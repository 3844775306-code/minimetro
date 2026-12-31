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
const Ink := preload("res://view/terrain_ink.gd")
var _tiles := {}
var _tile_offset := -1
var _lift := 0
var _map_cache := {}
var _syncing := false
var _online := []
var _samples := {}
var _next_page := false
var _page_number := 0
var _online_key := 0
var _title := ""
var _publishing := false


func open(select_id := "") -> void:
	active = true
	hits.clear()
	library.reload()
	focus_key = ""
	incoming = {}
	verifier = null
	draft = {}
	layout = {}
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
	_tiles.clear()
	_map_cache.clear()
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
	_map_cache.erase("main")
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
	if not active or verifier != null or _syncing:
		return
	incoming = {}
	var item := Pack.read(code.strip_edges())
	if item.is_empty() or (remote and not _same_metadata(item)):
		_message(Loc.t("分享码无效、版本不兼容或与目录不符。原有作品和草稿未改动。",
			"Invalid code, incompatible version or mismatched catalog. Your library and draft are intact."), true)
		dialog = "invalid"
		focus_key = "back"
		hits.clear()
		return
	# 解析只生成内存副本。明确选择导入后才复跑关卡和写入本机。
	incoming = item
	_remote_import = remote
	failed = false
	_map_cache.erase("incoming")
	dialog = "preview"
	focus_key = "back"
	note = ""
	hits.clear()


func _import_blocked() -> bool:
	return incoming.is_empty() or library.read_only or (library.items.size()>=Gallery.LIMIT and library.get_item(incoming.id).is_empty())


func _import() -> void:
	if _import_blocked():
		return
	if incoming.kind == "replay":
		_accept(incoming, false)
		return
	_title = Loc.t("重新运行参考方案", "Replaying solution")
	verifier = Pack.check(incoming)
	if verifier == null:
		_failed_check()


## 缩略图只读取当前页的本机副本，一帧至多解码一份。远端目录不会触发下载。
func _load_tile() -> void:
	if rows.is_empty() or scope in ["online","hidden"] or dialog != "" or _syncing:
		return
	if _tile_offset != offset or _tiles.size() > PAGE:
		_tiles.clear()
		_tile_offset = offset
		_map_cache.clear()
	for i in range(offset, mini(rows.size(),offset+PAGE)):
		var id: String = rows[i].id
		if _tiles.has(id):
			continue
		var data: Dictionary
		if id == pick.get("id"):
			data = current
		elif scope == "samples":
			data = _samples.get(id, {})
		else:
			data = library.read(id)
		var tile := {}
		if not data.is_empty():
			tile = {"city":data.city, "kind":data.kind, "id":id}
			if data.kind == "puzzle":
				tile.design = {"stops":data.design.stops}
			else:
				tile.frame = _last_frame(data)
		_tiles[id] = tile
		return


func _last_frame(data: Dictionary) -> Dictionary:
	var history := Pack.Replay.Journal.new()
	history.restore(data.frames)
	return history.frame(data.frames.size()-1)


func _same_metadata(item: Dictionary) -> bool:
	var actual := Gallery.summary(item)
	for key in ["id", "kind", "title", "author", "category", "count", "city", "city_en", "ticks", "stars"]:
		if actual.get(key) != pick.get(key):
			return false
	return true


