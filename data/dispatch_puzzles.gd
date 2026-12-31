class_name DispatchPuzzles
extends RefCounted
## 调度室关卡。固定路网、发客序列和预算，不进入普通或每日榜。
## 目标要求全部车站接入同一有车网络，且连续维持 8 秒。允许暂停规划。

const IDS := ["crossing", "orbit", "handover", "lean", "rush", "junction",
	"ridge", "reserve", "relay", "tide", "strait", "twins"]
const HOLD := 8.0
# awards 为二、三星的最晚达标秒。waves 每行依次为发客秒数、起点与终点下标、人数。
const SPECS := {
	"crossing": {
		"title": ["一桥两岸", "One crossing"],
		"brief": ["只有一座桥。把两岸接起来，缩短乘客等车的时间。", "Link the banks with one bridge. Keep the wait short on both sides."],
		"time": 105, "goal": 26, "lines": 2, "trains": 2, "bridges": 1,
		"spacing": 2.55, "water": [1200],
		"awards": [90, 85],
		"stops": [[520, 440, 0], [790, 640, 1], [920, 860, 2],
			[1470, 640, 2], [1720, 390, 1], [1900, 810, 0]],
	},
	"orbit": {
		"title": ["环湖往返", "Lake circuit"],
		"brief": ["闭环才计数。第二辆车放在哪、朝哪开，都会影响等车时间。", "Only a complete loop counts. Try different starting points and directions for the second train."],
		"time": 112, "goal": 33, "lines": 1, "trains": 2, "bridges": 0,
		"spacing": 2.27, "water": [],
		"awards": [98, 92],
		"stops": [[710, 480, 0], [970, 320, 1], [1410, 320, 2], [1670, 480, 0],
			[1670, 790, 1], [1410, 960, 2], [970, 960, 0], [710, 790, 1]],
	},
	"handover": {
		"title": ["紧急接管", "Emergency handover"],
		"brief": ["北线已有 10 人积压。先疏散，再把南侧三站接入路网。", "Ten riders are stranded on the north line. Clear the queue and connect the three southern stops."],
		"time": 98, "goal": 41, "lines": 2, "trains": 3, "bridges": 0,
		"spacing": 2.18, "water": [], "carriages": 1,
		"awards": [94, 89],
		"stops": [[510, 470, 0], [830, 470, 1], [1200, 470, 2], [1570, 470, 0],
			[1890, 470, 1], [920, 850, 0], [1200, 880, 3], [1650, 850, 2]],
	},
	"lean": {
		"title": ["精打细算", "Lean operations"],
		"brief": ["预算 12 点。每线 2 点、每车 4 点、每节车厢 1 点。超支时送达不计。", "Spend up to 12 points. Routes cost 2, trains 4 and carriages 1. Over-budget trips do not count."],
		"time": 130, "goal": 42, "lines": 3, "trains": 3, "bridges": 1,
		"spacing": 2.28, "water": [1330], "carriages": 1,
		"awards": [124, 119],
		"stops": [[440, 390, 0], [760, 390, 2], [1050, 610, 1], [760, 850, 0],
			[440, 850, 1], [1540, 610, 0], [1800, 350, 1], [2000, 610, 2], [1770, 900, 0]],
	},
	"rush": {
		"title": ["散场专车", "After the match"],
		"brief": ["体育场在第 20、45 秒各涌入 8 人。四个方向都要有车接应。", "Eight fans arrive at 20s and eight more at 45s. Cover all four destinations."],
		"time": 107, "goal": 54, "lines": 3, "trains": 4, "bridges": 0,
		"spacing": 2, "water": [], "hubs": 1, "carriages": 2,
		"awards": [101, 96],
		"waves": [[20,0,2,4], [20,0,6,4], [45,0,7,4], [45,0,8,4]],
		"stops": [[1200, 600, 8], [830, 600, 2], [500, 380, 0], [500, 860, 1],
			[1570, 600, 1], [1900, 380, 2], [1900, 860, 0], [1200, 315, 0], [1200, 920, 2]],
	},
	"junction": {
		"title": ["三城联运", "Three districts"],
		"brief": ["三批乘客跨区出行。两座桥只能各跨一条河，安排好快车的接驳。", "Three groups cross the city. Link both rivers and time the express for the transfers."],
		"time": 133, "goal": 69, "lines": 4, "trains": 4, "bridges": 2,
		"spacing": 1.95, "water": [830, 1570], "hubs": 1, "express": 1, "carriages": 2,
		"awards": [130, 126],
		"waves": [[15,0,11,4], [39,10,6,4], [68,7,3,4]],
		"stops": [[350, 380, 0], [630, 380, 1], [630, 620, 2], [350, 880, 0],
			[1060, 360, 0], [1200, 620, 1], [1340, 890, 2], [1080, 890, 0],
			[1780, 620, 2], [1780, 360, 0], [2060, 360, 1], [2060, 870, 0]],
	},
	"ridge": {
		"title": ["山口快线", "Over the ridge"],
		"brief": ["三批乘客要穿过山口。只够修一条隧道，别让支线等太久。", "Three groups cross the pass. With just one tunnel, limit waits on the branches."],
		"time": 133, "goal": 43, "lines": 2, "trains": 2, "bridges": 0, "tunnels": 1,
		"spacing": 2.38, "water": [], "carriages": 1,
		"awards": [122, 111],
		"waves": [[12,2,4,4], [39,5,0,4], [61,1,6,4]],
		"stops": [[450,340,0],[820,480,1],[550,860,2],[1530,480,2],[1870,330,0],[1800,850,1],[1440,910,0]],
	},
	"reserve": {
		"title": ["沿园而行", "Garden perimeter"],
		"brief": ["闭环绕过遗址，接送三批对岸乘客。试着调整第二辆车的起点和方向。", "Loop around the protected site. Three groups travel across the park. Place the second train carefully."],
		"time": 121, "goal": 51, "lines": 1, "trains": 2, "bridges": 0, "rule": "loop",
		"spacing": 2.27, "water": [], "carriages": 2,
		"awards": [118, 116],
		"waves": [[12,0,4,4], [36,2,6,4], [63,5,1,4]],
		"stops": [[490,550,0],[765,325,1],[1220,285,2],[1730,330,0],[1910,625,1],[1600,900,2],[1090,940,3],[600,865,0]],
	},
	"relay": {
		"title": ["双枢纽", "Twin hubs"],
		"brief": ["两座换乘中心都须有多条线运营。留意三批乘客换乘后还要等多久。", "Both hubs need multiple active routes. Watch how long each group waits after a transfer."],
		"time": 125, "goal": 54, "lines": 3, "trains": 3, "bridges": 1, "rule": "hubs",
		"spacing": 2.18, "water": [1200], "carriages": 1, "hubs": 2,
		"awards": [120, 117],
		"waves": [[10,4,7,4], [37,6,5,4], [58,5,6,4]],
		"stops": [[350,590,0],[780,590,1],[1560,590,2],[2040,590,0],[565,300,2],[815,940,0],[1740,300,1],[1790,900,3]],
	},
	"tide": {
		"title": ["逆向通勤", "Return tide"],
		"brief": ["第 15、42、70 秒各有 6 人过河。记得留座接回程客。", "Six commuters cross at 15s, 42s and 70s. Return in time for the next wave."],
		"time": 125, "goal": 54, "lines": 3, "trains": 3, "bridges": 1, "rule": "tide",
		"spacing": 2.35, "water": [1150], "hubs": 1, "carriages": 2,
		"awards": [122, 119],
		"waves": [[15,0,3,6], [42,3,0,6], [70,0,3,6]],
		"stops": [[410,610,0],[850,610,1],[1470,610,2],[1970,610,0],[490,330,1],[720,890,2],[1770,310,3],[1520,870,0]],
	},
	"strait": {
		"title": ["山海接力", "Channel link"],
		"brief": ["两桥一隧道，三批跨区客。中岛换乘点到两岸的接驳要连得上。", "Two bridges, one tunnel, three groups. Time the island connections to both shores."],
		"time": 116, "goal": 50, "lines": 4, "trains": 4, "bridges": 2, "tunnels": 1,
		"spacing": 2.28, "water": [710,1660], "hubs": 1, "carriages": 2,
		"awards": [112, 109],
		"waves": [[12,0,7,5], [38,6,9,5], [65,8,2,5]],
		"stops": [[300,330,2],[455,615,0],[340,900,1],[930,615,1],[1470,615,2],[1950,615,0],
			[1900,325,1],[2060,910,2],[940,340,0],[965,890,2]],
	},
	"twins": {
		"title": ["双环之夜", "Night loops"],
		"brief": ["两条环线只在 03 站换乘。15 人跨环出行，留意首班车的起点。", "Link the loops only at 03. Fifteen riders change loops. Starting points and directions matter."],
		"time": 112, "goal": 48, "lines": 2, "trains": 2, "bridges": 0, "rule": "twins",
		"spacing": 2.43, "water": [], "carriages": 2, "hubs": 1,
		"awards": [110, 108],
		"waves": [[10,0,5,5], [33,4,3,5], [63,1,6,5]],
		"stops": [[440,600,0],[720,320,2],[1200,600,1],[720,900,0],[1650,320,3],[1960,600,2],[1650,900,0]],
	},
}

