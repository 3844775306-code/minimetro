extends Control
## 票面使用游戏的中英文字库。输入交给原生 LineEdit，切换视口时保留输入和焦点。
const Palette := preload("res://ui/rail_style.gd")
const INK := Palette.INK
const MINT := Palette.MINT
const TEAL := Palette.TEAL
const PAPER := Palette.PAPER
const WHITE := Palette.WHITE
const MUTED := Palette.SUB
const RED := Palette.RUST
const LINE := Palette.HAIRLINE
const BRIGHT := Palette.BRIGHT
const LIGHT := Palette.LIGHT
const ROSE := Color("#FFE4D5")
const BOARD := Vector2(972, 606)
const PHONE := Vector2(484, 676)
const Gestures := preload("res://input/map_gestures.gd")
var board := Control.new()
var fields := {}
var buttons := {}
var notes := {}
var _phone := false
var _factor := 1.0
var _font_scale := 1.0
var _body := Vector2.ZERO
var _width := 0.0
var _keyboard := 0
var _finger := -1
var _last_pointer := Vector2.ZERO
var _decor := false


func _ready() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	board.name = "AccountTicket"
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(board)
	board.draw.connect(_draw_board)
	resized.connect(_resize)
	set_process(false)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#062631C7"))


func _draw_board() -> void:
	var shape := Rect2(Vector2.ZERO, board.size)
	board.draw_style_box(_box(Color("#00162046"), 23), Rect2(Vector2(0, 10), board.size))
	board.draw_style_box(_box(PAPER, 23), shape)
	var cap := _box(INK, 23)
	cap.corner_radius_bottom_right = 0
	if _phone:
		cap.corner_radius_bottom_left = 0
		board.draw_style_box(cap, Rect2(0,0,board.size.x,85))
		_envelope(Vector2(46,42), 0.82)
		_art_text(Loc.t("织轨账号","Railweft account"), Vector2(83,52), 27, WHITE)
		var end := Vector2(384,43)
		board.draw_line(end - Vector2(38,0),end,BRIGHT,6,true)
		board.draw_circle(end,10,BRIGHT,true,-1,true)
		board.draw_circle(end,5,INK,true,-1,true)
		return
	cap.corner_radius_top_right = 0
	board.draw_style_box(cap, Rect2(0,0,342,BOARD.y))
	_envelope(Vector2(60,66), 1.0)
	_art_text("R A I L W E F T",Vector2(103,73),18,BRIGHT)
	_art_text(Loc.t("织轨账号", "Your account"),Vector2(34,158),38,WHITE)
	var lines := [Loc.t("用邮箱验证身份。","Verify with your email."), Loc.t("在另一台设备登录后，","Sign in on a new device"), Loc.t("可以手动合并游戏纪录。","to merge your records.")]
	if _decor:
		lines = [Loc.t("本机保留当前进度。","Your local progress stays."), Loc.t("请只在自己的设备上","Only remember sign-in"), Loc.t("选择记住登录。","on a private device.")]
	for i in lines.size():
		_art_text(lines[i], Vector2(35,212+i*32),20,LIGHT,UiFonts.MEDIUM)
	var tracks := PackedVector2Array([Vector2(0,389),Vector2(83,389),Vector2(138,334),Vector2(236,334),Vector2(342,440)])
	board.draw_polyline(tracks, BRIGHT,8,true)
	for n in [1,2,3]:
		board.draw_circle(tracks[n],12,BRIGHT,true,-1,true)
		board.draw_circle(tracks[n],6,INK,true,-1,true)
	var accent := Vector2(157,334)
	board.draw_polyline(PackedVector2Array([Vector2(57,471),Vector2(57,434),accent,Vector2(157,306)]),Color("#FF9257"),7,true)
	board.draw_circle(accent,13,WHITE,true,-1,true)
	board.draw_circle(accent,6,INK,true,-1,true)
	Palette.city_art(board, "wuhan", Rect2(0,422,342,114))
	board.draw_dashed_line(Vector2(20,548), Vector2(322,548), Color(LIGHT,0.6),1.5,8)
	_art_text(Loc.t("线路与作品保存在本机", "Runs and creations stay local"), Vector2(30,583), 17, LIGHT,UiFonts.MEDIUM)


func _envelope(c: Vector2, scale_by: float) -> void:
	var extent := Vector2(25,18) * scale_by
	board.draw_style_box(_box(TEAL,6,BRIGHT,3),Rect2(c-extent, extent*2.0))
	board.draw_polyline(PackedVector2Array([c-extent+Vector2.ONE*3,c+Vector2(0,3),c+Vector2(extent.x-3,3-extent.y)]),BRIGHT,3,true)


