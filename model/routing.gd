class_name Routing
extends RefCounted
## 每个站为一个候车节点，每个有车的运行方向各有一个离站节点。
## 从离站节点只能向前乘一段，再选择下车或留在原车上。所有权重单位均为模拟秒。
## 反向多源最短路通过队列松弛，按目的地缓存，几何、车队或运营方式变化时失效。

const CityEvents := preload("res://sim/city_events.gd")
const FORECAST_INTERVAL := 3.0
const INF := 1.0e20
## 负号专指轮渡换乘腿，不进入铁路线路表。一次渡江 3 小时，每岸间隔 6 小时。
const FERRY_ID := -100
const CROSSING := 3.0
const TRANSFER_SECONDS := 1.4
const STOP_SECONDS := 0.85
var version := -1
var repair_line := -1
var control_line := -1
var closed_station := -1
var _repair_span := Vector2.ZERO
var _platform := {} # 站号 -> 候车节点
var _destinations := {}
var _departures := {} # 站号 -> [线路, 下一站, 离站节点, 上车时间]
var _legs := {} # 线路 -> {Vector2i(站号, 下一站): 离站节点}
var _incoming: Array = []
var _routes := {}
## 仅在查看乘客时建立逐段说明，普通模拟不分配行程对象。
var _detail := false
var _rides := {}
var _start := PackedInt32Array()
var _nodes := PackedInt32Array()
var _costs := PackedFloat64Array()


## 估算一次正常运营的单程（环线为一圈）。曲线、山地折减与实际速度模型同源。
## 预览和寻路都读圆角后的弧长。停站另算，避免将候车时间算进车上时间。
static func leg_seconds(path: LineGeometry, level: LevelData, survey: TerrainSurvey,
		speed := Train.MAX_SPEED, repair := Vector2.ZERO) -> PackedFloat32Array:
	var times := PackedFloat32Array()
	var offsets := path.stop_offsets
	var count := offsets.size() if path.is_loop_geometry else offsets.size() - 1
	for i in count:
		var start := offsets[i]
		var end := offsets[i + 1] if i + 1 < offsets.size() else path.total_length
		var seconds := (end - start) / speed
		for corner in path.curve_entries:
			if corner.x >= start and corner.x < end:
				seconds += corner_seconds(corner.y, speed)
		if level.city_id == "chongqing":
			for mountain in survey.tunnels:
				var span := maxf(0.0, minf(end, mountain.y) - maxf(start, mountain.x))
				seconds += span / speed * (1.0 / 0.70 - 1.0)
		if repair.y > start and repair.x < end:
			var blocked := minf(end, repair.y) - maxf(start, repair.x)
			seconds += blocked / speed * (1.0 / CityEvents.REPAIR_SPEED - 1.0)
		times.append(maxf(0.01, seconds))
	return times


static func corner_seconds(factor: float, speed := Train.MAX_SPEED) -> float:
	return (1.0 - factor) * (1.0 - factor) * speed * 0.5 * (1.0 / Train.ACCEL + 1.0 / Train.DECEL)


static func journey_seconds(times: PackedFloat32Array) -> float:
	var total := maxf(0, times.size() - 1) * STOP_SECONDS
	for t in times:
		total += t
	return total


static func expected_stop(st: Station) -> float:
	return STOP_SECONDS * st.service_interval() / Train.DWELL_PER_PASSENGER / st.platforms


static func load_penalty(seats: int, capacity: int) -> float:
	var load := float(seats) / float(maxi(1, capacity))
	return 3.0 * pow(maxf(0.0, load - 0.45) / 0.55, 2)


func _node() -> int:
	_incoming.append([])
	return _incoming.size() - 1


