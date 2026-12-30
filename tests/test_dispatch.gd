extends RefCounted
## 参考解只出现在测试中。真实的几何、列车、客流、计时和失败规则全部运行。
const ROUTES := {
	"crossing": [[0, 1, 2, 4], [4, 3, 5]],
	"orbit": [[4, 3, 2, 1, 0, 7, 6, 5]],
	"handover": [[5, 6, 7, 3]],
	"lean": [[0, 1, 2, 3, 4], [8, 7, 6, 5, 2]],
	"rush": [[2, 1, 0, 4, 6], [8, 0, 3], [5, 0, 7]],
	"junction": [[0, 1, 2], [3, 2, 5, 8], [6, 7, 5, 4], [11, 8, 10, 9]],
	"ridge": [[2, 1, 0], [6, 5, 4, 3, 1]],
	"reserve": [[0, 7, 6, 5, 4, 3, 2, 1]],
	"relay": [[5, 1, 2, 7], [0, 1, 4], [3, 2, 6]],
	"tide": [[6, 2, 7], [5, 1, 0, 4], [3, 2, 1]],
	"strait": [[5, 4, 3, 1], [2, 1, 0], [6, 5, 7], [9, 3, 8]],
	"twins": [[2, 3, 0, 1], [5, 4, 2, 6]],
}

# 换乘中心按站点下标、车厢按线路和列车下标定位。加车点用线路、区间和区间内比例，
# 区间 -1 表示直接按轨道弧长投放。和场景拖动测试共用同一份方案。
const EQUIPMENT := {
	"crossing": [],
	"orbit": [["train", 0, 3, 0.54]],
	"handover": [["train", 0, 3, 0.32], ["carriage", 0, 1]],
	"lean": [],
	"rush": [["interchange", 0], ["train", 0, 3, 0.1], ["carriage", 0, 0], ["carriage", 1, 0]],
	"junction": [["interchange", 5], ["express", 3, -1, 762], ["carriage", 1, 0], ["carriage", 2, 0]],
	"ridge": [["carriage", 1, 0]],
	"reserve": [["train", 0, -1, 728], ["carriage", 0, 0], ["carriage", 0, 1]],
	"relay": [["interchange", 1], ["interchange", 2], ["carriage", 0, 0]],
	"tide": [["interchange", 1], ["carriage", 0, 0], ["carriage", 1, 0]],
	"strait": [["interchange", 3], ["carriage", 0, 0], ["carriage", 1, 0]],
	"twins": [["interchange", 2], ["carriage", 0, 0], ["carriage", 1, 0]],
}


static func run(h: TestHarness) -> void:
	for key in DispatchPuzzles.IDS:
		_solution(h, key)
	_test_restrictions(h)
	_test_groups(h)
	_test_coverage(h)


