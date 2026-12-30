extends RefCounted
const Schedule := preload("res://sim/schedule.gd")
const Book := preload("res://sim/journey_book.gd")
const Trial := preload("res://sim/service_trial.gd")


static func _empty() -> Simulation:
	var level := LevelData.new()
	CityMaps.get_city("paper").configure(level)
	level.development_mode = true
	level.no_station_spawn = true
	level.endless = true
	level.start_trains = 9
	level.start_coins = 72
	level.start_hour = 7.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 183
	var sim := Simulation.new(MetroNetwork.new(level), level, rng)
	sim.auto_spawn = false
	return sim


static func _world(count := 3, stops := 6) -> Simulation:
	var sim := _empty()
	var net := sim.network
	var route := net.create_line()
	for i in stops:
		route.add_stop(net.add_station(Vector2(405+i*209, 418), i % 3))
	net.touch()
	sim._auto_assign_new_lines()
	for i in range(1, count):
		sim.place_train(route, route.stops[0].pos)
	return sim


static func _new_rider(sim: Simulation, start: int, end: int) -> Passenger:
	var a := sim.network.stations[start]
	var b := sim.network.stations[end]
	var rider := Passenger.new(b.shape, sim.elapsed, a.pos)
	rider.destination_id = b.id
	a.waiting.append(rider)
	sim.ops.generated += 1
	return rider


static func _step(sim: Simulation, ticks: int) -> void:
	for i in ticks:
		sim.tick(Simulation.STEP)


static func _capture(sim: Simulation) -> Dictionary:
	var data := NetworkCheckpoint.capture(sim, RunConfig.development(), CityMaps.get_city("paper"), 183, 1.0)
	data.erase("saved_at")
	return data


static func run(h: TestHarness) -> void:
	_sections(h)
	_line_changes(h)
	_slots(h)
	_peak(h)
	_journeys(h)
	_restore(h)
	_trial(h)


static func _sections(h: TestHarness) -> void:
	h.section("dispatch/short turns")
	var sim := _world()
	var l := sim.network.lines[0]
	var st := l.stops
	var a := l.trains[0]
	var b := l.trains[1]
	var c := l.trains[2]
	h.check(sim.set_section(l, b, st[1], st[4]), "2-5 区间车")
	h.check(sim.set_section(l, c, st[2], st[5]), "同线不同终点")
	h.check(not sim.set_section(l, a, st[1], st[5]), "保留一列全程车")
	h.check(not sim.set_section(l, a, st[4], st[1]), "拒绝逆序")
	h.check(not sim.set_section(l, a, st[2], st[2]), "拒绝零长交路")
	h.check(sim.set_service(l, "rapid") and l.limited(b) and not l.limited(a), "全程保留普通车")
	h.check(not l.skips(b, 1) and l.skips(b, 3), "区间折返点不能跳停")
	sim.set_service(l, "local")
	sim.routing.rebuild(sim.network, true)
	h.check(sim.routing.stay_cost(l.id, 0, 1, -7, false, b.section) >= Routing.INF * 0.5, "不能在交路外上车")
	h.check(sim.routing.stay_cost(l.id, 3, 4, -6, false, b.section) < Routing.INF * 0.5, "到达短线折返点")
	h.check(sim.routing.stay_cost(l.id, 3, 4, -7, false, b.section) > sim.routing.stay_cost(l.id, 3, 4, -7), "越过区间终点需要换乘")
	var dist := sim._train_distance_to_station(b, l, st[0])
	h.check(dist >= Routing.INF * 0.5, "交路外不预测来车")
	var previous_state := b.state
	b.state = Train.State.DWELL
	b.stop_index = 0
	h.check(sim._train_distance_to_station(b, l, st[0]) >= Routing.INF * 0.5, "交路外空驶停靠也不计可乘车辆")
	b.state = previous_state
	var count := 0
	for i in 4:
		_new_rider(sim, 1, 4)
		_new_rider(sim, 0, 5)
		count += 2
	var seen := {}
	var inside := true
	var short_ran := false
	for tick in 3900:
		sim.tick(Simulation.STEP)
		if b.stop_index == 1:
			short_ran = true
		if short_ran:
			inside = inside and b.target_index >= 1 and b.target_index <= 4 and b.dist >= l.geometry.stop_offsets[1] - 0.001 \
				and b.dist <= l.geometry.stop_offsets[4] + 0.001
			seen[b.stop_index] = true
	h.check(short_ran and inside and seen.has(4) and seen.size() == 4, "往返始终在实际区间内")
	h.eq(sim.delivered, count, "区间与直达客都能送达")
	h.eq(sim.od.get(Vector2i(0,5)), 4, "全程送达不漏记")
	var extra := sim.network.add_station(Vector2(733, 521), 4)
	l.insert_stop(2, extra)
	sim.network.touch()
	h.eq(l.bounds(b.section), Vector2i(1,5), "折返站按站号锁定")
	l.remove_stop_at(1)
	sim.network.touch()
	h.eq(b.section, Train.FULL, "移除折返点回到全程")
	l.is_loop = true
	l.rebuild()
	h.eq(c.section, Train.FULL, "闭环撤销区间")
	h.check(not sim.set_section(l, b, l.stops[1], l.stops[3]), "环线不可错误折返")
	var move := _world(2)
	var route := move.network.lines[0]
	var other := move.network.create_line()
	other.add_stop(route.stops[0])
	other.add_stop(route.stops[-1])
	move.network.touch()
	move.set_section(route, route.trains[1], route.stops[1], route.stops[4])
	h.check(move.request_train_relocation(route.trains[0], route, other, other.stops[0].pos), "调走全程车")
	h.eq(route.trains[1].section, Train.FULL, "调走后另一列车托底")
	var classic := _world(2)
	classic.level.development_mode = false
	var base := classic.network.lines[0]
	h.check(not classic.set_section(base, base.trains[1], base.stops[1], base.stops[4]), "经典模式不启用交路操作")


