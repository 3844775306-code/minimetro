extends Control
## 地图编辑器：绘制水域、山脊和带原因的禁建区，保存到 user://custom_maps.json，
## 通过剪贴板 Base64 分享码导出/导入整张地图。

const WORLD := Vector2(2400.0, 1200.0)
const LAND := Color("#F3EFE6")
const TerrainInk := preload("res://view/terrain_ink.gd")
const WATER := TerrainInk.WATER
const BRUSHES := {"water": Color("#3086AC"), "hill": Color("#47764A"), "reserve": TerrainInk.FORBIDDEN}
const DESK := Color("#D8D0C1")
const INK := Color("#2B2B2B")
const MUTED := Color("#7C7568")
const PAPER := Color("#FBF8F1")

var rivers: Array[PackedVector2Array] = []
var mountains: Array[PackedVector2Array] = []
var reserves: Array[PackedVector2Array] = []
var reasons: Array = []
var brush := "water"
var reason := "wetland"
var _terrain := TerrainInk.new()
var _dirty := true
var _name := ""
var current_center := PackedVector2Array()
var width := 100.0
var drawing := false
var map_origin := Vector2.ZERO
var map_scale := 1.0
var editing_id := ""
var _buttons: Array = []
var _undo_stack: Array = []
var _toast := ""
var _toast_left := 0.0
var _font: Font
var _shot_path := ""
var _demo_editor := false
var _submitting := false
var _emulation := true
var _finger := -1
var _saved_state := []
var _leave_until := 0


func _ready() -> void:
	_emulation = Input.emulate_mouse_from_touch
	Input.emulate_mouse_from_touch = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			_shot_path = arg.trim_prefix("--shot=")
		elif arg == "--editor-demo":
			_demo_editor = true
	_font = UiFonts.get_font()
	# 恢复上次最后保存的自定义地图，方便继续修改
	var maps := CustomMapStore.load_maps()
	if not maps.is_empty():
		var map: Dictionary = maps[maps.size() - 1]
		_apply_map(map)
	_saved_state = _state()
	if _demo_editor:
		rivers.append(CityMaps.editor_band(PackedVector2Array([
			Vector2(300, 380), Vector2(700, 520), Vector2(1100, 430),
			Vector2(1500, 620), Vector2(2000, 500),
		]), 110.0))
	queue_redraw()
	if _shot_path != "":
		_capture_and_quit()


func _capture_and_quit() -> void:
	await get_tree().create_timer(0.45).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var err := image.save_png(_shot_path)
	print("EDITOR_SCREENSHOT ", _shot_path, " err=", err)
	get_tree().quit(0 if err == OK else 1)


func _process(delta: float) -> void:
	if _toast_left > 0.0:
		_toast_left = maxf(0.0, _toast_left - delta)
		if _toast_left <= 0.0:
			_toast = ""
		queue_redraw()


func _apply_map(map: Dictionary) -> void:
	var city := CustomMapStore.to_city_map(map)
	rivers = city.rivers.duplicate()
	mountains = city.mountains.duplicate()
	reserves = city.restricted_zones.duplicate()
	reasons = map.get("reasons", []).duplicate()
	_name = city.name_zh
	_dirty = true
	editing_id = city.id
	width = float(map.get("width", 100.0))


func _exit_tree() -> void:
	Input.emulate_mouse_from_touch = _emulation


func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_back()
	elif what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_cancel_stroke()
		_leave_until = 0


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_back()
	elif event.ctrl_pressed and event.keycode in [KEY_Z, KEY_S] and not drawing:
		get_viewport().set_input_as_handled()
		_run_action("undo" if event.keycode == KEY_Z else "save")


func _back() -> void:
	if drawing:
		_cancel_stroke()
		return
	if _state() != _saved_state and Time.get_ticks_msec() >= _leave_until:
		_toast_now(Loc.t("地图尚未保存，再按一次返回可放弃修改。", "Unsaved map. Press Back again to discard changes."))
		_leave_until = Time.get_ticks_msec() + 2600
		return
	get_tree().change_scene_to_file("res://main.tscn")


