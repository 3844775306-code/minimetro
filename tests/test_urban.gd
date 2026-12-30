extends RefCounted
## P6：工程款仅在已采用的轨道上结算；设施、班次和开发度均可续局。

const K := Shape.Kind

static func run(h: TestHarness) -> void:
	_engineering(h)
	_upgrades(h)
	_growth(h)
	_patterns(h)
	_peaks(h)
	_camera(h)
	_forecast(h)
	_save(h)
	_classic(h)


static func _make(dev := true) -> Simulation:
	var lvl := LevelData.new()
	lvl.development_mode = dev
	lvl.city_id = "paper"
	lvl.endless = true
	lvl.start_coins = 200 if dev else 0
	lvl.start_trains = 4
	lvl.start_interchanges = 1
	lvl.start_tunnels = 2
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	var sim := Simulation.new(MetroNetwork.new(lvl), lvl, rng)
	sim.auto_spawn = false
	return sim


static func _prepare(sim: Simulation) -> MetroLine:
	var net := sim.network
	var line := net.create_line()
	var shapes := [K.CIRCLE, K.TRIANGLE, K.SQUARE, K.STAR]
	for i in 4:
		line.add_stop(net.add_station(Vector2(300 + i * 300, 550), shapes[i]))
	net.touch()
	sim._auto_assign_new_lines()
	return line


static func _edit(sim: Simulation) -> LineEditor:
	var ed := LineEditor.new()
	ed.setup(sim.network, sim.level)
	ed.simulation = sim
	return ed


static func _engineering(h: TestHarness) -> void:
	h.section("p6/engineering")
	var sim := _make()
	var net := sim.network
	var ed := _edit(sim)
	var a := net.add_station(Vector2(260, 400), 0)
	var b := net.add_station(Vector2(1060, 400), 1)
	var c := net.add_station(Vector2(1800, 400), 2)
	sim.level.rivers.assign([PackedVector2Array([Vector2(520, 0), Vector2(590, 0), Vector2(590, 1200), Vector2(520, 1200)])])
	sim.level.mountain_zones.assign([PackedVector2Array([Vector2(800, 10), Vector2(900, 10), Vector2(900, 1100), Vector2(800, 1100)])])
	var plan := net.route_survey([a, b], false, {})
	h.eq(sim.construction_value(plan), 9, "8 公里 + 一桥一隧")
	sim.level.city_id = "chongqing"
	h.eq(sim.construction_value(plan), 11, "重庆隧道施工费更高")
	sim.level.city_id = "paper"
	var notices := []
	ed.toast_requested.connect(func(t: String): notices.append(t))
	sim.coins = 8
	ed.begin_gesture(a.pos)
	ed.move_gesture(b.pos)
	ed.end_gesture(b.pos)
	h.check(net.lines.is_empty() and sim.coins == 8 and not notices.is_empty(), "缺款拒绝并提示，资源和历史未变")
	h.check(net.used_works() == Vector2i.ZERO and ed._undo.is_empty(), "无失败残留")
	sim.coins = 200
	ed.begin_gesture(a.pos)
	ed.move_gesture(b.pos)
	ed.cancel_gesture()
	h.eq(sim.coins, 200, "取消手势不扣款")
	h.check(sim.ops.spent == 0 and sim.ops.week.construction == 0, "取消同步还原净建设支出")
	ed.begin_gesture(a.pos)
	ed.move_gesture(b.pos)
	ed.end_gesture(b.pos)
	var line := net.lines[0]
	h.eq(line.capital, 9, "成功才占用工程款")
	var invalid := net.plan_waypoint(line, 0, Vector2(-8, 420))
	h.check(not sim.build_track(line, invalid), "越界途经点不能提交空方案")
	h.eq(net.line_survey(line).path.points, plan.path.points, "拒绝越界后原轨道不变")
	h.eq(sim.coins, 191, "建设扣款")
	h.eq(sim.ops.week.construction, 9, "周报入账")
	ed.begin_gesture(line.geometry.handle_position(false))
	ed.move_gesture(c.pos)
	ed.end_gesture(c.pos)
	h.eq(sim.coins, 188, "延伸只补差价")
	ed.undo()
	h.eq(sim.coins, 191, "撤销退还差价")
	ed.redo()
	h.eq(sim.coins, 188, "重做再次补差")
	ed.delete_line(line)
	h.eq(sim.coins, 200, "整线拆除返还已付工程款")
	sim.coins = 2
	ed.undo()
	h.check(net.lines.is_empty() and sim.coins == 2 and not ed._undo.is_empty(), "无力重建不透支，撤销记录仍在")
	sim.coins = 200
	ed.undo()
	h.eq(sim.coins, 188, "有钱后恢复工程")
	h.eq(net.lines[0].capital, 12, "恢复原实付价值")
	var save := NetworkCheckpoint.capture(sim, RunConfig.development(), CityMaps.get_city("paper"), 53, 1.0)
	save.version = 3
	save.lines[0].erase("capital")
	var old := _make()
	h.check(NetworkCheckpoint.restore(old, save), "既有轨道无需补缴")
	var existing := old.network.lines[0]
	h.eq(existing.capital, 0, "旧档无虚构本金")
	old.cancel_line(existing)
	h.eq(old.coins, 188, "旧线删除不会刷钱")
	ed.free()