func advance() -> void:
	if not active:
		return
	if verifier == null:
		_load_tile()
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
		dialog = "invalid"
		_message(Loc.t("未能写入，请检查空间或作品库容量。原有存档保留。", "Could not save. Check storage or library limits. Your saves are intact."), true)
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
	focus_key = ""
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
				KEY_TAB: action = nav_key(event)
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					action = focus_key if hits.has(focus_key) else "open" if dialog.is_empty() else ""
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		action = hit(event.position)
	if action in ["", "@focus"]:
		return ""
	if action == "back":
		if dialog != "":
			if dialog == "preview":
				incoming = {}
				_map_cache.erase("incoming")
				_message(Loc.t("导入已取消，作品库未改动。","Import cancelled. Library unchanged."))
			_dismiss()
		elif _syncing:
			_syncing = false
			_online_key += 1
			_message(Loc.t("已停止等待，可稍后刷新。", "Stopped waiting. Refresh to check the result."))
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
		"retry": _filter()
		"library":
			scope = "local"
			category = "all"
			query = ""
			_filter()
		"search", "paste": _entry(action)
		"clear", "clear_results":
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
	if dialog == "preview" and action == "confirm":
		if _import_blocked():
			return ""
		_dismiss()
		_import()
		return ""
	if dialog == "invalid" and action == "again":
		_dismiss()
		_entry("paste")
		return ""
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
	if pick.is_empty():
		return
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
	var tall := narrow()
	rail_layout(Vector2(2400,1340),Vector2(1180,2430))
	var end := 1143 if tall else 2320
	var x := 37 if tall else 80
	var w := end-x if tall else 1090
	nav_back(Loc.t("创意工坊", "Community"),end+x,"back",Loc.t("返回","Back"))
	if h.mode_menu:
		tool_button("create",r(end-555,7 if tall else 21,203,98),"edit",Loc.t("创作","Create"),false,31)
	tab_button("paste",r(end-339,7 if tall else 21,339,98),Loc.t("导入分享码","Import code"),true,32,TEAL)
	_lift = 133 * mini(3, PAGE-rows.size()) if tall and not rows.is_empty() and rows.size()<PAGE else 0
	_list(x,w)
	if tall:
		origin.y += 1203-_lift
		rule(x,0,end)
	else:
		h.draw_line(at(1213,184),at(1213,1283),FAINT,2)
		x = 1256
		w = end-x
		origin.y += 142
	if pick.is_empty():
		_empty(x,w)
	else:
		_detail(x,w)
	if not note.is_empty() and dialog == "":
		origin.y += _lift
		fill(r(x, 1076, w, 96), Color("#F6DFD4") if failed else MINT, 14)
		paragraph(note, r(x+22, 1085, w-44, 84), 27, RED if failed else TEAL)
	if verifier == null and not _syncing and dialog == "":
		focus_frame()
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
	var names := [Loc.t("本机", "Library"), Loc.t("收藏", "Saved"), Loc.t("我的", "Mine"),
		Loc.t("已隐藏", "Hidden"), Loc.t("示例", "Demos"), Loc.t("社区", "Online")]
	var unit := (w+10.0)/SCOPES.size()
	var y0 := 142 if narrow() else 186
	for i in SCOPES.size():
		tab_button("scope/"+SCOPES[i],r(x+i*unit,y0,unit-10,94),names[i],scope==SCOPES[i],29)
	var y := y0+116
	tool_button("search",r(x,y,w-434,93),"search",query if query != "" else Loc.t("搜索作品、城市或作者", "Title, city or author"),false,30)
	tab_button("category",r(x+w-419,y,308,93),_category(category)+"  ›",category!="all",28,TEAL)
	tool_button("clear",r(x+w-100,y,100,93),"close" if query!="" or category!="all" else "retry")
	var foot := 1071-_lift if narrow() else 1156
	if rows.is_empty():
		var title := Loc.t("没有符合条件的作品", "No matching creations")
		var info := Loc.t("清除筛选，或搜索其他城市和作者。", "Clear filters or try another city or author.")
		var action := "clear_results"
		var caption := Loc.t("清除筛选","Clear filters")
		if scope=="online" and (not Cloud.community.enabled or failed):
			var offline := not Cloud.community.enabled
			title = Loc.t("社区暂未连接", "Community offline") if offline else Loc.t("社区暂不可用","Community unavailable")
			info = Loc.t("仍可游玩本机作品、查看示例，或用分享码交换作品。","Play local creations, browse demos or import codes without a connection.")
			action = "scope/local" if offline else "retry"
			caption = Loc.t("打开本机作品库","Open library") if offline else Loc.t("重新连接","Retry")
		elif library.items.is_empty() and scope=="local" and query=="":
			title = Loc.t("本机作品库还是空的", "Your library is empty")
			info = Loc.t("从武汉的限时挑战或重庆的建设回放开始。","Try Wuhan’s puzzle or watch Chongqing’s network take shape.")
			action = "examples"
			caption = Loc.t("查看内置示例", "Browse demos")
		elif scope in ["favorites","hidden","mine"] and query=="" and category=="all":
			title = {"mine":Loc.t("还没有自己的作品","No creations yet"),"favorites":Loc.t("还没有收藏","No favorites yet"),"hidden":Loc.t("没有隐藏作品","Nothing hidden")}[scope]
			info = Loc.t("你可以在本机作品库里管理作品。","Manage your collection from the library.")
			action = "library"
			caption = Loc.t("打开本机作品库","Open library")
		glyph("book" if scope!="online" else "offline", at(x+w/2.0,520),87,TEAL)
		mid(title,r(x,598,w,102),44)
		mid(info,r(x+6,711,w-12,90),29,MUTED,false)
		tab_button("library" if action=="scope/local" else action,r(x+177,848,w-354,116),caption,true,34,TEAL)
		return
	var gap := 139 if narrow() else 145
	for i in range(offset, mini(rows.size(),offset+PAGE)):
		var row: Dictionary = rows[i]
		y = y0+240+(i-offset)*gap
		var box := r(x,y,w,gap-10)
		var key := "pick/%d" % i
		hits[key] = box
		var tint := TEAL if row.kind=="puzzle" else Color("#65519A")
		var chosen: bool = row.id == pick.id
		fill(box, MINT if chosen else WHITE, 16, tint if chosen or box.has_point(mouse) else FAINT, 3 if chosen else 2)
		var tile: Dictionary = _tiles.get(row.id, {})
		if tile.is_empty():
			glyph("off" if scope=="hidden" else ("target" if row.kind=="puzzle" else "play"),box.position+Vector2(105,63),63,tint)
		else:
			_miniature(tile,r(x+15,y+15,187,96),key)
		face(row.title,r(x+227,y+5,w-522,68),33)
		face(Loc.t(row.city,row.city_en)+"   /   "+row.author,r(x+227,y+71,w-517,49),25,MUTED,false)
		trailing(_category(row.category),r(x+w-281,y+6,254,65),28,tint,true)
		var summary := Loc.t("%d 站", "%d stops") % row.count if row.kind=="puzzle" else Loc.t("%d 步","%d steps") % row.count
		if row.favorite:
			summary = "★   "+summary
		if scope=="online" and row.get("reviews",0)>0:
			summary = "%.1f / 5    " % row.get("average",0.0)+summary
		trailing(summary,r(x+w-289,y+71,262,49),25,MUTED)
	tool_button("prev",r(x,foot,152,105),"prev")
	tool_button("next",r(x+w-152,foot,152,105),"next")
	var page := 1 + offset / PAGE + (_page_number * 4 if scope=="online" else 0)
	var counter := Loc.t("第 %d 页","Page %d") % page if scope=="online" else "%02d   /   %02d" % [page, maxi(1,ceili(rows.size()/float(PAGE)))]
	mid(counter,r(x+169,foot,w-338,105),29,MUTED)