func rebuild(network: MetroNetwork, only_serving := false, events: CityEvents = null,
		reuse_sample := false, details := false) -> void:
	_detail = details
	_rides.clear()
	version = network.version
	repair_line = events.repair_line() if events != null else -1
	control_line = events.line_id if events != null and events.active == "control" else -1
	closed_station = -1
	_repair_span = events.repair_span() if events != null else Vector2.ZERO
	_platform.clear()
	_destinations.clear()
	_departures.clear()
	_legs.clear()
	_incoming.clear()
	_routes.clear()
	for st in network.stations:
		_platform[st.id] = _node()
		_departures[st.id] = []
		if st.closed:
			closed_station = st.id
			continue
		if not _destinations.has(st.shape):
			_destinations[st.shape] = []
		_destinations[st.shape].append(_platform[st.id])
		_destinations[-2 - st.id] = [_platform[st.id]]
	var piers := network.level.ferry
	if _platform.has(piers.x) and _platform.has(piers.y) and closed_station not in [piers.x, piers.y]:
		_ferry_leg(piers.x, piers.y)
		_ferry_leg(piers.y, piers.x)
	for line in network.lines:
		if not reuse_sample:
			for train in line.trains:
				train.forecast_riders = train.riders.size()
		if line.stops.size() < 2 or not line.geometry.is_drawable():
			continue
		if only_serving and not line.has_service():
			continue
		var survey := network.line_survey(line)
		var sections := {Train.FULL: true}
		for train in line.trains:
			if not train.relocating and not train.legacy_active:
				sections[train.section] = true
		for section: Vector2i in sections:
			_legs[_service_key(line.id, false, section)] = {}
			_legs[_service_key(line.id, true, section)] = {}
			for direction in [-1, 1]:
				_add_direction(line, network.level, survey, direction, only_serving, false, section)
				if line.service != "local" and line.trains.size() > 1:
					_add_direction(line, network.level, survey, direction, true, true, section)
	# 相邻边在内存中连续存放。换表只压平一次，所有形状和定向终点共用。
	_start.resize(_incoming.size() + 1)
	_nodes.clear()
	_costs.clear()
	for i in _incoming.size():
		_start[i] = _nodes.size()
		for edge in _incoming[i]:
			_nodes.append(edge[0])
			_costs.append(edge[1])
	_start[_incoming.size()] = _nodes.size()


func _ferry_leg(a: int, b: int) -> void:
	var node := _node()
	_incoming[node].append([_platform[a], CROSSING])
	_incoming[_platform[b]].append([node, CROSSING])
	_departures[a].append([FERRY_ID, b, node, CROSSING])
	if _detail:
		_rides[node] = {"line": FERRY_ID, "from": a, "to": b, "next": -1, "ride": CROSSING,
			"dwell": 0.0, "skips": false, "span": Train.FULL, "limited": false}


static func _service_key(line_id: int, limited: bool, section: Vector2i) -> Variant:
	var key := -2 - line_id if limited else line_id
	return key if section == Train.FULL else Vector3i(key, section.x, section.y)


func _add_direction(line: MetroLine, level: LevelData, survey: TerrainSurvey,
		direction: int, only_serving: bool, limited: bool, section: Vector2i) -> void:
	var span := line.bounds(section)
	if span.x < 0 or span.x >= span.y:
		return
	var count := 0
	var speed := 0.0
	var crowd := 0.0
	for train in line.trains:
		if train.legacy_active or train.relocating or (line.is_loop and train.dir != direction):
			continue
		if train.section != section or (train.duty != 0 and direction != train.duty):
			continue
		if line.limited(train) != limited:
			continue
		count += 1
		speed += train.speed_limit() * (MetroLine.LIMITED_SPEED if limited else 1.0) * (level.express_bonus if train.high_speed else 1.0)
		crowd += load_penalty(train.forecast_riders, train.capacity)
	if count == 0 and only_serving:
		return
	var average := speed / count if count else Train.MAX_SPEED
	if control_line == line.id:
		average *= CityEvents.CONTROL_SPEED
	var times := leg_seconds(line.geometry, level, survey, average,
		_repair_span if repair_line == line.id else Vector2.ZERO)
	# 同一停站表决定车上时间和预计发车间隔。开放线往返时各端点只停一次。
	var cycle := 0.0
	for i in range(span.x, times.size() if line.is_loop else span.y):
		cycle += times[i]
	for i in range(span.x, span.y + 1):
		if line.stops[i].closed or (limited and line.skips_in(i, section)):
			continue
		var st := line.stops[i]
		cycle += expected_stop(st) * (0.5 if not line.is_loop and (i == span.x or i == span.y) else 1.0)
	if not line.is_loop:
		cycle *= 2.0
	var wait := maxf(cycle * 0.5 / maxi(1, count), line.interval(direction) * 0.5) + crowd / maxi(1, count)
	var nodes := {}
	var key: Variant = _service_key(line.id, limited, section)
	for i in range(span.x, span.y + 1):
		var j := i + direction
		if line.is_loop:
			j = posmod(j, line.stops.size())
		elif j < span.x or j > span.y:
			continue
		var st := line.stops[i]
		var next := line.stops[j]
		var node := _node()
		nodes[i] = node
		_legs[key][Vector2i(st.id, next.id)] = node
		if line.stops[i].closed or (limited and line.skips_in(i, section)):
			continue
		var boarding := wait + TRANSFER_SECONDS * st.transfer_factor()
		_incoming[node].append([_platform[st.id], boarding])
		_departures[st.id].append([line.id, next.id, node, boarding])
	for i: int in nodes:
		var j := posmod(i + direction, line.stops.size())
		var ride := times[i if direction == 1 else j]
		var skipped := line.stops[j].closed or (limited and line.skips_in(j, section))
		if not skipped:
			_incoming[_platform[line.stops[j].id]].append([nodes[i], ride])
		if nodes.has(j):
			var dwell := 0.0 if skipped else expected_stop(line.stops[j])
			_incoming[nodes[j]].append([nodes[i], ride + dwell])
		if _detail:
			_rides[nodes[i]] = {"line": line.id, "from": line.stops[i].id, "to": line.stops[j].id,
				"next": nodes.get(j, -1), "ride": ride, "dwell": 0.0 if skipped else expected_stop(line.stops[j]),
				"skips": skipped, "span": section, "limited": limited}


