extends "res://ui/transit_panel.gd"
## 查看任一建设步骤，完全不回写当前网络、乘客或随机数。
const Poster = preload("res://view/route_poster.gd")
var active := false
var playing := false
var resume := false
var index := 0
var total := 0
var speed := 1
var busy := false
var exported := ""
var poster := Poster.new()
var _title := ""
var _frame := {}
var _accum := 0.0
var _scrub := false
var _notice := ""
var _source
var _terrain: LevelData
var shared := false
var export_code := ""


func open(autoplay: bool) -> void:
	shared = false
	_source = h.simulation.journal
	_terrain = h.level
	export_code = ""
	active = true
	exported = ""
	_notice = ""
	_scrub = false
	speed = 1
	_title = h.map_name
	if Game.config.is_sandbox() and not Game.design.get("name", "").is_empty():
		_title += "   /   " + Game.design.name
	total = _source.entries.size()
	playing = autoplay and total > 1
	_seek(0 if playing else total - 1)


func open_shared(item: Dictionary) -> void:
	_source = preload("res://model/construction_log.gd").new()
	_source.restore(item.frames)
	_terrain = LevelData.new()
	item.city.configure(_terrain)
	shared = true
	export_code = ""
	exported = ""
	_title = item.title
	_notice = ""
	total = _source.entries.size()
	speed = 1
	active = true
	_scrub = false
	playing = total > 1
	_seek(0)


func _seek(to: int) -> void:
	_accum = 0
	index = clampi(to, 0, maxi(total - 1, 0))
	_frame = _source.frame(index)
	poster.compose(_frame, _terrain, _title)
	if index == total - 1:
		playing = false


func advance(delta: float) -> void:
	if not active or not playing or busy:
		return
	_accum += delta * speed
	if _accum >= 0.78:
		_seek(index + 1)


func _timeline(pos: Vector2) -> void:
	playing = false
	var rect: Rect2 = hits["timeline"]
	var pct := clampf((pos.x - rect.position.x) / rect.size.x, 0.0, 1.0)
	var to := roundi(pct * (total - 1))
	if to != index:
		_seek(int(to))


func input(event: InputEvent) -> bool:
	if busy:
		return false
	var action := ""
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE, KEY_G: action = "close"
			KEY_SPACE: action = "play"
			KEY_LEFT: action = "prev"
			KEY_RIGHT: action = "next"
			KEY_HOME: action = "first"
			KEY_END: action = "last"
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			_scrub = false
			return false
		action = hit(event.position)
	elif event is InputEventMouseMotion and _scrub and hits.has("timeline"):
		_timeline(event.position)
	match action:
		"close":
			active = false
			hits.clear()
			return true
		"play":
			if index == total - 1:
				_seek(0)
			playing = not playing and total > 1
		"prev", "next", "first", "last":
			playing = false
			match action:
				"prev": _seek(index - 1)
				"next": _seek(index + 1)
				"first": _seek(0)
				"last": _seek(total - 1)
		"timeline":
			_scrub = true
			_timeline(event.position)
		"speed": speed = 1 if speed == 4 else speed * 2
		"png", "svg": _export(action)
		"share": _share()
		"folder":
			if OS.shell_open(ProjectSettings.globalize_path(Poster.FOLDER)) != OK:
				_notice = ProjectSettings.globalize_path(Poster.FOLDER)
	return false


func _share() -> void:
	if shared or h.simulation == null:
		return
	playing = false
	var gallery := preload("res://data/gallery.gd").new()
	gallery.reload()
	var author: String = Loc.t("本机玩家", "Local player") if Save.needs_player_name() else Save.player_name()
	var data := gallery.Pack.make_replay(Game.city, h.level, _source.entries, _title, author)
	export_code = gallery.Pack.encode(data)
	var item := gallery.Pack.read(export_code)
	if item.is_empty() or not gallery.add(item, null, true):
		_notice = Loc.t("回放需要至少一条线，且不能超过分享容量。", "Build a line first. Large replays may exceed the size limit.")
		export_code = ""
		return
	_notice = Loc.t("回放已存入创意工坊。可以在那里复制分享码。", "Saved to Community. Open it there to copy the share code.")


func _export(format: String) -> void:
	playing = false
	busy = true
	_notice = Loc.t("正在导出…", "Writing…")
	exported = await poster.export_map(h, format)
	busy = false
	_notice = Loc.t("无法写入，请检查本地空间。", "Unable to save. Check local storage.") if exported.is_empty() else exported.get_file()


