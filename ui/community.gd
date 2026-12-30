extends "res://ui/transit_panel.gd"
## 创意工坊。导入从不触改当前草稿。关卡先在隔离副本复跑，再写入作品库。
const Gallery := preload("res://data/gallery.gd")
const Pack := preload("res://data/creation.gd")
const Work := preload("res://data/workshop.gd")
const PAGE := 5
const SCOPES := ["local", "favorites", "mine", "hidden", "samples", "online"]
var active := false
var library := Gallery.new()
var pick := {}
var rows := []
var current := {}
var offset := 0
var scope := "local"
var category := "all"
var query := ""
var note := ""
var failed := false
var dialog := ""
var field: LineEdit
var verifier: Pack.Solution
var incoming := {}
var draft := {}
var layout := {}
var _author_score := {}
var _remote_import := false
var _land := preload("res://view/terrain_ink.gd").new()
var _paper := Rect2()
var _syncing := false
var _online := []
var _samples := {}
var _next_page := false
var _page_number := 0
var _online_key := 0
var _preview := {}
var _title := ""
var _publishing := false


func open(select_id := "") -> void:
	active = true
	hits.clear()
	library.reload()
	_syncing = false
	_online_key += 1
	_online.clear()
	_page_number = 0
	_next_page = false
	_publishing = false
	scope = "local"
	category = "all"
	query = ""
	note = ""
	dialog = ""
	offset = 0
	_refresh(select_id)
	if library.read_only:
		_message(Loc.t("作品库来自不同版本，请升级游戏。", "Newer library. Please update the game."), true)


func _refresh(id := "") -> void:
	var source := _online
	if scope == "samples":
		if _samples.is_empty():
			for name in ["wuhan","chongqing"]:
				var code := Gallery.Store.text("res://data/samples/" + name + ".mt12", Pack.MAX_CODE)
				var sample := Pack.read(code.strip_edges())
				if not sample.is_empty():
					_samples[sample.id] = sample
		source = []
		for sample in _samples.values():
			source.append(Gallery.summary(sample))
	rows = library.search(query, category, scope, source)
	var index := 0
	if id != "":
		for i in rows.size():
			if rows[i].id == id:
				index = i
				break
	offset = (index / PAGE) * PAGE
	_select(index)


func _select(index: int) -> void:
	pick = {}
	current = {}
	_preview.clear()
	_paper = Rect2()
	if index < 0 or index >= rows.size():
		return
	pick = rows[index]
	if scope == "samples":
		current = _samples.get(pick.id, {})
	elif scope != "online" or not library.get_item(pick.id).is_empty():
		current = library.read(pick.id)
		if scope == "online" and not current.is_empty() and not _same_metadata(current):
			current = {}
			_message(Loc.t("社区目录与本机文件不匹配。", "Catalog and local file do not match."), true)
		elif current.is_empty():
			_message(Loc.t("本机文件损坏，可移除后重新导入。", "Damaged local copy. Remove and re-import."), true)


func _message(value: String, error := false) -> void:
	failed = error
	note = value


func _author() -> String:
	return Loc.t("本机玩家", "Local player") if Save.needs_player_name() else Save.player_name().left(24)


func certify(design: Dictionary) -> void:
	open()
	draft = Pack.snapshot(design)
	var cert := Gallery.certificate(design)
	if draft.is_empty() or cert.is_empty():
		_message(Loc.t("请先在工坊通关当前版本。修改地形、车站、资源或规则后要重新通关。",
			"Clear this exact puzzle in Workshop first. Changes to the map, stops, stock or rules need a new clear."), true)
		dialog = "locked"
		return
	layout = cert.layout
	_author_score = {"ticks": int(cert.ticks), "stars": int(cert.stars), "delivered": int(cert.delivered)}
	_title = Loc.t("正在复算作者方案", "Checking your solution")
	incoming = {}
	verifier = Pack.Solution.new()
	if not verifier.start(draft, layout):
		_failed_check()


func receive(code: String, remote := false) -> void:
	var item := Pack.read(code.strip_edges())
	if item.is_empty() or (remote and not _same_metadata(item)):
		_message(Loc.t("分享码损坏、版本不兼容或内容不匹配。", "Invalid code, incompatible version or mismatched content."), true)
		return
	_remote_import = remote
	if item.kind == "replay":
		_accept(item, false)
		return
	_title = Loc.t("重新运行参考方案", "Replaying solution")
	incoming = item
	verifier = Pack.check(incoming)
	if verifier == null:
		_failed_check()


