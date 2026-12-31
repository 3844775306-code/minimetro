extends RefCounted
## 焦点只在最上层面板的真实命中区之间移动。不保存 UI 对象或旧屏幕坐标。
const Style := preload("res://ui/rail_style.gd")
const PAD := -17
var gamepad := false
var _owner := 0
var _direction := Vector2.ZERO
var _selected := ""
var _press := 0
var _press_owner := 0
var _press_key := ""
var _focus_start := 0
var _hint_until := 0
var _last_frame := false


func reset() -> void:
	_owner = 0
	_direction = Vector2.ZERO
	_selected = ""
	_press_key = ""


func _visible(panel, key: String) -> bool:
	if not panel.hits.has(key):
		return false
	var rect: Rect2 = panel.hits[key]
	return rect.has_area() and panel.h.get_viewport_rect().has_point(rect.get_center())


func _choices(panel) -> Array[String]:
	var keys: Array[String] = []
	for key in panel.hits:
		if key is String and _visible(panel,key):
			keys.append(key)
	return keys


func _sync(panel, keys: Array[String]) -> bool:
	var switched: bool = _owner!=panel.get_instance_id()
	if switched or _selected not in keys:
		_owner = panel.get_instance_id()
		_selected = ""
		for safe in ["stay","cancel", "keep", "row_0",panel.focus_key]:
			if safe in keys:
				_selected = safe
				break
		if _selected=="" and not keys.is_empty():
			_selected = keys[0]
		panel.focus_key = _selected
		_focus_start = Time.get_ticks_msec()
		return true
	return false


func _move(panel, keys: Array[String], direction: Vector2) -> String:
	var source: Rect2 = panel.hits[_selected]
	var origin := source.get_center()
	var best := INF
	var next := _selected
	var wrap := ""
	var wrap_cost := INF
	for key in keys:
		if key == _selected:
			continue
		var box: Rect2 = panel.hits[key]
		var delta := box.get_center()-origin
		var forward := delta.dot(direction)
		var side := absf(delta.dot(direction.orthogonal()))
		var projected := absf((source.size+box.size).dot(direction.orthogonal()))*0.5
		var gap := maxf(0,side-projected)
		var cost := forward+side*0.7+gap*3.1
		if forward>2.0 and cost<best:
			best = cost
			next = key
		if forward < -2.0 and cost<wrap_cost:
			wrap_cost = cost
			wrap = key
	return wrap if next==_selected and wrap!="" else next


func _event_key(viewport: Viewport, code: Key) -> void:
	for pressed in [true,false]:
		var key := InputEventKey.new()
		key.device = PAD
		key.keycode = code
		key.pressed = pressed
		viewport.push_input(key,true)


func _activate(viewport: Viewport, point: Vector2) -> void:
	for pressed in [true,false]:
		var click := InputEventMouseButton.new()
		click.device = PAD
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point
		click.global_position = point
		click.pressed = pressed
		viewport.push_input(click,true)


