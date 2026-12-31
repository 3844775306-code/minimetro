extends RefCounted
## 解谜简报和复盘共用的地图。虚线描述出行需求，实线只画实际存在的轨道。
const Style := preload("res://ui/rail_style.gd")
const Terrain := preload("res://view/terrain_ink.gd")
var _terrain := Terrain.new()
var _key := []
var _curve := PackedVector2Array()
var _map_key := []
var _positions := PackedVector2Array()
var _types := PackedInt32Array()
var _world := Vector2.ZERO
var _start := -1
var _end := -1
var _rails: Array[PackedVector2Array] = []
var _dashes: Array[PackedVector2Array] = []
var _arrow := PackedVector2Array()


## 存档缩略图只恢复线路几何和车站。绝不装载列车、乘客、随机数或模拟时钟。
static func preview_network(data: Dictionary) -> MetroNetwork:
	var level := LevelData.new()
	NetworkCheckpoint.saved_city(data).configure(level)
	var net := MetroNetwork.new(level)
	for row in data.stations:
		net.add_station(row.pos, row.shape)
	for row in data.lines:
		var route := MetroLine.new(row.id, row.color)
		for i in row.stops:
			route.stops.append(net.stations[i])
		route.is_loop = row.loop
		route.bend_flips = row.flips.duplicate()
		route.detours = row.get("detours", {}).duplicate()
		route.rebuild()
		net.lines.append(route)
	net.touch()
	return net


func _prepare(rect: Rect2, mission: DispatchPuzzles, net: MetroNetwork, wave: int) -> void:
	var key := [rect, mission.id if mission != null else "", net.get_instance_id() if net != null else 0, net.version if net != null else 0]
	if key != _map_key:
		_map_key = key
		var level := net.level if net != null else LevelData.new()
		_positions.clear()
		_types.clear()
		_rails.clear()
		if net != null:
			var scale := rect.size / level.world_size
			for route in net.lines:
				var rail := PackedVector2Array()
				for p in route.geometry.track().points:
					rail.append(rect.position + p * scale)
				_rails.append(rail)
			for station in net.stations:
				_positions.append(station.pos)
				_types.append(station.shape)
		else:
			mission.configure(level)
			for row in mission.spec.stops:
				_positions.append(Vector2(row[0], row[1]))
				_types.append(row[2])
		_world = level.world_size
		_terrain.build(level, DrawUtil.rounded_rect(rect, 21), rect.position, rect.size / _world)
	if [key, wave] == _key:
		return
	_key = [key, wave]
	_start = -1
	_end = -1
	_curve.clear()
	_dashes.clear()
	_arrow.clear()
	if mission != null and wave >= 0 and wave < mission.waves.size():
		var pair: Array = mission.waves[wave]
		_start = pair[1]
		_end = pair[2]
		_curve = demand_curve(_positions, _start, _end, _world)
		var scale := rect.size / _world
		for i in _curve.size():
			_curve[i] = rect.position + _curve[i] * scale
		var k := scale.x
		var strip := LineGeometry.new()
		strip.points = _curve
		strip._rebuild_lengths()
		var distance := 0.0
		while distance < strip.total_length:
			var piece := strip.points_between(distance, minf(distance + k * 31, strip.total_length))
			if piece.size() > 1:
				_dashes.append(piece)
			distance += k * 49
		var frame := strip.sample(strip.total_length * 0.5)
		_arrow = PackedVector2Array([frame * (Vector2(47, 0) * k),
			frame * (Vector2(-22, -44) * k), frame * (Vector2(-22, 44) * k)])


