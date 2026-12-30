class_name NetworkCheckpoint
extends RefCounted
## 发展模式与独立沙盒本地续局。只编码白名单字段与值类型，禁止反序列化对象。
## 乘客用表索引保持“正在上车的动作”和候车队列对同一人的引用。
const VERSION := 5
const SIM_FIELDS := [
	"elapsed", "score", "delivered", "week_index", "coins", "coins_earned", "shop_purchases",
	"inventory_trains", "inventory_carriages", "inventory_high_speed", "inventory_interchanges",
	"endless_best_coins_per_30s", "_delivery_times", "_coin_events", "_station_spawn_timer",
	"_passenger_spawn_timer", "_week_end_hour", "_train_id", "_auto_lines", "_accum",
]
const TRAIN_FIELDS := [
	"id", "line_id", "high_speed", "dist", "speed", "dir", "state", "dwell_left", "action_timer",
	"action_interval", "stop_index", "target_index", "target_dist", "carriages", "legacy_active",
	"legacy_finishing", "legacy_lap_remaining", "legacy_range_start", "legacy_range_end",
	"relocating", "relocate_line_id", "relocate_pos", "relocate_docked",
]
const STATION_FIELDS := [
	"pos", "shape", "capacity", "overload_timer", "boarding", "opened_at",
	"last_visit", "last_full", "peak_waiting",
]
const GEOMETRY_FIELDS := ["points", "cumulative", "stop_offsets", "total_length",
	"curve_entries", "is_loop_geometry"]
const PASSENGER_FIELDS := ["target_shape", "spawn_time", "origin_pos", "queued_at", "transfers"]
const CITY_FIELDS := ["name_zh", "name_en", "rivers", "start_lines", "start_trains", "start_bridges"]
const TERRAIN_FIELDS := ["mountains", "restricted_zones", "restrictions", "start_tunnels"]
const MAGIC := 0x4D545231
const MAX_BYTES := 32 * 1024 * 1024
static var slot_prefix := "user://metro_"


static func _copy(source: Object, fields: Array) -> Dictionary:
	var out := {}
	for key in fields:
		out[key] = source.get(key)
	return out


static func _apply(target: Object, data: Dictionary, fields: Array) -> void:
	for key in fields:
		var value: Variant = data[key]
		if target.get(key) is Array:
			target.get(key).assign(value)
		else:
			target.set(key, value)


static func _people(group: Array, ids: Dictionary, table: Array) -> PackedInt32Array:
	var result := PackedInt32Array()
	for person in group:
		if not ids.has(person):
			ids[person] = table.size()
			table.append(_copy(person, PASSENGER_FIELDS + ["destination_id"]))
		result.append(ids[person])
	return result


static func _stops(list: Array[Station]) -> PackedInt32Array:
	var result := PackedInt32Array()
	for st in list:
		result.append(st.id)
	return result