func draw(size: Vector2) -> void:
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	if narrow():
		_portrait()
		return
	button("close", r(86, 41, 180, 84), Loc.t("返回", "Back"))
	label(Loc.t("建设回放", "Build history"), r(314, 26, 746, 105), 49)
	right(_caption(), r(1002, 43, 789, 80), 28, TEAL)
	_draw_map(r(86, 137, 1716, 892))
	var x := 1846.0
	label(Loc.t("建设步骤", "Changes"), r(x, 124, 464, 81), 33)
	body(_changes(), r(x, 218, 460, 155), 27, MUTED)
	button("first", r(x, 396, 218, 82), Loc.t("开局", "Start"), index == 0, 26, INK)
	button("last", r(x+236, 396, 218, 82), Loc.t("最新", "Latest"), index == total-1, 26, INK)
	rule(x, 523, 2300)
	label(Loc.t("导出这一步", "Export this step"), r(x, 548, 456, 81), 32)
	button("png", r(x, 646, 218, 90), "PNG", true, 29)
	button("svg", r(x+236, 646, 218, 90), "SVG", true, 29)
	if not shared:
		button("share", r(x, 755, 454, 84), Loc.t("分享建设回放", "Share replay"), true, 26, INK)
	if _notice == "":
		body(Loc.t("PNG 适合分享，SVG 可放大打印。仅保存路网和图例。", "Share a PNG or print a scalable SVG. Includes the map and legend."), r(x, 866, 461, 139), 24)
	else:
		body(_notice, r(x, 849, 461, 110), 23, TEAL if exported != "" or export_code != "" else RED)
	if exported != "" and not OS.has_feature("mobile") and not OS.has_feature("web"):
		button("folder", r(x, 965, 454, 74), Loc.t("打开所在目录", "Open folder"), false, 25)
	rule(86, 1054, 2300)
	button("prev", r(86, 1081, 178, 86), Loc.t("上一步", "Prev"), false, 26)
	button("play", r(280, 1081, 252, 86), Loc.t("暂停", "Pause") if playing else Loc.t("播放", "Play"), true, 28, INK)
	button("next", r(548, 1081, 178, 86), Loc.t("下一步", "Next"), false, 26)
	_scrubber(r(782, 1080, 1286, 88))
	button("speed", r(2120, 1081, 180, 86), "%d×" % speed, false, 27)


func _caption() -> String:
	return Loc.t("第 %d / %d 步    ·    局内 %s", "Step %d / %d    ·    %s") % [index+1, total, time_string(_frame.time)]


func _changes() -> String:
	var step: Dictionary = _source.entries[index]
	var text := Loc.t("开局布局", "Opening layout")
	if index > 0:
		var changes := PackedStringArray()
		if not step.stops.is_empty():
			changes.append(Loc.t("新增 %d 站", "%d new stops") % step.stops.size())
		if not step.gone.is_empty():
			changes.append(Loc.t("撤销 %d 条线", "%d lines removed") % step.gone.size())
		if not step.up.is_empty():
			var nums := PackedStringArray()
			for line in step.up:
				nums.append(str(line[0] + 1))
			changes.append(Loc.t("更新线路 ", "Changed lines ") + ", ".join(nums).left(55))
		text = "   ·   ".join(changes)
	return text


func _draw_map(bounds: Rect2) -> void:
	var scale := minf(bounds.size.x / poster.size.x, bounds.size.y / poster.size.y)
	var extent := Vector2(poster.size) * scale
	var pos := bounds.get_center() - extent * 0.5
	fill(Rect2(pos, extent).grow(3), FAINT, 5)
	h.draw_set_transform_matrix(_space * Transform2D(0.0, Vector2.ONE * scale, 0.0, pos))
	poster.paint(h)
	h.draw_set_transform_matrix(_space)


func _scrubber(rect: Rect2) -> void:
	hits["timeline"] = rect
	var left := rect.position + Vector2(0, rect.size.y / 2)
	var knob := left + Vector2(rect.size.x * index / maxi(total - 1, 1), 0)
	h.draw_line(left, left + Vector2(rect.size.x, 0), FAINT, 10, true)
	h.draw_line(left, knob, TEAL, 10, true)
	for i in mini(total, 33):
		h.draw_circle(left + Vector2(rect.size.x * i / maxi(mini(total, 33) - 1, 1), 0), 4, WHITE, true, -1, true)
	dot(knob, 21, TEAL)


func _portrait() -> void:
	fit_region(Vector2(1240, 1980))
	button("close", r(55, 36, 190, 94), Loc.t("返回", "Back"))
	label(Loc.t("建设回放", "Build history"), r(293, 28, 900, 108), 50)
	_draw_map(r(52, 164, 1136, 646))
	label(_caption(), r(55, 844, 1130, 80), 35, TEAL)
	body(_changes(), r(55, 935, 1130, 113), 30)
	_scrubber(r(70, 1060, 1100, 100))
	button("prev", r(55, 1180, 230, 106), Loc.t("上一步", "Prev"))
	button("play", r(308, 1180, 350, 106), Loc.t("暂停", "Pause") if playing else Loc.t("播放", "Play"), true, 32, INK)
	button("next", r(681, 1180, 230, 106), Loc.t("下一步", "Next"))
	button("speed", r(934, 1180, 251, 106), "%d×" % speed)
	button("first", r(55, 1313, 551, 98), Loc.t("开局", "Start"), index == 0, 29, INK)
	button("last", r(634, 1313, 551, 98), Loc.t("最新", "Latest"), index == total - 1, 29, INK)
	rule(55, 1465, 1185)
	label(Loc.t("导出这一步", "Export this step"), r(55, 1501, 513, 96), 36)
	button("png", r(608, 1501, 274, 96), "PNG", true, 32)
	button("svg", r(908, 1501, 277, 96), "SVG", true, 32)
	if _notice == "":
		body(Loc.t("PNG 适合分享，SVG 可放大打印。仅保存路网和图例。", "Share a PNG or print a scalable SVG. Includes the map and legend."), r(55, 1644, 1130, 148), 28)
	else:
		body(_notice, r(55, 1644, 708, 142), 27, TEAL if exported != "" else RED)
	if not shared:
		button("share", r(55, 1813, 1130, 98), Loc.t("分享建设回放", "Share replay"), true, 30, INK)
	if exported != "" and not OS.has_feature("mobile") and not OS.has_feature("web"):
		button("folder", r(790, 1644, 395, 96), Loc.t("打开所在目录", "Open folder"), false, 25)
	finish_region()
