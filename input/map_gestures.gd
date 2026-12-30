extends RefCounted
## 单指沿用既有点击/拖拽判定。短暂等待第二指，避免捏合时误铺线或翻转折角。
const TOUCH := 17922
const GRACE := 0.085
const MIN_ZOOM := 0.92
const MAX_ZOOM := 4.0
var manual := false
var zoom := 1.0
var center := Vector2.ZERO
var _points := {}
var _start := Vector2.ZERO
var _last := Vector2.ZERO
var _pending := false
var _pressed := false
var _pinch := false
var _can_pinch := false
var _age := 0.0
var _distance := 0.0
var _initial_zoom := 1.0
var _anchor := Vector2.ZERO
var _panning := false
var _slop := 8.0
var _moved := false
var _restore_accumulation := false


## 换算一次物理触摸距离。相机缩放仅影响世界中的拾取半径，不影响界面拖动阈值。
static func units_per_dp(vp: Viewport) -> float:
	var density := 1.0
	if OS.has_feature("android") or OS.has_feature("ios"):
		density = clampf(DisplayServer.screen_get_dpi() / 160.0, 1.0, 5.0)
	elif OS.has_feature("web"):
		density = maxf(1.0, DisplayServer.screen_get_scale())
	return density / maxf(vp.get_screen_transform().get_scale().x, 0.1)


func _drag_to(vp: Viewport, point: Vector2) -> void:
	if not _moved and point.distance_to(_start) <= _slop:
		return
	_moved = true
	if _pending:
		_button(vp, _start, true)
	if _pressed and not _last.is_equal_approx(point):
		_move(vp, point)


