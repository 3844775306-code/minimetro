extends RefCounted
## 环线：几何闭合、换乘寻路走环、列车单向循环。

static func run(h: TestHarness) -> void:
	_test_geometry(h)
	_test_routing(h)
	_test_trains(h)
	_test_handles(h)
	_test_placement_direction(h)
	_test_open_moving_loop(h)


static func _level() -> LevelData:
	var level := LevelData.new()
	level.start_lines = 3
	level.start_trains = 0
	level.station_spawn_interval = 99999.0
	level.passenger_spawn_start = 99999.0
	level.passenger_spawn_end = 99999.0
	level.overload_grace = 9999.0
	return level


## 三站环线：A(300,300) - B(700,300) - C(500,700) - 回到 A
static func _make_loop(level: LevelData) -> Array:
	var net := MetroNetwork.new(level)
	var a := net.add_station(Vector2(300, 300), Shape.Kind.CIRCLE)
	var b := net.add_station(Vector2(700, 300), Shape.Kind.SQUARE)
	var c := net.add_station(Vector2(500, 700), Shape.Kind.TRIANGLE)
	var line := net.create_line()
	line.add_stop(a)
	line.add_stop(b)
	line.add_stop(c)
	line.is_loop = true
	line.rebuild()
	net.touch()
	return [net, line, a, b, c]


static func _test_geometry(h: TestHarness) -> void:
	h.section("loop/geometry")
	var level := _level()
	var made := _make_loop(level)
	var line: MetroLine = made[1]
	var a: Station = made[2]
	var b: Station = made[3]
	var c: Station = made[4]

	h.check(line.geometry.is_drawable(), "环线几何可绘制")
	h.eq(line.geometry.stop_offsets.size(), 3, "三个站都有弧长位置")
	h.check(line.geometry.sample(line.geometry.total_length).origin.distance_to(a.pos) < 1.0,
		"环线终点回到起点")
	h.check(LineGeometry.is_octilinear(LineGeometry.octilinear_route([a, b, c], {}, true)),
		"闭合折线仍满足八向约束")

	var open := LineGeometry.new()
	open.build([a, b, c])
	h.check(line.geometry.total_length > open.total_length + 50.0,
		"环线比开放折线多出回到起点的一段（%.1f vs %.1f）"
		% [line.geometry.total_length, open.total_length])


static func _test_routing(h: TestHarness) -> void:
	h.section("loop/routing")
	var level := _level()
	var made := _make_loop(level)
	var net: MetroNetwork = made[0]
	var line: MetroLine = made[1]
	var a: Station = made[2]
	var c: Station = made[4]
	var routing := Routing.new()
	routing.rebuild(net)
	var step := routing.next_for(a.id, Shape.Kind.TRIANGLE)
	h.eq(int(step.get("line", -1)), line.id, "环线上车线路正确")
	h.eq(int(step.get("station", -1)), c.id, "环线可以走闭合段直达 C（而不是绕经 B）")


