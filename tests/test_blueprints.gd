extends RefCounted
const Work := preload("res://data/workshop.gd")
const Plan := preload("res://input/network_plan.gd")
const Planner := preload("res://model/route_planner.gd")


static func _world() -> Simulation:
	var level := Work.terrain("wuhan")
	level.development_mode = true
	level.start_coins = 120
	level.start_lines = 5
	level.start_bridges = 5
	level.start_tunnels = 3
	var net := MetroNetwork.new(level)
	for pt in Work.create("wuhan", true).stops:
		net.add_station(Vector2(pt[0],pt[1]), pt[2])
	return Simulation.new(net, level, RandomNumberGenerator.new())


static func _time(plan: TerrainSurvey, level: LevelData) -> float:
	return Routing.journey_seconds(Routing.leg_seconds(plan.path, level, plan))


static func run(h: TestHarness) -> void:
	_coverage(h)
	_candidates(h)
	_transactions(h)
	_drag(h)


static func _coverage(h: TestHarness) -> void:
	h.section("workshop/coverage")
	for city in CityMaps.all():
		if city.is_custom:
			continue
		var d := Work.create(city.id, true)
		h.check(Work.play_error(d) == "", "默认资源可以开局 " + city.id)
	var draft := Work.create("wuhan", true)
	draft.bridges = 0
	draft.tunnels = 0
	var warning := Work.coverage(draft)
	h.eq(warning.get("groups"), PackedInt32Array([0,0,0,1,1,1,1,1]), "武汉两岸 3+5")
	h.eq(warning.get("need"), 1, "跨江至少一桥")
	h.check(Work.play_error(draft) != "", "不能误开无桥死局")
	h.check(Work.validated(draft) != {}, "未完成草稿仍可保存")
	draft.bridges = 1
	h.eq(Work.play_error(draft), "", "增加一桥后不拦截")
	draft.rule = "loop"
	h.eq(Work.coverage(draft).get("need"), 2, "环线必须回到本岸")
	var level := LevelData.new()
	var wall := PackedVector2Array([Vector2(900, -100), Vector2(920, -100),
		Vector2(920, 1300), Vector2(900, 1300)])
	level.mountain_zones = [wall]
	h.eq(Work.coverage(draft, level).get("kind"), "hill", "贯通山体")
	level.restricted_zones = [wall]
	h.eq(Work.coverage(draft, level).get("kind"), "zone", "禁建带切断")
	draft.puzzle = false
	h.eq(Work.coverage(draft, level), {}, "创作沙盒不限制连通性")


static func _candidates(h: TestHarness) -> void:
	h.section("plans/choices")
	var sim := _world()
	var net := sim.network
	var planner := Planner.new(net)
	var stops: Array[Station] = [net.stations[0], net.stations[2], net.stations[3], net.stations[7]]
	var routes := planner.compare(stops, false, {}, {}, net.planning_budget(), range(3))
	h.eq(routes.size(), 3, "返回三个准则")
	if routes.size() != 3:
		return
	for i in 3:
		var trial := routes[i]
		h.check(trial.allowed(net.available_works()), "整条线路圆角后合法")
		h.check(trial.path.total_length >= routes[0].path.total_length - 0.01, "最短实际里程")
		h.check(trial.water.size() + trial.tunnels.size() >= routes[1].water.size() + routes[1].tunnels.size(), "最少工程")
		h.check(_time(trial, net.level) >= _time(routes[2], net.level) - 0.001, "最快按弯道里程估算")
	h.check(routes[0].path.points != routes[2].path.points and routes[1].path.points != routes[0].path.points, "武汉四站三个真实不同走向")
	var limited := planner.compare(stops, false, {}, {}, Vector2i(1, 0), range(3))
	h.check(limited.size() == 3 and limited[0].cost() == Vector2i(1,0), "只有一桥时全线共同分配")
	h.eq(planner.compare(stops, false, {}, {}, Vector2i.ZERO, range(3)).size(), 0, "无桥不生成跨岸可建候选")
	var ring := planner.compare(stops, true, {}, {}, Vector2i(9, 5), range(4))
	h.check(ring.size() == 3 and ring[0].path.is_loop_geometry and ring[2].path.points[0] == ring[2].path.points[-1], "环线接缝也参与规划")
	var locked := planner.compare(stops, false, routes[1].flips, routes[1].detours, Vector2i(9,5), [2])
	h.check(locked.size() == 3, "保留旧走向只规划新增段")
	for route in locked:
		for key in ["0>2", "2>3"]:
			h.eq(route.flips.has(key), routes[1].flips.has(key), "保留旧折向")
			h.eq(route.detours.get(key), routes[1].detours.get(key), "保留旧途经点")
	h.check(net.lines.is_empty() and sim.coins == 120, "试算没有副作用")