static func capture(sim: Simulation, config: RunConfig, city: CityMap, seed_value: int,
		speed: float) -> Dictionary:
	if sim.is_over and (sim.story == null or sim.story.status != "won"):
		return {}
	if config.is_campaign() != (sim.story != null):
		return {}
	if config.is_sandbox():
		if not sim.level.sandbox:
			return {}
	elif not sim.is_development() or not config.is_development() or (config.is_special() and not config.is_campaign()):
		return {}
	# 编辑或调车刚刚令旧估算失效时，续局和原局都在下一步重算。
	var current := sim.routing.version == sim.network.version \
		and sim.routing.repair_line == sim.city.events.repair_line() and sim._forecast_at > sim.elapsed
	var ids := {}
	var people := []
	var stations := []
	var lines := []
	for st in sim.network.stations:
		var saved := _copy(st, STATION_FIELDS + Station.CITY_FIELDS)
		saved["queue"] = _people(st.waiting, ids, people)
		stations.append(saved)
	for line in sim.network.lines:
		if line.stops.size() < 2:
			return {}
		var trains := []
		for train in line.trains:
			var vehicle := _copy(train, TRAIN_FIELDS + ["peak_extra", "section", "duty", "ready_since"])
			vehicle["forecast_riders"] = train.forecast_riders if current else train.riders.size()
			vehicle["riders"] = _people(train.riders, ids, people)
			var actions := []
			for action in train.stop_actions:
				var pid := _people([action["passenger"]], ids, people)[0]
				actions.append([action["kind"], pid])
			vehicle["actions"] = actions
			if train.legacy_geometry != null:
				vehicle["legacy"] = _copy(train.legacy_geometry, GEOMETRY_FIELDS)
				vehicle["legacy"]["lanes"] = train.legacy_geometry.lanes
				vehicle["legacy"]["spans"] = train.legacy_geometry.shared_spans
				vehicle["stops"] = _stops(train.legacy_stops)
			trains.append(vehicle)
		lines.append({"id": line.id, "color": line.color, "stops": _stops(line.stops),
			"detours": line.detours, "flips": line.bend_flips, "loop": line.is_loop, "seam": line.loop_seam_station_id,
			"service": line.service, "skip_ids": line.skip_ids, "peak_enabled": line.peak_enabled,
			"headway": line.headway, "departures": line.departures, "tide": line.tide, "tide_window": line.tide_window,
			"traffic": line._traffic, "capital": line.capital, "trains": trains})
	var data := {
		"version": VERSION, "mode": config.key(), "city": city.id, "seed": seed_value,
		"speed": speed, "rng_state": sim.rng.state, "saved_at": Time.get_unix_time_from_system(),
		"simulation": _copy(sim, SIM_FIELDS), "ops": sim.ops.to_dict(),
		"milestones": sim.milestones.counters, "od": sim.od, "journal": sim.journal.entries,
		"layout": city.layout_version,
		"events": _copy(sim.city.events, sim.city.events.FIELDS),
		"forecast_at": sim._forecast_at if current else 0.0,
		"reserve": sim.network.reserve, "strategy": sim.network.strategy,
		"limits": [sim.level.start_lines, sim.level.start_bridges, sim.level.start_tunnels],
		"next_line": sim.network.next_line_id, "stations": stations, "people": people, "lines": lines,
		"follow_stations": sim.current_camera_zoom <= 0.0,
		"camera": sim.current_camera_zoom if sim.current_camera_zoom > 0.0 else sim.camera_zoom_target(),
		"palette": sim.level.line_colors,
	}
	data["urban"] = sim.level.urban
	if sim.story != null:
		data["story"] = _copy(sim.story, sim.story.FIELDS)
		data.story["aboard"] = _people(sim.story.aboard, ids, people)
	if config.is_sandbox():
		data["design"] = sim.level.sandbox_design
	if city.is_custom:
		data["custom"] = _copy(city, CITY_FIELDS + TERRAIN_FIELDS)
	return data.duplicate(true)


static func saved_city(data: Dictionary) -> CityMap:
	if not data.has("custom"):
		if data.get("layout", 1) == 1:
			return CityMaps.legacy_city(data["city"])
		return CityMaps.get_city(data["city"])
	var city := CityMap.new()
	city.id = data["city"]
	city.is_custom = true
	_apply(city, data["custom"], CITY_FIELDS)
	if data.version >= 2:
		_apply(city, data["custom"], TERRAIN_FIELDS)
	return city


static func _valid_indices(list: Variant, count: int) -> bool:
	if not list is PackedInt32Array:
		return false
	for index in list:
		if index < 0 or index >= count:
			return false
	return true


## 每名乘客必须在一个队列或一辆车上。上下客动作只持有引用，不会重复计人。
static func _mark_people(group: PackedInt32Array, owners: PackedByteArray) -> bool:
	for index in group:
		if owners[index] != 0:
			return false
		owners[index] = 1
	return true


static func _matches(row: Variant, fields: Array, defaults: Variant) -> bool:
	if not row is Dictionary or not row.has_all(fields):
		return false
	for key in fields:
		var value: Variant = row[key]
		if typeof(value) != typeof(defaults.get(key)):
			return false
		if value is float and not is_finite(value):
			return false
		if value is Vector2 and not value.is_finite():
			return false
	return true


