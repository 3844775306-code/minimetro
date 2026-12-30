extends RefCounted
## M4：河道检测、桥隧预算、站点避水、形状权重。

static func run(h: TestHarness) -> void:
	_test_crossing_detect(h)
	_test_bridge_budget(h)
	_test_loop_budget(h)
	_test_remove_budget(h)
	_test_offset_dashes(h)
	_test_spawner_avoids_water(h)
	_test_shape_weights(h)
	_test_two_rivers_one_segment(h)


## 竖直河道把地图切成左右两半。
static func _level_with_river(bridges: int = 1) -> LevelData:
	var level := LevelData.new()
	level.rivers = [PackedVector2Array([
		Vector2(400, 0), Vector2(620, 0), Vector2(620, 1080), Vector2(400, 1080),
	])]
	level.start_bridges = bridges
	level.start_lines = 3
	level.start_trains = 0
	level.station_spawn_interval = 99999.0
	level.passenger_spawn_start = 99999.0
	level.passenger_spawn_end = 99999.0
	return level


static func _test_crossing_detect(h: TestHarness) -> void:
	h.section("water/crossing")
	var level := _level_with_river(1)
	var net := MetroNetwork.new(level)
	var a := net.add_station(Vector2(200, 500), Shape.Kind.CIRCLE)
	var b := net.add_station(Vector2(800, 500), Shape.Kind.SQUARE)
	var same_side := net.add_station(Vector2(300, 800), Shape.Kind.TRIANGLE)

	h.check(net.segment_crosses_water(a.pos, b.pos), "横跨河道需要桥")
	h.check(not net.segment_crosses_water(a.pos, same_side.pos), "同侧不需要桥")
	h.check(net.is_point_in_water(Vector2(500, 500)), "河中央在水里")
	h.eq(net.water_distance(Vector2(500, 500)), 0.0, "水里距离为 0")
	h.check(net.water_distance(Vector2(300, 500)) > 50.0, "离河道有距离")

	var line := net.create_line()
	line.add_stop(a)
	line.add_stop(b)
	net.touch()
	h.eq(net.used_bridges(), 1, "一段跨河 = 1 座桥")
	h.eq(net.available_bridges(), 0, "桥隧额度用尽")


static func _test_bridge_budget(h: TestHarness) -> void:
	h.section("water/bridge_budget")
	var level := _level_with_river(0)
	var net := MetroNetwork.new(level)
	var a := net.add_station(Vector2(200, 500), Shape.Kind.CIRCLE)
	var b := net.add_station(Vector2(800, 500), Shape.Kind.SQUARE)
	var editor := LineEditor.new()
	editor.setup(net, level, null)
	var toasts: Array[String] = []
	editor.toast_requested.connect(func(message: String) -> void: toasts.append(message))

	h.eq(editor.begin_gesture(a.pos), true, "从本站起手画线")
	editor.move_gesture(b.pos)
	h.eq(net.lines[0].stops.size(), 1, "没有桥时不能跨河接线")
	h.eq(toasts.size(), 1, "给出无桥提示")
	editor.end_gesture(b.pos)
	h.eq(net.lines.size(), 0, "不足两站的线抬手回滚")

	level.start_bridges = 1
	h.eq(editor.begin_gesture(a.pos), true, "再试一次")
	editor.move_gesture(b.pos)
	h.eq(net.lines[0].stops.size(), 2, "有桥时允许跨河")
	editor.end_gesture(b.pos)
	h.eq(net.used_bridges(), 1, "消耗一座桥")
	h.eq(net.available_bridges(), 0, "额度归零")
	editor.free()


