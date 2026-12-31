extends Control
## 手机拖轨时单独绘制落点，复用原有地形、站位和本帧要铺的线段。
## 只在地图上方有空位时出现。放大图不接收触摸，也不会移动主相机。
const Style := preload("res://ui/rail_style.gd")
const FACTOR := 3.0
var terrain
var _ground := Node2D.new()
var _rails := Node2D.new()
var _editor: LineEditor
var _night := false
var _built := false
var _requested := false
var _point := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	hide()
	add_child(_ground)
	add_child(_rails)
	_ground.draw.connect(_draw_ground)
	_rails.draw.connect(_draw_routes)


func show_at(box: Rect2, world_point: Vector2, camera_scale: float, editor: LineEditor, night: bool) -> void:
	_requested = true
	_editor = editor
	_point = world_point
	position = box.position
	size = box.size
	var k := camera_scale * FACTOR
	for ink: Node2D in [_ground, _rails]:
		ink.scale = Vector2.ONE * k
		ink.position = size * 0.5 - _point * k
	show()
	if not _built or _night != night:
		_built = true
		_night = night
		_ground.queue_redraw()
	_rails.queue_redraw()


func finish_frame() -> void:
	if not _requested:
		hide()
	_requested = false


func _draw_ground() -> void:
	if not visible or terrain == null:
		return
	var level := _editor.level
	var world := Rect2(Vector2.ZERO, level.world_size)
	_ground.draw_rect(world.grow(500), Color("#122E3C") if _night else MapView.PAPER)
	terrain.draw(_ground, 1.0 if _night else 0.0)


func _draw_routes() -> void:
	if not visible or not is_instance_valid(_editor):
		return
	var area := Rect2(_point - size / _rails.scale * 0.5, size / _rails.scale).grow(48)
	var ink := Style.WHITE if _night else Style.INK
	var paper := Style.INK if _night else Style.WHITE
	for line in _editor.network.lines:
		var points: PackedVector2Array = line.geometry.track().points
		if points.size() >= 2:
			_rails.draw_polyline(points, paper, 17, true)
			_rails.draw_polyline(points, line.color, 11, true)
	for path in _editor.preview_segments:
		for i in range(1, path.size()):
			_rails.draw_dashed_line(path[i-1], path[i], _editor.preview_color, 8, 13, true, true)
	for station in _editor.network.stations:
		if area.has_point(station.pos):
			Style.station_icon(_rails, station.pos, station.shape, Shape.STATION_RADIUS, ink, paper)
	var tint := Style.RUST if _editor.works_blocked else Style.BRIGHT if _night else Style.TEAL
	if _editor.hover_station == null:
		_rails.draw_circle(_point, 10, paper, true, -1, true)
		_rails.draw_circle(_point, 6, tint, true, -1, true)
	for i in 4:
		var angle := PI * 0.5 * i
		_rails.draw_arc(_point, 34, angle-0.42, angle+0.42, 14, paper, 8, true)
		_rails.draw_arc(_point, 34, angle-0.42, angle+0.42, 14, tint, 4, true)