## 弧线两侧都试算，优先绕开其它站牌与站号。曲线不参加施工规划和通关判断。
static func demand_curve(stops: PackedVector2Array, start: int, end: int, world: Vector2) -> PackedVector2Array:
	var a := stops[start]
	var b := stops[end]
	var side := a.direction_to(b).orthogonal()
	var best := INF
	var control := a.lerp(b, 0.5)
	for factor: float in [1.0, -1.0, 1.7, -1.7, 2.5, -2.5, 0.52, -0.52, 0.0, 3.5, -3.5]:
		var via := a.lerp(b, 0.5) + side * minf(244.0, a.distance_to(b)*0.32) * factor
		var cost := 24 * absf(absf(factor)-1)
		for j in range(1, 30):
			var t := j / 30.0
			var sample := a.lerp(via, t).lerp(via.lerp(b, t), t)
			if not Rect2(Vector2.ZERO, world).grow(-90).has_point(sample):
				cost += 1000.0
			for i in stops.size():
				if i != start and i != end:
					cost += maxf(0, 116.0 - sample.distance_to(stops[i]))
					cost += maxf(0, 81.0 - sample.distance_to(stops[i] + Vector2(0, 86)))
			if cost >= best:
				break
		if cost < best:
			best = cost
			control = via
	var path := PackedVector2Array()
	for j in 65:
		var t := j / 64.0
		path.append(a.lerp(control, t).lerp(control.lerp(b, t), t))
	return path


func draw(panel, rect: Rect2, mission: DispatchPuzzles, wave := -1, net: MetroNetwork = null,
		alert := -1, unmet := false) -> void:
	_prepare(rect, mission, net, wave)
	var canvas: CanvasItem = panel.h
	panel.fill(rect, Style.WHITE, 21, Style.HAIRLINE)
	var scale := rect.size / _world
	var k := scale.x
	var tint := Style.RUST if unmet else Style.TEAL
	_terrain.draw(canvas)
	if net != null:
		for i in _rails.size():
			var pts := _rails[i]
			if pts.size() > 1:
				canvas.draw_polyline(pts, Style.WHITE, 18*k, true)
				canvas.draw_polyline(pts, Color(net.lines[i].color, 0.53 if not _curve.is_empty() else 1.0), 13*k, true)
	elif mission.id == "handover":
		# 本关开始时已经运营的北线。
		canvas.draw_line(rect.position + _positions[0]*scale, rect.position + _positions[4]*scale, Style.TEAL, 15*k, true)
		alert = 3
	if not _curve.is_empty():
		canvas.draw_polyline(_curve, Style.WHITE, k * 25, true)
		for piece in _dashes:
			canvas.draw_polyline(piece, tint, k * 13, true)
		canvas.draw_polyline(DrawUtil.closed(_arrow), Style.WHITE, 12*k, true)
		canvas.draw_colored_polygon(_arrow, tint)
	var dense := _positions.size() > 15 or mission == null
	for i in _positions.size():
		var pos := rect.position + _positions[i] * scale
		var bad := (i if net == null else net.stations[i].id) == alert
		if bad or i == _start or i == _end:
			var color := Style.RUST if bad else Style.INK if i == _start else tint
			var key: int = net.stations[i].id if net != null else i
			var radius := k * (48 if dense else 63)
			canvas.draw_circle(pos, radius+5, Style.WHITE, true, -1, true)
			canvas.draw_circle(pos, radius, color, true, -1, true)
			panel.mid("%02d" % (key+1), Rect2(pos - Vector2.ONE * radius, Vector2.ONE * radius * 2), roundi(radius*0.94), Style.WHITE)
		else:
			panel.station_icon(pos, _types[i], k * (18 if dense else 32), Style.INK, Style.WHITE)
			if not dense:
				var box := Rect2(pos + Vector2(-64, 45)*k, Vector2(128, 72)*k)
				if box.end.y > rect.end.y:
					box.position.y = pos.y - 119*k
				if net != null or not _curve.is_empty():
					panel.fill(box.grow_individual(-17*k, 0, -17*k, 0), Color(Style.WHITE, 0.95), 15*k)
				panel.mid("%02d" % (i+1), box, roundi(k * (59 if panel.narrow() else 50)), Style.INK)