func _empty(x: int, w: int) -> void:
	face(Loc.t("收集路线与灵感", "Build a collection"), r(x, 27, w, 113), 48)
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
		face("0%d    %s" % [i+1, tips[i][0]], r(x, y, w, 62), 31, TEAL)
		paragraph(tips[i][1], r(x, y+71, w, 88), 25)


func _detail(x: int, w: int) -> void:
	face(pick.title, r(x, 18, w, 88), 43)
	face(Loc.t(pick.city, pick.city_en) + "   /   " + pick.author, r(x, 94, w-292, 63), 27, MUTED)
	trailing(_category(pick.category), r(x+w-277, 94, 277, 63), 27, TEAL)
	var box := r(x, 173, w, 461 + mini(_lift,96))
	fill(box, Color("#E5EBDE"), 28)
	if scope == "hidden":
		mid(Loc.t("作品已隐藏", "Hidden creation"), box, 39)
		var why := Loc.t("举报已提交", "Report sent") if pick.reported else Loc.t("仅在本机隐藏", "Hidden locally")
		mid(why, r(x,647,w,93), 28, MUTED)
		tab_button("restore", r(x, 790, w, 95), Loc.t("取消隐藏", "Unhide"), true)
		tab_button("remove", r(x, 906, w, 95), Loc.t("移除本机副本", "Remove local copy"))
		return
	if current.is_empty():
		var online := scope == "online"
		var text := Loc.t("点下方按钮获取并校验内容", "Download and verify before opening") if online else Loc.t("文件不可用", "File unavailable")
		mid(text, box, 32, MUTED)
		tab_button("open" if online else "remove", r(x, 772, w, 104), Loc.t("下载并核验", "Download & check") if online else Loc.t("移除", "Remove"), true)
		return
	_miniature(current,box,"main")
	var initial := origin.y
	var space := _lift - mini(_lift,96)
	origin.y += mini(_lift,96)
	var game: bool = pick.kind == "puzzle"
	if game:
		var d: Dictionary = current.design
		var record := Loc.t("参考 %d 星  ·  %.1f 秒", "Reference  %d stars · %.1fs") % [pick.stars, pick.ticks / 60.0]
		face(Loc.t("%d 秒内送达 %d 人", "%d s to deliver %d") % [d.time,d.goal], r(x, 645, w*0.5, 66), 32)
		trailing(record, r(x+w*0.5, 645, w*0.5, 66), 30, TEAL)
		face(Loc.t("%d 线    %d 车    %d 桥    %d 隧道    %d 人/分钟", "%d lines   %d trains   %d bridges   %d tunnels   %d/min") % [
			d.lines, d.trains+d.express, d.bridges, d.tunnels, d.flow], r(x,710,w,58), 29,MUTED)
	else:
		face(Loc.t("共 %d 个建设节点", "%d construction steps") % pick.count, r(x, 657, w, 73), 30)
		face(Loc.t("只读回放，可拖动时间轴查看改线。", "Read-only replay. Scrub to see route changes."), r(x,722,w,56), 29,MUTED)
	if space >= 164:
		var help := Loc.t("拖动时间轴可逐步查看线路、车站和列车的变化。","Scrub through edits to see how stations and routes were built.")
		if game:
			var pair: Array = Work.BRIEFS[Work.RULES.find(current.design.rule)]
			help = Loc.t(pair[0],pair[1])
		fill(r(x,787,w,132),MINT)
		paragraph(help,r(x+25,800,w-50,109),31,TEAL)
		origin.y += 164
		space -= 164
	if scope == "samples":
		paragraph(Loc.t("示例保存在游戏内。导入后可离线体验，现有设计与进度不会改变。", "Included with the game. Import to try offline. Existing designs and progress stay untouched."), r(x,809,w,114+maxi(0,space-48)),30)
		tab_button("open", r(x,930+maxi(0,space-42),w,119+mini(32,space)), Loc.t("预览导入关卡", "Preview puzzle") if game else Loc.t("预览导入回放", "Preview replay"), true, 35,TEAL)
		origin.y = initial
		return
	_score(x,w)
	origin.y += maxf(0, space - 105)
	var extra := mini(48,maxi(0,space/2))
	var visible: bool = pick.mine and Cloud.community.enabled
	var span := (w+15.0)/(4 if visible else 3)
	tab_button("open", r(x, 873, span-15, 89+extra), Loc.t("挑战关卡", "Play") if game else Loc.t("看回放", "Watch"), true, 31,TEAL)
	tab_button("copy", r(x+span, 873, span-15, 89+extra), Loc.t("分享码", "Share code"), false, 30)
	if game and h.mode_menu:
		tab_button("edit", r(x+span*2, 873, span-15, 89+extra), Loc.t("载入编辑", "Edit copy"), false, 30)
	else:
		tab_button("favorite", r(x+span*2, 873, span-15, 89+extra), Loc.t("已收藏", "Saved") if pick.favorite else Loc.t("收藏", "Save"), pick.favorite, 26)
	if visible:
		tab_button("unlist" if pick.remote else "publish", r(x+span*3, 873, span-15, 89+extra),
			Loc.t("撤下", "Withdraw") if pick.remote else Loc.t("提交社区", "Publish"), true, 25, INK)
	if game and h.mode_menu:
		tab_button("favorite", r(x,977+extra,span-15,80+extra), Loc.t("已收藏", "Saved") if pick.favorite else Loc.t("收藏", "Save"), pick.favorite, 28)
	tab_button("report", r(x+span,977+extra,span-15,80+extra), Loc.t("举报", "Report"), false, 28)
	tab_button("remove", r(x+span*2,977+extra,span-15,80+extra), Loc.t("移除本机", "Remove"), false, 28)
	origin.y = initial