var id := ""
var spec: Dictionary
var rule := ""
var progress := 0
var stable := 0.0
var wave := 0
var commuting := 0
var _commuters := {}
var waves: Array = []
var quota := 0
var arrived := PackedInt32Array()
var awards: Array = []
var won := false
var timed_out := false
var stars := 0
var cost := 0
var condition := ""
var _signature := ""
var _ready := false


func _init(key: String, custom := {}) -> void:
	if key == "workshop" and not custom.is_empty():
		id = key
		spec = custom
	else:
		id = key if IDS.has(key) else IDS[0]
		spec = SPECS[id]
	rule = str(spec.get("rule", id))
	if id != "workshop":
		waves = spec.get("waves", [])
		arrived.resize(waves.size())
		for group in waves:
			quota += group[3]
		awards = spec.get("awards", [])
	if awards.is_empty():
		awards = workshop_awards(int(spec.time))


static func workshop_awards(seconds: int) -> Array:
	return [seconds - 10, seconds - 24]


func title() -> String:
	return Loc.t(spec["title"][0], spec["title"][1])


func brief() -> String:
	return Loc.t(spec["brief"][0], spec["brief"][1])


func configure(level: LevelData) -> void:
	level.mission_id = id
	level.title = title()
	level.manager_mode = true
	level.no_station_spawn = true
	level.start_lines = spec["lines"]
	level.start_trains = spec["trains"]
	level.start_bridges = spec["bridges"]
	level.start_express = spec.get("express", 0)
	level.start_interchanges = spec.get("hubs", 0)
	level.start_carriages = spec.get("carriages", 0)
	level.passenger_spawn_start = float(spec["spacing"])
	level.passenger_spawn_end = float(spec["spacing"])
	level.start_tunnels = spec.get("tunnels", 0)
	if id == "workshop":
		level.mission_spec = spec
		return
	level.rivers.clear()
	for x in spec["water"]:
		level.rivers.append(CityMaps.editor_band(PackedVector2Array([
			Vector2(x - 60, -50), Vector2(x + 40, 405),
			Vector2(x - 15, 745), Vector2(x + 85, 1250)]), 105.0))
	if id in ["ridge", "strait"]:
		var low := 642 if id == "ridge" else 1030
		level.mountain_zones.append(CityMaps.editor_band(PackedVector2Array([
			Vector2(1130, 160), Vector2(1260, 345), Vector2(1195, 545), Vector2(1200, low)]), 168))
		if id == "ridge":
			level.mountain_zones.append(CityMaps.editor_band(PackedVector2Array([
				Vector2(1170, 926), Vector2(1080, 1040)]), 133))
	elif id == "reserve":
		level.restricted_zones.append(PackedVector2Array([Vector2(830,470),Vector2(1380,413),
			Vector2(1530,572),Vector2(1470,770),Vector2(1070,786),Vector2(830,640)]))
		level.restrictions = [["古城花园", "Historic garden"]]
	elif id == "twins":
		level.start_hour = 20
		for x in [765, 1640]:
			level.rivers.append(CityMaps.editor_band(PackedVector2Array([
				Vector2(x - 85, 576), Vector2(x + 120, 639)]), 154))
	if id == "orbit":
		level.rivers.append(CityMaps.editor_band(PackedVector2Array([
			Vector2(1010, 575), Vector2(1200, 665), Vector2(1380, 620)]), 205.0))


