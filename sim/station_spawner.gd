class_name StationSpawner
extends RefCounted
## 站点生成：拒绝采样保证"在陆地内、离河道/其他站/地图边缘足够远"，
## 形状按 LevelData.station_shape_weights 加权（菱形/星形是稀有站）。

var level: LevelData
var rng: RandomNumberGenerator
## 当前相机可见的世界范围；非空时新站只在这个范围内生成
var spawn_rect := Rect2()


## 开局三站的最大彼此距离：围绕第一座站生成，避免一开局就散得太远
const INITIAL_MAX_DISTANCE := 280.0


func _init(p_level: LevelData, p_rng: RandomNumberGenerator) -> void:
	level = p_level
	rng = p_rng


func spawn_initial(network: MetroNetwork, count: int, weights: Dictionary = {}) -> void:
	for i in count:
		try_spawn(network, weights)


## 开局固定三座基础地标：圆形居民区、三角形商务区、方形车站。
## 先在临时网络选址，按默认折线至少能用一种顺序直接连通，避免开局桥梁无解。
func spawn_starting_trio(network: MetroNetwork) -> void:
	for attempt in 20:
		var candidate := MetroNetwork.new(level)
		for st in network.stations:
			candidate.add_station(st.pos, st.shape)
		_sample_trio(candidate)
		var first := network.stations.size()
		if candidate.stations.size() < first + 3:
			continue
		var trio := candidate.stations.slice(first)
		if not _connectable(network, trio):
			continue
		for st in trio:
			network.add_station(st.pos, st.shape)
		return


func _connectable(network: MetroNetwork, trio: Array[Station]) -> bool:
	var budget := network.available_works()
	for order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]:
		var route: Array[Station] = [trio[order[0]], trio[order[1]], trio[order[2]]]
		if network.route_survey(route, false, {}).allowed(budget):
			return true
	return false


func _sample_trio(network: MetroNetwork) -> void:
	var first := _random_land_point(network)
	if first == Vector2.INF:
		return
	network.add_station(first, Shape.Kind.CIRCLE)
	for kind in [Shape.Kind.TRIANGLE, Shape.Kind.SQUARE]:
		var pos := _random_land_point(network, first, INITIAL_MAX_DISTANCE)
		if pos == Vector2.INF:
			pos = _random_land_point(network)
		if pos == Vector2.INF:
			continue
		network.add_station(pos, int(kind))


func try_spawn(network: MetroNetwork, weights: Dictionary = {}, anchor: Station = null) -> Station:
	if network.stations.size() >= level.max_stations:
		return null
	var pos := Vector2.INF
	if anchor != null:
		pos = _random_land_point(network, anchor.pos, 315.0)
	if pos == Vector2.INF:
		pos = _random_land_point(network)
	if pos == Vector2.INF:
		return null
	if anchor != null and pos.distance_to(anchor.pos) <= 315.0:
		weights = preload("res://sim/districts.gd").local_weights(weights, anchor)
	return network.add_station(pos, _pick_shape(weights))


## 管理模式专用：一次性铺满 40 座站（8×5 网格 + 抖动），之后不再生成。
func spawn_manager_layout(network: MetroNetwork, count: int = 40,
		weights: Dictionary = {}) -> void:
	var bounds := _spawn_bounds()
	if bounds.size.x <= 1.0 or bounds.size.y <= 1.0:
		return
	var cols := 8
	var rows := int(ceil(float(count) / float(cols)))
	var cell := Vector2(bounds.size.x / float(cols), bounds.size.y / float(rows))
	for i in count:
		var col := i % cols
		var row := i / cols
		var center := bounds.position + Vector2(
			(float(col) + 0.5) * cell.x,
			(float(row) + 0.5) * cell.y
		)
		var pos := _random_point_near(network, center, cell * 0.40)
		if pos == Vector2.INF:
			pos = _random_land_point(network)
		if pos != Vector2.INF:
			network.add_station(pos, _pick_shape(weights))
	var guard := 0
	while network.stations.size() < count and guard < 200:
		try_spawn(network, weights)
		guard += 1


