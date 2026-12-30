class_name MetroNetwork
extends RefCounted
## 线路网络：站点 + 线路 + 列车资源的唯一事实来源。
## 变更后调 touch()：刷新 station.line_ids 缓存并 bump version，视图/寻路据此重建。

signal station_added(station: Station)
signal line_added(line: MetroLine)
signal line_removed(line_id: int)

var level: LevelData
var stations: Array[Station] = []
var lines: Array[MetroLine] = []
var next_station_id: int = 0
var next_line_id: int = 0
## 预留的是空闲库存。原有线路已占用的份额仍可用于本线改建。
var reserve := Vector2i.ZERO
var strategy := -1
var version: int = 0
var _track_versions := {}

## 同时显示线号，颜色仅用于辅助识别。切换时保留各线路的色槽，不改几何版本。
const CONTRAST := [
	Color("#0072B2"), Color("#D55E00"), Color("#008364"), Color("#A14C92"),
	Color("#CD8C00"), Color("#303341"), Color("#4AAAE4"), Color("#86582B"),
]


func set_accessible(enabled: bool, previous: Array = []) -> void:
	if level.line_palette.is_empty():
		level.line_palette.assign(level.line_colors)
	var source := level.line_colors.duplicate() if previous.is_empty() else previous
	level.accessible_colors = enabled
	level.line_colors.assign(CONTRAST if enabled else level.line_palette)
	for line in lines:
		var slot := source.find(line.color)
		if slot >= 0:
			line.color = level.line_colors[slot % level.line_colors.size()]
	touch()


func _init(p_level: LevelData = null) -> void:
	level = p_level if p_level != null else LevelData.new()


func add_station(pos: Vector2, shape_kind: int) -> Station:
	var st := Station.new(next_station_id, shape_kind, pos)
	next_station_id += 1
	stations.append(st)
	touch()
	station_added.emit(st)
	return st


## 新建空线路（选择尚未被占用的调色板颜色；全部占用时才回到顺序分配）。
func pick_color(assigned: Array) -> Color:
	var color: Color = Color("#555555")
	if level != null and not level.line_colors.is_empty():
		var used := {}
		for existing in assigned:
			used[existing.color] = true
		var picked := false
		for candidate in level.line_colors:
			if not used.has(candidate):
				color = candidate
				picked = true
				break
		if not picked:
			color = level.line_colors[assigned.size() % level.line_colors.size()]
	return color


func create_line() -> MetroLine:
	var line := MetroLine.new(next_line_id, pick_color(lines))
	next_line_id += 1
	lines.append(line)
	touch()
	line_added.emit(line)
	return line


func remove_line(line: MetroLine) -> void:
	if line == null:
		return
	_rescue_line_riders(line)
	lines.erase(line)
	_surveys.erase(line)
	touch()
	line_removed.emit(line.id)


func line_by_id(line_id: int) -> MetroLine:
	if line_id >= 0 and line_id < lines.size() and lines[line_id].id == line_id:
		return lines[line_id]
	for line in lines:
		if line.id == line_id:
			return line
	return null


## 半径内最近的站点（拾取用）。
func station_at(pos: Vector2, radius: float) -> Station:
	var best: Station = null
	var best_dist := radius
	for st in stations:
		var d := pos.distance_to(st.pos)
		if d <= best_dist:
			best_dist = d
			best = st
	return best


func nearest_station(pos: Vector2) -> Station:
	var best: Station = null
	var best_dist := INF
	for st in stations:
		var d := pos.distance_squared_to(st.pos)
		if d < best_dist:
			best_dist = d
			best = st
	return best


func station_by_id(station_id: int) -> Station:
	for st in stations:
		if st.id == station_id:
			return st
	return null


func available_lines() -> int:
	if level == null:
		return 0
	return 1000000 if level.unlimited else maxi(0, level.start_lines - lines.size())


func train_count() -> int:
	var total := 0
	for line in lines:
		total += line.trains.size()
	return total


func available_trains() -> int:
	if level == null:
		return 0
	return 1000000 if level.unlimited else maxi(0, level.start_trains - train_count())


func total_waiting() -> int:
	var total := 0
	for st in stations:
		total += st.waiting.size()
	return total


func total_carriages() -> int:
	var total := 0
	for line in lines:
		total += line.carriages()
	return total


# ---------------------------------------------------------------------------
# 地形与线路工程
# ---------------------------------------------------------------------------

