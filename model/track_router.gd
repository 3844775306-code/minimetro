extends RefCounted
## 仅在直接连接和另一种折向都受阻时启用。地形只在换图时变化，
## 因此可缓存各类禁行组合的八向网格。网格只给出通道，最终仍按真实轨道验收。

const WATER := 1
const HILL := 2
const WEIGHTED := 4
const FINER := 8
const BORDER := 8.0
const MAX_GRIDS := 4

var _level: LevelData
var _cache := {}
var _grids := []
var _fence: PackedVector2Array


func _init(level: LevelData, fence := PackedVector2Array()) -> void:
	_level = level
	_fence = fence


## 从被挡的走向取障碍内的一点，向当前轨道所在的一侧画一条临时边界。
## 这样轻点改向时可以改走另一岸或山脊另一侧，而不会重复搜出之前的路线。
static func side_fence(level: LevelData, old: LineGeometry, hit: TerrainSurvey, room: Vector2i) -> PackedVector2Array:
	var center := Vector2.INF
	if hit.blocked_index >= 0:
		var parts := Geometry2D.intersect_polyline_with_polygon(hit.path.points, level.restricted_zones[hit.blocked_index])
		if not parts.is_empty() and not parts[0].is_empty():
			center = (parts[0][0] + parts[0][-1]) * 0.5
	elif hit.water.size() > room.x and not hit.water.is_empty():
		center = hit.path.sample((hit.water[0].x + hit.water[0].y) * 0.5).origin
	elif hit.tunnels.size() > room.y and not hit.tunnels.is_empty():
		center = hit.path.sample((hit.tunnels[0].x + hit.tunnels[0].y) * 0.5).origin
	if not center.is_finite():
		return PackedVector2Array()
	var near := old.sample(old.nearest_distance(center)).origin
	if near.distance_to(center) < 1.0:
		return PackedVector2Array()
	var dir := center.direction_to(near)
	var end := center + dir * level.world_size.length()
	var side := dir.orthogonal() * 2.0
	return PackedVector2Array([center - side, end - side, end + side, center + side])


## 还有工程可用、但直连要多次穿越同一弯河时，搜索更合适的过河点。
## 进入水面或山地才加权，沿连续地块行驶不会按格子重复收费。
class CrossingGrid extends AStarGrid2D:
	var terrain := PackedByteArray()
	var stride: int
	const ENTRY_COST := 160.0
	var shore := PackedByteArray()

	## 靠岸一格增加少量代价，避免在弯河内外反复擦岸。
	func mark_shores() -> void:
		shore.resize(terrain.size())
		for i in range(stride + 1, terrain.size() - stride - 1):
			var kind := terrain[i]
			if terrain[i-1] != kind or terrain[i+1] != kind or terrain[i-stride] != kind or terrain[i+stride] != kind:
				shore[i] = 1

	func _compute_cost(a: Vector2i, b: Vector2i) -> float:
		var kind := terrain[b.y * stride + b.x]
		var distance := 1.0 if a.x == b.x or a.y == b.y else 1.414214
		if kind != 0 and kind != terrain[a.y * stride + a.x]:
			distance += ENTRY_COST
		return distance + shore[b.y * stride + b.x] * 2.0

	## 拉直时不能把刚刚省下的桥隧又穿回来。实际计费仍由 TerrainSurvey 精确复核。
	func crossings(path: PackedVector2Array) -> Vector3i:
		var cost := Vector3i.ZERO
		var a := path[0] / cell_size
		var prev := terrain[roundi(a.y) * stride + roundi(a.x)]
		for i in range(1, path.size()):
			var b := path[i] / cell_size
			var n := maxi(1, ceili(maxf(absf(b.x-a.x), absf(b.y-a.y))))
			for j in range(1, n+1):
				var p := a.lerp(b, float(j) / n)
				var cell := roundi(p.y) * stride + roundi(p.x)
				var kind := terrain[cell]
				cost.z += shore[cell]
				if kind != prev and kind != 0:
					cost[kind-1] += 1
				prev = kind
			a = b
		return cost


