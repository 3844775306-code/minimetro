extends RefCounted
## 战役使同一张网跨越三期。只持有进度和船上乘客，不反向持有模拟器。
const Book := preload("res://data/campaigns.gd")
const FIELDS := ["phase", "began", "initial", "visits", "decision", "status", "crossed"]
const COST := 10
const ALERT := 18.0
const BERTHS := 5
var phase := 0
var began := 0.0
var initial := 0
var visits := 0
var decision := -1
var status := ""
var crossed := 0
var aboard: Array[Passenger] = []
var failure_id := -1
var linked := 0
var _sample := -1.0
var rehearsal := false


func open(sim: Simulation, index: int) -> void:
	phase = index
	began = sim.elapsed
	initial = sim.delivered
	visits = 0
	decision = -1
	status = ""
	_sample = -1.0
	if index > 0:
		sim.coins += 12
		sim.inventory_trains += 1
	var sites: Array = Book.CITIES[sim.level.city_id][7]
	for i in range(sim.network.stations.size(), Book.COUNTS[index]):
		var st := sim.network.add_station(sites[i], Book.SHAPES[i])
		if index > 0:
			st.opened_at = sim.elapsed
	# 开通首班有一批预约前往新地标的乘客，即使没有随机抽到该站也能完成任务。
	var target := sim.network.stations[Book.HUBS[index]]
	for i in Book.VISITS[index]:
		var origin := sim.network.stations[i]
		var person := Passenger.new(target.shape, sim.elapsed, origin.pos)
		person.destination_id = target.id
		origin.waiting.append(person)
		sim.ops.generated += 1
	sim._forecast_at = 0.0
	sim._accum = 0.0
	refresh(sim)


func remaining(sim: Simulation) -> int:
	return maxi(0, ceili(began + Book.HOURS[phase] - sim.elapsed - 0.000001))


func incident(sim: Simulation) -> String:
	var kind: String = Book.INCIDENTS[phase]
	if kind == "repair" and sim.network.used_bridges() == 0:
		kind = "control"
	if kind == "control" and sim.network.lines.is_empty():
		kind = "closure"
	return kind


func respond(sim: Simulation, quick: bool) -> bool:
	if status != "choice" or (quick and sim.coins - sim.reserved_refund < COST):
		return false
	if quick:
		sim.coins -= COST
		sim.ops.expense("incident", COST)
	decision = int(quick)
	sim.city.events.respond(sim.network, sim.elapsed, incident(sim), 1, quick)
	sim._forecast_at = 0.0
	status = ""
	return true


func count_delivery(st: Station) -> void:
	if st.id == Book.HUBS[phase]:
		visits += 1


func fail(sim: Simulation, station_id := -1) -> void:
	status = "lost"
	sim.is_over = true
	failure_id = station_id


## 要求有列车双向到达，站区和轮渡均不能用一条空轨道冒充通车。
func refresh(sim: Simulation) -> void:
	linked = 0
	var routes := Routing.new()
	routes.rebuild(sim.network, true, sim.city.events, true)
	for st in sim.network.stations:
		if st.closed or st.line_ids.is_empty():
			continue
		var served := false
		for id in st.line_ids:
			if sim.network.line_by_id(id).has_service():
				served = true
				break
		if served and routes.board_cost(0, -2 - st.id) < Routing.INF * 0.5 \
				and routes.board_cost(st.id, -2) < Routing.INF * 0.5:
			linked += 1
	_sample = sim.elapsed


func tick(sim: Simulation) -> void:
	if rehearsal:
		return
	var spent := sim.elapsed - began
	if decision < 0 and spent >= ALERT and not sim.edit_in_progress:
		status = "choice"
		return
	var timeout: bool = spent + 0.000001 >= Book.HOURS[phase]
	if not sim.edit_in_progress and (timeout or sim.elapsed - _sample >= 0.5):
		refresh(sim)
		if decision >= 0 and sim.city.events.active == "" and linked == Book.COUNTS[phase] \
				and visits >= Book.VISITS[phase] and sim.delivered - initial >= Book.goal(sim.level.city_id, phase) \
				and (phase != 2 or sim.level.city_id != "wuhan" or sim.network.used_bridges() == 1):
			status = "won" if phase == Book.COUNTS.size() - 1 else "clear"
			sim.is_over = status == "won"
			return
	if timeout:
		fail(sim)