static func _upgrades(h: TestHarness) -> void:
	h.section("p6/stations")
	var sim := _make()
	var line := _prepare(sim)
	var st := line.stops[0]
	h.check(sim.upgrade_station(st, "platform"), "建站台")
	h.check(sim.upgrade_station(st, "transfer"), "提换乘效率")
	h.check(sim.upgrade_station(st, "capacity"), "扩建候车厅")
	h.eq(st.platforms, 2, "两站台")
	h.eq(st.capacity, 10, "扩建增加四个位置")
	h.near(st.service_interval(), 0.4, 0.001, "通道缩短上下车时间")
	h.check(sim.place_interchange(st) and st.is_hub() and st.capacity == 16, "换乘中心和扩建叠加")
	h.near(st.service_interval(), 0.24, 0.001, "换乘中心加成可叠加")
	h.eq(sim.coins, 154, "三类升级扣费正确")
	h.eq(sim.ops.week.construction, 46, "设施计入周报")
	for i in 6:
		st.waiting.append(Passenger.new(line.stops[1].shape))
	sim.tick(Simulation.STEP)
	h.eq(line.trains[0].riders.size(), 2, "两站台同时处理两人")
	h.near(line.trains[0].dwell_left, 0.72, 0.001, "六人分三批完成")
	for item in ["platform", "transfer", "capacity"]:
		h.check(sim.upgrade_station(st, item), item + " 可二次升级")
		var balance := sim.coins
		h.check(not sim.upgrade_station(st, item) and sim.coins == balance, item + " 满级不扣款")
	sim.coins = 0
	h.check(not sim.upgrade_station(line.stops[1], "capacity"), "余额不足拒绝升级")
	h.check(not sim.upgrade_station(Station.new(), "capacity"), "不会升级网络外车站")