## 在 center 附近找合法落点（管理模式网格抖动）
func _random_point_near(network: MetroNetwork, center: Vector2, radius: Vector2) -> Vector2:
	for attempt in 24:
		var p := center + Vector2(
			rng.randf_range(-radius.x, radius.x),
			rng.randf_range(-radius.y, radius.y)
		)
		if _is_valid_point(network, p):
			return p
	# 退而求其次：中心与四角
	for offset in [Vector2.ZERO, Vector2(-radius.x, 0.0), Vector2(radius.x, 0.0),
			Vector2(0.0, -radius.y), Vector2(0.0, radius.y)]:
		var p: Vector2 = center + offset
		if _is_valid_point(network, p):
			return p
	return Vector2.INF


func _is_valid_point(network: MetroNetwork, p: Vector2) -> bool:
	for st in network.stations:
		if st.pos.distance_squared_to(p) < level.station_min_distance * level.station_min_distance:
			return false
	if not network.station_site_clear(p):
		return false
	# 禁建区可能将地图切断。至少有一条合法走向才能生成新站。
	if not level.restricted_zones.is_empty() and not network.stations.is_empty():
		var nearest := network.nearest_station(p)
		if _can_link(network, p, nearest.pos):
			return true
		for other in network.stations:
			if other != nearest and _can_link(network, p, other.pos):
				return true
		return false
	return true


func _can_link(network: MetroNetwork, p: Vector2, other: Vector2) -> bool:
	var budget := Vector2i(level.start_bridges, level.start_tunnels)
	return network.segment_survey(p, other).allowed(budget) \
		or network.segment_survey(p, other, true).allowed(budget)


func _spawn_bounds() -> Rect2:
	var margin: float = level.station_margin
	var min_x: float = margin
	var max_x: float = level.world_size.x - margin
	var min_y: float = margin
	var max_y: float = level.world_size.y - margin
	if spawn_rect.size.x > 0.0 and spawn_rect.size.y > 0.0:
		min_x = maxf(min_x, spawn_rect.position.x)
		max_x = minf(max_x, spawn_rect.end.x)
		min_y = maxf(min_y, spawn_rect.position.y)
		max_y = minf(max_y, spawn_rect.end.y)
	return Rect2(Vector2(min_x, min_y), Vector2(maxf(0.0, max_x - min_x),
		maxf(0.0, max_y - min_y)))


## 拒绝采样：随机落点，不满足约束就重试。
## anchor != INF 时只在 anchor 周围 max_radius 范围内取样（开局三站使用）。
func _random_land_point(network: MetroNetwork, anchor: Vector2 = Vector2.INF,
		max_radius: float = 0.0) -> Vector2:
	var margin: float = level.station_margin
	var min_x: float = margin
	var max_x: float = level.world_size.x - margin
	var min_y: float = margin
	var max_y: float = level.world_size.y - margin
	if spawn_rect.size.x > 0.0 and spawn_rect.size.y > 0.0:
		min_x = maxf(min_x, spawn_rect.position.x)
		max_x = minf(max_x, spawn_rect.end.x)
		min_y = maxf(min_y, spawn_rect.position.y)
		max_y = minf(max_y, spawn_rect.end.y)
	if anchor != Vector2.INF and max_radius > 0.0:
		min_x = maxf(min_x, anchor.x - max_radius)
		max_x = minf(max_x, anchor.x + max_radius)
		min_y = maxf(min_y, anchor.y - max_radius)
		max_y = minf(max_y, anchor.y + max_radius)
	if max_x < min_x or max_y < min_y:
		return Vector2.INF
	for attempt in 140:
		var p := Vector2(rng.randf_range(min_x, max_x), rng.randf_range(min_y, max_y))
		if anchor != Vector2.INF and max_radius > 0.0 and p.distance_to(anchor) > max_radius:
			continue
		if _is_valid_point(network, p):
			return p
	return Vector2.INF


## 按形状权重加权随机（权重 <= 0 的形状不会被选中）。
func _pick_shape(override_weights: Dictionary = {}) -> int:
	var weights: Dictionary = override_weights
	if weights.is_empty():
		weights = level.station_shape_weights
	if weights.is_empty():
		return Shape.Kind.CIRCLE
	var kinds: Array = weights.keys()
	var total := 0.0
	for i in kinds.size():
		total += maxf(0.0, float(weights[kinds[i]]) * float(level.shape_bias.get(kinds[i], 1.0)))
	if total <= 0.0:
		return Shape.Kind.CIRCLE
	var r := rng.randf() * total
	for i in kinds.size():
		r -= maxf(0.0, float(weights[kinds[i]]) * float(level.shape_bias.get(kinds[i], 1.0)))
		if r <= 0.0:
			return int(kinds[i])
	return int(kinds[kinds.size() - 1])