static func _line_changes(h: TestHarness) -> void:
	h.section("dispatch/edits")
	var sim := _world(2)
	var line := sim.network.lines[0]
	var editor := LineEditor.new()
	editor.setup(sim.network, sim.level)
	editor.simulation = sim
	var plan := Schedule.read(line)
	var short := line.trains[1]
	var span := Vector2i(line.stops[1].id, line.stops[4].id)
	plan.sections[short.id] = span
	plan.tide = 1
	plan.peak = true
	plan.headway = 4
	h.check(Schedule.apply(sim, plan), "初始交路")
	editor._push_undo()
	line.is_loop = true
	line.rebuild()
	sim.network.touch()
	editor._commit_undo()
	h.check(short.section == Train.FULL and line.tide == 0, "闭合线路安全取消折返与潮汐")
	editor.undo()
	h.check(not line.is_loop and line.tide == 1 and short.section == span, "撤销闭环同时恢复交路")
	editor.redo()
	h.check(line.is_loop and line.tide == 0 and short.section == Train.FULL, "重做闭环仍为全程")
	editor.undo()
	editor._push_undo()
	line.remove_stop_at(1)
	sim.network.touch()
	editor._restore_pending_undo()
	h.check(short.section == span and line.headway == 4, "取消移站后区间车恢复")
	editor.free()
	var active := _world(2)
	var route := active.network.lines[0]
	var all := route.trains[0]
	var part := route.trains[1]
	active.set_section(route, part, route.stops[1], route.stops[4])
	all.dist = route.geometry.stop_offsets[1]
	part.dist = route.geometry.stop_offsets[4]
	route.edit_legacy_geometry = route.geometry.clone()
	route.edit_legacy_stops = route.stops.duplicate()
	route.edit_legacy_valid = true
	route.insert_stop(1, active.network.add_station(Vector2(497, 550), 3))
	active.network.touch()
	active.on_line_edited(route)
	h.check(all.legacy_active and not part.legacy_active, "改线时全程车仍在原区间收尾")
	h.eq(part.section, Train.FULL, "暂停中改线立即保留正常全程车")
	h.eq(Schedule.error(route, Schedule.read(route)), "", "下一帧前可重新排班")


static func _slots(h: TestHarness) -> void:
	h.section("dispatch/headway")
	var sim := _world()
	var line := sim.network.lines[0]
	var spec := Schedule.read(line)
	spec.headway = 5
	h.check(Schedule.apply(sim, spec), "设置五秒间隔")
	var launches := []
	var ids := {}
	var last := -1.0
	for i in 1950:
		sim.tick(Simulation.STEP)
		var t: float = line.departures.get(Vector2i(0,1), -1.0)
		if t > last:
			launches.append(t)
			last = t
		for train in line.trains:
			if train.dist > 300:
				ids[train.id] = true
	h.check(launches.size() >= 3 and ids.size() == 3, "同时投放三列车无饿死")
	for i in range(1, launches.size()):
		h.check(launches[i] - launches[i-1] >= 5 - 0.0001, "同站同向按时刻发车")
	h.check(line.departures.has(Vector2i(5,-1)), "另一端独立计时")
	spec.headway = -1
	h.check(not Schedule.apply(sim, spec) and line.headway == 5, "拒绝非法间隔")
	spec.headway = 0
	h.check(Schedule.apply(sim, spec) and line.departures.is_empty(), "回到自动间距")