func _same_metadata(item: Dictionary) -> bool:
	var actual := Gallery.summary(item)
	for key in ["id", "kind", "title", "author", "category", "count", "city", "city_en", "ticks", "stars"]:
		if actual.get(key) != pick.get(key):
			return false
	return true


func advance() -> void:
	if not active or verifier == null:
		return
	verifier.advance()
	if not verifier.done:
		return
	if verifier.score.is_empty():
		_failed_check()
		return
	var mine := incoming.is_empty()
	if mine:
		if verifier.score != _author_score:
			_failed_check()
			return
		var data := Pack.make_puzzle(draft, layout, _author_score, _author())
		incoming = Pack.read(Pack.encode(data))
		_remote_import = false
	if incoming.is_empty() or not Pack.passed(incoming, verifier):
		_failed_check()
		return
	if _publishing:
		_publishing = false
		verifier = null
		incoming = {}
		_send_item()
		return
	_accept(incoming, mine)


func _accept(item: Dictionary, mine: bool) -> void:
	var ok := library.add(item, verifier, mine, _remote_import)
	verifier = null
	incoming = {}
	layout = {}
	draft = {}
	if not ok:
		_message(Loc.t("无法写入，检查空间或移除旧作品。", "Storage full. Remove older entries and try again."), true)
		return
	scope = "hidden" if library.get_item(item.id).reason != "" else "local"
	category = "all"
	query = ""
	_refresh(item.id)
	_message(Loc.t("已存入本机，可以复制分享码。", "Saved locally. Ready to share.") if mine else Loc.t("核验通过，已加入本机作品库。", "Checked and added to your library."))


func _failed_check() -> void:
	_publishing = false
	var mine := incoming.is_empty()
	verifier = null
	incoming = {}
	draft = {}
	layout = {}
	_message(Loc.t("无法完整复现这次通关或作品超出容量。已保留草稿，请减少改线次数后再试。", "The run did not reproduce or the work is too large. Draft kept. Try again with fewer edits.") if mine else Loc.t("参考方案未通关、超出资源或成绩不符，已拒绝导入。", "Import declined. Solution, resources or score did not check out."), true)
	dialog = "locked"


func _entry(kind: String) -> void:
	dialog = kind
	if field == null:
		field = LineEdit.new()
		h.add_child(field)
		field.alignment = HORIZONTAL_ALIGNMENT_LEFT
		field.add_theme_font_override("font", h.font)
		field.add_theme_color_override("font_color", INK)
		field.add_theme_color_override("caret_color", TEAL)
		field.add_theme_color_override("font_uneditable_color", INK)
		var bg := StyleBoxFlat.new()
		bg.bg_color = WHITE
		bg.border_color = TEAL
		bg.set_border_width_all(3)
		bg.set_corner_radius_all(15)
		bg.content_margin_left = 22
		bg.content_margin_right = 22
		for style in ["normal", "focus", "read_only"]:
			field.add_theme_stylebox_override(style, bg)
		field.text_submitted.connect(func(_s): _submit_entry())
	var clipboard := DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	field.max_length = 64 if kind == "search" else Pack.MAX_CODE
	field.editable = kind != "copy"
	field.text = query if kind == "search" else current.code if kind == "copy" else ""
	if kind == "paste" and clipboard and not OS.has_feature("web"):
		var clip := DisplayServer.clipboard_get().strip_edges()
		if clip.begins_with(Pack.PREFIX) and clip.length() <= Pack.MAX_CODE:
			field.text = clip
	field.visible = true
	field.grab_focus()
	field.select_all()


func _dismiss() -> void:
	if field != null and field.visible:
		field.release_focus()
		field.visible = false
	dialog = ""
	hits.clear()


func _submit_entry() -> void:
	if field == null or not field.visible:
		return
	var kind := dialog
	var value := field.text.strip_edges()
	_dismiss()
	if kind == "search":
		query = value
		_filter()
	elif kind == "paste":
		receive(value)
	elif kind == "copy":
		if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
			DisplayServer.clipboard_set(current.code)
			_message(Loc.t("分享码已复制。", "Code copied."))
		else:
			_message(Loc.t("当前设备不支持自动复制，请手动选中分享码。", "Select the code and copy it manually."), true)


