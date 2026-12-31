extends RefCounted


static func run(h: TestHarness) -> void:
	_test_service(h)
	_test_accounts(h)
	_test_spending(h)
	_test_save(h)
	_test_motion_save(h)
	_test_pace(h)
	_test_city_rules(h)
	_test_thresholds(h)
	_test_large_queue(h)
	_test_conservation(h)


static func _test_spending(h: TestHarness) -> void:
	h.section("reports/ledger")
	var ops := Operations.new()
	ops.week.fleet = 50
	ops.week.construction = 12
	ops.week.maintenance = 14
	ops.close_week(8)
	h.eq(ops.spending(1).amount,50,"首周统计最大支出")
	ops.week.fleet = 52
	ops.week.construction = 46
	ops.week.maintenance = 19
	ops.close_week(100)
	h.eq(ops.spending(1).key,"construction","支出增加最多的项目和绝对最大值分开")
	h.eq(ops.spending(1).amount,34,"周报对照前一已结算周")
	h.check(not ops.spending(0).compared and ops.spending(0).amount==0,"半周不比较完整周支出")
	ops.week.maintenance = 22.7
	h.eq(ops.spending(0).amount,23,"当前周展示待付维护费")
	h.check(ops.spending(4).is_empty(),"没有历史记录时不推测")


static func _run(seed_value: int, city_id: String = "paper") -> Simulation:
	var level := LevelData.new()
	CityMaps.get_city(city_id).configure(level)
	level.development_mode = true
	level.start_coins = 180
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return Simulation.new(MetroNetwork.new(level), level, rng)


static func _test_service(h: TestHarness) -> void:
	h.section("report/diagnosis")
	var sim := _run(6)
	var net := sim.network
	var a := net.add_station(Vector2(400, 440), Shape.Kind.CIRCLE)
	var b := net.add_station(Vector2(800, 440), Shape.Kind.SQUARE)
	var c := net.add_station(Vector2(900, 640), Shape.Kind.TRIANGLE)
	for i in 6:
		a.waiting.append(Passenger.new(c.shape, 0.0, a.pos))
	var seed_before := sim.rng.state
	h.eq(ServiceReport.inspect(sim, a).cause, "unlinked", "未接入")
	var ab := net.create_line()
	ab.add_stop(a)
	ab.add_stop(b)
	net.touch()
	h.eq(ServiceReport.inspect(sim, a).cause, "idle", "已接入但没有列车")
	sim.place_train(ab, b.pos)
	h.eq(ServiceReport.inspect(sim, a).blocked, 6, "有列车但无可达目的地")
	var bc := net.create_line()
	bc.add_stop(b)
	bc.add_stop(c)
	net.touch()
	h.eq(ServiceReport.inspect(sim, a).cause, "disconnected", "不能沿空线换乘")
	sim.place_train(bc, c.pos)
	h.eq(ServiceReport.inspect(sim, a).cause, "interval", "有车且可达时诊断班次")
	h.check(ServiceReport.inspect(sim, a).eta > 0, "预计到站时间可用")
	a.last_full = sim.elapsed
	h.eq(ServiceReport.inspect(sim, a).cause, "full", "识别满载")
	h.eq(ServiceReport.busiest(net), a, "定位高压站")
	h.eq(ServiceReport.forecast(sim).size(), 25, "整日预测含起点")
	h.eq(sim.rng.state, seed_before, "诊断与预测不改变随机序列")
	sim.auto_assign_lines = false
	sim.auto_spawn = false
	h.check(sim.request_train_relocation(bc.trains[0], bc, ab, a.pos), "撤走唯一的换乘列车")
	h.eq(ServiceReport.inspect(sim, a).blocked, 6, "正在调走的车不算服务")
	sim.tick(Simulation.STEP)
	h.check(not sim.routing.has_route(a.id, c.shape), "乘客不会沿空线换乘")
	h.check(sim.place_train(bc, b.pos), "补上调走列车的空缺")
	sim.tick(Simulation.STEP)
	h.check(sim.routing.has_route(a.id, c.shape), "补车即恢复新路由")


