class_name MetroLine
extends RefCounted
## 一条线路：颜色 + 有序站点 + 每段折线弯曲方向 + 车厢数 + 列车 + 几何缓存。
## 所有"结构变更"都必须 rebuild()，否则视图与列车会读到旧几何。

var id: int = 0
var color: Color = Color.WHITE
var stops: Array[Station] = []

## 每条线段是否翻转弯曲方向（key = LineGeometry.segment_key(起点 id, 终点 id)）。
var bend_flips := {}
## 自动绕行的中间折点，按有向站对保存。端点仍取自车站。
var detours := {}

## 环线的末站与首站相连，每列车按投放方向绕行。
var is_loop := false
## 发展模式为当前轨道实际支付的建设款。旧存档和预设线免费部分不参与回收。
var capital := 0
## 普通车优先承担保底的站站停。其他车可按大站快车或自选跳停表运行。
const LIMITED_SPEED := 1.14
const SERVICES := ["local", "rapid", "custom"]
var service := "local"
var skip_ids := PackedInt32Array()
var peak_enabled := false
## 仅在发展模式主动启用。同一控制站、同一方向的发车时刻共享。
const MAX_HEADWAY := 15
var headway := 0
var tide := 0
var priority := 0
var tide_window := -1
var departures := {}
var _station_indices := {}
## 闭合成环时鼠标所在站台（合并手柄放在这个站台上）
var loop_seam_station_id: int = -1

## 手动编辑前的旧几何/旧站序：供"正在被修改的线路"上的列车沿原线行驶完。
var edit_legacy_geometry: LineGeometry = null
var edit_legacy_stops: Array[Station] = []
var edit_legacy_flips := {}
var edit_legacy_detours := {}
var edit_legacy_valid := false

## 这条线上的列车（由 Simulation 负责投放 / 回收，也可被玩家拖动换线）。
var trains: Array[Train] = []

## 最近 30 秒每个站间区间的实际出发记录。几何改变后不沿用旧区间数据。
var _traffic := {}
const TRAFFIC_SPAN := 30.0

var geometry := LineGeometry.new()
var version: int = 0


func _init(p_id: int = 0, p_color: Color = Color.WHITE) -> void:
	id = p_id
	color = p_color


## 提交走向后再更新站序并 rebuild()，避免预览时修改真实线路。
func set_routing(plan: TerrainSurvey) -> void:
	bend_flips = plan.flips
	detours = plan.detours


func rebuild() -> void:
	_traffic.clear()
	if stops.size() < 3:
		is_loop = false
		loop_seam_station_id = -1
	if not detours.is_empty():
		var active := {}
		for i in segment_count():
			var key := LineGeometry.segment_key(stops[i].id, segment_end(i).id)
			if detours.has(key):
				active[key] = detours[key]
		detours = active
	if not skip_ids.is_empty():
		var keep := PackedInt32Array()
		for st in stops:
			if skip_ids.has(st.id):
				keep.append(st.id)
		skip_ids = keep
	_station_indices.clear()
	for i in stops.size():
		_station_indices[stops[i].id] = i
	departures.clear()
	if is_loop:
		tide = 0
		priority = 0
	for train in trains:
		train.ready_since = -1.0
		if is_loop:
			train.duty = 0
		if train.section != Train.FULL:
			var span := bounds(train.section)
			if is_loop or span.x < 0 or span.y < 0 or span == Vector2i(0, stops.size() - 1):
				train.section = Train.FULL
			elif span.x > span.y:
				train.section = Vector2i(train.section.y, train.section.x)
	geometry.build(stops, bend_flips, is_loop, detours)
	version += 1


## 与 LineGeometry.octilinear_route 一致，至少三站才有闭合段。
func segment_count() -> int:
	# 闭合段也单独统计。
	if is_loop and stops.size() >= 3:
		return stops.size()
	return maxi(0, stops.size() - 1)


func record_departure(train: Train, now: float) -> void:
	record_slot(train, now)
	var segment := train.stop_index if train.dir > 0 else train.target_index
	if segment < 0 or segment >= segment_count():
		return
	if not _traffic.has(segment):
		_traffic[segment] = []
	var visits: Array = _traffic[segment]
	while not visits.is_empty() and visits.front().x <= now - TRAFFIC_SPAN:
		visits.pop_front()
	visits.append(Vector3(now, train.riders.size(), train.capacity))


func traffic(segment: int, now: float) -> Vector2i:
	var counts := Vector2i.ZERO
	for visit: Vector3 in _traffic.get(segment, []):
		if visit.x > now - TRAFFIC_SPAN:
			counts += Vector2i(int(visit.y), int(visit.z))
	return counts


func segment_end(segment: int) -> Station:
	return stops[(segment + 1) % stops.size()]


func flip_segment_by_index(segment: int) -> void:
	if segment < 0 or segment >= segment_count():
		return
	flip_segment(stops[segment], segment_end(segment))


func flip_segment(a: Station, b: Station) -> void:
	var key := LineGeometry.segment_key(a.id, b.id)
	detours.erase(key)
	if bend_flips.has(key):
		bend_flips.erase(key)
	else:
		bend_flips[key] = true
	rebuild()


func is_segment_flipped(segment: int) -> bool:
	if segment < 0 or segment >= segment_count():
		return false
	return is_segment_flipped_pair(stops[segment], segment_end(segment))