static func _valid_ops(row: Variant, defaults: Operations) -> bool:
	if not _matches(row, Operations.FIELDS, defaults) or row.history.size() > Operations.HISTORY:
		return false
	var model := defaults.week
	var sample := defaults.line_report(0)
	for period in [row.week] + row.history:
		if not _matches(period, model.keys(), model) or period.contract not in [0, 1, 2]:
			return false
		for item in period.lines.values():
			if not _matches(item, sample.keys(), sample):
				return false
	for item in row.lifetime_lines.values():
		if not _matches(item, sample.keys(), sample):
			return false
	return true


static func _valid_train(train: Variant, line: Dictionary, stations: Array, p: int, base: Train) -> bool:
	if not _matches(train, TRAIN_FIELDS, base) or not _valid_indices(train.get("riders"), p):
		return false
	if train.line_id != line.id or train.dir not in [-1, 1] or train.state not in [Train.State.MOVING, Train.State.DWELL]:
		return false
	if train.carriages < 0 or train.riders.size() > Train.BASE_CAPACITY + Train.CARRIAGE_CAPACITY * train.carriages:
		return false
	var count: int = line.stops.size()
	if train.legacy_active != train.has("legacy"):
		return false
	if train.legacy_active:
		if train.relocating or not _valid_indices(train.get("stops"), stations.size()) or train.stops.size() < 2:
			return false
		count = train.stops.size()
		var path: Variant = train.legacy
		if not _matches(path, GEOMETRY_FIELDS, LineGeometry.new()) or path.stop_offsets.size() != count:
			return false
		if path.points.size() < 2 or path.cumulative.size() != path.points.size() or path.total_length <= 0.0:
			return false
		var lanes: Variant = path.get("lanes", PackedFloat32Array())
		if not lanes is PackedFloat32Array or lanes.size() > count:
			return false
		var spans: Variant = path.get("spans", PackedVector3Array())
		if not spans is PackedVector3Array:
			return false
		for span in spans:
			if not span.is_finite() or span.x < -0.01 or span.x >= span.y or span.y > path.total_length + 0.1 or absf(span.z) > 30:
				return false
		for offset in lanes:
			if not is_finite(offset):
				return false
		for i in path.points.size():
			if not path.points[i].is_finite() or not is_finite(path.cumulative[i]):
				return false
			if i > 0 and path.cumulative[i] < path.cumulative[i - 1]:
				return false
		for offset in path.stop_offsets:
			if not is_finite(offset):
				return false
		for entry in path.curve_entries:
			if not entry is Vector2 or not entry.is_finite():
				return false
	if train.stop_index < 0 or train.stop_index >= count or train.target_index < 0 or train.target_index >= count:
		return false
	if not train.get("actions") is Array:
		return false
	if not train.actions.is_empty() and (train.legacy_active or train.relocating or train.state != Train.State.DWELL):
		return false
	for entry in train.actions:
		if not entry is Array or entry.size() != 2 or entry[0] not in ["board", "transfer", "deliver"]:
			return false
		if not entry[1] is int or entry[1] < 0 or entry[1] >= p:
			return false
		var group: PackedInt32Array = train.riders
		if entry[0] == "board":
			group = stations[line.stops[train.stop_index]].queue
		if not group.has(entry[1]):
			return false
	return true


## 读盘时先检查结构和相互引用，确认可恢复后才向当前世界添加对象。
## 折点必须从属于一对相邻车站。禁止存档将旧区间、非法坐标或任意曲线写入轨道。
static func _valid_detours(line: Dictionary, stations: Array, world_size: Vector2) -> bool:
	if not line.get("detours") is Dictionary:
		return false
	if line.detours.is_empty():
		return true
	var count: int = line.stops.size()
	var matched := 0
	for i in range(count if line.loop else count - 1):
		var a: int = line.stops[i]
		var b: int = line.stops[(i + 1) % count]
		var key := LineGeometry.segment_key(a, b)
		if not line.detours.has(key):
			continue
		var bends: Variant = line.detours[key]
		if not bends is PackedVector2Array or bends.is_empty():
			return false
		var path := PackedVector2Array([stations[a].pos])
		for point: Vector2 in bends:
			if not point.is_finite() or not Rect2(Vector2.ZERO, world_size).has_point(point):
				return false
			path.append(point)
		path.append(stations[b].pos)
		if not LineGeometry.is_octilinear(path):
			return false
		matched += 1
	return matched == line.detours.size()