static func _growth(h: TestHarness) -> void:
	h.section("p6/districts")
	var sim := _make()
	var line := _prepare(sim)
	var outer := sim.network.add_station(Vector2(1700, 750), K.STAR)
	for i in 60 * 40:
		sim.tick(Simulation.STEP)
	for i in 4:
		h.eq(line.stops[i].district, i, "形成对应功能分区 %d" % i)
		h.check(line.stops[i].development >= 20, "有服务的站区成长 %d" % i)
	h.eq(outer.district, -1, "无服务的站尚未形成成熟站区")
	var a := line.stops[0]
	var before := a.development
	var weights := sim.Districts.local_weights({K.CIRCLE: 1.0, K.TRIANGLE: 1.0}, a)
	h.check(weights[K.CIRCLE] > weights[K.TRIANGLE], "附近更容易出现同类地标")
	h.check(not weights.has(K.DIAMOND), "不提前解锁稀有地标")
	h.check(sim.Districts.origin_factor(a, 8.0, false, 1) > 1.0, "成熟住宅区带来通勤需求")
	var anchors := 0
	for i in 60:
		var focus := sim.Districts.anchor(sim.network, sim.rng)
		if focus != null and focus != outer:
			anchors += 1
	h.check(anchors >= 15, "优先选择已运营的站区")
	for i in 8:
		a.waiting.append(Passenger.new(1))
	sim.Districts.grow(sim.network, sim.elapsed, -1)
	h.check(a.development - before < 0.5, "过载时开发放缓")


static func _patterns(h: TestHarness) -> void:
	h.section("p6/patterns")
	var sim := _make()
	var line := _prepare(sim)
	var a := line.stops[0]
	var b := line.stops[1]
	var c := line.stops[2]
	var d := line.stops[3]
	var original := line.trains[0]
	h.check(sim.set_service(line, "rapid"), "采用隔站快车")
	h.check(not line.limited(original) and not line.skips(original, 1), "只有一车时保证站站停")
	sim.place_train(line, a.pos)
	var fast := line.trains[1]
	h.check(line.limited(fast) and line.skips(fast, 1) and not line.skips(fast, 2), "第二辆车隔站停")
	h.check(not sim.toggle_skip(line, a) and not sim.toggle_skip(line, d), "端点不可跳停")
	h.check(sim.toggle_skip(line, c) and line.service == "custom", "自选跳停")
	h.check(line.skips(fast, 2) and not line.skips(fast, 1), "跳停表只影响快车")
	h.check(sim.place_interchange(c) and not line.skips(fast, 2), "新枢纽自动恢复停靠")
	sim.routing.rebuild(sim.network, true)
	var previous := sim.routing.board_cost(a.id, d.shape)
	h.check(sim.toggle_skip(line, b), "跳过普通站")
	sim.routing.rebuild(sim.network, true)
	h.check(sim.routing.board_cost(a.id, d.shape) < previous, "跳停缩短长途估计时间和发车间隔")
	var local_target := Passenger.new(b.shape)
	local_target.destination_id = b.id
	h.check(not sim._passenger_should_board(fast, line, a, local_target, b.id), "快车不会接走需要在跳过的站下车的人")
	h.check(sim._passenger_should_board(original, line, a, local_target, b.id), "慢车仍可到达")
	h.check(sim._passenger_should_board(fast, line, a, Passenger.new(d.shape), b.id), "远途乘客可上快车")
	b.waiting.append(Passenger.new(d.shape))
	fast.target_index = 1
	h.check(not sim._need_stop(fast, line), "实际运行跳站，不接普通站等待乘客")
	fast.riders.append(local_target)
	h.check(sim._need_stop(fast, line), "临时改表会保护已在车上乘客的目的地")
	fast.riders.clear()
	h.check(sim.set_service(line, "local") and not line.skips(fast, 1), "恢复全部停站")
	var cross := sim.network.create_line()
	cross.add_stop(b)
	cross.add_stop(c)
	sim.network.touch()
	h.check(not sim.toggle_skip(line, b), "换乘站不可跳过")