func handle(event: InputEvent, panel) -> bool:
	if panel == null or event.device == PAD:
		return false
	var button := -1
	var direction := Vector2.ZERO
	if event is InputEventJoypadMotion:
		if event.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			return false
		var axis := Vector2.RIGHT if event.axis == JOY_AXIS_LEFT_X else Vector2.DOWN
		if absf(event.axis_value) < 0.32 and _direction.abs()==axis:
			_direction = Vector2.ZERO
		if absf(event.axis_value) < 0.67 or _direction!=Vector2.ZERO:
			return false
		direction = axis*signf(event.axis_value)
		_direction = direction
	elif event is InputEventJoypadButton and event.pressed:
		button = event.button_index
		match button:
			JOY_BUTTON_DPAD_UP: direction = Vector2.UP
			JOY_BUTTON_DPAD_DOWN: direction = Vector2.DOWN
			JOY_BUTTON_DPAD_LEFT: direction = Vector2.LEFT
			JOY_BUTTON_DPAD_RIGHT: direction = Vector2.RIGHT
			JOY_BUTTON_A,JOY_BUTTON_B,JOY_BUTTON_START,JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER: pass
			_: return false
	else:
		if (event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey) and event.pressed:
			if gamepad:
				panel.focus_key = ""
				reset()
			gamepad = false
			if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
				_pressed(panel,panel.hit(event.position))
		return false
	var view: Viewport = panel.h.get_viewport()
	gamepad = true
	_hint_until = Time.get_ticks_msec()+2700
	if button in [JOY_BUTTON_B,JOY_BUTTON_START]:
		_event_key(view,KEY_ESCAPE)
		return true
	var keys := _choices(panel)
	if keys.is_empty():
		return true
	var first := _sync(panel,keys)
	if direction!=Vector2.ZERO or button in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
		if not first:
			if direction!=Vector2.ZERO:
				_selected = _move(panel,keys,direction)
			else:
				var step := 1 if button==JOY_BUTTON_RIGHT_SHOULDER else -1
				_selected = keys[posmod(keys.find(_selected)+step,keys.size())]
		_focus_start = Time.get_ticks_msec()
		panel.focus_key = _selected
		Audio.play("focus")
	elif button==JOY_BUTTON_A and not first:
		_pressed(panel,_selected)
		_activate(view,panel.hits[_selected].get_center())
	return true


func _pressed(panel,key: String) -> void:
	_press_key = key
	_press = Time.get_ticks_msec()
	_press_owner = panel.get_instance_id()


## 静态编辑页仅在有按压、焦点动效或提示时更新，最后一帧负责擦掉提示。
func needs_redraw() -> bool:
	var now := Time.get_ticks_msec()
	var painting := (_press_key != "" and now-_press < 110) or (gamepad and now <= _hint_until)
	var dirty := painting or _last_frame
	_last_frame = painting
	return dirty


func draw(panel, back := true) -> void:
	if panel == null:
		return
	var now := Time.get_ticks_msec()
	if not panel.h.reduce_motion and _press_key!="" and now-_press<110 and _press_owner==panel.get_instance_id() and _visible(panel,_press_key):
		var fraction := 1.0-(now-_press)/110.0
		panel.fill(panel.hits[_press_key],Color(Style.TEAL,0.16*fraction),13)
	if not gamepad:
		return
	var keys := _choices(panel)
	if keys.is_empty():
		return
	_sync(panel,keys)
	var box: Rect2 = panel.hits[_selected]
	var offset := 0.0 if panel.h.reduce_motion else 6.0*(1.0-clampf((now-_focus_start)/110.0,0,1))
	var border := DrawUtil.closed(DrawUtil.rounded_rect(box.grow(5+offset),15,6))
	panel.h.draw_polyline(border,Style.WHITE,11,true)
	panel.h.draw_polyline(border,Style.RUST,5,true)
	if now>_hint_until:
		return
	var size: Vector2 = panel.h.get_viewport_rect().size
	var k := clampf(2400.0/size.x,0.95,1.24) if size.x>size.y else 1.62
	var extent := Vector2(383 if back else 230,67)*k
	var x := clampf(box.get_center().x-extent.x*0.5,16.0,size.x-extent.x-16)
	var y := box.end.y+15 if box.position.y<extent.y+34 else box.position.y-extent.y-15
	var rect := Rect2(x,y,extent.x,extent.y)
	panel.fill(rect,Style.INK,14,Style.WHITE,2.5)
	Style.glyph(panel.h,"pad",rect.position+Vector2(37,34)*k,40*k,Style.BRIGHT)
	var label := Loc.t("A  选择     B  返回","A  Select     B  Back") if back else Loc.t("A  选择","A  Select")
	panel.mid(label,rect.grow_individual(-71*k,0,-14*k,0),roundi(24*k),Style.WHITE)