func _filter() -> void:
	note = ""
	if scope == "online":
		_online.clear()
		_next_page = false
		_page_number = 0
	_refresh()
	if scope == "online":
		_fetch()


func input(event: InputEvent) -> String:
	var action := ""
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			action = "back"
		elif field == null or not field.visible:
			match event.keycode:
				KEY_LEFT: action = "prev"
				KEY_RIGHT: action = "next"
				KEY_F: action = "search"
				KEY_ENTER, KEY_KP_ENTER: action = "open"
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		action = hit(event.position)
	if action == "":
		return ""
	if action == "back":
		if dialog != "":
			_dismiss()
		elif verifier != null:
			_publishing = false
			verifier = null
			incoming = {}
			draft = {}
			layout = {}
			_message(Loc.t("已取消复算。", "Check cancelled."))
		else:
			active = false
			_online_key += 1
		return ""
	if verifier != null or _syncing:
		return ""
	if dialog != "":
		return _dialog_action(action)
	hits.clear()
	note = ""
	match action:
		"search", "paste": _entry(action)
		"clear":
			query = ""
			category = "all"
			_filter()
		"category":
			category = Gallery.CATEGORIES[posmod(Gallery.CATEGORIES.find(category)+1, Gallery.CATEGORIES.size())]
			_filter()
		"prev", "next": _turn(1 if action == "next" else -1)
		"examples":
			scope = "samples"
			category = "all"
			query = ""
			_filter()
		"create":
			active = false
			return "create"
		_:
			if action.begins_with("scope/"):
				scope = action.get_slice("/", 1)
				_filter()
			elif action.begins_with("pick/"):
				_select(int(action.get_slice("/", 1)))
			elif not pick.is_empty():
				return _item_action(action)
	return ""


func _turn(direction: int) -> void:
	var next := offset + direction * PAGE
	if next >= 0 and next < rows.size():
		offset = next
		_select(offset)
	elif scope == "online" and ((_next_page and direction > 0) or (direction < 0 and _page_number > 0)):
		_page_number += direction
		_fetch()


func _item_action(action: String) -> String:
	match action:
		"open":
			if scope == "samples":
				if not current.is_empty():
					receive(current.code)
				return ""
			if scope == "hidden":
				return ""
			if current.is_empty():
				if scope == "online":
					_download()
			else:
				return current.kind
		"copy":
			if not current.is_empty():
				_entry("copy")
		"remove", "report", "edit", "publish", "unlist": dialog = action
		"restore":
			library.change(pick.id, "reason", "")
			_refresh()
		"favorite":
			_change("favorite", not pick.favorite)
		_:
			if action.begins_with("rate/"):
				_change("rating", int(action.get_slice("/", 1)))
	return ""


func _dialog_action(action: String) -> String:
	if action == "submit":
		_submit_entry()
		return ""
	if action.begins_with("flag/") and dialog == "report":
		_dismiss()
		_change("reason", action.get_slice("/",1))
	if action == "confirm":
		var which := dialog
		_dismiss()
		match which:
			"edit":
				if not current.is_empty():
					return "edit"
			"remove":
				if library.remove(pick.id):
					_refresh()
				else:
					_message(Loc.t("移除失败", "Could not remove"), true)
			"publish": _publish()
			"unlist": _unlist()
	return ""


func _change(key: String, value: Variant) -> void:
	if not library.change(pick.id, key, value):
		_message(Loc.t("保存失败", "Change not saved"), true)
		return
	var row := library.get_item(pick.id)
	if key == "reason":
		_message(Loc.t("已在本机隐藏。离线举报仅存本机。", "Hidden. Offline reports stay on this device."))
	if Cloud.community.enabled and (row.remote or scope == "online"):
		_react(row, key)
	if scope == "online":
		for k in ["favorite", "rating", "reason"]:
			pick[k] = row[k]
	_refresh(pick.id)


func _fetch() -> void:
	if not Cloud.community.enabled:
		_message(Loc.t("本版本未连接社区服务器，仍可用分享码交换作品。", "This build is offline. Exchange codes to share creations."))
		return
	_syncing = true
	_online_key += 1
	Cloud.community.request("metro_catalog", {"p_query": query, "p_category": category,
		"p_offset": _page_number * 20}, _catalog.bind(_online_key))