static func _test_loop_budget(h: TestHarness) -> void:
	h.section("water/loop_budget")
	var level := _level_with_river(2)
	var net := MetroNetwork.new(level)
	var editor := LineEditor.new()
	editor.setup(net, level)
	var a := net.add_station(Vector2(200, 200), Shape.Kind.CIRCLE)
	var b := net.add_station(Vector2(200, 600), Shape.Kind.TRIANGLE)
	var c := net.add_station(Vector2(800, 600), Shape.Kind.SQUARE)
	editor.begin_gesture(a.pos)
	editor.move_gesture(b.pos)
	editor.move_gesture(c.pos)
	editor.move_gesture(a.pos)
	editor.end_gesture(a.pos)
	h.check(net.lines[0].is_loop, "两座桥允许闭环")
	h.eq(net.used_bridges(), 2, "末站回首站也消耗桥")
	h.eq(net.available_bridges(), 0, "闭合后没有剩余桥")
	var marks := BridgeLayer.new()
	marks.setup(net)
	marks._rebuild()
	h.eq(marks.markings.marks.size(), 4, "两处跨河均在两岸标注")
	marks.free()
	var handle := editor._loop_handle_position(net.lines[0])
	editor.begin_gesture(handle)
	editor.advance(LineEditor.DWELL_REMOVE_TIME + 0.1)
	editor.end_gesture(handle)
	h.eq(net.used_bridges(), 1, "拆环返还闭合段的桥")
	editor.undo()
	h.eq(net.used_bridges(), 2, "撤销拆环恢复桥梁占用")
	editor.undo()
	h.eq(net.used_bridges(), 0, "撤销画线返还全部桥")
	level.start_bridges = 1
	editor.begin_gesture(a.pos)
	editor.move_gesture(b.pos)
	editor.move_gesture(c.pos)
	editor.move_gesture(a.pos)
	editor.end_gesture(a.pos)
	h.check(not net.lines[0].is_loop, "仅一座桥时不能闭环")
	h.eq(net.used_bridges(), 1, "闭环失败保留开放线路")
	editor.free()


static func _test_remove_budget(h: TestHarness) -> void:
	h.section("water/delete_detour")
	var level := _level_with_river(0)
	level.rivers = [PackedVector2Array([
		Vector2(450, 450), Vector2(550, 450), Vector2(550, 550), Vector2(450, 550)
	])]
	var net := MetroNetwork.new(level)
	var line := net.create_line()
	line.add_stop(net.add_station(Vector2(200, 500), Shape.Kind.CIRCLE))
	line.add_stop(net.add_station(Vector2(500, 200), Shape.Kind.TRIANGLE))
	line.add_stop(net.add_station(Vector2(800, 500), Shape.Kind.SQUARE))
	var editor := LineEditor.new()
	editor.setup(net, level)
	editor._segment_line = line
	editor._dwell_station = line.stops[1]
	h.eq(net.used_bridges(), 0, "绕行湖泊无需用桥")
	editor._remove_segment_endpoint()
	h.eq(line.stops.size(), 2, "无桥时移站自动绕湖")
	h.check(not line.detours.is_empty() and net.used_bridges() == 0, "绕行不欠桥")
	var before := line.geometry.points
	editor._segment_line = line
	editor._segment_index = 0
	editor._apply_segment_tap()
	h.check(before != line.geometry.points and net.used_bridges() == 0, "无桥时轻点改走湖泊另一侧")
	editor.undo()
	h.eq(line.geometry.points, before, "撤销恢复湖泊原侧的通道")
	level.start_bridges = 1
	editor._segment_line = line
	editor._segment_index = 0
	editor._apply_segment_tap()
	h.check(line.detours.is_empty(), "获得桥后点击绕行段可恢复直连")
	h.eq(net.used_bridges(), 1, "扣除直连所需的桥")
	editor.free()