func _miniature(item: Dictionary, box: Rect2, key: String) -> void:
	var tiny := key.begins_with("pick/")
	var scale := minf(box.size.x/2400.0,box.size.y/1200.0)
	var shift := box.get_center()-Vector2(1200,600)*scale
	var data: Dictionary = _map_cache.get(key,{})
	if data.get("box") != box or data.get("id") != item.id:
		var level := LevelData.new()
		item.city.configure(level)
		var ink := Ink.new()
		ink.build(level,DrawUtil.rounded_rect(box,10 if tiny else 23,8),shift,Vector2.ONE*scale)
		data = {"box":box, "id":item.id, "ink":ink}
		if item.kind == "replay":
			data.frame = item.frame if item.has("frame") else _last_frame(item)
		_map_cache[key] = data
	fill(box,Color("#E5EBDE"),10 if tiny else 23)
	data.ink.draw(h)
	var radius := 5 if tiny else 13
	if item.kind == "puzzle":
		for st in item.design.stops:
			var pos := shift + Vector2(st[0],st[1])*scale
			if tiny:
				h.draw_circle(pos,3.8,INK,true,-1,true)
			else:
				station_icon(pos, st[2], radius)
	else:
		for route in data.frame.lines:
			var path := PackedVector2Array()
			for pt in route[2]:
				path.append(shift+pt*scale)
			if path.size() >= 2:
				h.draw_polyline(path,route[1],4.0 if tiny else 8.0,true)
		for st in data.frame.stops:
			if tiny:
				h.draw_circle(shift+st[0]*scale,3.4,INK,true,-1,true)
			else:
				station_icon(shift+st[0]*scale,st[1],10)