func _catalog(code: int, result: Variant, seq: int) -> void:
	if seq != _online_key or not active:
		return
	_syncing = false
	if code != 200 or not result is Array or result.size() > 21:
		_message(Loc.t("拉取失败，已保留本机作品。", "Catalog unavailable. Local copies are safe."), true)
		return
	_online.clear()
	_next_page = result.size() > 20 and _page_number < 500
	for data in result.slice(0, 20):
		if not data is Dictionary:
			continue
		var local := library.get_item(str(data.get("id", "")))
		for key in ["favorite", "mine", "rating", "reason", "reported"]:
			data[key] = local.get(key, 0 if key == "rating" else "" if key == "reason" else false)
		data["remote"] = true
		if Gallery.valid_meta(data):
			_online.append(data)
	_refresh()


func _download() -> void:
	_syncing = true
	Cloud.community.request("metro_item", {"p_id": pick.id}, _received.bind(_online_key))


func _received(code: int, result: Variant, seq: int) -> void:
	if seq != _online_key or not active:
		return
	_syncing = false
	if code == 200 and result is String:
		receive(result, true)
	else:
		_message(Loc.t("无法获取作品，可能已下架。", "Could not fetch item. It may have been removed."), true)


func _publish() -> void:
	if not current.get("kind") in ["puzzle", "replay"] or not pick.mine or not Cloud.community.enabled:
		return
	if current.kind == "puzzle":
		var cert := Gallery.certificate(current.design)
		if cert.is_empty():
			_message(Loc.t("本机没有这份关卡的作者通关记录。", "No local author clear for this puzzle."), true)
			return
		verifier = Pack.check(current)
		incoming = current
		_publishing = true
		_title = Loc.t("上传前复算", "Pre-upload check")
		if verifier == null:
			_failed_check()
	else:
		_send_item()


func _send_item() -> void:
	_syncing = true
	var meta := Gallery.summary(current)
	for key in ["mine", "remote", "favorite", "rating", "reason", "reported"]:
		meta.erase(key)
	Cloud.community.request("metro_publish", {"p_meta": meta, "p_payload": current.code}, _sent.bind(_online_key))


func _sent(code: int, result: Variant, seq: int) -> void:
	if seq != _online_key or not active:
		return
	_syncing = false
	if code == 200 and result == "pending":
		library.change(pick.id, "remote", true)
		_message(Loc.t("已提交审核，通过后公开。", "Submitted for review. Visible after approval."))
	else:
		_message(Loc.t("提交失败，请检查网络、身份或重复作品。", "Submission failed. Check connection, account or duplicates."), true)


func _unlist() -> void:
	_syncing = true
	Cloud.community.request("metro_unlist", {"p_id": pick.id}, _withdrawn.bind(_online_key))


func _withdrawn(code: int, result: Variant, seq: int) -> void:
	if seq != _online_key or not active:
		return
	_syncing = false
	if code == 200 and result == true:
		library.change(pick.id, "remote", false)
		_message(Loc.t("已从社区撤下，保留本机副本。", "Withdrawn. Local copy kept."))
		if scope == "online":
			_fetch()
	else:
		_message(Loc.t("撤下失败，请检查发布账号。", "Could not withdraw. Check the publishing account."), true)


func _react(row: Dictionary, key: String) -> void:
	var reporting := key == "reason"
	var args := {"p_id": row.id, "p_reason": row.reason} if reporting else {
		"p_id": row.id, "p_rating": int(row.rating), "p_favorite": row.favorite}
	_syncing = true
	Cloud.community.request("metro_flag" if reporting else "metro_react", args, _reacted.bind(row.id, reporting, _online_key))


func _reacted(code: int, result: Variant, id: String, reporting: bool, seq: int) -> void:
	if seq != _online_key or not active:
		return
	_syncing = false
	if code == 200 and result == true:
		if not library.get_item(id).get("remote", false):
			library.change(id, "remote", true)
		if reporting:
			library.change(id, "reported", true)
		_message(Loc.t("举报已提交。", "Report sent.") if reporting else Loc.t("已同步。", "Synced."))
	else:
		_message(Loc.t("已存本机，尚未同步。", "Saved locally. Not synced."), true)