static func _peak(h: TestHarness) -> void:
	h.section("dispatch/tide")
	for shift in [1, -1]:
		var sim := _world(1, 4)
		var line := sim.network.lines[0]
		var spec := Schedule.read(line)
		spec.tide = 1
		spec.peak = true
		spec.headway = 3
		sim.level.start_hour = 7.0 if shift > 0 else 17.0
		var stock := sim.total_trains_owned()
		h.check(Schedule.apply(sim, spec), "采用潮汐排班")
		sim.tick(Simulation.STEP)
		h.eq(line.trains.size(), 2, "高峰调用备用车")
		if line.trains.size() != 2:
			continue
		var extra := line.trains[-1]
		h.eq(extra.duty, shift, "早晚方向相反")
		h.near(line.interval(shift), 2.1, 0.001, "高峰同向缩短三成")
		h.near(line.interval(-shift), 3, 0.001, "反向全程班次保留")
		h.eq(extra.stop_index, 0 if shift > 0 else 3, "对应端点始发")
		_step(sim, 210)
		h.check(line.trains.has(extra) and not extra.relocating, "峰后完成单程再收车")
		var terminal := false
		for i in 1180:
			sim.tick(Simulation.STEP)
			if not line.trains.has(extra):
				terminal = extra.stop_index == (3 if shift > 0 else 0)
				break
		h.check(terminal, "完成对应方向全程")
		h.eq(sim.total_trains_owned(), stock, "补车库存守恒")


static func _journeys(h: TestHarness) -> void:
	h.section("dispatch/journey")
	var sim := _world(2, 4)
	var net := sim.network
	var route := net.lines[0]
	var other := net.create_line()
	other.add_stop(route.stops[2])
	other.add_stop(net.add_station(Vector2(831,660), 0))
	other.add_stop(net.add_station(Vector2(831,880), 1))
	net.touch()
	sim._auto_assign_new_lines()
	sim.set_section(route, route.trains[-1], route.stops[1], route.stops[2])
	var p := _new_rider(sim, 0, 5)
	_new_rider(sim, 0, 5)
	_new_rider(sim, 5, 0)
	var unknown := Passenger.new(Shape.Kind.STAR, sim.elapsed, net.stations[0].pos)
	net.stations[0].waiting.append(unknown)
	var book := Book.new(sim)
	var plan := book.inspect(book.locate(p))
	h.check(not plan.is_empty() and plan.destination == 5 and plan.legs.size() == 2, "指定终点跨两线换乘")
	if not plan.is_empty():
		h.eq(plan.legs[0].to, 2, "在交点下车")
		h.near(plan.eta, book.routes.board_cost(0, p.route_key()), 0.001, "行程合计与乘客决策同源")
	h.eq(book.inspect(book.locate(unknown)), {}, "断网不显示虚假的到达时间")
	h.eq(book.routes.itinerary(0, 1).get("destination"), 1, "同形目的站选实际最优路径")
	var rows := book.flows(true, false)
	h.check(rows.size() == 2 and rows[0].count == 2 and rows[1].count == 1, "区分去回方向")
	h.eq(book.unresolved, 1, "无落点单列")
	var point := net.stations[0].pos + PassengerLayer._slot_offset(0)
	h.eq(PassengerLayer.pick(net, point, false, false), p, "点击站台图标")
	h.eq(PassengerLayer.pick(net, point, false, true), null, "热力图隐藏图标时不会误选")
	var seen := false
	for i in 3600:
		sim.tick(Simulation.STEP)
		if not seen and route.trains[0].riders.has(p):
			seen = true
			var fresh := Book.new(sim)
			var aboard := fresh.inspect(fresh.locate(p))
			h.check(aboard.get("destination") == 5 and aboard.has("next"), "列车内查询下一站和换乘")
	h.check(seen, "真实乘客已上车")
	h.eq(sim.delivered, 3, "可达需求全部送达")
	h.eq(sim.od.get(Vector2i(0,5)), 2, "换乘不改变原起点")
	h.eq(sim.od.get(Vector2i(5,0)), 1, "反向客流分开累计")
	h.eq(Book.new(sim).flows(false, false).size(), 2, "累计出行统计")
	var t := route.trains[0]
	t.carriages = 1
	t.refresh_capacity()
	t.dist = 245.0
	t.dir = 1
	for i in 9:
		t.riders.append(Passenger.new(1, 0.0, net.stations[0].pos))
	for i in [1, 7]:
		var pos := TrainView.rider_position(t, route, i)
		h.eq(PassengerLayer.pick(net, pos, false, false), t.riders[i], "车头和车厢座位可点选")