static func _valid_events(data: Dictionary, sample: Simulation, stations: int) -> bool:
	var model := sample.city.events
	if not _matches(data.get("events"), model.FIELDS, model):
		return false
	var row: Dictionary = data.events
	for id in [row.station_id, row.business_id]:
		if id < -1 or id >= stations:
			return false
	if data.mode == "campaign":
		if row.active not in ["", "control", "closure", "repair"]:
			return false
		if row.active == "closure" and row.station_id < 0:
			return false
		if row.active in ["repair", "control"] and (row.line_id < 0 or row.line_id >= data.next_line):
			return false
	elif row.active not in ["", "repair", "match", "opening", "holiday"]:
		return false
	if row.active in ["opening", "match"] and row.station_id < 0:
		return false
	if row.active == "repair" and (row.line_id < 0 or row.line_id >= data.next_line):
		return false
	return row.ends_at >= 0.0 and row.slot >= -1


static func _valid_traffic(line: Dictionary) -> bool:
	if not line.get("traffic") is Dictionary:
		return false
	var count: int = line.stops.size() if line.loop else line.stops.size() - 1
	for key in line.traffic:
		if not key is int or key < 0 or key >= count or not line.traffic[key] is Array:
			return false
		for item in line.traffic[key]:
			if not item is Vector3 or not item.is_finite() or item.x < 0 or item.y < 0 \
					or item.z < item.y or item.z > 10000:
				return false
	return true


static func _valid_dispatch(line: Dictionary, elapsed: float) -> bool:
	var gap: Variant = line.get("headway", 0)
	var tide: Variant = line.get("tide", 0)
	var times: Variant = line.get("departures", {})
	if not gap is int or gap < 0 or gap > MetroLine.MAX_HEADWAY or not times is Dictionary:
		return false
	if not tide is int or tide not in [-1, 0, 1] or (tide != 0 and (not line.peak_enabled or line.loop)):
		return false
	if not line.get("tide_window", -1) is int or line.get("tide_window", -1) < -1:
		return false
	for key in times:
		if not key is Vector2i or key.y not in [-1, 1] or not line.stops.has(key.x):
			return false
		var t: Variant = times[key]
		if not t is float or not is_finite(t) or t < 0.0 or t > elapsed + 0.001:
			return false
	return true


static func _valid_duty(train: Dictionary, line: Dictionary, elapsed: float) -> bool:
	var section: Variant = train.get("section", Train.FULL)
	var duty: Variant = train.get("duty", 0)
	var ready: Variant = train.get("ready_since", -1.0)
	if not section is Vector2i or not duty is int or duty not in [-1, 0, 1]:
		return false
	if not ready is float or not is_finite(ready) or (ready != -1.0 and (ready < 0 or ready > elapsed + 0.001)):
		return false
	if duty != 0 and (not train.peak_extra or line.loop):
		return false
	if section != Train.FULL:
		var first: int = line.stops.find(section.x)
		var last: int = line.stops.find(section.y)
		if train.peak_extra or line.loop or first < 0 or first >= last or (first == 0 and last == line.stops.size() - 1):
			return false
	return true