func draw(size: Vector2) -> void:
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	var stack := narrow()
	if stack:
		fit_region(Vector2(1260, 2330))
	var x := 74 if not stack else 56
	var w := 1116 if not stack else 1148
	button("back", r(x, 41, 166, 83), Loc.t("返回", "Back"))
	label(Loc.t("创意工坊", "Community"), r(x+205, 29, 418, 107), 52)
	if h.mode_menu:
		button("create", r(x+w-487, 41, 180, 83), Loc.t("创作", "Create"), false, 26)
	button("paste", r(x+w-288, 41, 288, 83), Loc.t("导入分享码", "Import code"), true, 27, INK)
	_list(x,w)
	if stack:
		origin.y += 1138
	x = 1282 if not stack else 56
	w = 1043 if not stack else 1148
	if pick.is_empty():
		_empty(x,w)
	else:
		_detail(x,w)
	if not note.is_empty() and dialog != "locked":
		fill(r(x, 1077, w, 88), Color("#F6DFD4") if failed else MINT, 14)
		center(note, r(x+10, 1080, w-20, 82), 25, RED if failed else TEAL)
	if stack:
		finish_region()
	if verifier != null or _syncing or dialog != "":
		_modal()


func _category(id: String) -> String:
	if id in Work.RULES:
		var pair: Array = Work.LABELS[Work.RULES.find(id)]
		return Loc.t(pair[0],pair[1])
	if id == "puzzle":
		return Loc.t("全部关卡", "Puzzles")
	if id == "replay":
		return Loc.t("建设回放", "Replays")
	return Loc.t("全部分类", "All kinds")


func _list(x: int, w: int) -> void:
	var names := [Loc.t("本机", "Library"), Loc.t("收藏", "Saved"), Loc.t("我的作品", "Mine"),
		Loc.t("已隐藏", "Hidden"), Loc.t("示例", "Demos"), Loc.t("社区", "Online")]
	var unit := (w + 14.0) / SCOPES.size()
	for i in SCOPES.size():
		button("scope/" + SCOPES[i], r(x+i*unit, 162, unit-14, 83), names[i], scope == SCOPES[i], 26)
	button("search", r(x, 271, w-411, 82), query if query != "" else Loc.t("搜索作品、城市或作者", "Find a title, city or author"), query != "", 27, INK)
	button("category", r(x+w-395, 271, 277, 82), _category(category) + "   ›", category != "all", 24, INK)
	button("clear", r(x+w-103, 271, 103, 82), Loc.t("清除", "Clear"), false, 22)
	if rows.is_empty():
		var hint := Loc.t("暂无匹配的作品", "No matching creations")
		if scope == "online" and not Cloud.community.enabled:
			hint = Loc.t("社区服务未启用", "Online service is off")
		elif scope == "local" and library.items.is_empty():
			hint = Loc.t("还没有本机作品", "Your library is empty")
		center(hint, r(x, 580, w, 90), 38)
		center(Loc.t("可以导入朋友的分享码，或保存自己的作品。", "Import a code or save your own creation."), r(x, 693, w, 63), 26, MUTED)
		if scope == "local" and library.items.is_empty() and h.mode_menu:
			button("examples", r(x + 207, 809, w - 414, 96), Loc.t("先看看示例作品", "Explore playable examples"), true, 29)
	for i in range(offset, mini(rows.size(),offset+PAGE)):
		var row: Dictionary = rows[i]
		var y := 386 + (i - offset) * 122
		var box := r(x, y, w, 108)
		hits["pick/%d" % i] = box
		var tint := TEAL if row.kind == "puzzle" else Color("#66519B")
		var chosen: bool = row.id == pick.id
		fill(box, MINT if chosen else WHITE, 17, tint if chosen else FAINT)
		if row.kind == "puzzle":
			station_icon(at(x+56,y+54), Shape.Kind.HEXAGON, 23, tint)
		else:
			station_icon(at(x+56,y+54), Shape.Kind.TRIANGLE, 24, tint)
		label(row.title, r(x+111, y+3, w-442, 59), 31)
		label(Loc.t(row.city, row.city_en) + "   /   " + row.author, r(x+111,y+57,w-425,44), 22, MUTED)
		right(_category(row.category), r(x+w-301,y+8,267,52), 25, tint)
		var summary := Loc.t("%d 站", "%d stops") % row.count if row.kind == "puzzle" else Loc.t("%d 步", "%d steps") % row.count
		if row.favorite:
			summary = "★    " + summary
		if scope == "online" and row.get("reviews",0) > 0:
			summary = "%.1f / 5    " % row.get("average",0.0) + summary
		right(summary, r(x+w-301,y+57,267,44), 22, MUTED)
	rule(x, 1015, x+w)
	chevron("prev", r(x, 1030, 92, 86), false)
	chevron("next", r(x+w-92, 1030, 92, 86), true)
	var page := 1 + offset / PAGE + (_page_number * 4 if scope == "online" else 0)
	var counter := Loc.t("第 %d 页", "Page %d") % page if scope == "online" else "%02d  /  %02d" % [page, maxi(1, ceili(rows.size()/float(PAGE)))]
	center(counter, r(x+109, 1030, w-218, 86), 26, MUTED)


