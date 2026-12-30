class_name TerrainSurvey
extends RefCounted
## 沿圆角化后的轨道中心线测量。区间两端用列车沿线走过的距离表示。
## 按单调段裁剪地块，再将交点映射回经过该处的全部里程。
const EPS := 0.01

var water: Array[Vector2] = []
var tunnels: Array[Vector2] = []
var blocked_index := -1
var flips := {}
var detours := {}
var rerouted := false
var path: LineGeometry
var stop_ids := PackedInt32Array()


func cost() -> Vector2i:
	return Vector2i(water.size(), tunnels.size())


func allowed(budget: Vector2i) -> bool:
	return blocked_index < 0 and water.size() <= budget.x and tunnels.size() <= budget.y


func shortage(budget: Vector2i) -> int:
	if blocked_index >= 0:
		return 0x7fffffff
	return maxi(0, water.size() - budget.x) + maxi(0, tunnels.size() - budget.y)


func obstruction(level: LevelData, budget: Vector2i) -> String:
	if blocked_index >= 0:
		for offset in path.stop_offsets:
			if contains_point(path.sample(offset).origin, level.restricted_zones[blocked_index]):
				return Loc.t("无法建造 · 落点在%s内", "Cannot build · endpoint inside %s") % level.restriction_text(blocked_index)
		return Loc.t("无法建造 · 绕不开%s", "Cannot build · no route around %s") % level.restriction_text(blocked_index)
	var missing := cost() - budget
	if missing.x > 0 and missing.y > 0:
		return Loc.t("无法建造 · 还缺 %d 座桥、%d 条隧道", "Cannot build · need %d more bridges and %d more tunnels") % [missing.x, missing.y]
	if missing.x > 0:
		return Loc.t("无法建造 · 水域阻断，还缺 %d 座桥", "Cannot build · need %d more bridge(s)") % missing.x
	if missing.y > 0:
		return Loc.t("无法建造 · 山地阻断，还缺 %d 条隧道", "Cannot build · need %d more tunnel(s)") % missing.y
	return ""


func _init(level: LevelData = null, geometry: LineGeometry = null) -> void:
	path = geometry
	if level == null or geometry == null or geometry.points.size() < 2:
		return
	var runs := _runs(geometry.points)
	for i in level.restricted_zones.size():
		var zone := level.restricted_zones[i]
		for run in runs:
			if zone.size() >= 3 and not Geometry2D.intersect_polyline_with_polygon(run, zone).is_empty():
				blocked_index = i
				break
		if blocked_index >= 0:
			break
	water = _crossings(geometry, level.rivers, runs)
	var hills := _crossings(geometry, level.mountain_zones, runs)
	# 峡谷水面在山脊之上绘制。跨河时不重复收取水下山体的费用。
	for hill in hills:
		var start := hill.x
		for river in water:
			if river.x >= hill.y:
				break
			if river.y <= start:
				continue
			if river.x > start + EPS:
				tunnels.append(Vector2(start, river.x))
			start = maxf(start, river.y)
		if hill.y > start + EPS:
			tunnels.append(Vector2(start, hill.y))


## 裁剪器可能将同一水平线上折返的两次过河拼成一段。改在方向反转处切开，
## 保证每一小段单调，再将全部岸线交点映射回原始里程，连续过水仍只计一次。
static func _runs(points: PackedVector2Array) -> Array[PackedVector2Array]:
	var runs: Array[PackedVector2Array] = []
	var start := 0
	var direction := Vector2.ZERO
	for i in range(1, points.size()):
		var step := points[i] - points[i-1]
		if absf(step.x) <= EPS:
			step.x = 0
		if absf(step.y) <= EPS:
			step.y = 0
		if step.x * direction.x < 0 or step.y * direction.y < 0:
			runs.append(points.slice(start, i))
			start = i - 1
			direction = Vector2.ZERO
		if step.x != 0:
			direction.x = signf(step.x)
		if step.y != 0:
			direction.y = signf(step.y)
	runs.append(points if start == 0 else points.slice(start))
	return runs


