extends RefCounted
const Work := preload("res://data/workshop.gd")
const Medals := preload("res://sim/milestones.gd")


static func run(h: TestHarness) -> void:
	h.section("workshop")
	for city in CityMaps.all():
		if city.is_custom:
			continue
		var design := Work.create(city.id)
		design.stops = Work.generate(city.id, 40, 720)
		h.eq(design.stops.size(), 40, "地形合法的 40 站 " + city.id)
		h.eq(Work.validated(JSON.parse_string(JSON.stringify(design))), design, "设计往返 " + city.id)
		h.check(Medals.CITIES.has(city.id), "城市目标 " + city.id)
	var d := Work.create("paper", true)
	h.check(Work.play_error(d).is_empty(), "可直接试玩")
	d.flow = 0
	h.check(not Work.play_error(d).is_empty(), "零客流不能挑战")
	d.flow = 30
	d.rule = "hubs"
	d.hubs = 1
	h.check(not Work.play_error(d).is_empty(), "双换乘中心需要相应库存")
	d.stops[1] = d.stops[0]
	h.check(Work.validated(d).is_empty(), "拒绝重叠站")
	for bad in [null, [], 1, {}, {"stops":{}}, {"city":"paper","stops":true,"name":""}]:
		h.check(Work.validated(bad).is_empty(), "拒绝无效设计")
	_resources(h)
	_progress(h)
	_tiers(h)
	_engineering(h)
	_journal(h)


static func _resources(h: TestHarness) -> void:
	var d := Work.create("paper")
	d.flow = 0
	d.stops = []
	d.lines = 1
	d.trains = 0
	d.carriages = 0
	d.hubs = 0
	d.express = 0
	d.bridges = 0
	var level := Work.terrain("paper")
	Work.configure(level, d)
	var net := MetroNetwork.new(level)
	var sim := Simulation.new(net, level, RandomNumberGenerator.new())
	var mode := RunConfig.from_key("sandbox")
	var city := CityMaps.get_city(d.city)
	var empty := NetworkCheckpoint.capture(sim, mode, city, 15, 1.0)
	h.check(NetworkCheckpoint.valid(empty), "空白沙盒也可保存")
	for stop in [[480,480,0],[840,480,1],[690,720,2]]:
		net.add_station(Vector2(stop[0],stop[1]), stop[2])
	for i in 2:
		var l := net.create_line()
		l.add_stop(net.stations[i])
		l.add_stop(net.stations[i + 1])
	net.touch()
	sim.tick(1.0 / 60)
	h.eq(net.train_count(), 2, "自动配车不限库存")
	h.check(net.available_lines() > 0 and net.available_bridges() > 0, "无限线路与桥梁")
	h.check(sim.place_train(net.lines[0], net.stations[1].pos, true), "无需快车库存")
	h.check(sim.place_carriage(net.stations[0].pos), "无需车厢库存")
	h.check(sim.place_interchange(net.stations[1]), "无需换乘中心库存")
	for i in 11000:
		sim.tick(1.0 / 60)
	h.check(not sim.week_pending and not sim.is_over and net.total_waiting() == 0 and sim.ops.generated == 0, "零客流沙盒稳定运行")
	var data := NetworkCheckpoint.capture(sim, mode, city, 15, 1.0)
	h.check(NetworkCheckpoint.valid(data), "超过有限资源的沙盒存档")
	data.design.stops = [[5,3,80]]
	h.check(not NetworkCheckpoint.valid(data), "损坏的沙盒不可加载")
	d.unlimited = false
	Work.configure(level, d)
	h.eq(net.available_lines(), 0, "限量供应不超建")
	h.eq(net.available_bridges(), 0, "限量供应遵循桥梁预算")