func _empty(x: int, w: int) -> void:
	label(Loc.t("收集路线与灵感", "Build a collection"), r(x, 27, w, 113), 48)
	rule(x, 161, x+w)
	var art := r(x, 208, w, 336)
	fill(art, Color("#DFEBE5"), 27)
	var path := PackedVector2Array()
	for p in [Vector2(0.08,0.71),Vector2(0.29,0.71),Vector2(0.44,0.28),Vector2(0.72,0.28),Vector2(0.88,0.73)]:
		path.append(art.position + p * art.size)
	h.draw_polyline(path, TEAL, 16, true)
	var crossing := art.position + Vector2(0.52,0.28)*art.size
	var path2 := PackedVector2Array([crossing-Vector2(0,72),crossing,crossing+Vector2(0,140),crossing+Vector2(108,248)])
	h.draw_polyline(path2, Color("#D5683D"), 14, true)
	for i in path.size():
		station_icon(path[i], [0,1,0,2,3][i], 25)
	dot(crossing, 26)
	station_icon(path2[2], 0, 22)
	var tips := [
		[Loc.t("自制关卡", "Custom puzzles"), Loc.t("从线路工坊发车，通关后复算建设过程并生成分享码。", "Clear a Workshop puzzle. Verify your run to get a share code.")],
		[Loc.t("建设回放", "Build history"), Loc.t("在运营中打开「线路图」，保存完整的路网建设过程。", "Open Map during a run to save your construction replay.")],
		[Loc.t("离线交换", "Offline exchange"), Loc.t("分享码包含地图和关卡数据。导入作品不会覆盖设计槽。", "Codes include the map. Importing a creation leaves design slots untouched.")],
	]
	for i in tips.size():
		var y := 582 + i * 163
		label("0%d    %s" % [i+1, tips[i][0]], r(x, y, w, 62), 31, TEAL)
		body(tips[i][1], r(x, y+71, w, 88), 25)


