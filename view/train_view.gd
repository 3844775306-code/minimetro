class_name TrainView
extends Node2D
## 列车表现：纸色描边的圆角胶囊车身 + 车头（驾驶室/挡风玻璃）+ 车内乘客图标 + 尾部车厢。
## 车身放大 1.5 倍便于拖动；车厢永远挂在车尾（按行进方向翻转朝向）。

const Traffic := preload("res://view/traffic.gd")
const PAPER := Color("#F8F5EC")
const INK := Color("#0B2D3A")
const MAX_RIDER_ICONS := 6
## 车厢和车体一样是圆角胶囊，只是没有车头；每节最多画 6 名乘客。
const CARRIAGE_BODY := Vector2(46.0, 27.0)
## 第一节车厢中心偏移；之后按车厢长度 + 间隙排列
const CARRIAGE_FIRST_OFFSET := 60.5
const CARRIAGE_SPACING := 49.0

var _drawn_color := Color.TRANSPARENT
var _riders: Array[Passenger] = []
var _rider_signature := -1
var _carriages := 0
var _high_speed := false
var _limited := false
var _extra := false
var _short := false
var _cars: Array[Node2D] = []
var _last_path: LineGeometry
var _last_distance := -1.0
var _last_direction := 0
var _last_version := -1


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func update_from(train: Train, line: MetroLine) -> void:
	# 旧线收尾期间列车沿“编辑前几何”行驶；线路刚编辑、模拟层还没 remap 的那一帧
	# 也继续按旧几何画，避免车先瞬移到新端点再被拉回来。
	var geometry := visible_geometry(train, line)
	var moved := geometry != _last_path or train.dist != _last_distance or train.dir != _last_direction \
		or _last_version != line.version or _carriages != train.carriages
	if moved:
		_last_path = geometry
		_last_distance = train.dist
		_last_direction = train.dir
		_last_version = line.version
		var xf := geometry.sample(train.dist)
		position = xf.origin
		rotation = xf.x.angle() + (PI if train.dir < 0 else 0.0)
	_riders = train.riders
	_carriages = train.carriages
	_high_speed = train.high_speed
	_limited = line.limited(train)
	_extra = train.peak_extra
	_short = train.section != Train.FULL
	# 车厢各自持有绘图缓存。转弯只改变局部变换，不重画每一位乘客。
	while _cars.size() < _carriages:
		var car := Node2D.new()
		car.use_parent_material = true
		car.show_behind_parent = true
		car.draw.connect(_draw_car.bind(_cars.size()))
		add_child(car)
		_cars.append(car)
	while _cars.size() > _carriages:
		var car: Node2D = _cars.pop_back()
		car.hide()
		car.queue_free()
	if moved and _carriages > 0:
		var inverse := transform.affine_inverse()
		for i in _carriages:
			_cars[i].transform = inverse * carriage_transform(train, line, i)
	var signature := _make_rider_signature(train)
	if line.color != _drawn_color or signature != _rider_signature:
		_drawn_color = line.color
		_rider_signature = signature
		queue_redraw()
		for car in _cars:
			car.queue_redraw()


func _make_rider_signature(train: Train) -> int:
	var count := mini(train.riders.size(), train.capacity)
	var signature := count * 131 + train.carriages * 7 + (1 if train.high_speed else 0)
	signature = signature * 8 + int(_limited) * 2 + int(_extra) + int(_short) * 4
	for i in count:
		signature = (signature * 31 + train.riders[i].target_shape) & 0x7fffffff
	return signature


func _draw() -> void:
	Traffic.train(self,0,PAPER)
	Traffic.train(self,1,_drawn_color)
	Traffic.train(self,3 if _high_speed else 2)
	_draw_riders()
	_draw_service()


## 车头用双箭头标示快车，尾部加号标示高峰临客。两种标识可以同时出现。
func _draw_service() -> void:
	if _limited:
		Traffic.badge(self,Vector2(19,0),2)
	if _short:
		var turn := Vector2(-29, -13)
		draw_circle(turn, 12.0, PAPER, true, -1, true)
		draw_circle(turn, 10.5, INK, true, -1, true)
		draw_polyline(PackedVector2Array([turn+Vector2(-5,4), turn+Vector2(-5,-4), turn+Vector2(5,-4),
			turn+Vector2(5,4), turn+Vector2(1,0)]), Color("#79EBDF"), 2.5, true)
	if _extra:
		var badge := Vector2(-29, -13)
		draw_circle(badge, 11.0, PAPER, true, -1, true)
		draw_circle(badge, 9.5, INK, true, -1, true)
		for axis in [Vector2.RIGHT, Vector2.DOWN]:
			draw_line(badge - axis * 6, badge + axis * 6, Color("#FFDD71"), 3.5, true)