static func _peaks(h: TestHarness) -> void:
	h.section("p6/peak")
	var sim := _make()
	var line := _prepare(sim)
	var initial := sim.total_trains_owned()
	h.check(sim.set_peak_service(line, true), "启用加班车")
	sim.tick(Simulation.STEP)
	h.eq(line.trains.size(), 2, "工作日早高峰加班")
	var extra := line.trains[1]
	h.check(extra.peak_extra and extra.dist > 500.0, "从远端发车")
	h.eq(sim.total_trains_owned(), initial, "加班车实际占库存")
	h.check(not sim.request_train_relocation(extra, line, line, line.stops[0].pos), "加班车不能被手动拖走")
	for i in 35:
		sim.tick(Simulation.STEP)
	h.eq(line.trains.size(), 2, "同一高峰不会无限加车")
	extra.riders.append(Passenger.new(line.stops[0].shape))
	extra.carriages = 1
	extra.refresh_capacity()
	sim.elapsed = 3.1
	sim.tick(Simulation.STEP)
	h.check(extra.relocating and line.trains.has(extra), "平峰后开往下一站")
	var capture := NetworkCheckpoint.capture(sim, RunConfig.development(), CityMaps.get_city("paper"), 53, 1.0)
	var copy := _make()
	h.check(NetworkCheckpoint.restore(copy, capture), "回库途中可以续局")
	# 第一个平峰窗口只有 6.5 秒，观察时刻必须早于傍晚再次加班。
	for i in 60 * 5:
		sim.tick(Simulation.STEP)
		copy.tick(Simulation.STEP)
	h.eq(line.trains.size(), 1, "靠站清客后退车")
	h.eq(sim.total_trains_owned(), initial, "加班回库车数守恒")
	h.eq(sim.inventory_carriages, 1, "加班车车厢返还")
	h.eq(sim.delivered + sim.network.total_waiting() + line.trains[0].riders.size(), 1, "清客无损")
	h.eq(sim.inventory_trains, copy.inventory_trains, "回库读档一致")
	sim.elapsed = 11.0
	sim.tick(Simulation.STEP)
	h.eq(line.trains.size(), 2, "晚高峰恢复加车")
	sim.set_peak_service(line, false)
	for i in 60 * 7:
		sim.tick(Simulation.STEP)
	h.eq(line.trains.size(), 1, "停用后不再加车")
	sim.elapsed = 121.0
	sim.set_peak_service(line, true)
	sim.tick(Simulation.STEP)
	h.eq(line.trains.size(), 1, "周末不加通勤班次")
	sim.inventory_trains = 0
	sim.elapsed = 1.0
	sim.tick(Simulation.STEP)
	h.eq(line.trains.size(), 1, "无库存时不凭空造车")


static func _camera(h: TestHarness) -> void:
	h.section("p6/camera")
	for zoom in [-1.0, 1.83]:
		var sim := _make()
		_prepare(sim)
		sim.current_camera_zoom = zoom
		var snap := NetworkCheckpoint.capture(sim, RunConfig.development(), CityMaps.get_city("paper"), 53, 1.0)
		var copy := _make()
		h.check(NetworkCheckpoint.restore(copy, snap), "恢复镜头")
		h.eq(copy.current_camera_zoom, zoom, "保留自动视野和实际相机的差别")
		for run in [sim, copy]:
			run.network.add_station(Vector2(920, 700), K.CIRCLE)
		h.eq(copy.spawn_world_rect(), sim.spawn_world_rect(), "新站出现后生成范围一致")
		h.eq(copy.visible_world_rect(), sim.visible_world_rect(), "新站出现后显示范围一致")