static func _test_accounts(h: TestHarness) -> void:
	h.section("development/accounts")
	var sim := _run(12)
	sim.auto_spawn = false
	sim.level.week_seconds = 6.0
	sim._week_end_hour = 6.0
	var net := sim.network
	var a := net.add_station(Vector2(200, 200), Shape.Kind.CIRCLE)
	var b := net.add_station(Vector2(900, 200), Shape.Kind.TRIANGLE)
	var line := net.create_line()
	line.add_stop(a)
	line.add_stop(b)
	net.touch()
	sim.purchase("bridge")
	sim.purchase("carriage")
	h.eq(sim.ops.week.construction, 30, "桥隧记建设款")
	h.eq(sim.ops.week.fleet, 25, "车厢记车辆采购")
	for i in 45:
		sim._deliver(Passenger.new(b.shape, sim.elapsed, a.pos), b, line.id)
	sim.tick(Simulation.STEP)
	h.eq(sim.coins_earned, 135, "补贴不计入累计票款")
	h.eq(sim.ops.grants, 18, "达到运量目标发放一次奖励")
	h.eq(sim.ops.satisfaction(), 100, "及时送达")
	for i in 360:
		sim.tick(Simulation.STEP)
	h.eq(sim.ops.history.size(), 1, "每周自动出账")
	h.eq(sim.ops.history[0].paid, 6, "一车一线按周收取维护费")
	h.eq(sim.ops.grants, 18, "奖励不会重复领取")
	h.eq(sim.coins, 180 + 135 + 18 - 30 - 25 - 6, "收支平衡")
	h.eq(sim.ops.week.contract, 1, "下周切换服务目标")
	h.check(not sim.week_pending, "发展模式不会暂停选周卡")
	sim.coins = 0
	for i in 360:
		sim.tick(Simulation.STEP)
	h.eq(sim.coins, 0, "余额不足时不产生负数")
	h.eq(sim.ops.history[0].paid, 0, "只记实际扣款")