class Corridor:
	var grid: AStarGrid2D
	var costs: CrossingGrid
	var _verify_level: LevelData
	var obstacles: Array[PackedVector2Array] = []
	var boxes: Array[Rect2] = []
	var land: PackedVector2Array
	var _rows: Array[Array] = []
	var _parent := PackedInt32Array()
	var step: float

	func _init(level: LevelData, mask: int, tight: bool, fence: PackedVector2Array) -> void:
		step = 5.0 if tight else 10.0
		if mask & WEIGHTED:
			costs = CrossingGrid.new()
			grid = costs
			step = 16.0 if mask & FINER else 24.0
			if mask & FINER:
				_verify_level = level
		else:
			grid = AStarGrid2D.new()
		var pad := 8.0 if tight else 16.0
		var size := Vector2i((level.world_size / step).ceil()) + Vector2i.ONE
		grid.region = Rect2i(Vector2i.ZERO, size)
		grid.cell_size = Vector2.ONE * step
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		grid.jumping_enabled = costs == null
		if costs != null:
			costs.stride = size.x
			costs.terrain.resize(size.x * size.y)
			for hill in level.mountain_zones:
				_paint(hill, false, HILL)
			for water in level.rivers:
				_paint(water, false, WATER)
			costs.mark_shores()
		var rect := Rect2(Vector2.ZERO, level.world_size).grow(-level.land_margin - BORDER)
		if not rect.has_area():
			return
		land = DrawUtil.rounded_rect(rect, maxf(level.land_corner_radius - BORDER, 0.0), 10)
		if not fence.is_empty():
			_block(fence, pad)
		for zone in level.restricted_zones:
			_block(zone, pad)
		if mask & WATER:
			for water in level.rivers:
				_block(water, pad)
		if mask & HILL:
			for hill in level.mountain_zones:
				_block(hill, pad)
		_label_rows()

	## 每行只记录能铺轨的连续格段 (左端，右端，连通片号)。
	## 斜行不得切过障碍角，故相邻行必须有至少一列重叠才相通。
	func _label_rows() -> void:
		_rows.resize(grid.region.size.y)
		for y in _rows.size():
			_rows[y] = []
		_paint(land, false)
		for obstacle in obstacles:
			_paint(obstacle, true)
		for y in _rows.size():
			for i in _rows[y].size():
				var span: Vector3i = _rows[y][i]
				span.z = _parent.size()
				_parent.append(span.z)
				_rows[y][i] = span
				if y == 0:
					continue
				for other: Vector3i in _rows[y - 1]:
					if other.x <= span.y and span.x <= other.y:
						_parent[_root(span.z)] = _root(other.z)

	func _root(id: int) -> int:
		while id != _parent[id]:
			_parent[id] = _parent[_parent[id]]
			id = _parent[id]
		return id

	func _region(cell: Vector2i) -> int:
		if grid.is_in_boundsv(cell):
			for span: Vector3i in _rows[cell.y]:
				if cell.x >= span.x and cell.x <= span.y:
					return _root(span.z)
		return -1

	## 无解的跨岸试探在分区阶段便能结束，只有实际需要寻路时才创建网格。
	func _prepare_grid() -> void:
		if not grid.is_dirty():
			return
		grid.update()
		grid.fill_solid_region(grid.region)
		for y in _rows.size():
			for span: Vector3i in _rows[y]:
				grid.fill_solid_region(Rect2i(span.x, y, span.y - span.x + 1, 1), false)

	func _block(poly: PackedVector2Array, pad: float) -> void:
		if poly.size() < 3:
			return
		# 预留轨道和圆角的空间，避免拐弯后切进山脚或保护区。
		for outline in Geometry2D.offset_polygon(poly, pad, Geometry2D.JOIN_ROUND):
			if outline.size() < 3:
				continue
			var rect := Rect2(outline[0], Vector2.ZERO)
			for p in outline:
				rect = rect.expand(p)
			obstacles.append(outline)
			boxes.append(rect)

	## 按扫描线填充，避免给每个格子遍历一遍完整岸线。
	func _paint(poly: PackedVector2Array, solid: bool, kind := 0) -> void:
		var rows := {}
		for i in poly.size():
			var a := poly[i - 1] / step
			var b := poly[i] / step
			var y0 := maxi(0, ceili(minf(a.y, b.y)))
			var y1 := mini(grid.region.size.y, ceili(maxf(a.y, b.y)))
			for y in range(y0, y1):
				if not rows.has(y):
					rows[y] = []
				rows[y].append(lerpf(a.x, b.x, (y - a.y) / (b.y - a.y)))
		for y: int in rows:
			var xs: Array = rows[y]
			xs.sort()
			for i in range(1, xs.size(), 2):
				var left := maxi(0, ceili(xs[i - 1]))
				var right := mini(grid.region.size.x - 1, floori(xs[i]))
				if right < left:
					continue
				if kind:
					for x in range(left, right + 1):
						costs.terrain[y * costs.stride + x] = kind
					continue
				if not solid:
					_rows[y].append(Vector3i(left, right, 0))
					continue
				for j in range(_rows[y].size() - 1, -1, -1):
					var span: Vector3i = _rows[y][j]
					if span.y < left or span.x > right:
						continue
					_rows[y].remove_at(j)
					if span.x < left:
						_rows[y].append(Vector3i(span.x, left - 1, 0))
					if span.y > right:
						_rows[y].append(Vector3i(right + 1, span.y, 0))

	func _clear(path: PackedVector2Array) -> bool:
		var rect := Rect2(path[0], Vector2.ZERO)
		for p in path:
			rect = rect.expand(p)
			if not Geometry2D.is_point_in_polygon(p, land):
				return false
		for i in obstacles.size():
			if rect.intersects(boxes[i], true) and not Geometry2D.intersect_polyline_with_polygon(path, obstacles[i]).is_empty():
				return false
		return true

	## 站点并不在网格上。只选能从真实站位无障碍到达的格点。
	func _anchor(p: Vector2) -> Vector2i:
		var base := Vector2i((p / step).round())
		var best := Vector2i(-1, -1)
		var distance := INF
		for radius in 3:
			for x in range(base.x - radius, base.x + radius + 1):
				for y in range(base.y - radius, base.y + radius + 1):
					var cell := Vector2i(x, y)
					if _region(cell) < 0:
						continue
					var q := Vector2(cell) * step
					var d := p.distance_squared_to(q)
					if d < distance and (_clear(LineGeometry.octilinear_segment(p, q)) \
							or _clear(LineGeometry.octilinear_segment(p, q, true))):
						distance = d
						best = cell
			if best.x >= 0:
				break
		return best

	## 细网格收尾时，检查新捷径与真实岸线的交点。进入前已在水中或山内
	## 的起始区间沿用前一段的工程，不能重复计费。
	func _over_limit(leg: PackedVector2Array, room: Vector3i) -> bool:
		var path := LineGeometry.new()
		path.build([Station.new(0, 0, leg[0]), Station.new(1, 0, leg[-1])], {}, false,
			{"0>1": leg.slice(1, leg.size() - 1)})
		var survey := TerrainSurvey.new(_verify_level, path)
		var cost := survey.cost()
		if not survey.water.is_empty() and survey.water[0].x < TerrainSurvey.EPS:
			cost.x -= 1
		if not survey.tunnels.is_empty() and survey.tunnels[0].x < TerrainSurvey.EPS:
			cost.y -= 1
		return cost.x > room.x or cost.y > room.y

	## 去掉格点锯齿。沿可见通道尽量一次走远，同时优先延续上一段方向。
	func _smooth(knots: PackedVector2Array) -> PackedVector2Array:
		var out := PackedVector2Array([knots[0]])
		var prefix: Array[Vector3i] = [Vector3i.ZERO]
		if costs != null:
			for k in range(1, knots.size()):
				prefix.append(prefix[-1] + costs.crossings(knots.slice(k-1, k+1)))
		var index := 0
		while index < knots.size() - 1:
			var chosen := PackedVector2Array()
			var next := index
			for j in range(knots.size() - 1, index, -1):
				var score := INF
				for flipped in [false, true]:
					var leg := LineGeometry.octilinear_segment(out[-1], knots[j], flipped)
					if flipped and leg.size() == 2:
						continue
					if not _clear(leg):
						continue
					if costs != null:
						var extra := costs.crossings(leg) - (prefix[j] - prefix[index])
						if extra.x > 0 or extra.y > 0 or extra.z > 1:
							continue
						if _verify_level != null and j > index + 1 and _over_limit(leg, prefix[j] - prefix[index]):
							continue
					var penalty := 0.0
					if out.size() >= 2:
						penalty = absf((out[-1] - out[-2]).angle_to(leg[1] - leg[0]))
					if j + 1 < knots.size():
						penalty += absf((leg[-1] - leg[-2]).angle_to(knots[j+1] - knots[j]))
					if penalty < score:
						score = penalty
						chosen = leg
						next = j
				if next != index:
					break
			if chosen.is_empty():
				return PackedVector2Array()
			for i in range(1, chosen.size()):
				var point := chosen[i]
				if out[-1].distance_squared_to(point) < 0.0001:
					continue
				if out.size() > 1 and absf((out[-1] - out[-2]).angle_to(point - out[-1])) < 0.0001:
					out.remove_at(out.size() - 1)
				out.append(point)
			index = next
		return out

	func trace(a: Vector2, b: Vector2) -> PackedVector2Array:
		if land.is_empty() or not Geometry2D.is_point_in_polygon(a, land) or not Geometry2D.is_point_in_polygon(b, land):
			return PackedVector2Array()
		for i in obstacles.size():
			if (boxes[i].has_point(a) and Geometry2D.is_point_in_polygon(a, obstacles[i])) \
					or (boxes[i].has_point(b) and Geometry2D.is_point_in_polygon(b, obstacles[i])):
				return PackedVector2Array()
		var start := _anchor(a)
		var end := _anchor(b)
		if start.x < 0 or end.x < 0 or _region(start) != _region(end):
			return PackedVector2Array()
		_prepare_grid()
		var raw := grid.get_point_path(start, end)
		if raw.is_empty():
			return PackedVector2Array()
		var turns := PackedVector2Array([a])
		for i in raw.size():
			if i > 0 and i < raw.size() - 1 and (raw[i] - raw[i-1]).cross(raw[i+1] - raw[i]) == 0.0:
				continue
			if turns[-1].distance_squared_to(raw[i]) > 0.0001:
				turns.append(raw[i])
		if turns[-1].distance_squared_to(b) > 0.0001:
			turns.append(b)
		return _smooth(turns)