static func valid(data: Dictionary) -> bool:
	if data.get("version") not in [1, 2, 3, 4, VERSION] or not data.get("mode") is String or (data.mode != "sandbox" and not RunConfig.from_key(data.mode).is_development()):
		return false
	if data.version >= 2 and data.get("layout") not in [1, 2]:
		return false
	if not data.get("city") is String or not data.get("speed") is float or data.speed not in [1.0, 2.0, 3.0]:
		return false
	if not preload("res://sim/milestones.gd").valid(data.get("milestones", {})):
		return false
	if data.version >= 4 and not data.get("follow_stations", false) is bool:
		return false
	if not data.get("camera") is float or not is_finite(data.camera) or data.camera <= 0.0:
		return false
	if not data.get("saved_at") is float or not is_finite(data.saved_at) or not data.get("generation", 0) is int:
		return false
	for key in ["seed", "rng_state", "next_line"]:
		if not data.get(key) is int:
			return false
	var level := LevelData.new()
	var sample := Simulation.new(MetroNetwork.new(level), level, RandomNumberGenerator.new())
	if not _matches(data.get("simulation"), SIM_FIELDS, sample) or not _valid_ops(data.get("ops"), sample.ops):
		return false
	for key in ["coins", "coins_earned", "inventory_trains", "inventory_carriages",
			"inventory_high_speed", "inventory_interchanges", "delivered", "elapsed"]:
		if data.simulation[key] < 0:
			return false
	if data.version >= 4:
		var forecast: Variant = data.get("forecast_at", 0.0)
		if not forecast is float or not is_finite(forecast) or forecast < 0.0 \
				or forecast > data.simulation.elapsed + Routing.FORECAST_INTERVAL:
			return false
	for value in data.simulation.shop_purchases.values():
		if not value is int or value < 0:
			return false
	for t in data.simulation._delivery_times:
		if not t is float or not is_finite(t):
			return false
	for event in data.simulation._coin_events:
		if not event is Vector2 or not event.is_finite():
			return false
	for key in ["stations", "people", "lines", "limits", "palette"]:
		if not data.get(key) is Array:
			return false
	if data.version >= 5 and not data.has("urban"):
		return false
	if not data.get("urban", false) is bool or (data.mode == "campaign") != data.has("story"):
		return false
	var sandbox: bool = data.mode == "sandbox"
	var infinite := false
	if sandbox:
		var design := preload("res://data/workshop.gd").validated(data.get("design"), false)
		if design.is_empty() or design.puzzle or design.city != data.city or data.version < 4:
			return false
		level.max_stations = preload("res://data/workshop.gd").LIMIT
		infinite = design.unlimited
	var n: int = data.stations.size()
	var od: Variant = data.get("od", {})
	if not od is Dictionary or od.size() > n * n:
		return false
	for pair in od:
		if not pair is Vector2i or pair.x < 0 or pair.y < 0 or pair.x >= n or pair.y >= n or pair.x == pair.y:
			return false
		if not od[pair] is int or od[pair] <= 0:
			return false
	var p: int = data.people.size()
	if not preload("res://model/construction_log.gd").valid(data.get("journal", []), n, data.simulation.elapsed):
		return false
	if (n < 1 and not sandbox) or n > level.max_stations or data.limits.size() != (3 if data.version >= 2 else 2) or data.palette.is_empty():
		return false
	for limit in data.limits:
		if not limit is int or limit < 0:
			return false
	var reserve: Variant = data.get("reserve", Vector2i.ZERO)
	if not reserve is Vector2i or reserve.x < 0 or reserve.y < 0 or reserve.x > data.limits[1] \
			or reserve.y > (data.limits[2] if data.version >= 2 else 0):
		return false
	if not data.get("strategy", -1) is int or data.get("strategy", -1) not in [-1, 0, 1, 2]:
		return false
	if not infinite and data.lines.size() > data.limits[0]:
		return false
	for color in data.palette:
		if not color is Color:
			return false
	if data.has("custom"):
		if not _matches(data.custom, CITY_FIELDS, CityMap.new()):
			return false
		var polygons: Array = data.custom.rivers.duplicate()
		if data.version >= 2:
			if not _matches(data.custom, TERRAIN_FIELDS, CityMap.new()) or data.custom.start_tunnels < 0:
				return false
			if data.custom.restrictions.size() != data.custom.restricted_zones.size():
				return false
			for row in data.custom.restrictions:
				if not row is Array or row.size() != 2 or not row[0] is String or not row[1] is String:
					return false
			polygons.append_array(data.custom.mountains)
			polygons.append_array(data.custom.restricted_zones)
		for water in polygons:
			if not water is PackedVector2Array or water.size() < 3:
				return false
			for point in water:
				if not point.is_finite():
					return false
	elif CityMaps.get_city(data.city).id != data.city:
		return false
	if data.version >= 4 and not _valid_events(data, sample, n):
		return false
	var person_template := Passenger.new()
	for person in data.people:
		if not _matches(person, PASSENGER_FIELDS, person_template) or not Shape.Kind.values().has(person.target_shape):
			return false
		if data.version >= 4:
			if not person.get("destination_id") is int or person.destination_id < -1 or person.destination_id >= n:
				return false
	var station_template := Station.new()
	var owners := PackedByteArray()
	owners.resize(p)
	for st in data.stations:
		if not _matches(st, STATION_FIELDS, station_template) or not _valid_indices(st.get("queue"), p):
			return false
		if data.version >= 4:
			if not _matches(st, Station.CITY_FIELDS, station_template):
				return false
			if st.platforms not in [1, 2, 3] or st.expansions not in [0, 1, 2] or st.transfer_level not in [0, 1, 2]:
				return false
			if st.development < 0 or st.development > 100 or st.district < -1 or st.district > 3 or st.activity < 0:
				return false
		if not Shape.Kind.values().has(st.shape) or st.capacity <= 0 or not _mark_people(st.queue, owners):
			return false
	if data.version >= 4:
		for person in data.people:
			if person.destination_id >= 0 and data.stations[person.destination_id].shape != person.target_shape:
				return false
	var line_ids := {}
	var train_ids := {}
	var claims := {}
	var train_template := Train.new()
	for line in data.lines:
		if not line is Dictionary or not line.get("trains") is Array or not line.get("flips") is Dictionary:
			return false
		if not line.get("id") is int or line.id < 0 or line.id >= data.next_line or line_ids.has(line.id):
			return false
		if not line.get("color") is Color or not line.get("loop") is bool or not line.get("seam") is int:
			return false
		if not _valid_indices(line.get("stops"), n) or line.stops.size() < (3 if line.loop else 2):
			return false
		if data.version >= 3 and not _valid_detours(line, data.stations, level.world_size):
			return false
		if data.version >= 4 and (not line.get("capital") is int or line.capital < 0 or not _valid_traffic(line)):
			return false
		line_ids[line.id] = true
		var seen := {}
		for index in line.stops:
			if seen.has(index):
				return false
			seen[index] = true
		if data.version >= 4:
			if line.get("service") not in MetroLine.SERVICES or not line.get("peak_enabled") is bool:
				return false
			if not _valid_dispatch(line, data.simulation.elapsed):
				return false
			if not _valid_indices(line.get("skip_ids"), n) or line.skip_ids.size() > line.stops.size():
				return false
			var skipped := {}
			for index in line.skip_ids:
				if not seen.has(index) or skipped.has(index):
					return false
				skipped[index] = true
		var has_extra := false
		for train in line.trains:
			if not _valid_train(train, line, data.stations, p, train_template) or train_ids.has(train.id):
				return false
			if data.version >= 4:
				if not train.get("peak_extra") is bool or not _valid_duty(train, line, data.simulation.elapsed):
					return false
				var occupancy: Variant = train.get("forecast_riders", 0)
				if not occupancy is int or occupancy < 0 or occupancy > Train.BASE_CAPACITY + train.carriages * Train.CARRIAGE_CAPACITY:
					return false
				if train.peak_extra:
					if has_extra or train.high_speed or (train.relocating and train.relocate_line_id != -1):
						return false
					has_extra = true
			if not _mark_people(train.riders, owners):
				return false
			for action in train.actions:
				if claims.has(action[1]):
					return false
				claims[action[1]] = true
			train_ids[train.id] = true
	if data.mode == "campaign":
		if not data.story is Dictionary or not _valid_indices(data.story.get("aboard"), p) \
				or not _mark_people(data.story.aboard, owners) or not Simulation.Campaign.valid(data):
			return false
	return not owners.has(0)


