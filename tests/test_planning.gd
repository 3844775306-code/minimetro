extends RefCounted
## 调度、手调走向和客流图的共用逻辑，不依赖渲染帧。

static func run(h: TestHarness) -> void:
	_routes(h)
	_spacing(h)
	_waypoints(h)
	_loop(h)


static func _sim(net: MetroNetwork) -> Simulation:
	var sim := Simulation.new(net, net.level, RandomNumberGenerator.new())
	sim.auto_spawn = false
	sim.auto_assign_lines = false
	return sim


static func _line(net: MetroNetwork, stops: Array) -> MetroLine:
	var line := net.create_line()
	line.stops.assign(stops)
	line.rebuild()
	net.touch()
	return line


static func _routes(h: TestHarness) -> void:
	h.section("planning/time")
	var net := MetroNetwork.new()
	var a := net.add_station(Vector2(250, 150), 0)
	var b := net.add_station(Vector2(500, 150), 1)
	var c := net.add_station(Vector2(750, 150), 2)
	var detour := _line(net, [a, c])
	var local := _line(net, [a, b, c])
	var via := net.plan_waypoint(detour, 0, Vector2(500, 1000))
	detour.set_routing(via)
	detour.rebuild()
	net.touch()
	var sim := _sim(net)
	sim.routing.rebuild(net)
	h.eq(sim.routing.next_for(a.id, c.shape).line, local.id, "两段短直线胜过一段长绕行")
	var express := _line(net, [a, c])
	sim.place_train(express, a.pos)
	sim.place_train(local, a.pos)
	sim.routing.rebuild(net, true)
	h.eq(sim.routing.next_for(a.id, c.shape).line, express.id, "相同里程时少停一站")
	var direct := express.trains[0]
	var passenger := Passenger.new(c.shape)
	h.check(sim._passenger_should_board(direct, express, a, passenger, c.id), "空车直达")
	for i in 5:
		direct.riders.append(Passenger.new(c.shape))
	h.check(not sim._passenger_should_board(direct, express, a, passenger, c.id), "挤满的直达车让位于空闲的慢车")
	local.trains[0].dist = 460.0
	local.trains[0].dir = -1
	h.check(sim._passenger_should_board(direct, express, a, passenger, c.id), "备选班次太远时愿意挤上车")
	h.check(not sim._passenger_should_board(local.trains[0], local, b, passenger, a.id), "不往回坐再换车")
	direct.dir = 1
	direct.stop_index = 0
	direct.target_index = 1
	express.record_departure(direct, 8.0)
	h.eq(express.traffic(0, 11.0), Vector2i(5, 6), "区间记录通过人数和可用座位")
	h.eq(express.traffic(0, 39.0), Vector2i.ZERO, "过期流量离开近 30 秒统计")


static func _spacing(h: TestHarness) -> void:
	h.section("planning/headway")
	var net := MetroNetwork.new()
	var a := net.add_station(Vector2(240, 200), 0)
	var b := net.add_station(Vector2(890, 200), 1)
	var line := _line(net, [a, b])
	var sim := _sim(net)
	for i in 3:
		sim.place_train(line, a.pos)
	h.near(sim.spacing_factor(line.trains[0], line), 1.0, 0.001, "同点投放首车先行")
	h.near(sim.spacing_factor(line.trains[1], line), 0.0, 0.001, "同点投放跟车等待")
	for i in 1080:
		sim.tick(Simulation.STEP)
	for i in 3:
		var first := line.trains[i]
		var second := line.trains[(i + 1) % 3]
		var cycle := line.geometry.total_length * 2.0
		var gap := fposmod(second.dist * second.dir - first.dist * first.dir, cycle)
		h.check(minf(gap, cycle - gap) >= 150.0, "车队在折返后仍保持间距 %d" % i)
	line.is_loop = true
	var c := net.add_station(Vector2(650, 450), 2)
	line.add_stop(c)
	line.trains[1].dir = -1
	line.trains[2].dir = -1
	line.trains[0].dir = 1
	h.near(sim.spacing_factor(line.trains[0], line), 1.0, 0.001, "环线反向车互不压速")