func populate(net: MetroNetwork) -> void:
	for stop in spec["stops"]:
		net.add_station(Vector2(stop[0], stop[1]), stop[2])
	if id == "handover":
		var line := net.create_line()
		for i in 5:
			line.add_stop(net.stations[i])
		net.touch()
		var crowded := net.stations[3]
		for i in 10:
			crowded.waiting.append(Passenger.new(Shape.Kind.SQUARE, -8.0, crowded.pos))
		crowded.overload_timer = 8.0


func _check_service(net: MetroNetwork) -> void:
	var served := {}
	var active: Array[MetroLine] = []
	cost = 0
	condition = ""
	for line in net.lines:
		cost += Operations.weekly_cost(line)
		if line.has_service():
			active.append(line)
		if rule in ["orbit", "loop", "twins"] and not line.is_loop:
			condition = "loop"
	if rule == "twins":
		if active.size() < 2:
			condition = "twins"
		elif id == "twins":
			var shared: Array[int] = []
			for st in active[0].stops:
				if active[1].has_station(st):
					shared.append(st.id)
			if shared.size() != 1 or shared[0] != net.stations[2].id:
				condition = "center"
	if rule == "hubs":
		var count := 0
		for station in net.stations:
			if not station.is_hub():
				continue
			var connections := 0
			for line in active:
				if line.has_station(station):
					connections += 1
			if connections >= 2:
				count += 1
		if count < 2:
			condition = "hubs"
	if rule == "lean" and cost > 12:
		condition = "cost"
	if not condition.is_empty():
		_ready = false
		return
	served[net.stations[0].id] = true
	for i in active.size():
		var before := served.size()
		for line in active:
			for st in line.stops:
				if served.has(st.id):
					for other in line.stops:
						served[other.id] = true
					break
		if before == served.size():
			break
	_ready = served.size() == net.stations.size() and net.available_works().x >= 0 and net.available_works().y >= 0
	if not _ready:
		condition = "network"