static func restore(sim: Simulation, data: Dictionary) -> bool:
	var net := sim.network
	if not net.stations.is_empty() or not net.lines.is_empty() or not valid(data):
		return false
	if (data.mode == "campaign") != (sim.story != null):
		return false
	sim.level.urban = data.get("urban", false)
	if data.mode == "sandbox":
		if not sim.level.sandbox:
			return false
		preload("res://data/workshop.gd").configure(sim.level, preload("res://data/workshop.gd").validated(data.design, false))
	elif not sim.is_development():
		return false
	var people: Array[Passenger] = []
	for person in data["people"]:
		var passenger := Passenger.new()
		_apply(passenger, person, PASSENGER_FIELDS)
		if data.version >= 4:
			passenger.destination_id = person.destination_id
		people.append(passenger)
	if sim.story != null:
		_apply(sim.story, data.story, sim.story.FIELDS)
		for index in data.story.aboard:
			sim.story.aboard.append(people[index])
	for row in data["stations"]:
		var st := net.add_station(row["pos"], row["shape"])
		_apply(st, row, STATION_FIELDS)
		if data.version >= 4:
			_apply(st, row, Station.CITY_FIELDS)
		for index in row["queue"]:
			st.waiting.append(people[index])
	for row in data["lines"]:
		var line := MetroLine.new(row["id"], row["color"])
		for index in row["stops"]:
			line.stops.append(net.stations[index])
		line.bend_flips = row["flips"].duplicate()
		if data.version >= 3:
			line.detours = row["detours"].duplicate()
		line.is_loop = row["loop"]
		line.loop_seam_station_id = row["seam"]
		line.rebuild()
		if data.version >= 4:
			line.service = row.service
			line.skip_ids = row.skip_ids.duplicate()
			line.peak_enabled = row.peak_enabled
			line.headway = row.get("headway", 0)
			line.tide = row.get("tide", 0)
			line.tide_window = row.get("tide_window", -1)
			line.departures = row.get("departures", {}).duplicate()
			line.capital = row.capital
			line._traffic = row.traffic.duplicate(true)
		net.lines.append(line)
		for vehicle in row["trains"]:
			var train := Train.new()
			_apply(train, vehicle, TRAIN_FIELDS)
			if data.version >= 4:
				train.peak_extra = vehicle.peak_extra
				train.section = vehicle.get("section", Train.FULL)
				train.duty = vehicle.get("duty", 0)
				train.ready_since = vehicle.get("ready_since", -1.0)
				train.forecast_riders = vehicle.get("forecast_riders", vehicle.riders.size())
			train.line_version = line.version
			train.refresh_capacity()
			for index in vehicle["riders"]:
				train.riders.append(people[index])
			for act in vehicle["actions"]:
				train.stop_actions.append({"kind": act[0], "passenger": people[act[1]]})
			if vehicle.has("legacy"):
				train.legacy_geometry = LineGeometry.new()
				_apply(train.legacy_geometry, vehicle["legacy"], GEOMETRY_FIELDS)
				train.legacy_geometry.layout_tracks(vehicle.legacy.get("lanes", PackedFloat32Array()),
					vehicle.legacy.get("spans", PackedVector3Array()))
				for index in vehicle["stops"]:
					train.legacy_stops.append(net.stations[index])
			line.trains.append(train)
	net.next_line_id = data["next_line"]
	sim.level.start_lines = data["limits"][0]
	sim.level.start_bridges = data["limits"][1]
	if data.version >= 2:
		sim.level.start_tunnels = data["limits"][2]
	if data.version < 3:
		# 初版按河道对象计桥，第二版可能漏掉原路折返时的第二次穿越。
		# 迁移时只补足已建成的工程，不让旧存档出现负库存。
		var used := net.used_works()
		sim.level.start_bridges = maxi(sim.level.start_bridges, used.x)
		sim.level.start_tunnels = maxi(sim.level.start_tunnels, used.y)
	net.strategy = data.get("strategy", -1)
	if not sim.level.unlimited and data.has("reserve"):
		net.reserve = (data.reserve as Vector2i).min(net.available_works()).max(Vector2i.ZERO)
	_apply(sim, data["simulation"].duplicate(true), SIM_FIELDS)
	if data.version >= 4:
		_apply(sim.city.events, data.events, sim.city.events.FIELDS)
	sim.city.events.sync(net, sim.elapsed)
	sim.rng.state = data["rng_state"]
	# 无渲染的模拟按站数自动扩展视野，不能把当时的倍率作为恒定镜头。
	sim.current_camera_zoom = -1.0 if data.version >= 4 and data.get("follow_stations", false) else data["camera"]
	sim.ops.restore(data["ops"].duplicate(true))
	sim.od = data.get("od", {}).duplicate()
	if sim.is_development():
		for line in net.lines:
			Simulation.Schedule.sync_priority(line, sim.peak_direction())
	sim.milestones.counters = data.get("milestones", {}).duplicate()
	sim.journal.restore(data.get("journal", []))
	net.set_accessible(net.level.accessible_colors, data["palette"])
	sim._forecast_at = data.get("forecast_at", 0.0) if data.version >= 4 else 0.0
	sim.routing.rebuild(net, true, sim.city.events, sim._forecast_at > sim.elapsed)
	if sim.story != null:
		sim.story.refresh(sim)
		sim.is_over = sim.story.status == "won"
	return true