## 视图使用的几何：旧线 > 刚编辑尚未 remap 的旧几何 > 当前几何。
static func visible_geometry(train: Train, line: MetroLine) -> LineGeometry:
	return train.visible_track(line)


## 车厢沿线路弧长挂在车尾。用“车厢前后端各采样一次线路”的弦来定位：
## 刚性胶囊过长时不会像单点切线那样在 90° 弯角外侧探出轨道。
static func carriage_transform(train: Train, line: MetroLine, index: int) -> Transform2D:
	var geometry := visible_geometry(train, line)
	var dir := 1.0 if train.dir >= 0 else -1.0
	var offset := CARRIAGE_FIRST_OFFSET + CARRIAGE_SPACING * float(index)
	var half_length := CARRIAGE_BODY.x * 0.5 - 2.0
	var near_distance := train.dist - dir * (offset - half_length)
	var far_distance := train.dist - dir * (offset + half_length)
	near_distance = _wrap_carriage_distance(geometry, near_distance)
	far_distance = _wrap_carriage_distance(geometry, far_distance)
	var near_xf := geometry.sample(near_distance)
	var far_xf := geometry.sample(far_distance)
	var near_pos := near_xf.origin
	var far_pos := far_xf.origin
	var center := (near_pos + far_pos) * 0.5
	var angle := (near_pos - far_pos).angle()
	if near_pos.distance_squared_to(far_pos) < 0.001:
		angle = near_xf.x.angle()
	return Transform2D(angle, center)


static func _wrap_carriage_distance(geometry: LineGeometry, distance: float) -> float:
	if geometry.is_loop_geometry and geometry.total_length > 0.001:
		return fposmod(distance, geometry.total_length)
	return clampf(distance, 0.0, geometry.total_length)


## 车厢：和车体同款的圆角胶囊（纸色描边 + 线路色），没有车头；车内也画乘客。
func _draw_car(i: int) -> void:
	if i >= _cars.size():
		return
	var car := _cars[i]
	Traffic.train(car,4,PAPER)
	Traffic.train(car,5,_drawn_color)
	Traffic.seat(car,Vector2(0,-7.5),13)
	var from := Train.BASE_CAPACITY + i * Train.CARRIAGE_CAPACITY
	if from < _riders.size():
		var count := mini(_riders.size() - from, Train.CARRIAGE_CAPACITY)
		for j in count:
			Traffic.seat(car,_carriage_seat_position(j,count),_riders[from+j].target_shape,0.82)


static func _carriage_seat_position(index: int, count: int) -> Vector2:
	if count <= 3:
		var x := (float(index) - (float(count) - 1.0) * 0.5) * 13.0
		return Vector2(x, 0.0)
	var row := index / 3
	var col := index % 3
	return Vector2((float(col) - 1.0) * 13.0, -5.5 if row == 0 else 5.5)


## 点击乘客与绘图共用座位坐标，包含转弯中的独立车厢。
static func rider_position(train: Train, line: MetroLine, index: int) -> Vector2:
	if index < Train.BASE_CAPACITY:
		var xf := visible_geometry(train, line).sample(train.dist)
		var seat := _seat_position(index, mini(train.riders.size(), Train.BASE_CAPACITY))
		return xf.origin + seat.rotated(xf.x.angle() + (PI if train.dir < 0 else 0.0))
	var car := (index - Train.BASE_CAPACITY) / Train.CARRIAGE_CAPACITY
	var count := mini(train.riders.size() - Train.BASE_CAPACITY - car * Train.CARRIAGE_CAPACITY, Train.CARRIAGE_CAPACITY)
	return carriage_transform(train, line, car) * _carriage_seat_position(index % Train.CARRIAGE_CAPACITY, count)


## 车内乘客：最多画 6 个（两排三列），用小图标表示目的地形状。
func _draw_riders() -> void:
	var count := mini(_riders.size(), MAX_RIDER_ICONS)
	for i in count:
		Traffic.seat(self,_seat_position(i,count),_riders[i].target_shape)


## 座位布局：1~3 人排一行居中；4~6 人排两行三列。
static func _seat_position(index: int, count: int) -> Vector2:
	if count <= 3:
		var x := (float(index) - (float(count) - 1.0) * 0.5) * 18.0
		return Vector2(x, 0.0)
	var row := index / 3
	var col := index % 3
	return Vector2((float(col) - 1.0) * 18.0, -8.0 if row == 0 else 8.0)