func _cancel_stroke() -> void:
	_finger = -1
	drawing = false
	current_center.clear()
	queue_redraw()


func _begin_stroke(pos: Vector2, pointer: int) -> void:
	if drawing:
		return
	var action := _button_at(pos)
	if action != "":
		_run_action(action)
	elif _map_rect().has_point(pos):
		_leave_until = 0
		_finger = pointer
		drawing = true
		current_center = PackedVector2Array([_screen_to_world(pos)])
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin_stroke(event.position, -1)
		elif drawing and _finger == -1:
			_finish_stroke()
	elif event is InputEventMouseMotion:
		if drawing and _finger == -1:
			_add_point(event.position)
		elif not drawing:
			queue_redraw()
	elif event is InputEventScreenTouch:
		if event.canceled:
			if _finger == event.index:
				_cancel_stroke()
		elif event.pressed:
			_begin_stroke(event.position, event.index)
		elif drawing and _finger == event.index:
			_finish_stroke()
	elif event is InputEventScreenDrag and drawing and _finger == event.index:
		_add_point(event.position)


func _add_point(screen_pos: Vector2) -> void:
	var world := _screen_to_world(screen_pos)
	if current_center.is_empty() or current_center[current_center.size() - 1].distance_to(world) >= 8.0:
		current_center.append(world)
		queue_redraw()


func _state() -> Array:
	return [rivers.duplicate(), mountains.duplicate(), reserves.duplicate(), reasons.duplicate(), editing_id, _name]


func _remember() -> void:
	_undo_stack.append(_state())
	if _undo_stack.size() > 64:
		_undo_stack.pop_front()
	_dirty = true


func _finish_stroke() -> void:
	_finger = -1
	drawing = false
	var band := PackedVector2Array()
	if current_center.size() >= 2:
		band = CityMaps.editor_band(current_center, width, brush != "reserve")
	elif not current_center.is_empty() and brush != "water":
		for i in 32:
			band.append(current_center[0] + Vector2.from_angle(i * TAU / 32.0) * width * 0.5)
	if band.size() >= 3:
		_remember()
		match brush:
			"water": rivers.append(band)
			"hill": mountains.append(band)
			"reserve":
				reserves.append(band)
				reasons.append(reason)
	current_center = PackedVector2Array()
	queue_redraw()


func _run_action(action: String) -> void:
	if action == "back":
		_back()
		return
	_leave_until = 0
	match action:
		"water", "hill", "reserve":
			brush = action
		"reason":
			var keys := CustomMapStore.REASONS.keys()
			reason = keys[(keys.find(reason) + 1) % keys.size()]
			brush = "reserve"
		"new", "clear":
			_remember()
			rivers.clear()
			mountains.clear()
			reserves.clear()
			reasons.clear()
			if action == "new":
				editing_id = ""
				_name = ""
		"undo":
			if not _undo_stack.is_empty():
				var snap: Array = _undo_stack.pop_back()
				rivers = snap[0]
				mountains = snap[1]
				reserves = snap[2]
				reasons = snap[3]
				editing_id = snap[4]
				_name = snap[5]
				_dirty = true
		"width_minus":
			width = maxf(40.0, width - 20.0)
		"width_plus":
			width = minf(240.0, width + 20.0)
		"save":
			_save_map()
		"share":
			_share_map()
		"upload":
			_upload_map()
		"import":
			_import_share()
	queue_redraw()


func _map_data() -> Dictionary:
	if rivers.is_empty() and mountains.is_empty() and reserves.is_empty():
		_toast_now(Loc.t("请先绘制水域、山地或禁建区", "Draw water, a hill or a no-build zone first"))
		return {}
	var title := _name
	if title.is_empty():
		title = Loc.t("自定义地图 %d", "Custom Map %d") % (CustomMapStore.load_maps().size() + 1)
	var map := CustomMapStore.new_map(rivers, width, title, mountains, reserves, reasons)
	if editing_id != "":
		map["id"] = editing_id
	return map


