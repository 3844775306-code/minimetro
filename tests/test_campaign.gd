extends RefCounted
const Book := preload("res://data/campaigns.gd")
const Plan := preload("res://input/network_plan.gd")
## 见证路线只存在于测试。每期按实际蓝图、库存、施工费、真实乘客与限时结算。
const ROUTES := {
	"paper": [[3,2,1,0,5,4],[5,6],[1,7,8,9]],
	"london": [[0,1,2,3,4],[4,5,6],[3,7,8,9]],
	"paris": [[2,1,0,8,9],[1,3,4],[6,5,4,7]],
	"newyork": [[0,1,2,3],[1,4,5,6],[2,7,8,9]],
	"berlin": [[0,1,2,3],[5,4,2,6],[7,6,8,9]],
	"tokyo": [[6,4,0,1,8,9],[1,2,3,7],[4,5]],
	"shanghai": [[0,1,2,3],[5,4,0,6],[3,7,8,9]],
	"chongqing": [[0,1,2,6],[3,1,4,5],[3,7,8,9]],
	"hongkong": [[9,8,1,2,5,6],[4,0,2,3,7]],
	"wuhan": [[1,0,2,3,7,8],[5,4,6],[0,9]],
	"guangzhou": [[0,1,2,3],[0,4,5,6],[3,7,8,9]],
	"beijing": [[0,1,2,3],[0,4,5,6],[2,7,8,9]],
}