const TrackRouter := preload("res://model/track_router.gd")
var _router: TrackRouter
var _surveys := {}


func line_survey(line: MetroLine) -> TerrainSurvey:
	if not _surveys.has(line) or _surveys[line][0] != line.version:
		_surveys[line] = [line.version, TerrainSurvey.new(level, line.geometry)]
	return _surveys[line][1]


func route_survey(stops: Array[Station], loop: bool, flips: Dictionary, detours := {}) -> TerrainSurvey:
	var path := LineGeometry.new()
	path.build(stops, flips, loop, detours)
	var survey := TerrainSurvey.new(level, path)
	if level.city_id == "london":
		for stop in stops:
			survey.stop_ids.append(stop.id)
	survey.flips = flips
	survey.detours = detours
	return survey


## 优先沿用原来的折向，再尝试改变新区间的折向。自动经营工具也可单独试算直连。
func plan_direct(stops: Array[Station], loop: bool, flips: Dictionary,
		budget: Vector2i, new_segments: Array, detours := {}) -> TerrainSurvey:
	var best := route_survey(stops, loop, flips, detours)
	if best.allowed(budget):
		return best
	var keys: Array[String] = []
	for index in new_segments:
		var a := stops[index]
		var b := stops[(index + 1) % stops.size()]
		if not LineGeometry.bends_between(a.pos, b.pos).is_empty():
			keys.append(LineGeometry.segment_key(a.id, b.id))
	# 长序列交给逐段动态规划，不枚举所有折向的组合。
	if keys.size() > 6:
		return best
	for mask in range(1, 1 << keys.size()):
		var alt := flips.duplicate()
		for i in keys.size():
			if mask & (1 << i) and not alt.erase(keys[i]):
				alt[keys[i]] = true
		var trial := route_survey(stops, loop, alt, detours)
		if trial.allowed(budget):
			trial.rerouted = true
			return trial
		if trial.shortage(budget) < best.shortage(budget):
			best = trial
	return best


## 先试玩家原来的走法。只有当前编辑碰到障碍或工程不足时才搜索通道。
## budget 已扣除别的线路，未被编辑的区间仍要保留原有工程和走向。
func plan_route(stops: Array[Station], loop: bool, flips: Dictionary, budget: Vector2i,
		new_segments: Array, detours := {}) -> TerrainSurvey:
	var direct := plan_direct(stops, loop, flips, budget, new_segments, detours)
	if direct.allowed(budget) or new_segments.is_empty():
		return direct
	var room := budget - direct.cost()
	for index: int in new_segments:
		var start := direct.path.stop_offsets[index]
		var end := direct.path.total_length if index + 1 >= stops.size() else direct.path.stop_offsets[index + 1]
		for span in direct.water:
			if span.x >= start and span.x < end:
				room.x += 1
		for span in direct.tunnels:
			if span.x >= start and span.x < end:
				room.y += 1
	if room.x < 0 or room.y < 0:
		return direct
	if _router == null:
		_router = TrackRouter.new(level)
	# 插站、交换站序时对几个新区间同时分配桥隧。相同占用只保留最短的走法。
	var states := {Vector2i.ZERO: {"length": 0.0, "flips": flips, "detours": detours}}
	for index: int in new_segments:
		var a := stops[index]
		var b := stops[(index + 1) % stops.size()]
		var key := LineGeometry.segment_key(a.id, b.id)
		var options := _segment_options(a, b, room, _router, new_segments.size() > 1, direct.flips.has(key))
		var next := {}
		for used: Vector2i in states:
			var state: Dictionary = states[used]
			for option in options:
				var cost := used + option.cost()
				if cost.x > room.x or cost.y > room.y:
					continue
				var length: float = state.length + option.path.total_length + 4.0 * option.path.curve_entries.size()
				if next.has(cost) and next[cost].length <= length:
					continue
				var turns: Dictionary = state.flips.duplicate()
				var bends: Dictionary = state.detours.duplicate()
				turns.erase(key)
				bends.erase(key)
				turns.merge(option.flips)
				bends.merge(option.detours)
				next[cost] = {"length": length, "flips": turns, "detours": bends}
		if next.is_empty():
			return _obstruction_plan(stops, loop, direct, new_segments, budget, room)
		states = next
	# 以整条圆角化轨道做最终复核，确保预览、施工、行车和工程计数一致。
	var best := direct
	var shortest := INF
	for state: Dictionary in states.values():
		if state.length >= shortest:
			continue
		var trial := route_survey(stops, loop, state.flips, state.detours)
		if trial.allowed(budget):
			trial.rerouted = true
			best = trial
			shortest = state.length
	return best