func _art_text(value: String, at: Vector2, px: int, tint: Color, weight := UiFonts.TITLE) -> void:
	board.draw_string(UiFonts.get_font(weight), at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, tint)


func _box(color: Color, radius := 12, border := Color.TRANSPARENT, thickness := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.border_color = border
	style.set_border_width_all(thickness)
	style.set_content_margin_all(0)
	return style


func _font(widget: Control, px: int, weight: int, numeric := false) -> void:
	widget.add_theme_font_override("font", UiFonts.get_font(weight, numeric))
	widget.add_theme_font_size_override("font_size", roundi(float(px) * _font_scale))


func _position(widget: Control, local_box: Rect2) -> void:
	widget.position = _body + local_box.position
	widget.size = local_box.size


func _layout() -> void:
	_phone = size.x < size.y * 1.18
	var bounds := PHONE if _phone else BOARD
	_body = Vector2(26,104) if _phone else Vector2(384,27)
	_width = 432 if _phone else 546
	board.size = bounds
	var margin := Vector2(28,32) if _phone else Vector2(92,72)
	_factor = minf(size.x / (bounds.x + margin.x),size.y / (bounds.y + margin.y))
	board.scale = Vector2.ONE * _factor
	_position_card()
	board.queue_redraw()


func _keyboard_height() -> int:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return 0
	return maxi(0,DisplayServer.virtual_keyboard_get_height())


func _hide_keyboard() -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()


func _position_card() -> void:
	var center := (size - board.size * _factor) * 0.5
	var focus := get_viewport().gui_get_focus_owner()
	_keyboard = _keyboard_height()
	if _keyboard > 0 and focus is LineEdit and focus.get_parent() == board:
		var bottom := maxf(0, size.y - float(_keyboard) * size.y / maxf(float(get_window().size.y),1.0))
		var field_end := (focus.position.y + focus.size.y + 18.0) * _factor
		center.y = minf(center.y, bottom - field_end)
	board.position = center.round()


func _resize() -> void:
	if visible and is_inside_tree():
		var tall := _phone
		_layout()
		if tall != _phone:
			_reflow()


func _reflow() -> void:
	pass


func _wipe() -> void:
	for field in fields.values():
		field.clear()
		field.secret = true
	for widget in board.get_children():
		widget.visible = false
		widget.queue_free()
	fields.clear()
	buttons.clear()
	notes.clear()


func _note(id: String, value: String, box: Rect2, px := 20, color := MUTED, strong := false, wrap := false) -> Label:
	var note := Label.new()
	board.add_child(note)
	notes[id] = note
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	note.text = value
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	note.clip_text = true
	if wrap:
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.add_theme_constant_override("line_spacing", 0)
	note.add_theme_color_override("font_color", color)
	_font(note, px, UiFonts.ACTION if strong else UiFonts.MEDIUM)
	_position(note, box)
	return note


func _button(id: String, title: String, box: Rect2, variant := "link", px := 21) -> Button:
	var item := Button.new()
	item.name = id
	board.add_child(item)
	buttons[id] = item
	var fg := TEAL
	var bg := Color.TRANSPARENT
	var hover := MINT
	var active := LINE
	match variant:
		"key", "selected":
			bg = TEAL if variant == "key" else INK
			fg = WHITE
			hover = Palette.DEEP
			active = INK
		"soft":
			bg = MINT
			hover = Color("#C5E7D4")
		"tab":
			bg = Color("#E6EAE0")
			fg = MUTED
		"danger":
			bg = RED
			fg = WHITE
			hover = Color("#912D18")
			active = RED
		"warning":
			fg = RED
			hover = ROSE
		"exit":
			bg = Palette.DEEP if _phone else Color("#E6EAE0")
			fg = WHITE if _phone else INK
			hover = TEAL if _phone else LINE
			active = TEAL
	item.text = title
	item.clip_text = true
	item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_font(item,px, UiFonts.ACTION,true)
	for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color","font_hover_pressed_color"]:
		item.add_theme_color_override(key, fg)
	item.add_theme_color_override("font_disabled_color",MUTED)
	item.add_theme_stylebox_override("normal",_box(bg))
	item.add_theme_stylebox_override("hover",_box(hover))
	item.add_theme_stylebox_override("pressed",_box(active))
	item.add_theme_stylebox_override("disabled",_box(Color("#E4E8DF")))
	item.add_theme_stylebox_override("focus",_box(Color.TRANSPARENT,12,Palette.AMBER,3))
	item.pressed.connect(_choose.bind(id))
	_position(item,box)
	return item


func _field(id: String, title: String, prompt: String, y: float, width: float) -> LineEdit:
	_note(id, title, Rect2(0,y,width,33),19,INK,true)
	var edit := LineEdit.new()
	edit.name = id
	fields[id] = edit
	board.add_child(edit)
	_font(edit,23,UiFonts.MEDIUM,id=="code")
	edit.placeholder_text = prompt
	edit.max_length = 254 if id=="email" else (6 if id=="code" else 128)
	edit.clear_button_enabled = false
	edit.caret_blink = true
	edit.select_all_on_focus = false
	edit.add_theme_color_override("font_color",INK)
	edit.add_theme_color_override("caret_color",TEAL)
	edit.add_theme_color_override("selection_color",Color("#ACE2D1"))
	edit.add_theme_color_override("font_selected_color",INK)
	edit.add_theme_color_override("font_placeholder_color",Color("#647A79"))
	for mode in ["normal","focus","read_only"]:
		var style := _box(WHITE,11,TEAL if mode=="focus" else LINE,3 if mode=="focus" else 2)
		style.content_margin_left = 15
		style.content_margin_right = 12
		edit.add_theme_stylebox_override(mode,style)
	match id:
		"email":
			edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
		"password":
			edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD
			edit.secret = true
			edit.secret_character = "•"
		"code":
			edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	edit.text_submitted.connect(_submitted.bind(id))
	edit.focus_entered.connect(func(): _position_card.call_deferred())
	edit.focus_exited.connect(func(): _position_card.call_deferred())
	edit.text_changed.connect(_typing)
	_position(edit,Rect2(0,y+36,width,58))
	return edit


func _typing(_value: String) -> void:
	pass


func _submitted(_value: String, _field_id: String) -> void:
	pass


func _choose(_id: String) -> void:
	pass


## Android 关闭系统动画时，旧输入框发出的隐藏请求可能晚于新输入框的显示请求。
## 仅在表单内转移焦点时沿用输入法窗口，离开表单仍按正常流程收起键盘。
func _focus_field(target: LineEdit) -> void:
	var previous := get_viewport().gui_get_focus_owner() as LineEdit
	if OS.has_feature("android") and previous != null and previous != target \
			and previous.get_parent() == board and previous.virtual_keyboard_enabled:
		previous.virtual_keyboard_enabled = false
		target.grab_focus()
		previous.virtual_keyboard_enabled = true
		return
	target.grab_focus()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit:
			focus.release_focus()
			_hide_keyboard()
		accept_event()


## 游戏关闭了引擎的全局鼠标模拟。表单独立转发单指触控，不把事件送给地图。
func handle(event: InputEvent) -> void:
	var vp := get_viewport()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE \
			or event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B:
		vp.set_input_as_handled()
		var focus := vp.gui_get_focus_owner()
		if _keyboard > 0 and focus is LineEdit:
			focus.release_focus()
			_hide_keyboard()
		else:
			_choose("close")
		return
	if event is InputEventScreenTouch:
		vp.set_input_as_handled()
		if event.pressed and not event.canceled and _finger == -1:
			_finger = event.index
		if event.index != _finger:
			return
		var mouse := InputEventMouseButton.new()
		mouse.device = Gestures.TOUCH
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = event.pressed and not event.canceled
		mouse.button_mask = MOUSE_BUTTON_MASK_LEFT if mouse.pressed else 0
		mouse.position = Vector2(-1000,-1000) if event.canceled else event.position
		mouse.global_position = mouse.position
		_last_pointer = mouse.position
		if not mouse.pressed:
			_finger = -1
		elif OS.has_feature("android") and vp.gui_get_focus_owner() is LineEdit:
			for field: LineEdit in fields.values():
				if field.editable and field.get_global_rect().has_point(mouse.position):
					_focus_field(field)
					break
		vp.push_input(mouse, true)
	elif event is InputEventScreenDrag:
		vp.set_input_as_handled()
		if event.index == _finger:
			var motion := InputEventMouseMotion.new()
			motion.position = event.position
			motion.global_position = event.position
			motion.device = Gestures.TOUCH
			motion.relative = event.position - _last_pointer
			motion.button_mask = MOUSE_BUTTON_MASK_LEFT
			_last_pointer = event.position
			vp.push_input(motion, true)