static func make(id: String) -> Simulation:
	var level := LevelData.new()
	CityMaps.get_city(id).configure(level)
	Book.configure(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = 72031 + Book.CITIES.keys().find(id)
	return Simulation.new(MetroNetwork.new(level), level, rng)


static func build(sim: Simulation) -> String:
	var net := sim.network
	var editor := LineEditor.new()
	editor.setup(net, net.level)
	editor.simulation = sim
	var draft := Plan.new(editor)
	var n := 0
	for row in ROUTES[net.level.city_id]:
		var stops: Array[Station] = []
		for i in row:
			if i < net.stations.size():
				stops.append(net.stations[i])
		if stops.size() < 2:
			continue
		if draft.rows.size() <= n:
			draft.add_route()
		draft.selected = n
		var entry := draft.current()
		entry.stops = stops
		entry.plan = net.plan_route(stops, false, {}, draft.total() - draft.used(n), range(stops.size() - 1))
		n += 1
	var reason := draft.commit()
	editor.free()
	sim._auto_assign_new_lines()
	for line in net.lines:
		if line.trains.size() < 2 and line.stops.size() >= 3:
			sim.place_train(line, line.stops.back().pos)
	return reason


static func run(h: TestHarness) -> void:
	_recovery(h)
	_rules(h)
	h.section("campaign/routes")
	for id in Book.CITIES:
		var sim := make(id)
		var s := sim.story
		for k in 3:
			s.open(sim, k)
			for st in sim.network.stations:
				h.check(sim.network.station_site_clear(st.pos), id + " 站址 " + str(st.id))
			var reason := build(sim)
			h.eq(reason, "", id + " 蓝图 " + str(k))
			if reason != "":
				break
			for i in (Book.HOURS[k] + 2) * 60:
				sim.tick(Simulation.STEP)
				if s.status == "choice":
					h.check(s.respond(sim, false), "免费处理")
				if s.status != "":
					break
			if k == 2:
				h.check(sim.network.used_bridges() <= Book.CITIES[id][4], "桥梁上限 " + id)
				if id == "wuhan":
					h.check(sim.network.used_bridges() == 1 and s.crossed > 0, "一桥三镇实乘")
				if id == "hongkong":
					h.eq(sim.network.lines.size(), 2, "双线覆盖香港")
			h.eq(s.status, "won" if k == 2 else "clear", id + " 通关 " + str(k))
			if s.status != "clear":
				break


static func _recovery(h: TestHarness) -> void:
	h.section("campaign/save")
	var sim := make("wuhan")
	var city := CityMaps.get_city("wuhan")
	var cfg := RunConfig.campaign()
	for k in 2:
		sim.story.open(sim, k)
		build(sim)
		for i in 6000:
			sim.tick(Simulation.STEP)
			if sim.story.status == "choice":
				sim.story.respond(sim, true)
			if sim.story.status == "clear" or not sim.story.aboard.is_empty():
				break
	var data := NetworkCheckpoint.capture(sim, cfg, city, sim.rng.seed, 1.0)
	h.check(not sim.story.aboard.is_empty() and NetworkCheckpoint.valid(data), "在途乘客可以存档")
	var other := make(city.id)
	h.check(NetworkCheckpoint.restore(other, data), "恢复渡船")
	h.check(NetworkCheckpoint._belongs("campaign_wuhan_live",data), "战役续局按城市隔离")
	h.check(not NetworkCheckpoint._belongs("campaign_hongkong_live",data), "拒收错放的其他城市")
	h.check(not NetworkCheckpoint._belongs("campaign_wuhan_1",data), "运营途中不能伪装成开局节点")
	h.check(not NetworkCheckpoint._belongs("auto",data), "战役不会盖掉常规自动档")
	var early := data.duplicate(true)
	early.story.decision = 1
	early.story.began = early.simulation.elapsed
	h.check(not NetworkCheckpoint.valid(early), "第 18 小时之前不得处理事件")
	early = data.duplicate(true)
	early.urban = false
	h.check(not NetworkCheckpoint.valid(early), "战役必须保留站区演变")
	h.eq(sim.story.aboard.size(), other.story.aboard.size(), "渡船座位")
	for i in 420:
		sim.tick(Simulation.STEP)
		other.tick(Simulation.STEP)
	h.eq(other.rng.state, sim.rng.state, "分期随机序列")
	h.eq(other.story.crossed, sim.story.crossed, "两岸班次一致")
	h.eq(other.delivered, sim.delivered, "实际送达保持一致")
	h.eq(other.network.total_waiting(), sim.network.total_waiting(), "候车人数保持一致")
	var bad := data.duplicate(true)
	bad.limits[1] = 8
	h.check(not NetworkCheckpoint.valid(bad), "拒绝突破工程限制")
	bad = data.duplicate(true)
	bad.story.phase = 3
	h.check(not NetworkCheckpoint.valid(bad), "拒绝非法年代")
	bad = data.duplicate(true)
	bad.story.aboard.append(0)
	h.check(not NetworkCheckpoint.valid(bad), "拒绝重复持有乘客")
	h.check(NetworkCheckpoint.capture(sim, RunConfig.development(), city, 1, 1.0).is_empty(), "战役与普通档隔离")


static func _rules(h: TestHarness) -> void:
	h.section("campaign/rules")
	var sim := make("hongkong")
	sim.story.open(sim, 0)
	sim.coins = 1000
	h.check(not sim.purchase("line") and not sim.purchase("bridge"), "不能从商店突破限制")
	build(sim)
	for i in 1300:
		sim.tick(Simulation.STEP)
	h.check(sim.story.status == "choice" and sim.elapsed < 18.1, "必须选择应对方案")
	sim.coins = 0
	h.check(not sim.story.respond(sim, true) and sim.story.respond(sim, false), "应急费用")
	var station := sim.network.stations[1]
	var count := station.waiting.size()
	for i in 300:
		sim.tick(Simulation.STEP)
	h.check(station.closed and station.waiting.size() == count, "封站停发客和交换")
	h.check(not sim.routing.has_route(0, -3), "封站不再参与寻路")
	for i in 1080:
		sim.tick(Simulation.STEP)
	h.check(not station.closed and sim.routing.has_route(0, -3), "如期恢复")
	var abandoned := make("paper")
	abandoned.story.open(abandoned, 0)
	abandoned.auto_spawn = false
	for i in 6400:
		abandoned.tick(Simulation.STEP)
		if abandoned.story.status == "choice":
			abandoned.story.respond(abandoned, false)
	h.check(abandoned.story.status == "lost" and abandoned.story.failure_id < 0, "期限未通车失败")
	var level := LevelData.new()
	level.development_mode = true
	level.urban = true
	var net := MetroNetwork.new(level)
	var home := net.add_station(Vector2(400,400), 0)
	var center := net.add_station(Vector2(800,400), 0)
	var last := net.add_station(Vector2(1200,400), 1)
	var town := Simulation.new(net, level, RandomNumberGenerator.new())
	for pair in [[home,center], [center,last]]:
		var line := net.create_line()
		line.add_stop(pair[0])
		line.add_stop(pair[1])
	net.touch()
	town._auto_assign_new_lines()
	for st in [home,center,last]:
		st.development = 55.0
		st.last_visit = 40.0
	Simulation.Districts.grow(net,42.0,-1)
	h.eq(center.district, Simulation.Districts.Zone.OFFICE, "多线有车形成商业中心")
	h.eq(home.district, Simulation.Districts.Zone.HOME, "单线住宅区")