func refresh(net: MetroNetwork) -> void:
	# 手动调车和加挂车厢不一定改变拓扑版本。
	var signature := str(net.version)
	for line in net.lines:
		signature += "/%d/%d/%d" % [line.trains.size(), line.carriages(), int(line.has_service())]
	if rule == "hubs":
		for st in net.stations:
			if st.is_hub():
				signature += "h%d" % st.id
	if _signature != signature:
		_signature = signature
		_check_service(net)
		if not _ready:
			stable = 0.0


func count_delivery(line_id: int, passenger: Passenger = null, station: Station = null) -> void:
	# 定向客以实际抵达指定站为准，避免改线清客时一旦到站就再也无法完成这批任务。
	if passenger != null and _commuters.has(passenger):
		if station == null or not passenger.arrived_at(station):
			return
		arrived[_commuters[passenger]] += 1
		_commuters.erase(passenger)
		commuting += 1
	# 普通运量必须由列车送达。保留 MT12 自制关卡的计分条件，以便旧分享码复算。
	if line_id >= 0 and (condition.is_empty() or (id == "workshop" and condition == "network")):
		progress += 1


func _arrivals(sim) -> void:
	# 同一时刻的两批客流应在同一个模拟步进入站台。
	while wave < waves.size() and sim.elapsed + 0.00001 >= waves[wave][0]:
		var batch: Array = waves[wave]
		var origin: Station = sim.network.stations[batch[1]]
		var goal: Station = sim.network.stations[batch[2]]
		for n in batch[3]:
			var person := Passenger.new(goal.shape, sim.elapsed, origin.pos)
			person.destination_id = goal.id
			_commuters[person] = wave
			origin.waiting.append(person)
			sim.ops.generated += 1
		wave += 1


func rating(seconds: float) -> int:
	return 1 + int(seconds <= awards[0] + 0.00001) + int(seconds <= awards[1] + 0.00001)


func tick(sim, dt: float) -> void:
	if wave < waves.size():
		_arrivals(sim)
	refresh(sim.network)
	if _ready:
		stable += dt
	if progress >= int(spec.goal) and stable + 0.00001 >= HOLD and commuting >= quota:
		won = true
		stars = rating(sim.elapsed)
	elif sim.elapsed + 0.00001 >= float(spec.time):
		timed_out = true


func next_group() -> int:
	if wave < waves.size():
		return wave
	for i in arrived.size():
		if arrived[i] < waves[i][3]:
			return i
	return -1