static func _crossings(geometry: LineGeometry, polygons: Array[PackedVector2Array],
		runs: Array[PackedVector2Array]) -> Array[Vector2]:
	var ranges: Array[Vector2] = []
	if polygons.is_empty():
		return ranges
	var pts := geometry.points
	var lengths := geometry.cumulative
	for polygon in polygons:
		if polygon.size() < 3:
			continue
		# 每个裁剪结果来自一个已知起止里程的单调段。按该段本地投影，
		# 反复经过同一个岸线坐标时仍逐次计数，长线也无需为每个交点重扫全线。
		var cuts := PackedFloat32Array([0.0, geometry.total_length])
		var end_index := 0
		var hit := false
		for run in runs:
			var first := end_index
			end_index += run.size() - 1
			var parts := Geometry2D.intersect_polyline_with_polygon(run, polygon)
			if parts.is_empty():
				continue
			hit = true
			for part in parts:
				if part.size() < 2:
					continue
				for boundary: Vector2 in [part[0], part[-1]]:
					for i in range(first, end_index):
						var a := pts[i]
						var b := pts[i + 1]
						if boundary.x < minf(a.x, b.x) - EPS or boundary.x > maxf(a.x, b.x) + EPS \
								or boundary.y < minf(a.y, b.y) - EPS or boundary.y > maxf(a.y, b.y) + EPS:
							continue
						var nearest := Geometry2D.get_closest_point_to_segment(boundary, a, b)
						if nearest.distance_squared_to(boundary) <= EPS * EPS:
							cuts.append(lengths[i] + a.distance_to(nearest))
		if not hit:
			continue
		cuts.sort()
		for i in range(1, cuts.size()):
			var start := cuts[i - 1]
			var end := cuts[i]
			if end - start <= EPS:
				continue
			var midpoint := geometry.sample((start + end) * 0.5).origin
			if contains_point(midpoint, polygon):
				ranges.append(Vector2(start, end))
	# 两江交汇、重叠地块、折点恰在水中时都只算一次。离开再进入则另计。
	ranges.sort()
	var merged: Array[Vector2] = []
	for span in ranges:
		if merged.is_empty() or span.x > merged[-1].y + EPS:
			merged.append(span)
		else:
			merged[-1].y = maxf(merged[-1].y, span.y)
	return merged


## 使用水平射线和半开边。射线恰好经过一个顶点时只计一条边，
## 避免岸线外的点因浮点取整被偶尔判在水里。轮廓本身视作地块的一部分。
static func contains_point(p: Vector2, polygon: PackedVector2Array) -> bool:
	if polygon.size() < 3:
		return false
	var inside := false
	var a := polygon[-1]
	for b in polygon:
		if a.y == b.y and p.y == a.y and p.x >= minf(a.x, b.x) and p.x <= maxf(a.x, b.x):
			return true
		if (a.y > p.y) != (b.y > p.y):
			var x := a.x + (b.x-a.x) * (p.y-a.y) / (b.y-a.y)
			if absf(x-p.x) < 0.00001:
				return true
			if x > p.x:
				inside = not inside
		a = b
	return inside


static func index_at(p: Vector2, polygons: Array[PackedVector2Array]) -> int:
	for i in polygons.size():
		if contains_point(p, polygons[i]):
			return i
	return -1


static func distance_to(p: Vector2, polygons: Array[PackedVector2Array]) -> float:
	var best := INF
	for poly in polygons:
		if poly.size() < 3:
			continue
		if contains_point(p, poly):
			return 0.0
		for i in poly.size():
			var nearest := Geometry2D.get_closest_point_to_segment(p, poly[i - 1], poly[i])
			best = minf(best, p.distance_squared_to(nearest))
	return sqrt(best)