static func _test_save(h: TestHarness) -> void:
	h.section("development/save")
	var sim := _run(120)
	sim.milestones.enabled = true
	var net := sim.network
	sim.journal.capture(net, 0.0)
	var a := net.add_station(Vector2(500, 430), Shape.Kind.CIRCLE)
	var b := net.add_station(Vector2(1000, 430), Shape.Kind.TRIANGLE)
	var c := net.add_station(Vector2(1000, 650), Shape.Kind.SQUARE)
	var line := net.create_line()
	line.add_stop(a)
	line.add_stop(b)
	line.add_stop(c)
	net.touch()
	for i in 6:
		a.waiting.append(Passenger.new(c.shape, 0, a.pos))
	sim.tick(Simulation.STEP)
	sim.purchase("express")
	sim.purchase("line")
	h.check(not line.trains[0].stop_actions.is_empty(), "覆盖上下客动作执行中存档")
	sim.journal.capture(net, sim.elapsed)
	sim.milestones.counters = {"city": 6, "trips": 6}
	var data := NetworkCheckpoint.capture(sim, RunConfig.development(), CityMaps.get_city("paper"), 120, 2.0)
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(data))
	h.check(NetworkCheckpoint.valid(snapshot), "序列化可读")
	h.check(not NetworkCheckpoint.valid({"version": 1}), "拒绝残缺存档")
	var bad := snapshot.duplicate(true)
	bad["lines"][0]["stops"] = PackedInt32Array([0, 432])
	h.check(not NetworkCheckpoint.valid(bad), "拒绝无效站点引用")
	for entry in [["target_index", 9], ["dir", 0], ["line_id", -2], ["actions", [["board", -1]]],
			["actions", [["board", snapshot.lines[0].trains[0].riders[0]]]]]:
		bad = snapshot.duplicate(true)
		bad.lines[0].trains[0][entry[0]] = entry[1]
		h.check(not NetworkCheckpoint.valid(bad), "拒绝无效列车状态 %s" % entry[0])
	bad = snapshot.duplicate(true)
	bad.lines[0].trains = "bad"
	h.check(not NetworkCheckpoint.valid(bad), "拒绝损坏的车队列表")
	bad = snapshot.duplicate(true)
	bad.ops.week.erase("fare")
	h.check(not NetworkCheckpoint.valid(bad), "拒绝缺失票价的周报")
	bad = snapshot.duplicate(true)
	bad.ops.week.contract = 3
	h.check(not NetworkCheckpoint.valid(bad), "拒绝越界的任务编号")
	bad = snapshot.duplicate(true)
	bad.stations[1].queue.append(bad.lines[0].trains[0].riders[0])
	h.check(not NetworkCheckpoint.valid(bad), "拒绝乘客同时在车上和站内")
	bad = snapshot.duplicate(true)
	bad.people.append(bad.people[0].duplicate(true))
	h.check(not NetworkCheckpoint.valid(bad), "拒绝无归属的乘客")
	bad = snapshot.duplicate(true)
	bad.lines[0].trains[0].actions.append(bad.lines[0].trains[0].actions[0])
	h.check(not NetworkCheckpoint.valid(bad), "拒绝重复的上下车动作")
	bad = snapshot.duplicate(true)
	bad.simulation.shop_purchases["express"] = -1
	h.check(not NetworkCheckpoint.valid(bad), "拒绝负数的采购记录")
	var restored := _run(1)
	if not NetworkCheckpoint.restore(restored, snapshot):
		h.check(false, "可以恢复发展模式存档")
		return
	h.eq(restored.journal.frame(1), sim.journal.frame(1), "保存和恢复建设记录")
	h.eq(restored.milestones.counters, sim.milestones.counters, "城市目标随局恢复")
	h.check(not restored.journal.capture(restored.network, restored.elapsed), "读档不增加重复建设记录")
	var old_data := snapshot.duplicate(true)
	old_data.erase("journal")
	old_data.erase("milestones")
	var legacy := _run(3)
	h.check(NetworkCheckpoint.restore(legacy, old_data), "兼容不包含建设记录的旧续局")
	legacy.journal.capture(legacy.network, legacy.elapsed)
	h.eq(legacy.journal.entries.size(), 1, "旧档从读取时的路网开始回放")
	h.eq(legacy.journal.frame(0), sim.journal.frame(1), "旧档首帧保留全部车站和轨道")
	bad = snapshot.duplicate(true)
	bad.journal[1].time = 1.0e5
	h.check(not NetworkCheckpoint.valid(bad), "读档拒绝未来的建设步骤")
	bad = snapshot.duplicate(true)
	bad.milestones.city = -1
	h.check(not NetworkCheckpoint.valid(bad), "读档拒绝负数进度")
	h.eq(restored.network.lines[0].trains[0].stop_actions[0]["passenger"],
		restored.network.stations[0].waiting[0], "动作队列正确引用候车乘客")
	h.eq(restored.level.start_lines, sim.level.start_lines, "恢复线路额度")
	h.eq(restored.inventory_high_speed, 1, "恢复库存")
	h.eq(restored.shop_price("express"), sim.shop_price("express"), "恢复动态价格")
	for i in 2400:
		sim.tick(Simulation.STEP)
		restored.tick(Simulation.STEP)
	h.eq(restored.rng.state, sim.rng.state, "随机流一致")
	h.eq(restored.coins, sim.coins, "继续后的收入一致")
	h.eq(restored.delivered, sim.delivered, "继续后的送达人数一致")
	h.eq(restored.ops.to_dict(), sim.ops.to_dict(), "运营报表一致")
	h.eq(restored.network.total_waiting(), sim.network.total_waiting(), "继续后的候车人数一致")
	h.near(restored.network.lines[0].trains[0].dist, line.trains[0].dist, 0.01, "列车位置一致")
	var slot := "test_%d" % Time.get_ticks_usec()
	h.check(NetworkCheckpoint.write_slot(slot, data), "写入独立测试槽")
	h.check(NetworkCheckpoint.write_slot(slot, data), "交替写入第二代")
	h.eq(NetworkCheckpoint.load_slot(slot).get("generation"), 2, "读取最新代次")
	var broken := FileAccess.open("user://metro_%s_b.bin" % slot, FileAccess.WRITE)
	if broken != null:
		broken.store_8(0)
		broken.close()
	h.eq(NetworkCheckpoint.load_slot(slot).get("generation"), 1, "写入中断回退到上一代")
	for suffix in ["a", "b"]:
		DirAccess.remove_absolute("user://metro_%s_%s.bin" % [slot, suffix])