static func _forecast(h: TestHarness) -> void:
	h.section("p6/forecast")
	var sim := _make()
	var line := _prepare(sim)
	sim.tick(Simulation.STEP)
	var train := line.trains[0]
	var before := sim.routing.board_cost(0, K.STAR)
	for i in 5:
		train.riders.append(Passenger.new(K.STAR))
	var snap := NetworkCheckpoint.capture(sim, RunConfig.development(), CityMaps.get_city("paper"), 53, 1.0)
	var other := _make()
	h.check(NetworkCheckpoint.restore(other, snap), "两次估算之间读档")
	h.eq(other._forecast_at, sim._forecast_at, "估算时钟同步")
	h.near(other.routing.board_cost(0, K.STAR), before, 0.0001, "读档未提前更新载客率")
	for i in 182:
		sim.tick(Simulation.STEP)
		other.tick(Simulation.STEP)
	h.check(other.routing.board_cost(0, K.STAR) > before, "定时重算后使用新的载客率")
	h.eq(other.routing.board_cost(0, K.STAR), sim.routing.board_cost(0, K.STAR), "恢复后估算一致")
	snap.lines[0].trains[0].forecast_riders = -1
	h.check(not NetworkCheckpoint.valid(snap), "拒绝负载客数")
	snap.lines[0].trains[0].forecast_riders = 0
	snap.forecast_at = INF
	h.check(not NetworkCheckpoint.valid(snap), "拒绝无效估算时刻")


static func _save(h: TestHarness) -> void:
	h.section("p6/restore")
	var sim := _make()
	var line := _prepare(sim)
	sim.upgrade_station(line.stops[1], "capacity")
	sim.upgrade_station(line.stops[0], "platform")
	sim.upgrade_station(line.stops[0], "transfer")
	sim.place_train(line, line.stops[2].pos)
	sim.toggle_skip(line, line.stops[1])
	sim.set_peak_service(line, true)
	for i in 60 * 26:
		sim.tick(Simulation.STEP)
	var cfg := RunConfig.development()
	var city := CityMaps.get_city("paper")
	var snap: Dictionary = bytes_to_var(var_to_bytes(NetworkCheckpoint.capture(sim, cfg, city, 53, 1.0)))
	var other := _make()
	if not NetworkCheckpoint.restore(other, snap):
		h.check(false, "新版经营存档无效")
		return
	var restored := other.network.lines[0]
	h.check(restored.service == line.service and restored.skip_ids == line.skip_ids, "自选停站表保留")
	h.check(restored.peak_enabled and restored.trains.size() == 3, "高峰加班车保留")
	h.eq(restored.stops[1].capacity, 10, "扩建保留")
	h.eq(restored.stops[0].platforms, 2, "站台数保留")
	h.eq(restored.stops[0].transfer_level, 1, "换乘等级保留")
	h.eq(restored.stops[0].development, line.stops[0].development, "开发度保留")
	h.eq(restored._traffic, line._traffic, "热力图的近 30 秒发车记录保留")
	for i in 60 * 30:
		sim.tick(Simulation.STEP)
		other.tick(Simulation.STEP)
	var now := NetworkCheckpoint.capture(sim, cfg, city, 53, 1.0)
	var then := NetworkCheckpoint.capture(other, cfg, city, 53, 1.0)
	now.erase("saved_at")
	then.erase("saved_at")
	h.eq(now, then, "跨高峰的续局与连续运行结果一致")
	for row in [["service","unknown"], ["capital",-1], ["skip_ids", PackedInt32Array([44])], ["traffic", {2:[Vector3(NAN,1,1)]}]]:
		var broken := snap.duplicate(true)
		broken.lines[0][row[0]] = row[1]
		h.check(not NetworkCheckpoint.valid(broken), "拒绝非法调度字段 " + row[0])
	var wrong := snap.duplicate(true)
	wrong.stations[0].platforms = 0
	h.check(not NetworkCheckpoint.valid(wrong), "拒绝零站台")


static func _classic(h: TestHarness) -> void:
	h.section("p6/classic")
	var sim := _make(false)
	var line := _prepare(sim)
	h.check(not sim.set_service(line, "rapid") and not sim.set_peak_service(line, true), "经典模式没有经营调度")
	h.check(not sim.upgrade_station(line.stops[0], "capacity"), "经典不买永久设施")
	h.eq(sim.construction_value(sim.network.line_survey(line)), 0, "经典修路不收费")
	for i in 2500:
		sim.tick(Simulation.STEP)
	h.eq(line.stops[0].development, 0.0, "经典不解锁发展区")
