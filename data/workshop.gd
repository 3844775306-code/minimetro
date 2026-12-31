extends RefCounted
## 工坊只保存玩家的设计。列车、乘客和运行中的计时另存在沙盒续局里。
const Terrain := preload("res://data/shared_terrain.gd")
const SLOTS := 6
const LIMIT := 96
const AREA := Rect2(135, 245, 2130, 757)
const MIN_GAP := 75.0
const RULES := ["free", "loop", "lean", "hubs", "twins"]
const LABELS := [
	["连通全网", "Connect all"], ["环线运营", "Loops only"], ["12 点预算", "Budget 12"],
	["双换乘中心", "Twin hubs"], ["两条环线", "Two loops"],
]
const BRIEFS := [
	["连通所有车站并保持通车 8 秒。", "Serve all stations on one connected network for 8s."],
	["只允许环线运营，闭环后才计送达。", "Close every line for deliveries to count."],
	["线路 2 点、普通车 4 点、快车 6 点、车厢 1 点。超出 12 点不计送达。", "Line 2, train 4, express 6, carriage 1. Trips count up to 12 points."],
	["两座换乘中心各有至少两条运营线路。", "Serve two upgraded hubs with two lines each."],
	["同时运营至少两条环线，并接通全网。", "Run at least two connected loops. Close every line."],
]
const LIMITS := {
	"lines": [1, 20, 1], "trains": [0, 60, 1], "carriages": [0, 60, 1],
	"express": [0, 30, 1], "hubs": [0, 30, 1], "bridges": [0, 60, 1], "tunnels": [0, 60, 1],
	"flow": [0, 180, 5], "goal": [5, 500, 5], "time": [30, 600, 15],
}


static func create(city_id: String, puzzle := false) -> Dictionary:
	var design := {
		"city": CityMaps.get_city(city_id).id, "stops": [], "puzzle": puzzle, "unlimited": not puzzle,
		"lines": 4, "trains": 5, "carriages": 3, "express": 1, "hubs": 2, "bridges": 5,
		"tunnels": 3, "flow": 30, "goal": 35, "time": 135, "rule": "free", "name": "",
	}
	design.stops = generate(design.city, 8, 710)
	return design


static func source(d: Dictionary) -> CityMap:
	return Terrain.read(d.terrain) if d.has("terrain") else CityMaps.get_city(d.city)


static func terrain(city_id: String, snapshot := {}) -> LevelData:
	var level := LevelData.new()
	var city := Terrain.read(snapshot) if not snapshot.is_empty() else CityMaps.get_city(city_id)
	city.configure(level)
	level.station_margin = 100
	level.station_min_distance = MIN_GAP + 2
	return level