static func _test_motion_save(h: TestHarness) -> void:
	h.section("development/resume_service")
	var city := CityMap.new()
	city.id = "custom_river"
	city.is_custom = true
	city.name_zh = "河湾试验线"
	city.name_en = "Estuary"
	city.rivers = [PackedVector2Array([Vector2(100, 940), Vector2(2300, 940),
		Vector2(2300, 960), Vector2(100, 960)])]
	var sim := _run(370)
	var other := _run(101)
	for world in [sim, other]:
		city.configure(world.level)
		world.level.endless = true
		world.level.no_station_spawn = true
	var net := sim.network
	for i in 5:
		net.add_station(Vector2(500 + 210 * i, 495 + (i % 2) * 145), i % 3)
	var first := net.create_line()
	var second := net.create_line()
	for i in [0, 1, 2]:
		first.add_stop(net.stations[i])
	for i in [2, 3, 4]:
		second.add_stop(net.stations[i])
	net.touch()
	sim._auto_assign_new_lines()
	var a := first.trains[0]
	var b := second.trains[0]
	a.place_on_line(first, first.geometry.sample(55.0).origin)
	b.place_on_line(second, second.geometry.sample(105.0).origin)
	b.riders.append(Passenger.new(net.stations[4].shape, 0.0, net.stations[3].pos))
	sim.ops.generated += 1
	h.check(sim.request_train_relocation(b, second, first, first.stops[0].pos), "带客列车等待调入")
	first.edit_legacy_geometry = first.geometry.clone()
	first.edit_legacy_geometry.layout_tracks(PackedFloat32Array([6.0, 0.0]))
	first.edit_legacy_stops = first.stops.duplicate()
	first.edit_legacy_valid = true
	first.flip_segment_by_index(0)
	net.touch()
	sim.on_line_edited(first)
	h.check(a.legacy_active and b.relocating and not b.relocate_docked, "旧线收尾与调车任务同时存在")
	var data := NetworkCheckpoint.capture(sim, RunConfig.new("development", true), city, 370, 3.0)
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(data))
	h.check(NetworkCheckpoint.valid(snapshot), "动态载客状态可存档")
	var copy := NetworkCheckpoint.saved_city(snapshot)
	h.check(copy.is_custom and copy.id == city.id and copy.rivers == city.rivers, "自制地图随存档保留")
	var bad := snapshot.duplicate(true)
	bad.lines[0].trains[0].legacy.stop_offsets = PackedFloat32Array()
	h.check(not NetworkCheckpoint.valid(bad), "拒绝无效旧线站点偏移")
	bad = snapshot.duplicate(true)
	bad.lines[0].trains[0].legacy.lanes = PackedFloat32Array([NAN])
	h.check(not NetworkCheckpoint.valid(bad), "拒绝非有限的旧轨偏移")
	bad.lines[0].trains[0].legacy.erase("lanes")
	h.check(NetworkCheckpoint.valid(bad), "旧版未写分轨的进度仍可用")
	if not NetworkCheckpoint.restore(other, snapshot):
		h.check(false, "同时恢复旧线和调度")
		return
	h.check(other.network.lines[0].trains[0].legacy_active and other.network.lines[1].trains[0].relocating,
		"读档保留两种临时行车状态")
	var old_route := other.network.lines[0].trains[0].legacy_geometry
	h.check(old_route.track() != old_route and old_route.track().points == a.legacy_geometry.track().points,
		"读档时旧线收尾仍在原来的并行轨道上")
	for i in 60 * 180:
		sim.tick(Simulation.STEP)
		other.tick(Simulation.STEP)
	h.eq(other.network.lines[0].trains.size(), 2, "调车完成后归属正确")
	h.eq(other.ops.to_dict(), sim.ops.to_dict(), "跨周后完整报表一致")
	h.eq(other.rng.state, sim.rng.state, "调车续局后的客流序列一致")
	h.eq(other.network.total_waiting(), sim.network.total_waiting(), "跨周后的候车人数一致")
	h.eq(other.coins, sim.coins, "续局后收支和任务结算一致")
	for i in first.trains.size():
		h.near(other.network.lines[0].trains[i].dist, first.trains[i].dist, 0.01, "续局后列车弧长一致")