## 在可供选择的走向中，优先提示所缺工程最少的走法。比如过江无法避免，
## 但另一岸的山能绕开，就只提示缺桥。此路径只作红色预览，不能直接施工。
func _obstruction_plan(stops: Array[Station], loop: bool, direct: TerrainSurvey,
		changed: Array, budget: Vector2i, room: Vector2i) -> TerrainSurvey:
	if changed.size() != 1 or direct.shortage(budget) <= 1:
		return direct
	var i: int = changed[0]
	var a := stops[i]
	var b := stops[(i + 1) % stops.size()]
	if restricted_at(a.pos) >= 0 or restricted_at(b.pos) >= 0:
		return direct
	var pair := LineGeometry.segment_key(a.id, b.id)
	var best := direct
	for mask in [TrackRouter.HILL, TrackRouter.WATER, 0, TrackRouter.WEIGHTED]:
		if mask == TrackRouter.HILL and (level.mountain_zones.is_empty() or room.y > 0):
			continue
		if mask == TrackRouter.WATER and (level.rivers.is_empty() or room.x > 0):
			continue
		if mask == 0 and best.blocked_index < 0:
			continue
		var path := _router.find(a.pos, b.pos, mask)
		if path.size() < 3:
			continue
		var turns := direct.flips.duplicate()
		var bends := direct.detours.duplicate()
		turns.erase(pair)
		bends[pair] = path.slice(1, path.size() - 1)
		var trial := route_survey(stops, loop, turns, bends)
		if trial.shortage(budget) < best.shortage(budget):
			best = trial
			if best.allowed(budget):
				best.rerouted = true
				break
			if best.shortage(budget) == 1:
				break
	return best


## 手动改向先尝试另一种常规折向。已在绕行时，资源足够就优先恢复直连。
## 如果仍然有障碍，临时封住原通道的一侧，仅影响这次轻点，不修改地图或缓存。
func plan_turn(line: MetroLine, index: int) -> TerrainSurvey:
	var a := line.stops[index]
	var b := line.segment_end(index)
	var key := LineGeometry.segment_key(a.id, b.id)
	var turns := line.bend_flips.duplicate()
	var bends := line.detours.duplicate()
	var was_detour := bends.erase(key)
	if not turns.erase(key) and not was_detour:
		turns[key] = true
	var budget := planning_budget(line)
	var direct := plan_direct(line.stops, line.is_loop, turns, budget, [index] if was_detour else [], bends)
	if direct.allowed(budget):
		return direct
	var before := route_survey([a,b], false, line.bend_flips, line.detours)
	var room := budget - line_survey(line).cost() + before.cost()
	var hit := route_survey([a,b], false, direct.flips)
	var fence := TrackRouter.side_fence(level, before.path, hit, room)
	if fence.is_empty():
		return null
	var alternate := TrackRouter.new(level, fence)
	var options := _segment_options(a, b, room, alternate, false, direct.flips.has(key))
	for option in options:
		turns.erase(key)
		bends[key] = option.detours[key]
		var trial := route_survey(line.stops, line.is_loop, turns, bends)
		if trial.allowed(budget) and trial.path.points != line.geometry.points:
			trial.rerouted = true
			return trial
	return null