func _detail(x: int, w: int) -> void:
	label(pick.title, r(x, 18, w, 88), 43)
	label(Loc.t(pick.city, pick.city_en) + "   /   " + pick.author, r(x, 94, w-292, 63), 27, MUTED)
	right(_category(pick.category), r(x+w-277, 94, 277, 63), 27, TEAL)
	var box := r(x, 173, w, 461)
	fill(box, Color("#E5EBDE"), 24)
	if scope == "hidden":
		center(Loc.t("作品已隐藏", "Hidden creation"), box, 39)
		var why := Loc.t("举报已提交", "Report sent") if pick.reported else Loc.t("仅在本机隐藏", "Hidden locally")
		center(why, r(x,647,w,93), 28, MUTED)
		button("restore", r(x, 790, w, 95), Loc.t("取消隐藏", "Unhide"), true)
		button("remove", r(x, 906, w, 95), Loc.t("移除本机副本", "Remove local copy"))
		return
	if current.is_empty():
		var online := scope == "online"
		var text := Loc.t("点下方按钮获取并校验内容", "Download and verify before opening") if online else Loc.t("文件不可用", "File unavailable")
		center(text, box, 32, MUTED)
		button("open" if online else "remove", r(x, 772, w, 104), Loc.t("下载并核验", "Download & check") if online else Loc.t("移除", "Remove"), true)
		return
	_map(box)
	var game: bool = pick.kind == "puzzle"
	if game:
		var d: Dictionary = current.design
		var record := Loc.t("参考 %d 星  ·  %.1f 秒", "Reference  %d stars · %.1fs") % [pick.stars, pick.ticks / 60.0]
		label(Loc.t("%d 秒内送达 %d 人", "%d s to deliver %d") % [d.time,d.goal], r(x, 645, w*0.5, 66), 27)
		right(record, r(x+w*0.5, 645, w*0.5, 66), 26, TEAL)
		label(Loc.t("%d 线    %d 车    %d 桥    %d 隧道    %d 人/分钟", "%d lines   %d trains   %d bridges   %d tunnels   %d/min") % [
			d.lines, d.trains+d.express, d.bridges, d.tunnels, d.flow], r(x,710,w,58), 24,MUTED)
	else:
		label(Loc.t("共 %d 个建设节点", "%d construction steps") % pick.count, r(x, 657, w, 73), 30)
		label(Loc.t("逐步播放，或拖动时间轴查看改线。", "Play or scrub through route changes."), r(x,722,w,56), 24,MUTED)
	if scope == "samples":
		body(Loc.t("示例保存在游戏内。导入后可离线体验，现有设计与进度不会改变。", "Included with the game. Import to try offline. Existing designs and progress stay untouched."), r(x,779,w,122),25)
		button("open", r(x,927,w,109), Loc.t("复算并加入本机", "Verify & save locally") if game else Loc.t("导入建设回放", "Import replay"), true, 30)
		return
	_score(x,w)
	var visible: bool = pick.mine and Cloud.community.enabled
	var span := (w+15.0)/(4 if visible else 3)
	button("open", r(x, 873, span-15, 89), Loc.t("挑战关卡", "Play") if game else Loc.t("看回放", "Watch"), true, 27)
	button("copy", r(x+span,873,span-15,89), Loc.t("分享码", "Share code"), false, 26)
	if game and h.mode_menu:
		button("edit", r(x+span*2,873,span-15,89), Loc.t("载入编辑", "Edit copy"), false, 26)
	else:
		button("favorite", r(x+span*2,873,span-15,89), Loc.t("已收藏", "Saved") if pick.favorite else Loc.t("收藏", "Save"), pick.favorite, 26)
	if visible:
		button("unlist" if pick.remote else "publish", r(x+span*3,873,span-15,89),
			Loc.t("撤下", "Withdraw") if pick.remote else Loc.t("提交社区", "Publish"), true, 25, INK)
	if game and h.mode_menu:
		button("favorite", r(x,977,span-15,74), Loc.t("已收藏", "Saved") if pick.favorite else Loc.t("收藏", "Save"), pick.favorite, 24)
	button("report", r(x+span,977,span-15,74), Loc.t("举报", "Report"), false, 24)
	button("remove", r(x+span*2,977,span-15,74), Loc.t("移除本机", "Remove"), false, 24)


func _map(box: Rect2) -> void:
	var scale := minf(box.size.x / 2400.0, box.size.y / 1200.0)
	var shift := box.get_center() - Vector2(1200,600)*scale
	if box != _paper:
		var level := LevelData.new()
		current.city.configure(level)
		_land.build(level, DrawUtil.rounded_rect(box, 24, 10), shift, Vector2.ONE*scale)
		_paper = box
		if current.kind == "replay":
			var history := Pack.Replay.Journal.new()
			history.restore(current.frames)
			_preview = history.frame(current.frames.size()-1)
	_land.draw(h)
	if current.kind == "puzzle":
		for st in current.design.stops:
			station_icon(shift + Vector2(st[0],st[1])*scale, st[2], 12)
	else:
		for route in _preview.lines:
			var path := PackedVector2Array()
			for pt in route[2]:
				path.append(shift+pt*scale)
			h.draw_polyline(path,route[1],7.0,true)
		for st in _preview.stops:
			station_icon(shift + st[0]*scale, st[1], 10)