static func _test_pace(h: TestHarness) -> void:
	h.section("balance/pace")
	var sim := _run(1, "beijing")
	sim.elapsed = 528.0
	var st := sim.network.add_station(Vector2(500, 500), Shape.Kind.CIRCLE)
	var base := sim.origin_weight(st)
	st.line_ids.assign([1, 2, 3, 4])
	h.check(sim.origin_weight(st) < base * 2.0, "四线枢纽不重复制造大量客流")
	var mature := sim.origin_weight(st)
	st.opened_at = sim.elapsed
	h.check(sim.origin_weight(st) < 0.4 * mature, "新站有接入缓冲")
	var small := sim.demand_per_minute()
	for i in 49:
		sim.network.add_station(Vector2(10, i * 15), Shape.Kind.TRIANGLE)
	h.check(sim.demand_per_minute() > small * 1.45, "时间曲线走完后仍随城市成长")
	h.check(sim.demand_tide(8.0, false) > sim.demand_tide(2.0, false), "早高峰高于深夜")
	var hk := _run(2, "hongkong")
	h.check(hk.demand_tide(14, true) > hk.demand_tide(14, false), "海湾周末客流")
	h.eq(_run(3, "tokyo").inventory_high_speed, 1, "东京赠快车")
	h.eq(_run(4, "wuhan").inventory_interchanges, 2, "武汉两处换乘")
	h.eq(sim.inventory_carriages, 2, "北京两节额外车厢")


static func _test_city_rules(h: TestHarness) -> void:
	h.section("cities/service")
	var cq := _run(44, "chongqing")
	var at := Vector2(390, 460)
	h.check(cq.network.is_mountain(at) and not cq.network.is_point_in_water(at), "重庆山脊在陆地上")
	h.check(not cq.spawner._is_valid_point(cq.network, at), "重庆山地不能建站")
	var path := LineGeometry.new()
	path.build([Station.new(0, 0, Vector2(170, 460)), Station.new(1, 1, Vector2(750, 460))])
	var train := Train.new()
	train.dist = 220
	h.near(cq._track_speed(train, path), 0.7 * train.speed_limit(), 0.001, "穿山限速")
	train.dist = 520
	h.near(cq._track_speed(train, path), train.speed_limit(), 0.001, "出山恢复")
	var gz := _run(45, "guangzhou")
	h.near(gz.demand_tide(14, true) / cq.demand_tide(14, true), 1.18, 0.001, "广州周末增幅")
	h.near(_run(46, "hongkong").demand_tide(14, true) / cq.demand_tide(14, true),
		1.35, 0.001, "香港周末增幅")
	h.check(gz.level.shape_bias[Shape.Kind.OCTAGON] > 2.0, "广州体育场权重")
	h.check(_run(47, "wuhan").level.shape_bias[Shape.Kind.HEXAGON] > 2.0, "武汉大学权重")
	h.check(_run(48, "beijing").demand_tide(8, false) > gz.demand_tide(8, false), "北京早高峰更集中")


static func _test_thresholds(h: TestHarness) -> void:
	h.section("operations/boundaries")
	var sim := _run(25)
	sim.auto_spawn = false
	for i in 17 * 60:
		sim.tick(Simulation.STEP)
	h.eq(sim.clock_text(), "00:00", "午夜不会晚一分钟")
	for i in 37:
		sim.tick(Simulation.STEP)
	h.eq(sim.clock_text(6), "06:37", "预测坐标保留当前分钟")
	h.eq(sim.clock_text(24), "00:37", "预测跨天")
	for i in 168 * 60 - 17 * 60 - 37:
		sim.tick(Simulation.STEP)
	h.eq(sim.ops.week.number, 2, "整周最后一步触发结算")
	var ops := sim.ops
	ops.week.rides = 46
	ops.week.happy = 32
	h.eq(Operations.satisfaction_percent(32, 46), 69, "未满 70% 不向上取整")
	h.eq(ops.contract_value(), 69, "补贴和显示的比例一致")
	h.eq(ops.award_due(), 0, "临界值下不发奖")
	ops.week.rides = 50
	ops.week.happy = 35
	h.eq(ops.award_due(), 24, "满意度正好达标")
	h.eq(ops.award_due(), 0, "达标奖励只发一次")
	ops.close_week(0)
	ops.week.rides = 34
	ops.week.links = 17
	ops.week.needed = 17
	h.eq(ops.award_due(), 0, "覆盖达标还需送达 35 人")
	ops.week.rides = 35
	h.eq(ops.award_due(), 30, "覆盖和运量同时达标")