func _save_map() -> void:
	var map := _map_data()
	if map.is_empty():
		return
	if CustomMapStore.save_map(map):
		editing_id = map.id
		_name = map.name_zh
		_saved_state = _state()
		CityMaps.reload()
		_toast_now(Loc.t("已保存，可从城市列表进入", "Saved to the city list"))
	else:
		_toast_now(Loc.t("保存失败，请检查地图数据和存储空间", "Save failed. Check the map and storage."))


func _share_map() -> void:
	var map := _map_data()
	if map.is_empty():
		return
	var code := CustomMapStore.share_code(map)
	DisplayServer.clipboard_set(code)
	_toast_now(Loc.t("分享码已复制，共 %d 字符", "Copied %d characters to the clipboard") % code.length())


func _upload_map() -> void:
	if _submitting:
		return
	var map := _map_data()
	if map.is_empty():
		return
	_submitting = true
	_toast_now(Loc.t("正在提交地图…", "Submitting map…"))
	if Cloud == null or not Cloud.upload_map(map, _upload_result):
		_upload_result("failed")


func _upload_result(state: String) -> void:
	_submitting = false
	match state:
		"pending": _toast_now(Loc.t("已提交审核，通过后显示在地图大厅。", "Submitted for review. Visible after approval."))
		"public": _toast_now(Loc.t("已提交到地图大厅", "Submitted to the map hall"))
		"local": _toast_now(Loc.t("当前离线，已加入本机大厅。", "Offline. Added to this device only."))
		_: _toast_now(Loc.t("未能上传，请检查网络或地图数据。", "Upload failed. Check the connection or the map."))


func _import_share() -> void:
	var map := CustomMapStore.decode_share(DisplayServer.clipboard_get())
	if map.is_empty():
		_toast_now(Loc.t("剪贴板里没有有效分享码", "No valid code on the clipboard"))
		return
	_remember()
	_apply_map(map)
	editing_id = ""
	_toast_now(Loc.t("已从剪贴板导入地图", "Map imported"))


func _toast_now(text: String) -> void:
	_toast = text
	_toast_left = 2.6
	queue_redraw()


func _map_rect() -> Rect2:
	var vp := get_viewport_rect().size
	var avail := Vector2(vp.x - 90.0, vp.y - 340.0)
	map_scale = minf(avail.x / WORLD.x, avail.y / WORLD.y)
	map_scale = maxf(map_scale, 0.1)
	var size := WORLD * map_scale
	map_origin = Vector2((vp.x - size.x) * 0.5, 227.0 + (avail.y - size.y) * 0.5)
	return Rect2(map_origin, size)


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	return ((screen_pos - map_origin) / map_scale).clamp(Vector2.ZERO, WORLD)


func _world_to_screen(world_pos: Vector2) -> Vector2:
	return map_origin + world_pos * map_scale


func _button_at(pos: Vector2) -> String:
	for raw in _buttons:
		var button: Dictionary = raw
		if (button["rect"] as Rect2).has_point(pos):
			return String(button["action"])
	return ""