func summary(seconds: float) -> String:
	if quota == 0:
		return ""
	if wave < waves.size():
		var batch: Array = waves[wave]
		var destination := "%02d" % (batch[2] + 1)
		var size: int = batch[3]
		if wave + 1 < waves.size() and waves[wave + 1][0] == batch[0]:
			destination += "/%02d" % (waves[wave + 1][2] + 1)
			size += waves[wave + 1][3]
		return Loc.t("%d 秒后   %02d → %s   %d 人", "In %ds   %02d → %s   %d riders") % [
			maxi(0, ceili(batch[0] - seconds)), batch[1] + 1, destination, size]
	var missing := next_group()
	if missing == -1:
		return Loc.t("定向客全部送达", "All groups arrived")
	var group: Array = waves[missing]
	return Loc.t("%02d → %02d   还差 %d 人", "%02d → %02d   %d to go") % [
		group[1] + 1, group[2] + 1, group[3] - arrived[missing]]


func issue() -> String:
	if not condition.is_empty():
		return status()
	if commuting < quota:
		return Loc.t("定向送达 %d / %d    ·    ", "Special arrivals %d / %d    ·    ") % [commuting, quota] + summary(float(spec.time))
	if progress < int(spec.goal):
		return Loc.t("有效送达还差 %d 人", "Short by %d valid trips") % (int(spec.goal) - progress)
	return Loc.t("全网通车尚未连续保持 8 秒", "Stay connected for 8 consecutive seconds")


func help() -> String:
	match id:
		"crossing": return Loc.t("两条线在一站换乘，可以缩短折返距离。只铺一条长线时，记得投入备用车。", "Join two short routes at a transfer stop, or put the spare train on your long route.")
		"orbit": return Loc.t("把备用车放在另一侧，两车分开接客。落在站台前后会改变环行方向。", "Place another train across the lake. Drop it just before or after a stop to change its direction.")
		"handover": return Loc.t("把备用车放到北线排队最多的站附近。新线也要留一辆车。", "Start a spare train near the busiest northern stop. Leave one train for the new route.")
		"lean": return Loc.t("两线各一辆车正好 12 点。如果加挂车厢，就要从别处省下预算。", "Two routes with a train each cost 12 points. A carriage needs savings elsewhere.")
		"rush": return Loc.t("把换乘中心放在体育场，加快上下车。两次散场的目的站不同。", "Upgrade the arena to shorten boarding. The two crowds have different destinations.")
		"junction": return Loc.t("检查快车到站时支线是否刚刚开走。换个起点试试。", "Check whether the feeder leaves just before the express arrives. Try another starting point.")
		"ridge": return Loc.t("把车厢给更长的线路，给后半程上车的乘客留出座位。", "Give the longer route more seats for the stops later in its run.")
		"reserve": return Loc.t("让两列车分头接走三批人。把第二辆车放在站台前后试试。", "Split the groups between both trains. Try dropping the second train on either side of a stop.")
		"relay": return Loc.t("看哪一批换乘次数最多，试着把其中一对起终点放在同一条线上。", "Find the group with the most transfers and give one pair a direct ride.")
		"tide": return Loc.t("预留座位接第二批回程乘客。跨河线路也可以在枢纽折返。", "Save seats for the return trip. The river line can turn back at a hub.")
		"strait": return Loc.t("把跨海干线延长一站，减少定向客换乘后的等待时间。", "Extend the island trunk by one stop to cut a transfer wait.")
		"twins": return Loc.t("让两列车在 03 站接力。改变闭环起点或绕行方向，比单纯增加车厢更有效。", "Coordinate arrivals at 03. Change the loop starting points or reverse one direction.")
	return brief()


func status() -> String:
	match condition:
		"center": return Loc.t("两环只在 03 站相交", "Join both loops only at 03")
		"twins": return Loc.t("需要两条有车环线", "Run two loops")
		"hubs": return Loc.t("需两座多线换乘中心", "Two transfer hubs needed")
		"loop": return Loc.t("请先闭环", "Close the loop")
		"cost": return Loc.t("超出预算 %d / 12", "Over budget %d / 12") % cost
		"network": return Loc.t("需全网通车", "Link all stops")
	var label := Loc.t("全网通车 %d / 8 秒", "Connected %d / 8s") % mini(8, int(stable))
	if rule == "lean":
		label += "   %d / 12" % cost
	if quota > 0:
		label += Loc.t("   定向 %d / %d", "   Special %d / %d") % [commuting, quota]
	return label