## 自动与手动分槽；每槽交替写两个副本，断电/写入失败仍可读上一代。
static func _read(path: String, protect_newer := false) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 12 or file.get_length() > MAX_BYTES + 12:
		return {}
	if file.get_32() != MAGIC:
		return {}
	var length := file.get_32()
	var checksum := file.get_32()
	if length != file.get_length() - 12:
		return {}
	var payload := file.get_buffer(length)
	file.close()
	if hash(payload) != checksum:
		return {}
	var result: Variant = bytes_to_var(payload)
	if protect_newer and result is Dictionary and result.get("version") is int and result.version > VERSION:
		return {"newer": true}
	if not result is Dictionary or not valid(result):
		return {}
	return result


static func slot_exists(slot: String) -> bool:
	for suffix in ["_a.bin", "_b.bin"]:
		if FileAccess.file_exists(slot_prefix + slot + suffix):
			return true
	return false


static func _belongs(slot: String, data: Dictionary) -> bool:
	if data.is_empty():
		return true
	if slot in ["manual", "auto"]:
		return data.mode not in ["campaign","sandbox"]
	if slot == "sandbox":
		return data.mode == "sandbox"
	if not slot.begins_with("campaign_"):
		return true
	if data.mode != "campaign":
		return false
	if slot == Simulation.Campaign.Book.slot(data.city):
		return true
	return slot == Simulation.Campaign.Book.slot(data.city, data.story.phase) \
		and data.story.status == "" and is_equal_approx(data.story.began, data.simulation.elapsed)


static func load_slot(slot: String) -> Dictionary:
	var a := _read(slot_prefix + "%s_a.bin" % slot)
	var b := _read(slot_prefix + "%s_b.bin" % slot)
	if not _belongs(slot, a):
		a = {}
	if not _belongs(slot, b):
		b = {}
	return a if int(a.get("generation", 0)) > int(b.get("generation", 0)) else b


static func write_slot(slot: String, data: Dictionary) -> bool:
	if not valid(data) or not _belongs(slot, data):
		return false
	var a := _read(slot_prefix + "%s_a.bin" % slot, true)
	var b := _read(slot_prefix + "%s_b.bin" % slot, true)
	if a.has("newer") or b.has("newer") or not _belongs(slot, a) or not _belongs(slot, b):
		return false
	var generation := maxi(a.get("generation", 0), b.get("generation", 0)) + 1
	var path := slot_prefix + "%s_%s.bin" % [slot, "a" if generation % 2 == 1 else "b"]
	data["generation"] = generation
	var payload := var_to_bytes(data)
	if payload.size() > MAX_BYTES:
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_32(MAGIC)
	file.store_32(payload.size())
	file.store_32(hash(payload))
	file.store_buffer(payload)
	file.close()
	return _read(path).get("generation", -1) == generation
