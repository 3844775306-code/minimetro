extends Control
## 地图编辑器：绘制水域、山脊和带原因的禁建区，保存到 user://custom_maps.json，
## 通过剪贴板 Base64 分享码导出/导入整张地图。

const WORLD := Vector2(2400.0, 1200.0)
const LAND := Color("#F3EFE6")
const TerrainInk := preload("res://view/terrain_ink.gd")
const WATER := TerrainInk.WATER
const BRUSHES := {"water": Color("#3086AC"), "hill": Color("#47764A"), "reserve": TerrainInk.FORBIDDEN}
const Style := preload("res://ui/rail_style.gd")
var panel := preload("res://ui/terrain_editor.gd").new(self)
var navigation := preload("res://ui/panel_navigation.gd").new()
var font: Font
var strong_font: Font
var type_scale := 1.0
var reduce_motion := false
var field: LineEdit
var pending := {}
var dialog := ""
var error := ""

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
var _redo_stack: Array = []
var _undo_stack: Array = []
var _toast := ""
var _toast_left := 0.0
var _shot_path := ""
var _demo_editor := false
var _submitting := false
var _emulation := true
var _finger := -1
var _oversampling := 0.0
var _saved_state := []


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
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_oversampling = get_viewport().oversampling_override
	_viewport_changed()
	font = UiFonts.get_font()
	strong_font = UiFonts.get_font(UiFonts.ACTION, true)
	type_scale = Profile.FONT_SCALES[int(Save.get_setting("font_step",0))]
	reduce_motion = Save.get_setting("reduce_motion",false)
	field = LineEdit.new()
	field.visible = false
	field.max_length = CustomMapStore.FILE_LIMIT
	field.add_theme_font_override("font",font)
	field.add_theme_color_override("font_color",Style.INK)
	field.add_theme_color_override("font_uneditable_color",Style.INK)
	field.add_theme_color_override("caret_color",Style.INK)
	var border := StyleBoxFlat.new()
	border.bg_color = Style.WHITE
	border.border_color = Style.TEAL
	border.set_border_width_all(3)
	border.set_corner_radius_all(12)
	border.content_margin_left = 20
	border.content_margin_right = 20
	for key in ["normal","focus","read_only"]:
		field.add_theme_stylebox_override(key,border)
	add_child(field)
	resized.connect(_viewport_changed)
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
	await Audio.finish()
	get_tree().quit(0 if err == OK else 1)


func _process(delta: float) -> void:
	if navigation.needs_redraw():
		queue_redraw()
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
	width = clampf(float(map.get("width",100)),40,240)


func _viewport_changed() -> void:
	_cancel_stroke()
	var win := DisplayServer.window_get_size()
	get_viewport().oversampling_override = 1.0 if win.x > 0 and win.x < win.y and win.x < 1500 else _oversampling


func _exit_tree() -> void:
	get_viewport().oversampling_override = _oversampling
	Input.emulate_mouse_from_touch = _emulation


func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_back()
	elif what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_cancel_stroke()
		panel.focus_key = ""


func _input(event: InputEvent) -> void:
	if navigation.handle(event,panel):
		get_viewport().set_input_as_handled()
		queue_redraw()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var action := ""
		if event.keycode == KEY_ESCAPE:
			action = "back"
		elif field.visible and event.keycode not in [KEY_ENTER,KEY_KP_ENTER]:
			return
		elif field.visible:
			action = "confirm"
		elif not drawing and dialog=="" and (event.ctrl_pressed or event.keycode in [KEY_Z, KEY_Y]):
			match event.keycode:
				KEY_Z: action = "redo" if event.shift_pressed else "undo"
				KEY_Y: action = "redo"
				KEY_S: action = "save"
		elif not drawing:
			action = panel.nav_key(event)
		if action!="":
			get_viewport().set_input_as_handled()
			_run_action(action)


func _back() -> void:
	if drawing:
		_cancel_stroke()
	elif dialog!="":
		_dismiss()
	elif _state() != _saved_state:
		_ask("leave")
	else:
		get_tree().change_scene_to_file("res://main.tscn")


func _ask(kind: String) -> void:
	dialog = kind
	error = ""
	panel.hits.clear()
	panel.focus_key = "cancel"
	queue_redraw()


func _dismiss() -> void:
	field.release_focus()
	field.visible = false
	field.text = ""
	dialog = ""
	pending = {}
	error = ""
	panel.hits.clear()
	panel.focus_key = ""
	queue_redraw()