func is_segment_flipped_pair(a: Station, b: Station) -> bool:
	if a == null or b == null:
		return false
	return bend_flips.has(LineGeometry.segment_key(a.id, b.id))


func add_stop(st: Station) -> void:
	if st == null:
		return
	stops.append(st)
	rebuild()


func prepend_stop(st: Station) -> void:
	if st == null:
		return
	stops.push_front(st)
	rebuild()


func insert_stop(index: int, st: Station) -> void:
	if st == null:
		return
	stops.insert(clampi(index, 0, stops.size()), st)
	rebuild()


func remove_tail() -> void:
	if stops.is_empty():
		return
	stops.pop_back()
	rebuild()


func remove_head() -> void:
	if stops.is_empty():
		return
	stops.pop_front()
	rebuild()


func remove_stop_at(index: int) -> void:
	if index < 0 or index >= stops.size():
		return
	stops.remove_at(index)
	rebuild()


func can_skip(st: Station) -> bool:
	if stops.size() < 3 or st == null or is_endpoint(st) or st.is_hub() or st.line_ids.size() > 1:
		return false
	if is_loop and (st == stops[0] or st == stops[stops.size() / 2]):
		return false
	return stops.has(st)


func pattern_skips(index: int) -> bool:
	if service == "local" or index < 0 or index >= stops.size() or not can_skip(stops[index]):
		return false
	return index % 2 == 1 if service == "rapid" else skip_ids.has(stops[index].id)


func limited(train: Train) -> bool:
	if service == "local" or train.legacy_active or train.relocating or trains.size() < 2:
		return false
	var local: Train
	for other in trains:
		if other.legacy_active or other.relocating or other.section != Train.FULL or other.duty != 0:
			continue
		if local == null or (local.high_speed and not other.high_speed) \
				or (local.high_speed == other.high_speed and other.id < local.id):
			local = other
	return local != null and local != train


func skips(train: Train, index: int) -> bool:
	return limited(train) and skips_in(index, train.section)


func bounds(section: Vector2i) -> Vector2i:
	if section == Train.FULL:
		return Vector2i(0, stops.size() - 1)
	return Vector2i(_station_indices.get(section.x, -1), _station_indices.get(section.y, -1))


func skips_in(index: int, section: Vector2i) -> bool:
	if section != Train.FULL:
		var span := bounds(section)
		if index <= span.x or index >= span.y:
			return false
	return pattern_skips(index)


func departure_direction(train: Train, index: int, dir: int) -> int:
	if not is_loop:
		var span := bounds(train.section)
		if index <= span.x:
			return 1
		if index >= span.y:
			return -1
	return dir


## 进出交路的空驶和潮汐加班车的反方向不进入候车人的可乘班次。
func carries(train: Train, index: int, direction: int) -> bool:
	if train.duty != 0 and direction != train.duty:
		return false
	if train.section == Train.FULL:
		return true
	var span := bounds(train.section)
	return index >= span.x and index <= span.y


func control_point(index: int) -> bool:
	if index == 0:
		return true
	if is_loop:
		return false
	if index == stops.size() - 1:
		return true
	var station_id := stops[index].id
	for train in trains:
		if train.section.x == station_id or train.section.y == station_id:
			return true
	return false


func interval(direction: int) -> float:
	return headway * 0.7 if direction == priority else float(headway)


func hold_time(train: Train, index: int, now: float) -> float:
	if headway == 0 or not control_point(index):
		return 0.0
	var direction := departure_direction(train, index, train.dir)
	if not carries(train, index, direction) or skips(train, index):
		return 0.0
	var key := Vector2i(stops[index].id, direction)
	return maxf(0.0, float(departures.get(key, -100.0)) + interval(direction) - now)


func record_slot(train: Train, now: float) -> void:
	train.ready_since = -1.0
	if headway > 0 and control_point(train.stop_index) and carries(train, train.stop_index, train.dir) and not skips(train, train.stop_index):
		departures[Vector2i(stops[train.stop_index].id, train.dir)] = now


func has_station(st: Station) -> bool:
	return stops.has(st)


func index_of(st: Station) -> int:
	return stops.find(st)


## 端点：至少 2 站，且是该线首站或末站（环线没有端点）。
func is_endpoint(st: Station) -> bool:
	if is_loop or stops.size() < 2:
		return false
	return stops[0] == st or stops[stops.size() - 1] == st


## 中间站：不在首尾。
func is_middle(st: Station) -> bool:
	var i := index_of(st)
	return i > 0 and i < stops.size() - 1


func length() -> int:
	return stops.size()


## 本线所有列车上的车厢总数（车厢现在挂在单列车上）。
func carriages() -> int:
	var total := 0
	for train in trains:
		total += train.carriages
	return total


## 仅旧线收尾或正准备调走的车不再接客，不能作为换乘或任务覆盖的依据。
func has_service() -> bool:
	if stops.size() >= 2 and geometry.is_drawable():
		for train in trains:
			if not train.relocating and not train.legacy_active:
				return true
	return false


func total_capacity() -> int:
	var total := 0
	for train in trains:
		total += train.capacity
	return total


func handle_position(at_start: bool) -> Vector2:
	return geometry.handle_position(at_start)