static func _transactions(h: TestHarness) -> void:
	h.section("plans/commit")
	var sim := _world()
	var net := sim.network
	var editor := LineEditor.new()
	editor.setup(net, net.level)
	editor.simulation = sim
	var state := sim.rng.state
	var version := net.version
	var bp := Plan.new(editor)
	for i in [0,2,3,7]:
		bp.visit(net.stations[i])
	bp.choose(Planner.ECONOMY)
	bp.adjust(1, 1)
	h.check(bp.add_route(), "第二条草稿")
	for i in [1,2,4]:
		bp.visit(net.stations[i])
	bp.shorten()
	bp.undo()
	h.eq(bp.current().stops.size(), 3, "蓝图内撤销")
	h.check(net.version == version and net.next_line_id == 0 and editor._undo.is_empty(), "预览不分配线号、不占撤销")
	sim.coins = 1
	h.check(bp.commit() != "" and net.lines.is_empty() and sim.coins == 1, "资金不足整网拒绝")
	sim.coins = 120
	for i in 5:
		bp.adjust(0, 1)
	h.check(bp.commit() != "" and net.reserve == Vector2i.ZERO, "预留不足不泄露变更")
	for i in 5:
		bp.adjust(0, -1)
	var cost := bp.balance()
	var works := bp.used()
	h.eq(bp.commit(), "", "通过校核后一次施工")
	h.check(net.lines.size() == 2 and editor._undo.size() == 1 and net.next_line_id == 2, "两条线一个事务")
	h.eq(sim.coins, 120 - cost, "报价实扣相同")
	h.eq(net.used_works(), works, "桥隧与报价一致")
	h.eq(sim.rng.state, state, "施工不消耗运营随机数")
	h.eq(net.reserve, Vector2i(0,1), "保留一条隧道")
	editor.undo()
	h.check(net.lines.is_empty() and sim.coins == 120, "整网一次撤销退费")
	editor.redo()
	h.check(net.lines.size() == 2 and sim.coins == 120-cost, "统一恢复")
	var data := NetworkCheckpoint.capture(sim, RunConfig.development(), CityMaps.get_city("wuhan"), 99, 1.0)
	h.check(NetworkCheckpoint.valid(data), "蓝图提交后可保存")
	var restored := _world()
	restored.network.stations.clear()
	restored.network.next_station_id = 0
	h.check(NetworkCheckpoint.restore(restored, data) and restored.network.reserve == net.reserve \
		and restored.network.strategy == net.strategy, "预留和偏好可续局")
	data.reserve = Vector2i(-1, 0)
	h.check(not NetworkCheckpoint.valid(data), "拒绝负数预留")
	data.erase("reserve")
	data.erase("strategy")
	h.check(NetworkCheckpoint.valid(data), "兼容旧存档")
	var deletion := Plan.new(editor)
	deletion.remove_route()
	h.check(deletion.commit().is_empty() and net.lines.size() == 1, "改造既有网")
	h.eq(sim.coins, 120 - sim.construction_total(), "撤线不能重复退款")
	var stale := Plan.new(editor)
	net.touch()
	h.check(not stale.commit().is_empty(), "外界已改线需重新校核")
	editor.free()


static func _drag(h: TestHarness) -> void:
	h.section("plans/drag")
	var sim := _world()
	var net := sim.network
	var editor := LineEditor.new()
	editor.setup(net, net.level)
	editor.simulation = sim
	editor.begin_gesture(net.stations[0].pos)
	for i in [2,3,7]:
		editor.move_gesture(net.stations[i].pos)
	editor.cycle_strategy()
	editor.cycle_strategy()
	h.check(editor.comparison.size() == 3 and net.strategy == Planner.ECONOMY, "拖线切换方案")
	h.eq(net.used_works(), Vector2i(1,0), "已经画下的三段共同重算")
	editor.cancel_gesture()
	h.check(net.lines.is_empty() and sim.coins == 120 and net.strategy == -1, "取消手势还原线路、余额及偏好")
	net.reserve = Vector2i(5,3)
	editor.begin_gesture(net.stations[0].pos)
	editor.move_gesture(net.stations[7].pos)
	editor.end_gesture(net.stations[7].pos)
	h.check(net.lines.is_empty() and sim.coins == 120, "普通拖线也不可占用预留工程")
	var test := net.create_line()
	test.add_stop(net.stations[0])
	var attempt := net.plan_route([net.stations[0],net.stations[7]], false, {}, net.available_works(test), [0])
	h.check(attempt.allowed(net.available_works(test)) and not sim.build_track(test, attempt),
		"实际施工也不能绕过预留校核")
	h.check(sim.coins == 120 and test.capital == 0, "预留拦截不收工程款")
	editor.free()
