class_name PassengerLayer
extends Node2D
## 站内等待乘客：围绕站点画小图标（形状 = 目的地形状）。
## 极端积压时用总数替代外圈，确保无尽模式下每个站的绘制量有上限。

const INK := Color("#2B2B2B")
const RING_COUNT := 8
const MAX_DRAWN := 16

var network: MetroNetwork = null
var _signature := -1
var _night := false
var show_counts := false:
	set(value):
		if show_counts != value:
			show_counts = value
			_signature = -1
			queue_redraw()


func set_night_strength(strength: float) -> void:
	var dark := strength > 0.55
	if _night != dark:
		_night = dark
		queue_redraw()


func setup(net: MetroNetwork) -> void:
	network = net
	_signature = -1


func _process(_delta: float) -> void:
	if network == null:
		return
	var signature := _make_signature()
	if signature != _signature:
		_signature = signature
		queue_redraw()


func _make_signature() -> int:
	var signature := 0
	for st in network.stations:
		signature = signature * 31 + st.waiting.size()
		signature = signature * 7 + st.shape
		if show_counts:
			signature = signature * 31 + st.capacity
			continue
		# 同一帧上下客后人数可能没变，但队首的目的地变了。
		for i in _visible_count(st):
			signature = signature * 13 + st.waiting[i].route_key() + 1
	return signature


static func _visible_count(st: Station) -> int:
	return st.waiting.size() if st.waiting.size() <= MAX_DRAWN else RING_COUNT


static func pick(net: MetroNetwork, point: Vector2, touch: bool, counts: bool) -> Passenger:
	var nearest: Passenger
	var best := 14.0 if touch else 9.0
	if not net.is_mountain(point) or net.is_point_in_water(point):
		for line in net.lines:
			for train in line.trains:
				if train.riders.is_empty():
					continue
				var path := TrainView.visible_geometry(train, line)
				if not path.is_drawable() or path.sample(train.dist).origin.distance_to(point) > 60 + train.carriages * 60:
					continue
				for i in train.riders.size():
					var distance := TrainView.rider_position(train, line, i).distance_to(point)
					if distance < best:
						best = distance
						nearest = train.riders[i]
	if nearest != null or counts:
		return nearest
	for st in net.stations:
		if st.waiting.is_empty() or st.pos.distance_squared_to(point) > 65 * 65:
			continue
		for i in _visible_count(st):
			var d := (st.pos + _slot_offset(i)).distance_to(point)
			if d < best:
				best = d
				nearest = st.waiting[i]
	return nearest


func _draw() -> void:
	if network == null:
		return
	for st in network.stations:
		if show_counts:
			if not st.waiting.is_empty():
				_draw_count(st)
			continue
		for i in _visible_count(st):
			var passenger: Passenger = st.waiting[i]
			var pos := st.pos + _slot_offset(i)
			_draw_icon(pos, passenger.target_shape)
			if passenger.destination_id >= 0:
				var badge := pos + Vector2(6.0, -6.0)
				draw_circle(badge, 4.3, Color("#FFFDF8"), true, -1, true)
				draw_circle(badge, 3.1, Color("#0673BA"), true, -1, true)
		if st.waiting.size() > MAX_DRAWN:
			var font := UiFonts.get_font()
			var label := str(st.waiting.size())
			var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 16.0
			var box := Rect2(st.pos - Vector2(width * 0.5, 67), Vector2(width, 25))
			draw_colored_polygon(DrawUtil.rounded_rect(box, 8.0), Color("#AC392B"))
			draw_string(font, box.position + Vector2(0, 19), label, HORIZONTAL_ALIGNMENT_CENTER,
				width, 18, Color.WHITE)


## 客流图只标每站的候车总数，腾出空间看相邻区间的颜色和线宽。
func _draw_count(st: Station) -> void:
	var font := UiFonts.get_font()
	var count := st.waiting.size()
	var label := str(count) if count < 1000 else "999+"
	var width := maxf(30.0, font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 13.0)
	var pos := st.pos + Vector2(23.0, -25.0)
	var box := Rect2(pos - Vector2(width * 0.5, 15), Vector2(width, 30))
	var color := Color("#A72029") if count >= st.capacity else Color("#183640")
	draw_colored_polygon(DrawUtil.rounded_rect(box.grow(2.0), 16.0), Color("#FFFDF8"))
	draw_colored_polygon(DrawUtil.rounded_rect(box, 14.0), color)
	draw_string(font, box.position + Vector2(0, 23), label, HORIZONTAL_ALIGNMENT_CENTER,
		width, 22, Color.WHITE)


## 固定槽位：第一圈 8 个、半径 32（跟随缩小后的车站收紧），往外每圈 +18。
static func _slot_offset(index: int) -> Vector2:
	var ring := index / RING_COUNT
	var slot := index % RING_COUNT
	var radius := 32.0 + float(ring) * 18.0
	var angle := -PI * 0.5 + TAU * float(slot) / float(RING_COUNT)
	return Vector2(cos(angle), sin(angle)) * radius


func _draw_icon(pos: Vector2, shape_kind: int) -> void:
	var radius := Shape.PASSENGER_RADIUS
	var ink := Color("#FFFCF3") if _night else INK
	draw_circle(pos, radius + 3.2, Color("#383F43") if _night else Color("#F3EFE6"), true, -1.0, true)
	if shape_kind == Shape.Kind.CIRCLE:
		draw_circle(pos, radius, ink, true, -1.0, true)
		return
	if shape_kind == Shape.Kind.RING:
		draw_arc(pos, radius * 0.9, 0.0, TAU, 20, ink, 2.4, true)
		return
	var poly := Shape.polygon(shape_kind, radius * 1.15)
	if poly.is_empty():
		draw_circle(pos, radius, ink, true, -1.0, true)
		return
	var shifted := DrawUtil.offset(poly, pos)
	draw_colored_polygon(shifted, ink)
	draw_polyline(DrawUtil.closed(shifted), ink, 2.0, true)