## 汉江轮渡与地铁共用寻路和到站计分。船上旅客独立保管，靠岸后才可接续铁路。
func ferry(sim: Simulation, dt: float) -> void:
	var pair := sim.level.ferry
	if pair.x < 0 or sim.network.stations.size() <= pair.y:
		return
	var turn := floori((sim.elapsed + 0.000001) / Routing.CROSSING)
	if turn == floori((sim.elapsed - dt + 0.000001) / Routing.CROSSING):
		return
	var pier := sim.network.stations[pair.x if turn % 2 == 0 else pair.y]
	for passenger in aboard:
		crossed += 1
		if passenger.arrived_at(pier):
			sim._deliver(passenger, pier, Routing.FERRY_ID)
			sim.passengers_delivered.emit(pier, 1)
		else:
			passenger.transfers += 1
			sim.ops.transfers += 1
			passenger.queued_at = sim.elapsed
			pier.waiting.append(passenger)
			sim.passenger_transferred.emit(pier)
	aboard.clear()
	var i := 0
	while i < pier.waiting.size() and aboard.size() < BERTHS:
		var p := pier.waiting[i]
		if sim.routing.next_for(pier.id, p.route_key()).get("line") == Routing.FERRY_ID:
			pier.remove_waiting(i)
			sim.ops.board(p, sim.elapsed, Routing.FERRY_ID)
			aboard.append(p)
		else:
			i += 1


static func valid(data: Dictionary) -> bool:
	if data.version < 5 or not data.get("urban", false) or not Book.CITIES.has(data.city) or data.has("custom") or not data.get("story") is Dictionary:
		return false
	var c: Dictionary = data.story
	if c.get("phase") not in [0, 1, 2] or not c.phase is int or c.get("decision") not in [-1, 0, 1] \
			or not c.decision is int or c.get("status") not in ["", "choice", "clear", "won"]:
		return false
	if not c.get("began") is float or not is_finite(c.began) or c.began < 0 or c.began > data.simulation.elapsed:
		return false
	for key in ["initial", "visits", "crossed"]:
		if not c.get(key) is int or c[key] < 0:
			return false
	if c.initial + c.visits > data.simulation.delivered or c.aboard.size() > BERTHS \
			or (not c.aboard.is_empty() and (data.city != "wuhan" or c.phase == 0)):
		return false
	var spent: float = data.simulation.elapsed - c.began
	if spent > Book.HOURS[c.phase] + Simulation.STEP or (c.status == "choice" and c.decision >= 0):
		return false
	if (c.decision >= 0 or c.status == "choice") and spent + 0.00001 < ALERT:
		return false
	if data.events.active != "" and (c.decision < 0 or data.events.ends_at < data.simulation.elapsed):
		return false
	if data.events.active == "closure" and data.events.station_id != 1:
		return false
	if c.status in ["won","clear"] and (c.decision < 0 or data.events.active != "" \
			or c.visits < Book.VISITS[c.phase] or data.simulation.delivered - c.initial < Book.goal(data.city, c.phase)):
		return false
	var spec: Array = Book.CITIES[data.city]
	if data.limits[0] != spec[5] or data.limits[1] != spec[4] or data.stations.size() != Book.COUNTS[c.phase]:
		return false
	for i in data.stations.size():
		if data.stations[i].pos != spec[7][i] or data.stations[i].shape != Book.SHAPES[i]:
			return false
	if c.status == "won" and c.phase != 2:
		return false
	return data.events.enabled and not (c.status == "clear" and c.phase >= 2)