func _button(vp: Viewport, pos: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.device = TOUCH
	e.button_index = MOUSE_BUTTON_LEFT
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	e.position = pos
	e.global_position = pos
	e.pressed = down
	_pressed = down
	_pending = false
	vp.push_input(e, true)


func _move(vp: Viewport, pos: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.device = TOUCH
	e.position = pos
	e.global_position = pos
	e.relative = pos - _last
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	_last = pos
	vp.push_input(e, true)


func advance(vp: Viewport, delta: float) -> void:
	if _pending:
		_age += delta
		if _age >= GRACE:
			_button(vp, _start, true)


func _begin_pinch(camera: Camera2D, vp: Viewport) -> void:
	var pair := _points.values()
	var mid: Vector2 = (pair[0] + pair[1]) * 0.5
	_distance = maxf(pair[0].distance_to(pair[1]), 32.0)
	_initial_zoom = camera.zoom.x
	_anchor = vp.get_canvas_transform().affine_inverse() * mid


func _apply(camera: Camera2D, mid: Vector2, size: Vector2, world: Vector2, factor: float) -> void:
	manual = true
	zoom = clampf(factor, MIN_ZOOM, MAX_ZOOM)
	center = _anchor - (mid - size * 0.5) / zoom
	fit(camera, size, world)
	camera.force_update_scroll()


func fit(camera: Camera2D, size: Vector2, world: Vector2) -> void:
	var margin := size * Vector2(0.40, 0.32) / zoom
	margin = margin.min(world * 0.5)
	center = center.clamp(margin, world - margin)
	camera.position = center
	camera.zoom = Vector2.ONE * zoom


func reset(camera: Camera2D, world: Vector2, automatic_zoom: float) -> void:
	manual = false
	camera.position = world * 0.5
	camera.zoom = Vector2.ONE * automatic_zoom
	camera.force_update_scroll()


func touching() -> bool:
	return not _points.is_empty()


func _restore_input() -> void:
	if _restore_accumulation:
		Input.use_accumulated_input = true
		_restore_accumulation = false


func cancel() -> void:
	_restore_input()
	_points.clear()
	_pinch = false
	_panning = false
	_pending = false
	_pressed = false


## 仅当第一根手指已实际开始拖动时，才允许第二指点方案卡。
func second_tap(event: InputEventScreenTouch) -> bool:
	return event.pressed and _pressed and not _pinch and _points.size() == 1 and not _points.has(event.index)


func handle(event: InputEvent, vp: Viewport, camera: Camera2D, editor: LineEditor,
		can_navigate: bool, world: Vector2) -> bool:
	var size := vp.get_visible_rect().size
	if event is InputEventScreenTouch:
		if event.pressed:
			_points[event.index] = event.position
			if _points.size() == 1:
				# 低帧率下保留每个触摸采样，避免多次转折只收到最后一个位置。
				if Input.use_accumulated_input:
					_restore_accumulation = true
					Input.use_accumulated_input = false
				_start = event.position
				_last = _start
				_age = 0.0
				_pending = true
				_can_pinch = can_navigate
				_moved = false
				var units := units_per_dp(vp)
				_slop = clampf(7.0 * units, 7.0, 36.0)
				editor.touch_unit = units / maxf(camera.zoom.x, 0.1)
			elif _points.size() == 2 and _can_pinch and can_navigate:
				if _pressed:
					editor.cancel_gesture()
				_pressed = false
				_pending = false
				_pinch = true
				_begin_pinch(camera, vp)
		elif _points.has(event.index):
			var primary: bool = _points.keys()[0] == event.index
			_points.erase(event.index)
			if event.canceled:
				if editor.is_busy():
					editor.cancel_gesture()
				cancel()
				return true
			if _pinch:
				if _points.size() == 2:
					_begin_pinch(camera, vp)
				if _points.is_empty():
					_pinch = false
					_restore_input()
				return true
			if primary:
				_points.clear()
				# 触屏可能合并移动事件。松手前仍要处理最后经过的车站。
				_drag_to(vp, event.position)
				if _pending:
					_button(vp, _start, true)
				if _pressed and is_instance_valid(vp):
					_button(vp, _last, false)
				_restore_input()
		return true
	if event is InputEventScreenDrag:
		if not _points.has(event.index):
			return true
		_points[event.index] = event.position
		if _pinch:
			if _points.size() == 2 and can_navigate:
				var pair := _points.values()
				var mid: Vector2 = (pair[0] + pair[1]) * 0.5
				_apply(camera, mid, size, world, _initial_zoom * pair[0].distance_to(pair[1]) / _distance)
		elif _points.keys()[0] == event.index:
			_drag_to(vp, event.position)
		return true
	if not can_navigate or editor.is_busy():
		_panning = false
		return false
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = event.pressed
			_anchor = vp.get_canvas_transform().affine_inverse() * event.position
			return true
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_anchor = vp.get_canvas_transform().affine_inverse() * event.position
			var multiplier := 1.15 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15
			_apply(camera, event.position, size, world, camera.zoom.x * multiplier)
			return true
	if event is InputEventMouseMotion and _panning:
		_apply(camera, event.position, size, world, camera.zoom.x)
		return true
	if event is InputEventMagnifyGesture:
		_anchor = vp.get_canvas_transform().affine_inverse() * event.position
		_apply(camera, event.position, size, world, camera.zoom.x * event.factor)
		return true
	return false


var _bounds := Rect2()
var _revision := -1
var _narrow := false


## 竖窗优先展示整个已建网络。包含实际绕行折点，编辑过程中固定画面以免吸附目标移动。
func follow(camera: Camera2D, net: MetroNetwork, size: Vector2, natural: float, editing: bool, delta: float) -> void:
	var world := net.level.world_size
	if manual:
		fit(camera, size, world)
		_narrow = false
		return
	if size.y <= size.x * 1.03 or net.stations.size() < 2 or net.level.sandbox:
		if _narrow:
			camera.position = world * 0.5
		_narrow = false
		camera.zoom = Vector2.ONE * natural
		return
	if editing:
		return
	if _revision != net.version:
		_revision = net.version
		_bounds = Rect2(net.stations[0].pos, Vector2.ZERO)
		for st in net.stations:
			_bounds = _bounds.expand(st.pos)
		for line in net.lines:
			for p in line.geometry.track().points:
				_bounds = _bounds.expand(p)
	var k := minf(size.x / 1350.0, (size.y - 1080.0) / 790.0)
	var fit_x := size.x / (_bounds.size.x + 252.0)
	var fit_y := (size.y - k * 905.0) / (_bounds.size.y + 192.0)
	var goal := clampf(minf(fit_x, fit_y), 1.0, 3.35)
	var half := (size * 0.48 / goal).min(world * 0.5)
	var aim := _bounds.get_center().clamp(half, world - half)
	var weight := 1.0 if not _narrow else 1.0 - exp(-5.0 * delta)
	_narrow = true
	camera.position = camera.position.lerp(aim, weight)
	camera.zoom = camera.zoom.lerp(Vector2.ONE * goal, weight)