static func _progress(h: TestHarness) -> void:
	h.section("medals")
	var best := {}
	h.eq(Medals.merge(best, {"first": 1, "happy": 7}).size(), 1, "新解锁")
	h.eq(Medals.merge(best, {"first": 2, "happy": 4}).size(), 0, "不重复解锁")
	h.eq(best.happy, 7, "最高值不累加")
	var profile := Profile.new()
	profile.set_setting("honors", best)
	h.eq(Profile.from_json(profile.to_json()).get_setting("honors"), best, "本地进度往返")
	var stars := Medals.puzzle_totals({"workshop": 3, "tide": 2, "reserve": 3})
	h.eq(stars, {"puzzles": 2, "stars": 5}, "只算内置星级")
	for id in Medals.CITIES:
		var level := Work.terrain(id)
		var net := MetroNetwork.new(level)
		var sim := Simulation.new(net, level, RandomNumberGenerator.new())
		var book = sim.milestones
		h.check(book.measure(sim).is_empty(), "未开启不记进度")
		book.enabled = true
		var pts := [Vector2(555, 330), Vector2(1260, 560), Vector2(2050, 850)]
		match id:
			"hongkong": pts[1] = Vector2(1340, 790)
			"guangzhou": pts[1] = Vector2(1250, 340)
			"wuhan": pts = [Vector2(889,333), Vector2(654,842), Vector2(1344,614)]
		var line := net.create_line()
		for i in pts.size():
			line.add_stop(net.add_station(pts[i], i))
		if id == "paris":
			line.is_loop = true
			line.rebuild()
		var second := net.create_line()
		second.add_stop(net.stations[0])
		second.add_stop(net.stations[1])
		net.touch()
		for i in 3:
			var st := net.stations[i]
			st.capacity = 12
			var person := Passenger.new(st.shape, 0, pts[posmod(i - 1, 3)])
			person.transfers = 1
			sim._deliver(person, st, line.id)
		var values: Dictionary = book.measure(sim)
		h.check(values[id] > 0, "实际送达满足目标事件 " + id)
		h.eq(values.transfer, 3, "换乘送达")
		if id == "beijing" or id == "wuhan":
			h.eq(values[id], 1, "按最薄弱方向记录")
		var before: Dictionary = book.counters.duplicate()
		book.deliver(sim, Passenger.new(), net.stations[1], -1)
		h.eq(book.counters, before, "撤线清客不计城市目标")


static func _journal(h: TestHarness) -> void:
	h.section("journal")
	var level := Work.terrain("paper")
	var net := MetroNetwork.new(level)
	var log := preload("res://model/construction_log.gd").new()
	log.capture(net, 0)
	var a := net.add_station(Vector2(460, 680), 0)
	var b := net.add_station(Vector2(1120, 760), 1)
	log.capture(net, 1)
	for i in 38:
		var line := net.create_line()
		line.add_stop(a)
		line.add_stop(b)
		net.touch()
		log.capture(net, 1)
		net.remove_line(line)
		log.capture(net, 1)
	h.eq(log.entries.size(), 78, "暂停时也区别同秒内的操作")
	h.check(not log.capture(net, 1), "无变化不写记录")
	h.eq(log.frame(77).lines.size(), 0, "末步撤线")
	h.eq(log.frame(66).lines.size(), 1, "逆向跳转跨越缓存分段")
	h.eq(log.frame(0).stops.size(), 0, "重放开局")
	h.eq(log.frame(74).lines[0][0], 36, "重放后跳到指定线号")
	h.check(log.valid(log.entries, 2, 2.0), "有效建设记录")
	var invalid := log.entries.duplicate(true)
	invalid[2].up[0][3] = PackedInt32Array([0, 3])
	h.check(not log.valid(invalid, 2, 2.0), "拒绝不存在的站点编号")
	var poster := preload("res://view/route_poster.gd").new()
	poster.compose(log.frame(2), level, "水城 <1> & 测试")
	var svg := poster.svg()
	h.check(svg.contains("水城 &lt;1&gt; &amp; 测试") and not svg.contains("<1>"), "SVG 标题转义")
	h.check(svg.contains("<polyline") and svg.contains("<circle") and svg.ends_with("</svg>"), "可缩放矢量线路和站点")
	var parser := XMLParser.new()
	h.eq(parser.open_buffer(svg.to_utf8_buffer()), OK, "读取矢量图")
	var result := parser.read()
	while result == OK:
		result = parser.read()
	h.eq(result, ERR_FILE_EOF, "矢量图结构完整")