## 先把途经点作为两段共同的约束，再合回站对。最终预算以没有虚拟站的轨道为准。
func plan_waypoint(line: MetroLine, index: int, via: Vector2, keep_at := Vector2.INF) -> TerrainSurvey:
	if index < 0 or index >= line.segment_count() or not Rect2(Vector2.ZERO, level.world_size).has_point(via):
		return null
	var a := line.stops[index]
	var b := line.segment_end(index)
	var pivot := Station.new(-1, 0, via)
	var pair: Array[Station] = [a, pivot, b]
	var fixed := line.detours.duplicate()
	var first := index
	if keep_at.is_finite():
		# Shift 拖动只开放鼠标所在的直线段。左右其余折点固定，不会扩大折向搜索规模。
		var raw := LineGeometry.octilinear_route([a, b], line.bend_flips, false, PackedInt32Array(), fixed)
		var hit := 0
		var closest := INF
		for i in raw.size() - 1:
			var point := Geometry2D.get_closest_point_to_segment(keep_at, raw[i], raw[i + 1])
			var distance := point.distance_squared_to(keep_at)
			if distance < closest:
				hit = i
				closest = distance
		if hit > 0:
			var left := Station.new(-2, 0, raw[hit])
			pair.insert(1, left)
			fixed[LineGeometry.segment_key(a.id, left.id)] = raw.slice(1, hit)
			first += 1
		if hit < raw.size() - 2:
			var right := Station.new(-3, 0, raw[hit + 1])
			pair.insert(pair.size() - 1, right)
			fixed[LineGeometry.segment_key(right.id, b.id)] = raw.slice(hit + 2, raw.size() - 1)
	var stops := line.stops.duplicate()
	for i in range(1, pair.size() - 1):
		stops.insert(index + i, pair[i])
	var trial := plan_route(stops, line.is_loop, line.bend_flips, planning_budget(line),
		[first, first + 1], fixed)
	var path := LineGeometry.octilinear_route(pair, trial.flips, false, PackedInt32Array(), trial.detours)
	var key := LineGeometry.segment_key(a.id, b.id)
	var turns := line.bend_flips.duplicate()
	turns.erase(key)
	var bends := line.detours.duplicate()
	bends[key] = path.slice(1, path.size() - 1)
	var result := route_survey(line.stops, line.is_loop, turns, bends)
	result.rerouted = trial.rerouted
	var zone := restricted_at(via)
	if zone >= 0:
		result.blocked_index = zone
	return result


## 主动比选时，即便直连合法也要保留另一种折向和更节约的通道。
func segment_choices(a: Station, b: Station, budget: Vector2i) -> Array[TerrainSurvey]:
	if _router == null:
		_router = TrackRouter.new(level)
	return _segment_options(a, b, budget, _router, true, false, true)


func _segment_options(a: Station, b: Station, room: Vector2i, router: TrackRouter,
		shared: bool, preferred_flip: bool, compare := false) -> Array[TerrainSurvey]:
	var stops: Array[Station] = [a, b]
	var key := LineGeometry.segment_key(a.id, b.id)
	var options: Array[TerrainSurvey] = []
	var seen := []
	var original := route_survey(stops, false, {key: true} if preferred_flip else {})
	if shared:
		for alternate in [false, true]:
			if alternate and LineGeometry.bends_between(a.pos, b.pos).is_empty():
				break
			var plain := route_survey(stops, false, {} if preferred_flip else {key: true}) if alternate else original
			if plain.allowed(room):
				options.append(plain)
				if plain.cost() == Vector2i.ZERO and not compare:
					return options
	if compare:
		var free := not options.is_empty()
		for option in options:
			if option.cost() != Vector2i.ZERO:
				free = false
		if free:
			return options
	var required := router.required_mask(room)
	for mask in router.choices(required, room, shared, original):
		var route := router.find(a.pos, b.pos, mask)
		# 最宽松的通道已被封死，继续增加障碍也无法通过。
		if route.is_empty() and mask == required:
			break
		if route.size() <= 2 or seen.has(route):
			continue
		seen.append(route)
		var bends := route.slice(1, route.size() - 1)
		var trial := route_survey(stops, false, {}, {key: bends})
		if trial.allowed(room):
			options.append(trial)
			if not shared or (trial.cost() == Vector2i.ZERO and not compare):
				break
	return options


func segment_survey(a: Vector2, b: Vector2, flipped := false) -> TerrainSurvey:
	var stops: Array[Station] = [Station.new(0, 0, a), Station.new(1, 0, b)]
	return route_survey(stops, false, {LineGeometry.segment_key(0, 1): true} if flipped else {})


## 改线前只扣除其他线路的占用，原线路全部工程可用于改建。
func used_works(except_line: MetroLine = null) -> Vector2i:
	var used := Vector2i.ZERO
	for line in lines:
		if line != except_line:
			used += line_survey(line).cost()
	return used


func planning_budget(line: MetroLine = null) -> Vector2i:
	return available_works(line) - reserve


func available_works(replacing: MetroLine = null) -> Vector2i:
	if level.unlimited:
		return Vector2i(1000000, 1000000)
	return Vector2i(level.start_bridges, level.start_tunnels) - used_works(replacing)


func used_bridges() -> int:
	return used_works().x


func used_tunnels() -> int:
	return used_works().y


func available_bridges() -> int:
	return maxi(0, available_works().x)