static func _restore(h: TestHarness) -> void:
	h.section("dispatch/checkpoint")
	var sim := _world()
	var line := sim.network.lines[0]
	var settings := Schedule.read(line)
	settings.sections[line.trains[1].id] = Vector2i(1,3)
	settings.headway = 4
	settings.peak = true
	settings.tide = 1
	h.check(Schedule.apply(sim, settings), "配置交路与间隔")
	for i in 7:
		_new_rider(sim, 0, (i % 5) + 1)
	_step(sim, 110)
	var data := _capture(sim)
	data.saved_at = 12.0
	var copy := _empty()
	h.check(NetworkCheckpoint.restore(copy, data), "潮汐和候发中的存档可恢复")
	if copy.network.lines.is_empty():
		return
	h.eq(Schedule.read(copy.network.lines[0]), settings, "交路设置可续局")
	h.eq(copy.network.lines[0].departures, line.departures, "发车时刻可续局")
	_step(sim, 2490)
	_step(copy, 2490)
	h.eq(sim.od, copy.od, "两副本累计客流一致")
	h.eq(_capture(sim), _capture(copy), "连续与中断运营的完整状态一致")
	for row in [["headway",-2],["tide",3],["departures",{Vector2i(0,1): NAN}]]:
		var bad := data.duplicate(true)
		bad.lines[0][row[0]] = row[1]
		h.check(not NetworkCheckpoint.valid(bad), "拒绝错误线路字段 " + row[0])
	for row in [["section",Vector2i(5,1)],["duty",2],["ready_since",INF]]:
		var bad := data.duplicate(true)
		bad.lines[0].trains[0][row[0]] = row[1]
		h.check(not NetworkCheckpoint.valid(bad), "拒绝错误调度字段 " + row[0])
	data.od = {Vector2i(0,9999): 1}
	h.check(not NetworkCheckpoint.valid(data), "拒绝越界客流对")


static func _trial(h: TestHarness) -> void:
	h.section("dispatch/trial")
	var sim := _world(3)
	sim.auto_spawn = true
	for i in 16:
		_new_rider(sim, i % 2, (i % 4) + 2)
	_step(sim, 87)
	var before := _capture(sim)
	var city := CityMaps.get_city("paper")
	var same := Trial.new()
	h.check(same.start(sim, city, {}, 24), "同一存档建立独立副本")
	if same.worlds.size() < 2:
		return
	var a := same.worlds[0]
	var b := same.worlds[1]
	h.check(a != b and a.level != b.level and a.network.lines[0].trains[0] != b.network.lines[0].trains[0], "列车和配置完全分离")
	h.eq(a.level.city_id, sim.level.city_id, "保留非导出的城市属性")
	same.advance(5, 0)
	h.check(not same.ended and same.elapsed_ticks == 5, "可以跨帧运行")
	same.advance(99999, 0)
	h.check(same.ended and same.arrivals > 0 and same.elapsed_ticks == 1440, "24 秒等长比较")
	h.eq(same.results[0], same.results[1], "相同排班的指标完全一致")
	h.eq(_capture(sim), before, "试运营不推进真实时间、队列、经济或随机状态")
	var changed := Trial.new()
	var edit := Schedule.read(sim.network.lines[0])
	edit.headway = 12
	edit.sections[1] = Vector2i(1, 3)
	h.check(changed.start(sim, city, {0:edit}, 24), "编辑 B 方案")
	changed.advance(99999, 0)
	h.eq(changed.results[0], same.results[0], "修改 B 不污染 A")
	h.check(changed.results[0] != changed.results[1], "真实排班改变指标")
	h.eq(changed.arrivals, same.arrivals, "使用同一批新增客流")
	h.eq(changed.worlds[0].ops.generated, changed.worlds[1].ops.generated, "两侧发客一致")
	h.eq(_capture(sim), before, "丢弃草稿不写原局")
	sim.level.endless = false
	sim.level.overload_grace = 0.05
	sim.network.stations[0].capacity = 1
	for i in 18:
		_new_rider(sim, 0, 5)
	var early := Trial.new()
	h.check(early.start(sim, city, {}, 24), "非无尽也可试运行")
	early.advance(100, 0)
	h.check(early.ended and early.stopped >= 0 and early.elapsed_ticks < 100, "超载提前结束")
	h.eq(early.worlds[0].elapsed, early.worlds[1].elapsed, "超载时同步停表")
	h.check(not sim.is_over, "副本超载不影响原局")