## 玩家用完某类工程之后，该类地形就和禁建区一样不可通行。
func required_mask(room: Vector2i) -> int:
	var water := WATER if room.x == 0 and not _level.rivers.is_empty() else 0
	var hill := HILL if room.y == 0 and not _level.mountain_zones.is_empty() else 0
	return water | hill


## 先避开必须避让的地形，插站时也可给下一个区间留出工程。
func choices(required: int, room: Vector2i, shared: bool, hit: TerrainSurvey) -> Array[int]:
	var result: Array[int] = []
	var present := (0 if _level.rivers.is_empty() else WATER) | (0 if _level.mountain_zones.is_empty() else HILL)
	if required != 0 or hit.blocked_index >= 0:
		result.append(required)
	for mask in [WATER, HILL, WATER | HILL]:
		if (mask & present) != mask or (mask & required) != required or mask == required:
			continue
		if not shared and hit.blocked_index < 0 and required == 0:
			if (mask == WATER and hit.cost().x <= room.x) or (mask == HILL and hit.cost().y <= room.y):
				continue
		result.append(mask)
	# 还有部分库存时，允许过河或穿山，优先减少穿越次数。
	if present != required:
		result.append(required | WEIGHTED)
		result.append(required | WEIGHTED | FINER)
	return result


func find(a: Vector2, b: Vector2, mask: int) -> PackedVector2Array:
	# 同一站对反向绘制时保持一致，便于识别共线段。
	var reverse := a > b
	for tight in ([bool(mask & FINER)] if mask & WEIGHTED else [false, true]):
		var key := Vector2i(mask, int(tight))
		if not _cache.has(key):
			_cache[key] = Corridor.new(_level, mask, tight, _fence)
		var corridor: Corridor = _cache[key]
		var points := corridor.trace(b if reverse else a, a if reverse else b)
		if not corridor.grid.is_dirty():
			_grids.erase(corridor)
			_grids.append(corridor)
			# 保留轻量的分区数据，限制同时常驻的寻路网格。
			if _grids.size() > MAX_GRIDS:
				var old: Corridor = _grids.pop_front()
				var region := old.grid.region
				old.grid.clear()
				old.grid.region = region
		if points.size() >= 2:
			if reverse:
				points.reverse()
			return points
	return PackedVector2Array()