static func _tiers(h: TestHarness) -> void:
	h.section("medals/tiers")
	var best := {}
	var keys := Medals.GOALS.keys() + Medals.CITIES.keys()
	h.eq(keys.size(), 24, "12 项通用成就和 12 项城市目标")
	h.eq(Medals.targets("hundred"), [100, 500, 1000], "百人同行门槛")
	for key in keys:
		var targets := Medals.targets(key)
		h.check(targets.size() == 3 and 0 < targets[0] and targets[0] < targets[1] and targets[1] < targets[2], "三级目标严格递增 " + key)
		for tier in 3:
			var target: int = targets[tier]
			h.eq(Medals.rank_for(key, target - 1), tier, "差一未达标 " + key)
			h.eq(Medals.next_target(key, target - 1), target, "下一目标 " + key)
			h.check(Medals.detail(key, target - 1).contains(str(target)), "说明包含下一目标 " + key)
			h.eq(Medals.merge(best, {key: target}), [key], "到达门槛只触发一次 " + key)
			h.eq(Medals.rank_for(key, best[key]), tier + 1, "按门槛升星 " + key)
			h.check(Medals.merge(best, {key: target}).is_empty(), "重复不弹出 " + key)
		h.check(Medals.merge(best, {key: 0}).is_empty() and best[key] == targets[2], "后续对局不会降星 " + key)
	h.eq(Medals.total(best, Medals.GOALS) + Medals.total(best, Medals.CITIES), 72, "全成就星数")
	best.clear()
	h.eq(Medals.merge(best, {"hundred": 2001, "other": 98}), ["hundred"], "一次跨过多档只提示最高星")
	h.eq(best, {"hundred": 1000}, "达到上限后不再写入且拒绝未知目标")
	h.eq(Medals.merge(best, {"hundred": 99999}).size(), 0, "不重复触发三星")


static func _engineering(h: TestHarness) -> void:
	h.section("medals/engineering")
	var level := LevelData.new()
	level.start_bridges = 3
	level.start_tunnels = 3
	level.start_trains = 2
	level.rivers.clear()
	for x in [500, 1000, 1500]:
		level.rivers.append(CityMaps.editor_band(PackedVector2Array([Vector2(x, 100), Vector2(x, 500)]), 70))
		level.mountain_zones.append(CityMaps.editor_band(PackedVector2Array([Vector2(x, 700), Vector2(x, 1100)]), 70))
	var net := MetroNetwork.new(level)
	var sim := Simulation.new(net, level, RandomNumberGenerator.new())
	sim.milestones.enabled = true
	for y in [300, 900]:
		var route := net.create_line()
		route.add_stop(net.add_station(Vector2(300, y), 0))
		route.add_stop(net.add_station(Vector2(1900, y), 1))
	net.touch()
	h.eq(sim.milestones.measure(sim).engineer, 0, "无车的桥隧不计入成就")
	sim._auto_assign_new_lines()
	h.eq(sim.milestones.measure(sim).engineer, 6, "同时运营三桥三隧道")
	net.lines[1].trains[0].relocating = true
	h.eq(sim.milestones.measure(sim).engineer, 1, "三桥没有隧道仍未达一星")
	net.lines[0].trains[0].relocating = true
	net.lines[1].trains[0].relocating = false
	h.eq(sim.milestones.measure(sim).engineer, 1, "三隧道没有桥仍未达一星")
