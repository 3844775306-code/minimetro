extends RefCounted
## 所有坐标均取自游戏地图，不访问外部地理服务。

static func run(h: TestHarness) -> void:
	_commute(h)
	_destinations(h)
	_heritage(h)
	_events(h)


static func _make(id: String) -> Simulation:
	var level := LevelData.new()
	CityMaps.get_city(id).configure(level)
	level.development_mode = true
	level.endless = true
	level.start_coins = 90
	var rng := RandomNumberGenerator.new()
	rng.seed = 311
	var sim := Simulation.new(MetroNetwork.new(level), level, rng)
	sim.auto_spawn = false
	return sim


static func _commute(h: TestHarness) -> void:
	h.section("dynamics/commute")
	for id in ["beijing", "guangzhou", "hongkong"]:
		var sim := _make(id)
		var net := sim.network
		var home := net.add_station(Vector2(830, 735), Shape.Kind.CIRCLE)
		var work := net.add_station(Vector2(1420, 430), Shape.Kind.TRIANGLE)
		if id == "hongkong":
			home.pos = Vector2(1150, 480)
			work.pos = Vector2(1080, 820)
		h.eq(sim.city.area(home.pos), 0, id + " 居住侧")
		h.eq(sim.city.area(work.pos), 1, id + " 就业侧")
		for peak in [1, -1]:
			sim.elapsed = 1.0 if peak > 0 else 11.0
			h.eq(sim.peak_direction(), peak, id + " 高峰方向")
			var a := home if peak > 0 else work
			var b := work if peak > 0 else home
			h.check(sim.origin_weight(a) > sim.origin_weight(b), id + " 起点切换")
			var aimed := 0
			for i in 200:
				var target := sim.city.destination(a, peak, sim.rng)
				if target == b:
					aimed += 1
			h.check(aimed >= 65, id + " 足够多的对向通勤客")
		sim.elapsed = 121.0
		h.eq(sim.peak_direction(), 0, id + " 周末没有强制通勤高峰")
	var wh := _make("wuhan")
	for i in 3:
		var st := wh.network.add_station(wh.city.TOWNS[i], i)
		h.eq(wh.city.area(st.pos), i, "武汉三镇分别成区 %d" % i)
		h.check(wh.city.origin_factor(st, 0) > 1.6, "独立客流中心 %d" % i)
	var tokyo := _make("tokyo")
	var hub := tokyo.network.add_station(Vector2(950, 450), 0)
	var single := tokyo.city.origin_factor(hub, 1)
	hub.line_ids.assign([0, 1])
	h.check(tokyo.city.origin_factor(hub, 1) > single * 1.5, "东京高峰换乘站聚集客流")
	h.check(tokyo.level.station_min_distance < 90 and tokyo.level.station_spawn_interval < 11, "东京车站增长快且密")


static func _destinations(h: TestHarness) -> void:
	h.section("dynamics/exact")
	var sim := _make("hongkong")
	var net := sim.network
	var a := net.add_station(Vector2(1000, 450), 0)
	var b := net.add_station(Vector2(1200, 450), 1)
	var c := net.add_station(Vector2(1200, 840), 1)
	var line := net.create_line()
	line.stops.assign([a, b])
	line.rebuild()
	net.touch()
	sim._auto_assign_new_lines()
	var rider := Passenger.new(c.shape, 0, a.pos)
	rider.destination_id = c.id
	a.waiting.append(rider)
	h.eq(ServiceReport.inspect(sim, a).blocked, 1, "本岸同形状地标不能算作可达")
	line.add_stop(c)
	net.touch()
	sim.routing.rebuild(net, true)
	h.check(sim.routing.has_route(b.id, rider.route_key()), "从同形状站仍会继续寻路")
	h.check(not rider.arrived_at(b) and rider.arrived_at(c), "指定目的地严格按站号送达")
	for i in 700:
		sim.tick(Simulation.STEP)
	h.eq(sim.delivered, 1, "实际列车送达对岸")
	h.check(c.last_visit > 0, "列车确实过海")


