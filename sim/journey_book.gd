extends RefCounted
## 在暂停快照上展开乘客路径与起讫统计，不改动实际班次、候车队列或预测时钟。
var sim: Simulation
var routes := Routing.new()
var _predictions := {}
var _origins := {}
var unresolved := 0


func _init(world: Simulation) -> void:
	sim = world
	routes.rebuild(sim.network, true, sim.city.events, true, true)
	for st in sim.network.stations:
		_origins[st.pos] = st.id


func origin_id(p: Passenger) -> int:
	return _origins.get(p.origin_pos, -1)


func locate(passenger: Passenger) -> Dictionary:
	if passenger == null:
		return {}
	for st in sim.network.stations:
		if st.waiting.has(passenger):
			return {"station": st, "group": st.waiting, "passenger": passenger, "train": null, "line": null}
	for line in sim.network.lines:
		for train in line.trains:
			if train.riders.has(passenger):
				return {"train": train, "line": line, "passenger": passenger, "group": train.riders, "station": null}
	return {}


func first(prefer: Station = null) -> Dictionary:
	if prefer != null and not prefer.waiting.is_empty():
		return locate(prefer.waiting[0])
	for st in sim.network.stations:
		if not st.waiting.is_empty():
			return locate(st.waiting[0])
	for line in sim.network.lines:
		for train in line.trains:
			if not train.riders.is_empty():
				return locate(train.riders[0])
	return {}


func inspect(where: Dictionary) -> Dictionary:
	if where.is_empty():
		return {}
	var p: Passenger = where.passenger
	var train: Train = where.train
	if train == null:
		return routes.itinerary(where.station.id, p.route_key())
	if train.legacy_active or train.relocating:
		return {}
	var line: MetroLine = where.line
	var moving := train.state == Train.State.MOVING
	var idx := train.target_index if moving else train.stop_index
	var st := line.stops[idx]
	var dir := line.departure_direction(train, idx, train.dir)
	var k := sim._next_station_index(line, idx, dir, train)
	var following := line.stops[k].id if k >= 0 and line.carries(train, idx, dir) else -1
	var trip := routes.itinerary(st.id, p.route_key(), line.id, following, line.limited(train),
		train.section, line.skips(train, idx))
	if trip.is_empty():
		return {}
	var remaining := maxf(train.dwell_left, 0.0)
	if moving:
		remaining = maxf(0, sim._target_gap(train)) / maxf(1, sim._track_speed(train, line.geometry))
		if train.speed < 1 and remaining > 0:
			remaining += train.speed_limit() / (2.0 * Train.ACCEL)
	if not p.arrived_at(st):
		remaining = maxf(remaining, line.hold_time(train, idx, sim.elapsed))
	trip.eta += remaining
	if not moving:
		trip["here"] = st.id
	# 正在站内上下客时展示实际停靠站和下一站，避免把本站误写成下一站。
	trip["next"] = st.id if moving or following < 0 else following
	trip["remaining"] = remaining
	return trip


## 普通同形目的地以当前可用路径的落点估计，定向乘客即使暂不通车也有明确去处。
func _destination(st: Station, p: Passenger) -> int:
	if p.destination_id >= 0:
		return p.destination_id
	var key := Vector2i(st.id, p.route_key())
	if not _predictions.has(key):
		var trip := routes.itinerary(st.id, p.route_key())
		_predictions[key] = trip.get("destination", -1)
	return _predictions[key]


func area(st: Station) -> String:
	var named := sim.city.area_name(st)
	if sim.level.city_id in ["wuhan", "beijing", "guangzhou", "hongkong"]:
		return named
	if sim.level.city_id == "london":
		return named if not named.is_empty() else Loc.t("老城外", "Outer city")
	var grid := (st.pos * 3 / sim.level.world_size).floor().clamp(Vector2.ZERO, Vector2(2,2))
	var index := int(grid.y) * 3 + int(grid.x)
	return [Loc.t("西北", "NW"), Loc.t("北部", "North"), Loc.t("东北", "NE"),
		Loc.t("西部", "West"), Loc.t("中部", "Central"), Loc.t("东部", "East"),
		Loc.t("西南", "SW"), Loc.t("南部", "South"), Loc.t("东南", "SE")][index]


## 按当前站群的几何中心画箭头。区域内、站间方向分别计数，反向出行不会相互抵消。
func flows(waiting: bool, regional: bool) -> Array:
	unresolved = 0
	var rows := {}
	var counts := {}
	var centers := {}
	var keys := {}
	for st in sim.network.stations:
		var name := area(st) if regional else Loc.t("%d 站", "S%d") % (st.id + 1)
		keys[st.id] = name
		counts[name] = int(counts.get(name, 0)) + 1
		centers[name] = Vector2(centers.get(name, Vector2.ZERO)) + st.pos
	for key in centers:
		centers[key] /= float(counts[key])
	var pairs := sim.od
	if waiting:
		pairs = {}
		for st in sim.network.stations:
			for p in st.waiting:
				var end := _destination(st, p)
				if end < 0:
					unresolved += 1
					continue
				var source := origin_id(p)
				var key := Vector2i(source if source >= 0 else st.id, end)
				pairs[key] = int(pairs.get(key, 0)) + 1
	for pair: Vector2i in pairs:
		if not keys.has(pair.x) or not keys.has(pair.y):
			continue
		var a: String = keys[pair.x]
		var b: String = keys[pair.y]
		var key := a + ">" + b
		if not rows.has(key):
			rows[key] = {"from": a, "to": b, "a": centers[a], "b": centers[b], "count": 0, "name": key}
		rows[key].count += pairs[pair]
	var result := rows.values()
	result.sort_custom(func(a, b): return a.count > b.count if a.count != b.count else a.name < b.name)
	return result