static func _test_offset_dashes(h: TestHarness) -> void:
	h.section("water/offset_dashes")
	var net := MetroNetwork.new(_level_with_river(3))
	for y in [200, 400, 600]:
		var line := net.create_line()
		line.add_stop(net.add_station(Vector2(200, y), Shape.Kind.CIRCLE))
		line.add_stop(net.add_station(Vector2(800, y), Shape.Kind.SQUARE))
	var layer := RiverDashLayer.new()
	layer.setup(net)
	var rows := {}
	for dash in layer._dashes:
		rows[roundi(dash[0].y)] = true
	h.eq(rows.size(), 3, "三条跨河线均有虚线")
	for i in net.lines.size():
		var line := net.lines[i]
		var path := line.geometry.track().points
		h.eq(path[0], line.stops[0].pos, "不重叠的线路始终居中")
		h.check(rows.has(roundi(path[0].y)), "跨河虚线与第 %d 条轨道对齐" % (i + 1))
	layer.free()


static func _test_spawner_avoids_water(h: TestHarness) -> void:
	h.section("water/spawner")
	var level := _level_with_river(2)
	var net := MetroNetwork.new(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var spawner := StationSpawner.new(level, rng)
	for i in 14:
		spawner.try_spawn(net)
	h.check(net.stations.size() >= 4, "河道两岸都能生成站点（实际 %d）" % net.stations.size())
	var clear := true
	for st in net.stations:
		if net.is_point_in_water(st.pos):
			clear = false
		if net.water_distance(st.pos) < level.station_water_clearance:
			clear = false
	h.check(clear, "站点都不在河里，且离岸有安全距离")


static func _test_shape_weights(h: TestHarness) -> void:
	h.section("water/shape_weights")
	var level := LevelData.new()
	level.rivers = []
	level.station_shape_weights = {Shape.Kind.DIAMOND: 1.0}
	level.station_min_distance = 60.0
	var net := MetroNetwork.new(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var spawner := StationSpawner.new(level, rng)
	for i in 3:
		spawner.try_spawn(net)
	h.eq(net.stations.size(), 3, "生成三个站点")
	for st in net.stations:
		h.eq(st.shape, Shape.Kind.DIAMOND, "权重表生效：全部为菱形")


## 同一段线路连续穿过两条独立河流，必须消耗 2 座桥，而不是 1 座。
static func _test_two_rivers_one_segment(h: TestHarness) -> void:
	h.section("water/two_rivers_one_segment")
	var level := LevelData.new()
	level.rivers = [
		PackedVector2Array([
			Vector2(300, 0), Vector2(420, 0), Vector2(420, 1000), Vector2(300, 1000),
		]),
		PackedVector2Array([
			Vector2(600, 0), Vector2(720, 0), Vector2(720, 1000), Vector2(600, 1000),
		]),
	]
	level.start_bridges = 1
	level.start_lines = 3
	level.start_trains = 0
	var net := MetroNetwork.new(level)
	var a := net.add_station(Vector2(100, 500), Shape.Kind.CIRCLE)
	var b := net.add_station(Vector2(900, 500), Shape.Kind.SQUARE)
	h.eq(net.segment_bridge_count(a.pos, b.pos), 2, "一段连续跨两条河 = 2 座桥")
	var line := net.create_line()
	line.add_stop(a)
	line.add_stop(b)
	net.touch()
	h.eq(net.line_bridge_count(line), 2, "线路桥数也计为 2")
	h.eq(net.used_bridges(), 2, "总桥数使用 2")
	var editor := LineEditor.new()
	editor.setup(net, level, null)
	var toasts: Array[String] = []
	editor.toast_requested.connect(func(message: String) -> void: toasts.append(message))
	editor.begin_gesture(a.pos)
	editor.move_gesture(b.pos)
	h.eq(network_line_count_free(net), 1, "没有桥额度时第二条跨河线不会被接上")
	h.eq(toasts.size(), 1, "给出无桥提示")
	editor.cancel_gesture()
	editor.free()


static func network_line_count_free(net: MetroNetwork) -> int:
	# 只保留第一条完整线路；草稿线若被拒会立即回滚
	var count := 0
	for line in net.lines:
		if line.stops.size() >= 2:
			count += 1
	return count