static func _waypoints(h: TestHarness) -> void:
	h.section("planning/waypoints")
	var net := MetroNetwork.new()
	var a := net.add_station(Vector2(300, 300), 0)
	var b := net.add_station(Vector2(900, 300), 1)
	var line := _line(net, [a, b])
	var editor := LineEditor.new()
	editor.setup(net, net.level)
	editor.simulation = _sim(net)
	var via := Vector2(580, 560)
	editor.begin_gesture(Vector2(570, 300))
	editor.move_gesture(via)
	var plan := editor._waypoint_plan()
	h.check(editor.plan_summary(line, plan).contains("0"), "建设预览列出资源用量")
	editor.end_gesture(via)
	h.eq(line.stops, [a, b], "途经点不增加停靠")
	h.eq(line.geometry.points, plan.path.points, "松手后轨道与预览完全一致")
	h.check(line.detours["0>1"].has(via), "手动设置的折点存入站对")
	var second := Vector2(805, 715)
	var last_leg := line.geometry.sample(line.geometry.total_length - 138.0).origin
	editor.begin_gesture(last_leg, true)
	editor.move_gesture(second)
	editor.end_gesture(second)
	h.check(line.detours["0>1"].has(second) and line.detours["0>1"].has(via), "Shift 追加途经点保留原有曲折")
	h.eq(line.stops.size(), 2, "多个途经点不产生停车动作")
	editor.undo()
	h.eq(line.geometry.points, plan.path.points, "撤销局部折点只退一步")
	editor.undo()
	h.check(line.detours.is_empty(), "撤销途经点")
	editor.begin_gesture(Vector2(570, 300))
	editor.move_gesture(Vector2(-100, 700))
	editor.end_gesture(Vector2(-100, 700))
	editor.redo()
	h.eq(line.geometry.points, plan.path.points, "无效编辑不破坏重做")
	editor.undo()
	editor.begin_gesture(Vector2(570, 300))
	editor.move_gesture(Vector2(620, 130))
	editor.end_gesture(Vector2(620, 130))
	h.check(editor._redo.is_empty(), "新编辑清除旧分支")
	var sim := editor.simulation
	sim.place_train(line, a.pos)
	line.trains[0].riders.append(Passenger.new(b.shape))
	editor.delete_line(line)
	h.check(net.lines.is_empty() and sim.inventory_trains == 3, "删除整条线路退车")
	h.eq(a.waiting.size() + b.waiting.size(), 1, "乘客回到车站")
	editor.undo()
	h.eq(net.lines[0].detours, line.detours, "撤销删除恢复完整走向")
	editor.redo()
	h.check(net.lines.is_empty() and sim.inventory_trains == 3, "重做删除不重复退款")
	for i in LineEditor.UNDO_LIMIT:
		editor._push_undo()
		editor._commit_undo()
	editor.begin_gesture(a.pos)
	editor.cancel_gesture()
	h.eq(editor._undo.size(), LineEditor.UNDO_LIMIT, "未完成的草稿不会挤掉最旧的撤销记录")
	editor.free()


static func _loop(h: TestHarness) -> void:
	h.section("planning/loop")
	var net := MetroNetwork.new()
	var a := net.add_station(Vector2(200, 200), 0)
	var b := net.add_station(Vector2(800, 200), 1)
	var c := net.add_station(Vector2(800, 800), 2)
	var d := net.add_station(Vector2(200, 800), 3)
	var line := _line(net, [a, b, c, d])
	line.is_loop = true
	line.loop_seam_station_id = a.id
	line.rebuild()
	net.touch()
	var editor := LineEditor.new()
	editor.setup(net, net.level)
	editor.begin_gesture(a.pos)
	editor.move_gesture(d.pos)
	editor.end_gesture(d.pos)
	h.eq(line.stops, [d, b, c, a], "拖动环线接缝站可跨首尾换序")
	h.check(line.is_loop, "换序保留闭合")
	editor.undo()
	h.eq(line.stops, [a, b, c, d], "撤销还原环线顺序")
	editor.begin_gesture(Vector2(200, 500))
	editor.move_gesture(Vector2(450, 550))
	editor.end_gesture(Vector2(450, 550))
	h.check(line.detours.has("3>0") and line.is_loop, "闭合区间也可手调")
	editor.free()