static func _heritage(h: TestHarness) -> void:
	h.section("dynamics/old-city")
	var sim := _make("london")
	var net := sim.network
	var a := net.add_station(Vector2(950, 380), 0)
	var b := net.add_station(Vector2(1400, 320), 1)
	var c := net.add_station(Vector2(1780, 300), 2)
	var line := net.create_line()
	line.stops.assign([a, b])
	line.rebuild()
	net.touch()
	var plan := net.plan_waypoint(line, 0, Vector2(1220, 262))
	h.eq(sim.city.alteration_limit(line, plan, 1), "", "未运营线路可改")
	sim._auto_assign_new_lines()
	h.check(not sim.city.alteration_limit(line, plan, 1).is_empty(), "高峰老城运营段不可改")
	h.eq(sim.city.alteration_limit(line, plan, 0), "", "平峰可改")
	var extension := net.route_survey([a, b, c], false, {})
	h.eq(sim.city.alteration_limit(line, extension, 1), "", "高峰仍可向外延长")
	var ed := LineEditor.new()
	ed.setup(net, sim.level)
	ed.simulation = sim
	sim.elapsed = 5.0
	h.check(ed.delete_line(line), "平峰可撤线")
	ed.undo()
	sim._auto_assign_new_lines()
	sim.elapsed = 11.0
	ed.redo()
	h.check(net.lines.size() == 1 and ed._redo.size() == 1, "高峰不能用重做绕过老城保护")
	sim.elapsed = 15.0
	ed.redo()
	h.eq(net.lines.size(), 0, "平峰到来后原重做仍可用")
	ed.free()


static func _events(h: TestHarness) -> void:
	h.section("dynamics/calendar")
	var sim := _make("paper")
	var net := sim.network
	net.level.rivers.assign([PackedVector2Array([Vector2(690, 1), Vector2(810, 1), Vector2(810, 1199), Vector2(690, 1199)])])
	var a := net.add_station(Vector2(400, 500), Shape.Kind.OCTAGON)
	var b := net.add_station(Vector2(1100, 500), Shape.Kind.STAR)
	var line := net.create_line()
	line.stops.assign([a, b])
	line.rebuild()
	net.touch()
	sim._auto_assign_new_lines()
	var events := sim.city.events
	var old_rng := sim.rng.state
	events.sync(net, 36.0)
	h.eq(events.active, "match", "散场")
	h.check(events.origin_factor(a) > 5.0 and events.demand_factor(36.0) > 1.0, "散场影响场馆和总量")
	events.sync(net, 77.0)
	h.eq(events.active, "opening", "商圈开放")
	h.check(events.business_id >= 0, "商业中心保留客流")
	sim.elapsed = 96.0
	events.sync(net, sim.elapsed)
	h.eq(events.active, "repair", "桥梁检修")
	sim.routing.rebuild(net, true)
	var normal := sim.routing.stay_cost(line.id, a.id, b.id, b.shape)
	sim.routing.rebuild(net, true, events)
	var detour_time := sim.routing.stay_cost(line.id, a.id, b.id, b.shape)
	h.check(detour_time > normal and detour_time < normal + 2.0, "选路时只计入桥上减速")
	var train := line.trains[0]
	train.dist = 355
	h.near(events.speed_factor(train), 0.45, 0.001, "桥上限速")
	train.dist = 355 - 1500
	h.near(events.speed_factor(train, 1500.0), 0.45, 0.001, "逆向环线闭合区间也会限速")
	train.dist = 150
	h.near(events.speed_factor(train), 1.0, 0.001, "桥外不限速")
	h.eq(sim.rng.state, old_rng, "活动排期不消耗生成随机数")
	var rider := Passenger.new(b.shape)
	rider.destination_id = b.id
	a.waiting.append(rider)
	var data := NetworkCheckpoint.capture(sim, RunConfig.development(), CityMaps.get_city("paper"), 311, 1.0)
	var other := _make("paper")
	other.level.rivers.assign(net.level.rivers)
	h.check(NetworkCheckpoint.restore(other, data), "检修中恢复")
	h.eq(other.city.events.active, "repair", "检修读档仍在")
	h.eq(other.network.stations[0].waiting[0].destination_id, b.id, "定向乘客读档")
	var broken := data.duplicate(true)
	broken.people[0].destination_id = 123
	h.check(not NetworkCheckpoint.valid(broken), "拒绝失效目的站")
	var old := data.duplicate(true)
	old.version = 3
	old.erase("events")
	old.people[0].erase("destination_id")
	old.lines[0].erase("traffic")
	var legacy := _make("paper")
	h.check(NetworkCheckpoint.restore(legacy, old), "v3 旧档可恢复")
	h.eq(legacy.network.stations[0].waiting[0].destination_id, -1, "旧档按形状出行")
	events.sync(net, 128.0)
	h.eq(events.active, "holiday", "假日")
	h.check(events.origin_factor(b) > 2.0 and events.demand_factor(128.0) > 1.0, "旅游潮作用于景点")
	events.configure(false, net, 128.0)
	h.check(events.active.is_empty() and events.demand_factor(128.0) == 1.0, "关闭后立即恢复普通客流")
	events.configure(true, net, 96.0)
	net.remove_line(line)
	events.sync(net, 97.0)
	h.check(events.active.is_empty(), "拆除检修桥梁不转移限速")