func next_for(station_id: int, target: int) -> Dictionary:
	var dist := _solve(target)
	if dist.is_empty() or not _platform.has(station_id) or dist[_platform[station_id]] == 0:
		return {}
	var best := INF
	var choice := {}
	for option in _departures[station_id]:
		var cost: float = dist[option[2]] + option[3]
		if cost < best:
			best = cost
			choice = {"line": option[0], "station": option[1]}
	return choice


func has_route(station_id: int, target: int) -> bool:
	return not next_for(station_id, target).is_empty()


func _leg(line_id: int, station_id: int, next_id: int, limited: bool, section: Vector2i) -> int:
	var key: Variant = _service_key(line_id, limited, section)
	if not _legs.has(key):
		return -1
	return _legs[key].get(Vector2i(station_id, next_id), -1)


func stay_cost(line_id: int, station_id: int, next_id: int, target: int,
		limited := false, section := Train.FULL) -> float:
	var node := _leg(line_id, station_id, next_id, limited, section)
	if node < 0:
		return INF
	var dist := _solve(target)
	return INF if dist.is_empty() else dist[node]


func board_cost(station_id: int, target: int) -> float:
	var dist := _solve(target)
	if dist.is_empty() or not _platform.has(station_id):
		return INF
	return dist[_platform[station_id]]


func _solve(target: int) -> PackedFloat64Array:
	if _routes.has(target):
		return _routes[target]
	var dist := PackedFloat64Array()
	var origins: Array = _destinations.get(target, [])
	if origins.is_empty():
		_routes[target] = dist
		return dist
	# 从同类目的站一起反向松弛。只有代价确实改善的节点需要再次传播。
	# 以队列替代每次线性查找最近节点，避免多目的地同时换表时的大量重复扫描。
	var queue := PackedInt32Array(origins)
	var pending := PackedByteArray()
	pending.resize(_incoming.size())
	dist.resize(_incoming.size())
	dist.fill(INF)
	for origin in origins:
		dist[origin] = 0.0
		pending[origin] = 1
	var head := 0
	while head < queue.size():
		var u := queue[head]
		head += 1
		pending[u] = 0
		var current := dist[u]
		for k in range(_start[u], _start[u+1]):
			var v := _nodes[k]
			var alternate := current + _costs[k]
			if alternate < dist[v]:
				dist[v] = alternate
				if pending[v] == 0:
					queue.append(v)
					pending[v] = 1
	_routes[target] = dist
	return dist


## 展开与乘客决策相同的反向最短路。到站后只有下车比留在车上更快时才换乘。
## 必须由 details=true 的独立查询表调用，不使实际运营中的三秒客流采样失效。
func itinerary(origin: int, target: int, on_line := -1, following := -1,
		limited := false, section := Train.FULL, must_stay := false) -> Dictionary:
	var dist := _solve(target)
	if not _detail or dist.is_empty() or not _platform.has(origin):
		return {}
	var at := origin
	var stages := []
	var total := 0.0
	var node := _leg(on_line, at, following, limited, section) if on_line >= 0 else -1
	if node >= 0 and not must_stay and dist[node] > dist[_platform[at]]:
		node = -1
	# 每步至少通过一条正权边。上限只针对损坏或无解的数据。
	for step in _rides.size() + 1:
		if dist[_platform[at]] == 0.0:
			return {"legs": stages, "destination": at, "eta": total}
		var wait := 0.0
		if node < 0:
			var best := INF
			for option in _departures[at]:
				var cost: float = dist[option[2]] + option[3]
				if cost < best:
					best = cost
					node = option[2]
					wait = option[3]
		if node < 0 or dist[node] >= INF * 0.5:
			return {}
		var info: Dictionary = _rides[node]
		var stage := {"line": info.line, "from": at, "to": at, "stops": PackedInt32Array([at]),
			"wait": wait, "ride": 0.0, "limited": info.limited, "span": info.span}
		while node >= 0:
			info = _rides[node]
			at = info.to
			stage.stops.append(at)
			stage.to = at
			stage.ride += info.ride
			node = info.next
			if node < 0 or (not info.skips and dist[_platform[at]] < dist[node] + info.dwell):
				node = -1
				break
			stage.ride += info.dwell
		stages.append(stage)
		total += wait + float(stage.ride)
	return {}