func _import_preview() -> void:
	modal_layout(Vector2(1100,1260),46)
	fill(r(0,0,1100,1260),PAPER,30)
	var item := incoming
	var puzzle: bool = item.kind == "puzzle"
	var exists := not library.get_item(item.id).is_empty()
	var blocked := _import_blocked()
	glyph("target" if puzzle else "play",at(98,108),72,TEAL)
	var kind := Loc.t("自制关卡","Custom puzzle") if puzzle else Loc.t("只读回放","Read-only replay")
	face(Loc.t("导入预览", "Import preview"),r(174,42,534,132),49)
	trailing(kind,r(696,47,332,126),30,TEAL,true)
	rule(62,186,1038)
	face(item.title,r(65,209,972,82),43)
	face(Loc.t(item.city.name_zh,item.city.name_en)+"   /   "+item.author,r(65,296,970,62),29,MUTED,false)
	_miniature(item,r(64,384,972,439),"incoming")
	var summary := Loc.t("共 %d 步  ·  仅播放，不修改路网", "%d edits  ·  Watch without changing a run") % item.count
	if puzzle:
		var design: Dictionary = item.design
		summary = Loc.t("%s    %d 站    %d 秒内送达 %d 人","%s    %d stops    %d s to deliver %d") % [
			_category(item.category),item.count,design.time,design.goal]
	face(summary,r(65,841,968,72),32)
	var target := Loc.t("格式兼容，将加入本机作品库。设计槽、草稿和存档不变。", "Compatible format. Saves to your library. Drafts, slots and saves stay intact.")
	if exists:
		target = Loc.t("本机已有此作品。更新副本会保留收藏与评分，草稿不变。", "Already in your library. Keeps your rating, favorites and unfinished draft.")
	if blocked:
		target = Loc.t("作品库为只读或已满。请更新版本或清理空间后再试。","Library full or read-only. Update the game or free some space.")
	paragraph(target,r(65,931,969,127),30,RED if blocked else MUTED)
	tab_button("back",r(62,1089,358,112),Loc.t("取消","Cancel"),false,35)
	if not blocked:
		var cta := Loc.t("复算通过后存入","Verify & save") if puzzle else Loc.t("存入本机","Save locally")
		action_button("confirm",r(443,1089,594,112),cta,false,34)
	focus_frame()
	finish_region()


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
	if dialog == "preview":
		_import_preview()
		return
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
		button("submit",r(469,542,655,99),{"search":Loc.t("搜索", "Search"),"copy":Loc.t("复制分享码", "Copy code"),"paste":Loc.t("预览作品", "Preview")}[dialog],true,31)
	elif dialog == "invalid":
		title = Loc.t("导入未完成", "Import not completed")
		text = note
		action_button("again",r(469,542,655,99),Loc.t("重新粘贴","Paste again"))
	elif dialog == "locked":
		title = Loc.t("分享前还差一步", "Before sharing")
		text = note
	elif dialog == "report":
		title = Loc.t("选择举报原因", "Report a creation")
		text = Loc.t("将隐藏作品，原因会提交给社区审核。", "Hide this item and send the reason to moderation.") if pick.remote and Cloud.community.enabled else Loc.t("离线作品会在本机隐藏，举报原因保留在本机。", "Offline items and report reasons stay on this device.")
		for i in Gallery.REASONS.size():
			direct_only["flag/"+Gallery.REASONS[i]] = true
			button("flag/"+Gallery.REASONS[i], r(120+339*i,372,323,99),
				[Loc.t("广告", "Spam"), Loc.t("不当内容", "Abuse"), Loc.t("关卡损坏", "Broken")][i])
	else:
		match dialog:
			"remove":
				title = Loc.t("移除本机副本？", "Remove local copy?")
				text = Loc.t("收藏和个人评分一并移除。已发布的社区作品不受影响。", "Local ratings and favorites will be removed too. Published copies are unaffected.")
			"edit":
				title = Loc.t("载入工坊？", "Open in Workshop?")
				text = Loc.t("编辑副本不会写入设计槽。撤销可还原上一份草稿。修改后须自行通关才能分享。", "Edit a copy. Undo restores your draft. Slots stay intact. Clear the edited puzzle to share it.")
			"publish":
				title = Loc.t("提交到公开社区？", "Submit to the community?")
				text = Loc.t("审核后作品标题、作者名、地图、关卡或回放将公开。", "After review, the title, author, terrain and puzzle or replay will be public.") + "\n" + pick.title + "   /   " + pick.author
			"unlist":
				title = Loc.t("撤下社区作品？", "Withdraw creation?")
				text = Loc.t("停止新的社区下载。已保存的本机副本仍可使用。", "Stop new downloads. Local copies remain playable.")
		if dialog in ["remove","publish","unlist"]:
			direct_only["confirm"] = true
		var captions := {
			"remove":Loc.t("移除副本","Remove copy"),
			"edit":Loc.t("编辑副本","Edit a copy"),
			"publish":Loc.t("提交审核","Submit for review"),
			"unlist":Loc.t("撤下作品","Withdraw")
		}
		var caption: String = captions.get(dialog,Loc.t("确认","Confirm"))
		tab_button("confirm", r(469,542,655,99), caption, true, 31, RED if dialog in ["remove","unlist"] else TEAL)
	face(title, r(120,112,1004,109), 45)
	paragraph(text,r(120,258,1004,103 if dialog == "report" else 230),30,INK)
	focus_frame()
	finish_region()