static func _test_trains(h: TestHarness) -> void:
	h.section("loop/trains")
	var level := _level()
	level.start_trains = 1
	var made := _make_loop(level)
	var net: MetroNetwork = made[0]
	var line: MetroLine = made[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var sim := Simulation.new(net, level, rng)
	sim.auto_spawn = false
	sim.tick(Simulation.STEP)
	h.eq(line.trains.size(), 1, "环线自动配一列车")
	var train: Train = line.trains[0]
	var visited := {}
	var dir_ok := true
	for i in 1200:
		sim.tick(Simulation.STEP)
		visited[train.stop_index] = true
		if train.dir != 1:
			dir_ok = false
			break
	h.check(dir_ok, "环线列车方向始终为 +1（不掉头）")
	h.eq(visited.size(), 3, "列车跑遍环线三站")
	h.check(train.dist >= 0.0 and train.dist <= line.geometry.total_length + 0.01,
		"列车位置始终在环线范围内")
	h.check(not sim.is_over, "环线运行不会触发失败")


## 接环处只有一只合并手柄：长按 0.8s 拆环，之后才能从两端继续延伸。
static func _test_handles(h: TestHarness) -> void:
	h.section("loop/handles")
	var level := _level()
	var made := _make_loop(level)
	var net: MetroNetwork = made[0]
	var line: MetroLine = made[1]
	var editor := LineEditor.new()
	editor.setup(net, level, null)
	var merged := editor._loop_handle_position(line)
	h.eq(editor.begin_gesture(merged), true, "环线合并手柄可抓取")
	h.eq(editor.state, LineEditor.State.LOOP, "合并手柄进入长按状态")
	editor.advance(0.5)
	h.check(line.is_loop, "不到 0.8 秒不会拆环")
	editor.advance(0.4)
	h.check(not line.is_loop, "长按 0.8 秒后拆环")
	editor.end_gesture(merged)
	h.eq(editor.state, LineEditor.State.IDLE, "拆环后回到 IDLE")
	h.eq(line.stops.size(), 3, "拆环不会删除站点，只打开闭合段")

	# 拆环后从末端继续延伸
	var end_handle := line.geometry.handle_position(false)
	h.eq(editor.begin_gesture(end_handle), true, "拆环后末端手柄可抓取")
	h.eq(editor.state, LineEditor.State.DRAFT, "末端手柄进入延长状态")
	var extra := net.add_station(Vector2(950, 650), Shape.Kind.CIRCLE)
	editor.move_gesture(extra.pos)
	h.eq(line.stops.size(), 4, "打开环线后新增一站")
	editor.end_gesture(extra.pos)
	editor.free()

	# 拆环后从首端延伸
	var level2 := _level()
	var made2 := _make_loop(level2)
	var net2: MetroNetwork = made2[0]
	var line2: MetroLine = made2[1]
	var editor2 := LineEditor.new()
	editor2.setup(net2, level2, null)
	var merged2 := editor2._loop_handle_position(line2)
	editor2.begin_gesture(merged2)
	editor2.advance(0.9)
	editor2.end_gesture(merged2)
	var front := net2.add_station(Vector2(150, 150), Shape.Kind.SQUARE)
	var start_handle2 := line2.geometry.handle_position(true)
	h.eq(editor2.begin_gesture(start_handle2), true, "拆环后首端手柄可抓取")
	editor2.move_gesture(front.pos)
	h.eq(line2.stops.size(), 4, "首端方向新增一站")
	h.eq(line2.stops[0], front, "新站插到起点")
	editor2.end_gesture(front.pos)
	editor2.free()


## 把车放到环线上时，按最近站台决定顺时针/逆时针，而不是固定单向。
static func _test_placement_direction(h: TestHarness) -> void:
	h.section("loop/placement_direction")
	var level := _level()
	level.start_trains = 0
	var made := _make_loop(level)
	var net: MetroNetwork = made[0]
	var line: MetroLine = made[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var sim := Simulation.new(net, level, rng)
	sim.auto_spawn = false
	var c_offset := line.geometry.stop_offsets[2]
	# 放在闭合段上、刚过 C 站的位置：最近站台在车后，方向应为 -1
	var pos := line.geometry.sample(c_offset + 40.0).origin
	var train := Train.new()
	train.id = 99
	train.line_id = line.id
	train.line_version = line.version
	line.trains.append(train)
	sim._place_train_at(train, line, pos)
	h.eq(train.dir, -1, "环线上按最近站台选择逆时针方向")
	h.eq(train.target_index, 2, "先驶向最近的 C 站")
	for i in 240:
		sim.tick(Simulation.STEP)
	h.eq(train.dir, -1, "到站后仍保持逆时针，不会强制掉头成单向")
	h.check(train.dist >= 0.0 and train.dist < line.geometry.total_length + 0.01,
		"逆时针回绕后位置仍在环线范围内")


static func _test_open_moving_loop(h: TestHarness) -> void:
	h.section("loop/open_moving")
	for direction in [1, -1]:
		var level := _level()
		var made := _make_loop(level)
		var net: MetroNetwork = made[0]
		var line: MetroLine = made[1]
		var sim := Simulation.new(net, level, RandomNumberGenerator.new())
		sim.auto_spawn = false
		var train := Train.new()
		train.id = 27
		train.line_id = line.id
		train.line_version = line.version
		line.trains.append(train)
		train.state = Train.State.MOVING
		train.dir = direction
		train.dist = line.geometry.total_length - 70.0 if direction > 0 else -70.0
		var before := line.geometry.sample(train.dist).origin
		var editor := LineEditor.new()
		editor.setup(net, level)
		editor.simulation = sim
		var handle := editor._loop_handle_position(line)
		editor.begin_gesture(handle)
		editor.advance(LineEditor.DWELL_REMOVE_TIME + 0.1)
		editor.end_gesture(handle)
		h.check(not line.is_loop, "行车期间可以拆环")
		h.check(train.legacy_active, "拆环时闭合段上的列车继续沿原路行驶")
		if train.legacy_active:
			h.check(train.legacy_geometry.sample(train.dist).origin.distance_to(before) < 0.1,
				"正反向过接缝后拆环都不会瞬移")
			h.eq(train.target_index, 0 if direction > 0 else 2, "按开行方向抵达正确端点")
			for i in 900:
				sim.tick(Simulation.STEP)
				if not train.legacy_active:
					break
			h.check(not train.legacy_active, "旧环只驶完拆开的段")
			h.eq(train.stop_index, 0 if direction > 0 else 2, "在对应站接入开放线路")
		editor.free()
	var line: MetroLine = _make_loop(_level())[1]
	line.remove_stop_at(1)
	h.check(not line.is_loop and not line.geometry.is_loop_geometry, "环线删至两站后恢复往返")