func _confirm() -> void:
	match dialog:
		"leave":
			get_tree().change_scene_to_file("res://main.tscn")
		"upload":
			_dismiss()
			_upload_map()
		"import": _import_share(field.text)
		"preview":
			_remember()
			_apply_map(pending)
			editing_id = ""
			_dismiss()
			_toast_now(Loc.t("已打开草稿，可撤销本次导入","Copy opened. Undo to restore your draft."))
		"share":
			if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
				DisplayServer.clipboard_set(field.text)
				_dismiss()
				_toast_now(Loc.t("已复制地图分享码","Map code copied"))
			else:
				field.select_all()
				error = Loc.t("请手动复制选中的分享码。","Copy the selected code manually.")
				queue_redraw()


func _open_field(kind: String, value := "") -> void:
	_ask(kind)
	field.editable = kind=="import"
	field.text = value
	field.visible = true
	field.grab_focus()
	field.select_all()


func _swap(source: Array, target: Array) -> void:
	if source.is_empty():
		return
	target.append(_state())
	var snap: Array = source.pop_back()
	rivers = snap[0]
	mountains = snap[1]
	reserves = snap[2]
	reasons = snap[3]
	editing_id = snap[4]
	_name = snap[5]
	width = snap[6]
	_dirty = true
	_toast = ""


func _cancel_stroke() -> void:
	_finger = -1
	drawing = false
	current_center.clear()
	queue_redraw()


func _begin_stroke(pos: Vector2, pointer: int) -> void:
	if drawing:
		return
	var action := panel.hit(pos)
	if pointer >= 0:
		var safe := _map_rect() if dialog=="" else (field.get_global_rect() if field.visible else Rect2())
		var dp := preload("res://input/map_gestures.gd").units_per_dp(get_viewport())
		action = panel.touch_hit(pos,dp,safe)
		if action!="":
			navigation._pressed(panel,action)
	if action != "":
		_run_action(action)
	elif dialog=="" and _map_rect().has_point(pos):
		panel.focus_key = ""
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
	return [rivers.duplicate(), mountains.duplicate(), reserves.duplicate(), reasons.duplicate(), editing_id, _name, width]


func _remember() -> void:
	_redo_stack.clear()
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
	if dialog!="":
		if action=="confirm":
			_confirm()
		elif action=="cancel":
			_dismiss()
		queue_redraw()
		return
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
		"undo": _swap(_undo_stack,_redo_stack)
		"redo": _swap(_redo_stack,_undo_stack)
		"width_minus":
			width = maxf(40.0, width - 20.0)
		"width_plus":
			width = minf(240.0, width + 20.0)
		"save":
			_save_map()
		"share":
			_share_map()
		"upload":
			if not _map_data().is_empty():
				_ask("upload")
		"import":
			# 粘贴由玩家主动触发，避免打开空白输入页就读取系统剪贴板。
			_open_field("import","")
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
	_open_field("share",CustomMapStore.share_code(map))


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


func _import_share(code: String) -> void:
	var map := CustomMapStore.decode_share(code)
	if map.is_empty():
		error = Loc.t("分享码无效，原有地图未改动。","Invalid code. Your map is unchanged.")
		queue_redraw()
		return
	_dismiss()
	pending = map
	panel._preview_rect = Rect2()
	_ask("preview")


func _toast_now(text: String) -> void:
	_toast = text
	_toast_left = 2.6
	queue_redraw()


func _map_rect() -> Rect2:
	var area := panel.map_bounds(get_viewport_rect().size)
	map_scale = area.size.x/WORLD.x
	map_origin = area.position
	return area


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	return ((screen_pos - map_origin) / map_scale).clamp(Vector2.ZERO, WORLD)


func _world_to_screen(world_pos: Vector2) -> Vector2:
	return map_origin + world_pos * map_scale


func _tip() -> String:
	if not drawing and _map_rect().has_point(get_local_mouse_position()):
		var zone := TerrainSurvey.index_at(_screen_to_world(get_local_mouse_position()), reserves)
		if zone >= 0 and zone < reasons.size():
			var info: Array = CustomMapStore.REASONS[reasons[zone]]
			return Loc.t("禁建 · %s","Protected · %s") % Loc.t(info[0],info[1])
	match brush:
		"water": return Loc.t("拖动画出水系。跨越连续水面需要一座桥。","Drag to paint water. Each crossing uses a bridge.")
		"hill": return Loc.t("轻点或拖动形成山脊。穿山需要隧道。","Tap or drag to add hills. Trains need tunnels here.")
		_: return Loc.t("选择禁建原因后，轻点或拖动标出范围。","Choose a reason, then tap or drag to protect an area.")


func _draw() -> void:
	var vp := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, vp), Style.PAPER)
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
	panel.draw(vp)
	navigation.draw(panel)