func available_tunnels() -> int:
	return maxi(0, available_works().y)


func line_bridge_count(line: MetroLine) -> int:
	return line_survey(line).water.size()


func route_bridge_count(stops: Array[Station], loop: bool, flips: Dictionary) -> int:
	return route_survey(stops, loop, flips).water.size()


func segment_bridge_count(a: Vector2, b: Vector2, flipped: bool = false) -> int:
	return segment_survey(a, b, flipped).water.size()


func segment_crosses_water(a: Vector2, b: Vector2, flipped: bool = false) -> bool:
	return segment_bridge_count(a, b, flipped) > 0


func is_mountain(p: Vector2) -> bool:
	return TerrainSurvey.index_at(p, level.mountain_zones) >= 0


func is_point_in_water(p: Vector2) -> bool:
	return TerrainSurvey.index_at(p, level.rivers) >= 0


func restricted_at(p: Vector2) -> int:
	return TerrainSurvey.index_at(p, level.restricted_zones)


func water_distance(p: Vector2) -> float:
	return TerrainSurvey.distance_to(p, level.rivers)


func station_site_clear(p: Vector2) -> bool:
	return water_distance(p) >= maxf(level.station_water_clearance, 0.01) \
		and TerrainSurvey.distance_to(p, level.mountain_zones) >= Shape.STATION_RADIUS + 4.0 \
		and TerrainSurvey.distance_to(p, level.restricted_zones) >= Shape.STATION_RADIUS + 4.0


## 撤销 / 重建线路前调用：把车上乘客放回最近站台，避免"删线时乘客蒸发"。
func rescue_riders() -> void:
	for line in lines:
		_rescue_line_riders(line)


func touch() -> void:
	version += 1
	_rebuild_station_lines()
	sync_tracks()


## 同一对车站之间走相同折线的区间才分轨，单独开线不会让其他线路移动。
func sync_tracks() -> void:
	var changed := _track_versions.size() != lines.size()
	for line in lines:
		if _track_versions.get(line, -1) != line.version:
			changed = true
			break
	if not changed:
		return
	_track_versions.clear()
	for old in _surveys.keys():
		if not lines.has(old):
			_surveys.erase(old)
	var groups := {}
	var shifts: Array[PackedFloat32Array] = []
	for i in lines.size():
		var line := lines[i]
		_track_versions[line] = line.version
		var offsets := PackedFloat32Array()
		offsets.resize(line.segment_count())
		shifts.append(offsets)
		for j in line.segment_count():
			var a := line.stops[j]
			var b := line.segment_end(j)
			var reversed := a.id > b.id
			var variant := 0
			if not LineGeometry.bends_between(a.pos, b.pos).is_empty():
				variant = int(line.is_segment_flipped(j) != reversed)
			var key: Variant = Vector3i(mini(a.id, b.id), maxi(a.id, b.id), variant)
			var pair := LineGeometry.segment_key(a.id, b.id)
			if line.detours.has(pair):
				# 同站对可能绕障碍物的不同侧，只有真实走向相同才能分轨。
				var bends: PackedVector2Array = line.detours[pair].duplicate()
				if reversed:
					bends.reverse()
				key = [mini(a.id, b.id), maxi(a.id, b.id), bends]
			if not groups.has(key):
				groups[key] = []
			groups[key].append(Vector3i(i, j, -1 if reversed else 1))
	for group: Array in groups.values():
		if group.size() <= 1:
			continue
		for i in group.size():
			var item: Vector3i = group[i]
			shifts[item.x][item.y] = LineGeometry.render_offset(i, group.size()) * item.z
	var spans := preload("res://model/shared_tracks.gd").collect(lines, shifts)
	for i in lines.size():
		lines[i].geometry.layout_tracks(shifts[i], spans[i])


func _rebuild_station_lines() -> void:
	for st in stations:
		st.line_ids.clear()
	for line in lines:
		for st in line.stops:
			if not st.line_ids.has(line.id):
				st.line_ids.append(line.id)


func _rescue_line_riders(line: MetroLine) -> void:
	for train in line.trains:
		if train.riders.is_empty():
			continue
		var pos: Vector2 = Vector2.ZERO
		if not line.stops.is_empty():
			pos = line.geometry.sample(train.dist).origin
		var target := nearest_station(pos)
		if target == null:
			continue
		for passenger in train.riders:
			target.waiting.append(passenger)
		train.riders.clear()