func _score(x: int, w: int) -> void:
	var label_text := Loc.t("我的评分", "My rating")
	if pick.get("reviews", 0) > 0:
		label_text += "    %.1f / 5  (%d)" % [pick.average, pick.reviews]
	label(label_text, r(x,777,w-563,77), 25)
	for i in 5:
		var box := r(x+w-538+108*i,777,100,77)
		hits["rate/%d" % (i+1)] = box
		var shape := DrawUtil.offset(Shape.polygon(Shape.Kind.STAR, 27),box.get_center())
		h.draw_colored_polygon(shape, GOLD if i < pick.rating or box.has_point(mouse) else FAINT)


func _modal() -> void:
	hits.clear()
	mask_screen()
	fit_region(Vector2(1250, 765))
	fill(r(47, 52, 1156, 661), PAPER, 32)
	button("back", r(120,542,315,99), Loc.t("返回", "Back"))
	var text := ""
	var title := ""
	if verifier != null or _syncing:
		title = _title if verifier != null else Loc.t("正在连接社区", "Connecting")
		var value := float(verifier.ticks) / maxi(1,verifier.limit) if verifier != null else 0.0
		if verifier != null:
			fill(r(120, 291, 1001, 15), FAINT, 7)
			fill(r(120, 291, maxf(16.0, value*1001), 15), TEAL, 7)
			label(Loc.t("已模拟 %.1f 秒  ·  送达 %d 人", "Simulated %.1fs  ·  %d deliveries") % [verifier.ticks/60.0,verifier.sim.mission.progress],
				r(120,362,1001,85),32)
	elif field != null and field.visible:
		title = {"search":Loc.t("搜索作品", "Find creations"), "copy":Loc.t("分享码", "Share code"), "paste":Loc.t("粘贴分享码", "Paste code")}[dialog]
		var box := _space * r(120, 260, 1004, 105)
		field.position = box.position
		field.size = box.size
		field.add_theme_font_size_override("font_size", maxi(18,roundi(32*_space.get_scale().x)))
		label(Loc.t("只交换作品内容，不带玩家存档或账号。", "Creations do not include save files or accounts.") if dialog != "search"
			else Loc.t("可以输入标题、作者或城市。", "Type a title, author or city."),r(120,398,1004,65),26,MUTED)
		button("submit",r(469,542,655,99),{"search":Loc.t("搜索", "Search"),"copy":Loc.t("复制分享码", "Copy code"),"paste":Loc.t("校验并导入", "Verify & import")}[dialog],true,31)
	elif dialog == "locked":
		title = Loc.t("分享前还差一步", "Before sharing")
		text = note
	elif dialog == "report":
		title = Loc.t("选择举报原因", "Report a creation")
		text = Loc.t("将隐藏作品，原因会提交给社区审核。", "Hide this item and send the reason to moderation.") if pick.remote and Cloud.community.enabled else Loc.t("离线作品会在本机隐藏，举报原因保留在本机。", "Offline items and report reasons stay on this device.")
		for i in Gallery.REASONS.size():
			button("flag/"+Gallery.REASONS[i], r(120+339*i,372,323,99),
				[Loc.t("广告", "Spam"), Loc.t("不当内容", "Abuse"), Loc.t("关卡损坏", "Broken")][i])
	else:
		match dialog:
			"remove":
				title = Loc.t("移除本机副本？", "Remove local copy?")
				text = Loc.t("收藏和个人评分一并移除。已发布的社区作品不受影响。", "Local ratings and favorites will be removed too. Published copies are unaffected.")
			"edit":
				title = Loc.t("载入工坊？", "Open in Workshop?")
				text = Loc.t("将替换当前未保存草稿，保留全部设计槽。修改后需要自行通关才能分享。", "Replace your unsaved draft. Slots stay intact. Clear your edited design to share it.")
			"publish":
				title = Loc.t("提交到公开社区？", "Submit to the community?")
				text = Loc.t("审核后作品标题、作者名、地图、关卡或回放将公开。", "After review, the title, author, terrain and puzzle or replay will be public.") + "\n" + pick.title + "   /   " + pick.author
			"unlist":
				title = Loc.t("撤下社区作品？", "Withdraw creation?")
				text = Loc.t("停止新的社区下载。已保存的本机副本仍可使用。", "Stop new downloads. Local copies remain playable.")
		button("confirm", r(469,542,655,99), Loc.t("确认", "Confirm"), true, 31, INK)
	label(title, r(120,112,1004,109), 45)
	body(text,r(120,258,1004,103 if dialog == "report" else 230),30,INK)
	finish_region()