static func _test_large_queue(h: TestHarness) -> void:
	h.section("operations/large-queue")
	var sim := _run(921, "beijing")
	sim.level.endless = true
	sim.auto_spawn = false
	var net := sim.network
	var a := net.add_station(Vector2(300, 500), Shape.Kind.CIRCLE)
	var b := net.add_station(Vector2(530, 500), Shape.Kind.SQUARE)
	var c := net.add_station(Vector2(740, 500), Shape.Kind.TRIANGLE)
	var star := net.add_station(Vector2(880, 500), Shape.Kind.STAR)
	var line := net.create_line()
	for stop in [a, b, c]:
		line.add_stop(stop)
	net.touch()
	sim._auto_assign_new_lines()
	for i in 5000:
		b.waiting.append(Passenger.new(star.shape, 0.0, b.pos))
	for i in 20:
		b.waiting.append(Passenger.new(c.shape, 0.0, b.pos))
	sim.ops.generated = 5020
	var next := b.waiting[5012]
	for i in 1800:
		sim.tick(Simulation.STEP)
	h.eq(sim.delivered, 12, "队尾可达的乘客正常上车")
	h.eq(b.waiting.size(), 5008, "长队列无乘客丢失")
	h.eq(b.waiting[5000], next, "同目的地保持先进先出")
	h.eq(sim.coins_earned, 24, "正确累计票价")
	h.near(line.trains[0].dist, 235.25, 0.001, "长队列不改变制动结果")
	b.waiting.append(Passenger.new(b.shape, 30, c.pos))
	b.remove_waiting(0)
	sim._update_stations(Simulation.STEP)
	h.eq(sim.delivered, 13, "同一帧人数不变，仍检查刚刚回站的乘客")


static func _test_conservation(h: TestHarness) -> void:
	h.section("balance/long_run")
	var sim := _run(27)
	sim.level.endless = true
	sim.level.no_station_spawn = true
	sim.level.passenger_spawn_start = 1.3
	sim.level.passenger_spawn_end = 1.3
	var net := sim.network
	for i in 6:
		net.add_station(Vector2(300 + 150 * i, 510), i % 3)
	var a := net.create_line()
	var b := net.create_line()
	for i in [0, 1, 2, 3]:
		a.add_stop(net.stations[i])
	for i in [3, 4, 5]:
		b.add_stop(net.stations[i])
	net.touch()
	var ok := true
	for i in 60 * 168 * 10 + 5:
		sim.tick(Simulation.STEP)
		if i % 120 == 0:
			var current := net.total_waiting() + sim.delivered
			for line in net.lines:
				for train in line.trains:
					current += train.riders.size()
					ok = ok and train.riders.size() <= train.capacity and is_finite(train.dist)
			ok = ok and current == sim.ops.generated and sim.total_trains_owned() == 3
	h.check(ok, "连续十周乘客、列车和车厢容量守恒")
	h.eq(sim.ops.history.size(), 8, "周报仅保留最近八份")
	h.eq(sim.ops.history[0].number, 10, "最新周报排在首位")
	h.eq(sim.ops.history[-1].number, 3, "十周后移除最早两周")
	h.eq(sim.delivered, sim.ops.trips, "统计与分数一致")
	h.eq(sim.coins, 180 + sim.coins_earned + sim.ops.grants - sim.ops.maintenance_paid, "整局收支守恒")
	h.check(sim._delivery_times.size() < sim.delivered, "历史窗口不会随运营时长无限增长")