static func _setup(key: String) -> Simulation:
	var level := LevelData.new()
	DispatchPuzzles.new(key).configure(level)
	var net := MetroNetwork.new(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = 48201 + DispatchPuzzles.IDS.find(key)
	var sim := Simulation.new(net, level, rng)
	sim.mission.populate(net)
	sim.ops.generated = net.total_waiting()
	return sim


static func placement(net: MetroNetwork, item: Array) -> Vector2:
	if item[0] == "interchange":
		return net.stations[item[1]].pos
	var track := net.lines[item[1]]
	var index: int = item[2]
	if item[0] == "carriage":
		return track.geometry.sample(track.trains[index].dist).origin
	var dist := float(item[3])
	if index >= 0:
		var stops := track.geometry.stop_offsets
		var end := stops[index + 1] if index + 1 < stops.size() else track.geometry.total_length
		dist = lerpf(stops[index], end, dist)
	return track.geometry.sample(dist).origin


static func _equip(sim: Simulation, item: Array) -> bool:
	var net := sim.network
	var point := placement(net, item)
	match item[0]:
		"interchange": return sim.place_interchange(net.stations[item[1]])
		"carriage": return sim.place_carriage(point)
	return sim.place_train(net.lines[item[1]], point, item[0] == "express")


static func _solution(h: TestHarness, key: String) -> void:
	h.section("dispatch/" + key)
	var sim := _setup(key)
	var net := sim.network
	var spec := sim.mission.spec
	var cfg := RunConfig.from_key("puzzle_" + key)
	h.check(cfg.is_puzzle() and cfg.title() == sim.mission.title(), "关卡键和标题")
	for st in net.stations:
		h.check(not net.is_point_in_water(st.pos), "站点在陆地上")
	for path in ROUTES[key]:
		var line := net.create_line()
		for i in path:
			line.stops.append(net.stations[i])
		if key in ["orbit", "reserve", "twins"]:
			line.is_loop = true
			line.loop_seam_station_id = line.stops[0].id
		var budget := net.planning_budget(line)
		var plan := net.plan_route(line.stops, line.is_loop, {}, budget, range(line.segment_count()))
		h.check(plan.allowed(budget) and sim.build_track(line, plan), "实际规划、支付并建造")
		line.rebuild()
		net.touch()
	h.check(net.lines.size() <= sim.level.start_lines, "不超线路预算")
	h.check(net.available_works().x >= 0 and net.available_works().y >= 0, "不超桥隧预算")
	for track in net.lines:
		h.eq(net.line_survey(track).blocked_index, -1, "参考路线避开禁建区")
	sim._auto_assign_new_lines()
	for item in EQUIPMENT[key]:
		h.check(_equip(sim, item), "布置库存 " + str(item))
	var m := sim.mission
	m.refresh(net)
	h.eq(m.condition, "", "发车前已满足结构限制")
	h.check(m.awards[1] < m.awards[0] and m.awards[0] < spec.time, "星级要求严格递增")
	h.eq(m.rating(m.awards[1]), 3, "三星含截止时刻")
	h.eq(m.rating(m.awards[1] + Simulation.STEP), 2, "超过三星时刻一帧为二星")
	h.eq(m.rating(m.awards[0]), 2, "二星含截止时刻")
	h.eq(m.rating(m.awards[0] + Simulation.STEP), 1, "超过二星时刻一帧为一星")
	for i in (int(spec["time"]) + 1) * 60:
		sim.tick(Simulation.STEP)
		if sim.is_over:
			break
	print("PUZZLE %s   t=%.1f   trips=%d/%d   stars=%d" % [
		key, sim.elapsed, sim.mission.progress, spec["goal"], sim.mission.stars])
	h.check(sim.mission.won and sim.is_over, "参考方案可运营达标")
	h.eq(m.stars, 3, "参考方案可拿三星")
	h.eq(m.commuting, m.quota, "所有定向客已送达")
	h.eq(m.next_group(), -1, "无遗留待发批次")
	for i in m.waves.size():
		h.eq(m.arrived[i], m.waves[i][3], "批次送达满额")
	h.check(m.stable >= m.HOLD - 0.00001, "全网维持 8 秒")
	h.check(not sim.week_pending, "关卡不会弹周卡")


static func _test_restrictions(h: TestHarness) -> void:
	h.section("dispatch/limits")
	var sim := _setup("lean")
	for i in 3:
		var line := sim.network.create_line()
		line.add_stop(sim.network.stations[i])
		line.add_stop(sim.network.stations[i + 1])
		sim.network.touch()
	sim.tick(Simulation.STEP)
	sim.mission.count_delivery(0)
	h.eq(sim.mission.progress, 0, "超支送达不计")
	var orbit := _setup("orbit")
	var open := orbit.network.create_line()
	for st in orbit.network.stations:
		open.add_stop(st)
	orbit.network.touch()
	orbit.tick(Simulation.STEP)
	orbit.mission.count_delivery(0)
	h.eq(orbit.mission.progress, 0, "没有闭环不计")
	orbit.elapsed = float(orbit.mission.spec["time"])
	orbit.tick(Simulation.STEP)
	h.check(orbit.is_over and orbit.mission.timed_out and not orbit.mission.won, "超时失败")
	var service := _setup("crossing")
	for path in ROUTES["crossing"]:
		var line := service.network.create_line()
		for i in path:
			line.add_stop(service.network.stations[i])
		service.network.touch()
	service.tick(Simulation.STEP)
	h.check(service.mission.stable > 0.0, "全线配车后开始累计达标时间")
	var train := service.network.lines[0].trains[0]
	train.relocating = true
	service.mission.refresh(service.network)
	h.eq(service.mission.stable, 0.0, "唯一列车调离时重置达标时间")
	train.relocating = false
	service.mission.refresh(service.network)
	h.eq(service.mission.condition, "", "恢复运营后重新计时")
	service.mission.count_delivery(-1)
	h.eq(service.mission.progress, 0, "撤线清客不算任务运量")
	var rush := _setup("rush")
	var count := rush.network.total_waiting()
	for second in [19, 20, 21, 45, 46]:
		rush.elapsed = second
		rush.mission.tick(rush, Simulation.STEP)
		var extra := 0 if second < 20 else (8 if second < 45 else 16)
		h.eq(rush.network.total_waiting(), count + extra, "散场人群只在 20 秒和 45 秒出现")


static func _test_groups(h: TestHarness) -> void:
	h.section("dispatch/groups")
	for i in DispatchPuzzles.IDS.size():
		var m := DispatchPuzzles.new(DispatchPuzzles.IDS[i])
		h.eq(m.quota > 0, i >= 4, "前四关练基本功，从第五关开始定向接送")
		var last := 0
		for batch in m.waves:
			h.check(last <= batch[0] and batch[0] < m.awards[1], "批次依次进站且早于三星时限")
			h.check(batch[1] != batch[2] and batch[3] > 0, "起终点不同且有人出行")
			last = batch[0]
	var sim := _setup("tide")
	var net := sim.network
	for path in ROUTES["tide"]:
		var track := net.create_line()
		for id in path:
			track.add_stop(net.stations[id])
	net.touch()
	sim._auto_assign_new_lines()
	var m := sim.mission
	h.eq(m.quota, 18, "通勤三批合计十八人")
	h.eq(m.next_group(), 0, "首批预告")
	sim.elapsed = 15 - Simulation.STEP
	m.tick(sim, Simulation.STEP)
	h.eq(net.total_waiting(), 0, "尚未到发客时刻")
	sim.elapsed = 15.0
	m.tick(sim, Simulation.STEP)
	h.eq(net.total_waiting(), 6, "首批六人同帧进站")
	h.eq(m.next_group(), 1, "第二批预告")
	var special := net.stations[0].waiting[0]
	h.eq(special.destination_id, net.stations[3].id, "目的站不是同形任意站")
	m.count_delivery(0, special, net.stations[0])
	h.eq(m.commuting, 0, "同形但站号不符不计送达")
	h.eq(m.progress, 0, "误投不计入总人数")
	m.count_delivery(0, special, net.stations[3])
	h.eq(m.arrived[0], 1, "送至目标站才计入对应批次")
	h.eq(m.progress, 1, "定向客也计入总人数")
	m.count_delivery(-1, special, net.stations[3])
	h.eq(m.commuting, 1, "改线清客重复通知不重复计入批次")
	var rescued := net.stations[0].waiting[1]
	m.count_delivery(-1, rescued, net.stations[3])
	h.eq(m.commuting, 2, "改线时已到达目标站的乘客可以结清批次")
	h.eq(m.progress, 1, "清客不额外增加列车运量")
	sim.elapsed = 70.0
	m.tick(sim, Simulation.STEP)
	h.eq(sim.ops.generated, 18, "跨越两次发客时间也不漏发")
	h.eq(m.next_group(), 0, "全部进站后回到尚未完成的批次")
	m.progress = m.spec.goal
	m.stable = m.HOLD
	sim.elapsed = m.spec.time
	m.tick(sim, Simulation.STEP)
	h.check(m.timed_out and not m.won and m.stars == 0, "总人数已达标仍须完成定向任务")
	h.check(m.issue().contains("01") and m.issue().contains("04"), "超时指出缺失的起终点")


static func _test_coverage(h: TestHarness) -> void:
	h.section("dispatch/coverage")
	var sim := _setup("crossing")
	var first := sim.network.create_line()
	for i in 3:
		first.add_stop(sim.network.stations[i])
	sim.network.touch()
	sim.tick(Simulation.STEP)
	sim.mission.count_delivery(first.id)
	h.eq(sim.mission.condition, "network", "只接通一侧不能计分")
	h.eq(sim.mission.progress, 0, "不允许局部刷送达")
	var old := DispatchPuzzles.new("workshop", DispatchPuzzles.SPECS.crossing.duplicate(true))
	old.refresh(sim.network)
	old.count_delivery(first.id)
	h.eq(old.progress, 1, "MT12 分享关保留旧的有效运量规则")
	h.eq(old.awards, [95, 81], "MT12 保留提前 10、24 秒的星级算法")
	var twins := _setup("twins")
	for ids in [[0, 1, 2, 3], [4, 5, 6, 2, 3]]:
		var route := twins.network.create_line()
		for i in ids:
			route.add_stop(twins.network.stations[i])
		route.is_loop = true
		route.rebuild()
	twins.network.touch()
	twins.tick(Simulation.STEP)
	h.eq(twins.mission.condition, "center", "两座换乘站无法规避末关的 03 站要求")
	h.eq(twins.mission.stable, 0.0, "违规双环不累计达标时长")