func _draw() -> void:
	var vp := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, vp), DESK)
	_map_rect()
	# 地图本体
	draw_set_transform(map_origin, 0.0, Vector2(map_scale, map_scale))
	draw_rect(Rect2(Vector2.ZERO, WORLD), WATER)
	var land := DrawUtil.rounded_rect(Rect2(Vector2(110, 110), WORLD - Vector2(220, 220)), 72.0, 12)
	draw_colored_polygon(land, LAND)
	if _dirty:
		var settings := LevelData.new()
		settings.rivers = rivers
		settings.mountain_zones = mountains
		settings.restricted_zones = reserves
		_terrain.build(settings, land)
		_dirty = false
	_terrain.draw(self)
	if not current_center.is_empty():
		var color := Color(BRUSHES[brush], 0.56)
		if current_center.size() >= 2:
			draw_polyline(current_center, color, width, true)
		draw_circle(current_center[-1], width * 0.5, color, true, -1, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_buttons.clear()
	var cx := vp.x * 0.5
	var start := cx - 858
	_text_centered(Loc.t("地图编辑器", "Map editor"), start + 133, 75, 38, INK)
	var nav := [
		["new", Loc.t("新建", "New")], ["undo", Loc.t("撤销", "Undo")],
		["clear", Loc.t("清空", "Clear")], ["save", Loc.t("保存", "Save")],
		["share", Loc.t("分享码", "Copy code")], ["import", Loc.t("导入", "Import")],
		["upload", Loc.t("上传大厅", "Upload")], ["back", Loc.t("返回", "Back")],
	]
	for i in nav.size():
		_button(nav[i][0], nav[i][1], Rect2(start + 295 + i * 179, 24, 165, 72),
			Color("#086F71") if nav[i][0] == "save" else Color.TRANSPARENT)
	var tools := [
		["water", Loc.t("水域 · 桥梁", "Water · bridge")],
		["hill", Loc.t("山地 · 隧道", "Hills · tunnel")],
		["reserve", Loc.t("禁建区", "No-build zone")],
	]
	for i in tools.size():
		var key: String = tools[i][0]
		_button(key, tools[i][1], Rect2(start + 234 * i, 120, 220, 78),
			BRUSHES[key] if brush == key else Color.TRANSPARENT)
	var row: Array = CustomMapStore.REASONS[reason]
	_button("reason", Loc.t("原因 · %s  ›", "Reason · %s  ›") % Loc.t(row[0], row[1]),
		Rect2(start + 702, 120, 506, 78), Color.TRANSPARENT)
	_button("width_minus", "−", Rect2(start + 1255, 120, 104, 78), Color.TRANSPARENT)
	_text_centered(Loc.t("笔宽 %d", "Size %d") % int(width), start + 1485, 169, 26, INK)
	_button("width_plus", "+", Rect2(start + 1610, 120, 104, 78), Color.TRANSPARENT)
	var tip := Loc.t("拖动绘制地形，点击“原因”切换下一块禁建区的用途", "Drag to paint. Select Reason to set the next protected area.")
	if not drawing:
		var zone := TerrainSurvey.index_at(_screen_to_world(get_local_mouse_position()), reserves)
		if zone >= 0 and zone < reasons.size():
			var info: Array = CustomMapStore.REASONS[reasons[zone]]
			tip = Loc.t("禁建 · %s", "No building · %s") % Loc.t(info[0], info[1])
	_text_centered(_toast if _toast != "" else tip, cx, vp.y - 69.0, 25, INK)
	_text_centered(Loc.t("%d 片水域    %d 处山地    %d 个禁建区", "%d waters    %d ridges    %d no-build zones")
		% [rivers.size(), mountains.size(), reserves.size()], cx, vp.y - 26.0, 22, Color("#57574E"))


func _button(action: String, caption: String, rect: Rect2, selected: Color) -> void:
	_buttons.append({"action": action, "rect": rect})
	var active := selected.a > 0
	var over := rect.has_point(get_local_mouse_position())
	var poly := DrawUtil.rounded_rect(rect, 16, 8)
	draw_colored_polygon(poly, selected if active else (Color.WHITE if over else PAPER))
	draw_polyline(DrawUtil.closed(poly), Color(INK, 0.32 if over else 0.13), 2.0, true)
	_text_centered(caption, rect.get_center().x, rect.get_center().y + 10, 27,
		Color.WHITE if active else INK)


func _text_centered(text: String, center_x: float, baseline_y: float, size: int,
		color: Color) -> void:
	if _font == null:
		return
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	draw_string(_font, Vector2(center_x - w * 0.5, baseline_y), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)