static func generate(city_id: String, count: int, map_seed: int, snapshot := {}) -> Array:
	var level := terrain(city_id, snapshot)
	var net := MetroNetwork.new(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	var spawner := StationSpawner.new(level, rng)
	spawner.spawn_rect = AREA.grow(-2.0)
	spawner.spawn_manager_layout(net, clampi(count, 3, 60))
	var stops := []
	for st in net.stations:
		var p := st.pos.round()
		if site_error(net, stops, p).is_empty():
			stops.append([int(p.x), int(p.y), stops.size() if stops.size() < 3 else st.shape])
	# 取整后若靠岸太近，补足被剔除的站点。
	for attempt in 500:
		if stops.size() >= clampi(count, 3, 60):
			break
		var p := Vector2(rng.randi_range(145, 2250), rng.randi_range(250, 990))
		if site_error(net, stops, p).is_empty():
			stops.append([int(p.x), int(p.y), stops.size() % 3])
	return stops


static func site_error(net: MetroNetwork, stops: Array, p: Vector2, moving := -1) -> String:
	if moving < 0 and stops.size() >= LIMIT:
		return Loc.t("已达 96 站上限", "96-station limit")
	if not AREA.has_point(p):
		return Loc.t("请在虚线框内设站", "Place stations inside the dashed border")
	if not net.station_site_clear(p):
		if TerrainSurvey.distance_to(p, net.level.restricted_zones) < Shape.STATION_RADIUS + 4.0:
			return Loc.t("这里是禁建区，请移到边界外", "Protected land. Move outside its boundary.")
		if net.water_distance(p) < maxf(net.level.station_water_clearance, 0.01):
			return Loc.t("离水面太近，请向岸上移动", "Too close to water. Move inland.")
		return Loc.t("山体上不能设站，请移到山脚外", "Move away from the mountain.")
	for i in stops.size():
		if i != moving and p.distance_squared_to(Vector2(stops[i][0], stops[i][1])) < MIN_GAP * MIN_GAP:
			return Loc.t("两站距离太近", "Too close to another station")
	return ""


static func play_error(d: Dictionary) -> String:
	return inspect(d).get("message", "")


## 工坊实时校验与点击试玩共用一次检查。field 对应玩家可以改动的工具或规则。
static func inspect(d: Dictionary, level: LevelData = null) -> Dictionary:
	if not d.puzzle:
		return {}
	var shapes := {}
	for stop in d.stops:
		shapes[stop[2]] = true
	if d.stops.size() < 3 or shapes.size() < 2:
		return {"field": "stops", "message": Loc.t("解谜至少需要 3 站、2 种形状", "Use at least 3 stops and 2 shapes")}
	if d.trains + d.express < 1:
		return {"field": "trains", "message": Loc.t("请至少配备一辆车", "Supply at least one train")}
	if d.flow * d.time <= d.goal * 60:
		return {"field": "flow", "message": Loc.t("客流不足，请加大客流或延长时限", "Increase passenger flow or duration")}
	if d.rule in ["hubs", "twins"] and (d.lines < 2 or d.trains + d.express < 2):
		return {"field": "lines" if d.lines < 2 else "trains", "message": Loc.t("此目标至少需要两条线和两辆车", "This rule needs two lines and two trains")}
	if d.rule == "hubs" and d.hubs < 2:
		return {"field": "hubs", "message": Loc.t("请配备至少两座换乘中心", "Supply two interchange upgrades")}
	var issue := coverage(d, level)
	if not issue.is_empty():
		issue.field = {"water": "bridges", "hill": "tunnels", "both": "bridges", "zone": "stops"}[issue.kind]
	return issue


## 只拦截能确定的缺口。每段连续的桥或隧道最多连接两块陆地。
## 忽略内孔和轨道宽度，相当于给玩家放宽条件，避免把狭窄通道误报为死局。
static func coverage(d: Dictionary, level: LevelData = null) -> Dictionary:
	if not d.puzzle or d.stops.size() < 2:
		return {}
	if level == null:
		level = terrain(d.city, d.get("terrain", {}))
	var tests := [[[], 0, "zone"], [level.rivers, d.bridges, "water"]]
	if not level.mountain_zones.is_empty():
		# 水面覆盖山体的部分只计桥梁。不能把跨水路线误判为必经隧道。
		var hills := []
		for hill in level.mountain_zones:
			hills.append_array(_subtract([hill], level.rivers, true))
		tests.append([hills, d.tunnels, "hill"])
		tests.append([level.rivers + level.mountain_zones, d.bridges + d.tunnels, "both"])
	var size := level.world_size
	var boundary := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
	var ground := _subtract([boundary], level.restricted_zones)
	for test in tests:
		if test[2] != "zone" and (test[0].is_empty() or test[1] >= d.stops.size()):
			continue
		var pieces := _subtract(ground, test[0])
		if pieces.size() < 2:
			continue
		var ids := []
		var groups := PackedInt32Array()
		for stop in d.stops:
			var region := -1
			for j in pieces.size():
				if Geometry2D.is_point_in_polygon(Vector2(stop[0], stop[1]), pieces[j]):
					region = j
					break
			if region < 0:
				break
			if not ids.has(region):
				ids.append(region)
			groups.append(ids.find(region))
		if groups.size() != d.stops.size() or ids.size() < 2:
			continue
		var count := ids.size()
		var need := count if d.rule in ["twins", "loop"] else count - 1
		if need <= test[1]:
			continue
		var message := Loc.t("禁建区隔开了 %d 片站群，请移动站点", "Protected land splits stops into %d groups. Move stops.") % count
		match test[2]:
			"water": message = Loc.t("水域分隔 %d 片站群，至少需 %d 座桥", "%d groups across water. Supply at least %d bridges.") % [count, need]
			"hill": message = Loc.t("山地分隔 %d 片站群，至少需 %d 条隧道", "%d groups across hills. Supply at least %d tunnels.") % [count, need]
			"both": message = Loc.t("山水分隔 %d 片站群，桥隧合计至少需 %d 个", "%d groups. Supply at least %d crossings in total.") % [count, need]
		return {"groups": groups, "kind": test[2], "need": need, "message": message}
	return {}


static func _subtract(parts: Array, walls: Array, drop_perforated := false) -> Array:
	for wall in walls:
		var next := []
		for part in parts:
			var cut := Geometry2D.clip_polygons(part, wall)
			var outside := []
			for poly in cut:
				if not Geometry2D.is_polygon_clockwise(poly):
					outside.append(poly)
			if not drop_perforated or cut.size() == outside.size():
				next.append_array(outside)
		parts = next
	return parts


static func configure(level: LevelData, d: Dictionary) -> void:
	level.manager_mode = true
	level.no_station_spawn = true
	level.sandbox = not d.puzzle
	level.unlimited = level.sandbox and d.unlimited
	level.sandbox_flow = d.flow
	if level.sandbox:
		level.endless = true
		level.sandbox_design = d.duplicate(true)
	level.max_stations = LIMIT
	level.start_lines = d.lines
	level.start_trains = maxi(1, d.trains) if level.unlimited else d.trains
	level.start_interchanges = maxi(1, d.hubs) if level.unlimited else d.hubs
	level.start_express = maxi(1, d.express) if level.unlimited else d.express
	level.start_carriages = maxi(1, d.carriages) if level.unlimited else d.carriages
	level.start_bridges = d.bridges
	level.start_tunnels = d.tunnels
	level.passenger_spawn_start = 60.0 / maxi(1, d.flow)
	level.passenger_spawn_end = level.passenger_spawn_start
	if d.puzzle:
		var spec := d.duplicate(true)
		spec.title = ["自制关卡", "Custom puzzle"] if d.name.is_empty() else [d.name, d.name]
		spec.brief = BRIEFS[RULES.find(d.rule)]
		spec.spacing = level.passenger_spawn_start
		DispatchPuzzles.new("workshop", spec).configure(level)


## 只接受可用的城市、在界内的整数站点和白名单参数。未完成的关卡可以保存草稿。
static func validated(raw: Variant, check_terrain := true) -> Dictionary:
	if not raw is Dictionary or not raw.get("city") is String or not raw.get("name") is String \
			or not raw.get("stops") is Array or raw.stops.size() > LIMIT or not raw.get("rule") in RULES \
			or not raw.get("puzzle") is bool or not raw.get("unlimited") is bool:
		return {}
	if raw.name.length() > 20 or "\n" in raw.name or "\r" in raw.name or raw.city.length() > 128:
		return {}
	if raw.has("terrain"):
		var city := Terrain.read(raw.terrain)
		if city == null or city.id != raw.city:
			return {}
	elif check_terrain and CityMaps.get_city(raw.city).id != raw.city:
		return {}
	var d := {"name": raw.name, "city": raw.city, "unlimited": raw.unlimited and not raw.puzzle,
		"rule": raw.rule, "stops": [], "puzzle": raw.puzzle}
	for k in LIMITS:
		if not _integer(raw.get(k), LIMITS[k][0], LIMITS[k][1]):
			return {}
		d[k] = int(raw[k])
	if raw.has("terrain"):
		d["terrain"] = raw.terrain.duplicate(true)
	var net := MetroNetwork.new(terrain(d.city, d.get("terrain", {}))) if check_terrain else null
	for s in raw.stops:
		if not s is Array or s.size() != 3 or not _integer(s[0], 0, 2400) or not _integer(s[1], 0, 1200) \
				or not _integer(s[2], 0, Shape.Kind.size() - 1):
			return {}
		if check_terrain and not site_error(net, d.stops, Vector2(s[0], s[1])).is_empty():
			return {}
		d.stops.append([int(s[0]), int(s[1]), int(s[2])])
	return d


static func _integer(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and value >= low and value <= high and int(value) == value


static func _path(slot: int, generation: int) -> String:
	return NetworkCheckpoint.slot_prefix + "design_%d_%d.json" % [slot, generation % 2]


static func _read(slot: int, copy: int) -> Dictionary:
	var path := _path(slot, copy)
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 512 * 1024:
		return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or not _integer(data.get("generation"), 1, 2147483647):
		return {}
	var design := validated(data.get("design"))
	return {} if design.is_empty() else {"design": design, "generation": int(data.generation)}


static func load_design(slot: int) -> Dictionary:
	if slot < 1 or slot > SLOTS:
		return {}
	var a := _read(slot, 0)
	var b := _read(slot, 1)
	return a if a.get("generation", 0) > b.get("generation", 0) else b


static func save_design(slot: int, design: Dictionary) -> bool:
	if slot < 1 or slot > SLOTS or validated(design).is_empty():
		return false
	var generation := int(load_design(slot).get("generation", 0)) + 1
	var file := FileAccess.open(_path(slot, generation), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"design": design, "generation": generation}))
	file.close()
	return _read(slot, generation).get("generation") == generation
