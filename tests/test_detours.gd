extends RefCounted
## 轨道绕行必须同时满足地形、库存、可编辑性和真实行车几何。


static func run(h: TestHarness) -> void:
	_corridor(h)
	_budget(h)
	_winding(h)
	_overlap(h)
	_edits(h)
	_sealed(h)
	_framing(h)
	_resume(h)


static func _rect(x: float, y: float, w: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x+w, y), Vector2(x+w, y+height), Vector2(x, y+height)])


static func _draw(editor: LineEditor, stations: Array) -> void:
	editor.begin_gesture(stations[0].pos)
	for i in range(1, stations.size()):
		editor.move_gesture(stations[i].pos)
	editor.end_gesture(stations[-1].pos)


static func _corridor(h: TestHarness) -> void:
	h.section("detours/mixed")
	var lvl := LevelData.new()
	lvl.start_bridges = 0
	lvl.start_tunnels = 0
	lvl.restricted_zones = [_rect(390, 0, 140, 860)]
	lvl.mountain_zones = [_rect(715, 440, 140, 760)]
	lvl.rivers = [_rect(982, 0, 93, 660)]
	var net := MetroNetwork.new(lvl)
	var a := net.add_station(Vector2(201.3, 510.5), 0)
	var b := net.add_station(Vector2(1362.8, 510.5), 1)
	var editor := LineEditor.new()
	editor.setup(net, lvl)
	var straight := net.segment_survey(a.pos, b.pos)
	h.check(straight.blocked_index == 0 and straight.cost() == Vector2i.ONE, "直线同时碰到三类地形")
	editor.begin_gesture(a.pos)
	var line := net.lines[0]
	var preview := editor._plan(line, [a,b], false, [0])
	h.check(preview.rerouted and preview.allowed(Vector2i.ZERO), "找到上下交错的狭长通道")
	h.eq(line.stops, [a], "试算不会提前落线")
	h.eq(net.used_works(), Vector2i.ZERO, "预览不扣库存")
	h.check(editor._plan(line, [a,b], false, [0]) == preview, "静止重绘不重复寻路")
	editor.move_gesture(b.pos)
	editor.end_gesture(b.pos)
	h.eq(line.geometry.points, preview.path.points, "预览与实际圆角轨道逐点相同")
	h.eq(line.stops, [a,b], "只经过真正的车站")
	h.eq(net.stations.size(), 2, "未创建虚拟车站")
	h.eq(line.geometry.stop_offsets.size(), 2, "不在绕行折点停靠")
	h.check(net.line_survey(line).allowed(Vector2i.ZERO), "过山过河和禁建区均已绕开")
	var raw := LineGeometry.octilinear_route(line.stops, line.bend_flips, false, PackedInt32Array(), line.detours)
	h.check(raw.size() >= 6 and LineGeometry.is_octilinear(raw), "多折线仍然使用八向轨道")
	var inside := true
	var rect := Rect2(Vector2.ZERO, lvl.world_size).grow(-lvl.land_margin)
	var land := DrawUtil.rounded_rect(rect, lvl.land_corner_radius, 10)
	for p in line.geometry.points:
		inside = inside and Geometry2D.is_point_in_polygon(p, land)
	h.check(inside, "不能借地图外缘绕行")
	var reverse := net.plan_route([b,a], false, {}, Vector2i.ZERO, [0])
	var back := LineGeometry.octilinear_route([b,a], reverse.flips, false, PackedInt32Array(), reverse.detours)
	back.reverse()
	h.eq(raw, back, "反向画同一段走同一条通道")
	var other := net.create_line()
	other.set_routing(reverse)
	other.stops = [b,a]
	other.rebuild()
	net.touch()
	h.check(line.geometry.lanes[0] != 0.0 and other.geometry.lanes[0] != 0.0, "反向共线也能分轨")
	editor._segment_line = line
	editor._segment_index = 0
	var original := line.geometry.points
	editor._apply_segment_tap()
	h.eq(line.geometry.points, original, "唯一通道不能改向时保留原线")
	editor.free()


static func _budget(h: TestHarness) -> void:
	h.section("detours/budget")
	var lvl := LevelData.new()
	lvl.start_bridges = 1
	lvl.start_tunnels = 0
	lvl.rivers = [_rect(390, 0, 62, 1200), _rect(767, 390, 118, 244)]
	var net := MetroNetwork.new(lvl)
	var a := net.add_station(Vector2(202, 512), 0)
	var b := net.add_station(Vector2(610, 512), 1)
	var c := net.add_station(Vector2(1130, 512), 2)
	var direct := net.segment_survey(a.pos, c.pos)
	h.eq(direct.cost(), Vector2i(2,0), "主河加湖泊需要两座桥")
	var one := net.plan_route([a,c], false, {}, Vector2i(1,0), [0])
	h.check(one.rerouted and one.allowed(Vector2i(1,0)), "保留唯一不可替代的桥并绕湖")
	h.eq(one.cost(), Vector2i(1,0), "不能用绕行免掉过主河的桥")
	var editor := LineEditor.new()
	editor.setup(net, lvl)
	_draw(editor, [a,b,c])
	var line := net.lines[0]
	h.eq(line.stops, [a,b,c], "延长时可以保留前一段用掉的桥")
	h.eq(net.available_works(), Vector2i.ZERO, "续画不重复使用同一座桥")
	h.check(line.detours.has("1>2") and not line.detours.has("0>1"), "只改动新连接的站对")
	var old := line.detours.duplicate()
	var d := net.add_station(Vector2(1580, 512), 0)
	editor.begin_gesture(editor._handle_world_position(line, false))
	editor.move_gesture(d.pos)
	editor.end_gesture(d.pos)
	h.eq(line.detours, old, "此后加站不会把早先的绕行拉直")
	editor.undo()
	h.eq(line.stops, [a,b,c], "撤销单独的延长操作")
	h.eq(line.detours, old, "撤销保留已有绕行")
	_draw(editor, [c,b])
	h.check(net.lines.size() == 2 and net.lines[1].detours.has("2>1"), "其他线路已占桥时新线也绕行")
	h.eq(net.used_bridges(), 1, "跨线库存准确")
	editor.undo()
	editor.undo()
	h.check(net.lines.is_empty(), "撤销所有线路")
	lvl.start_bridges = 2
	_draw(editor, [a,c])
	h.check(net.lines[0].detours.is_empty() and net.used_bridges() == 2, "有资源时保留直线并正常收费")
	editor.free()


static func _winding(h: TestHarness) -> void:
	h.section("detours/winding")
	var winding := PackedVector2Array([Vector2(380,0), Vector2(460,0), Vector2(460,720),
		Vector2(570,720), Vector2(570,240), Vector2(880,240), Vector2(880,1200),
		Vector2(800,1200), Vector2(800,320), Vector2(650,320), Vector2(650,800), Vector2(380,800)])
	for water in [true, false]:
		var lvl := LevelData.new()
		if water:
			lvl.rivers = [winding]
		else:
			lvl.mountain_zones = [winding]
		var net := MetroNetwork.new(lvl)
		var a := net.add_station(Vector2(205, 513), 0)
		var b := net.add_station(Vector2(1190, 513), 1)
		var one := Vector2i(1,0) if water else Vector2i(0,1)
		h.eq(net.segment_survey(a.pos, b.pos).cost(), one*3, "直连三次穿越同一地块")
		var plan := net.plan_route([a,b], false, {}, one, [0])
		h.check(plan.rerouted and plan.allowed(one), "同一地块有多处交叉时能寻找替代穿越点")
		h.eq(plan.cost(), one, "仅保留一次无法避开的穿越")
		var denied := net.plan_route([a,b], false, {}, Vector2i.ZERO, [0])
		h.check(not denied.allowed(Vector2i.ZERO), "弯曲地块仍将两侧完全隔断")
		h.eq(denied.cost(), one, "工程缺口按绕行后的实际需要提示")
	var lvl := LevelData.new()
	lvl.rivers = [_rect(390, 0, 68, 1200), _rect(570, 405, 135, 256), _rect(915, 0, 65, 1200)]
	var net := MetroNetwork.new(lvl)
	var a := net.add_station(Vector2(204, 530), 0)
	var b := net.add_station(Vector2(1192, 530), 1)
	var plan := net.plan_route([a,b], false, {}, Vector2i(2,0), [0])
	h.check(plan.rerouted and plan.cost() == Vector2i(2,0), "跨两条主河并绕开中间的湖泊")
	lvl = LevelData.new()
	lvl.restricted_zones = [_rect(480,0,133,491), _rect(480,516,133,684)]
	net = MetroNetwork.new(lvl)
	plan = net.plan_route([a,b], false, {}, Vector2i.ZERO, [0])
	h.check(plan.allowed(Vector2i.ZERO) and not plan.detours.is_empty(), "窄通道会在细网格复查")


static func _overlap(h: TestHarness) -> void:
	h.section("detours/retracing")
	var london := LevelData.new()
	CityMaps.get_city("london").configure(london)
	var london_net := MetroNetwork.new(london)
	var london_track := london_net.segment_survey(Vector2(1751.514, 507.3463), Vector2(1539.396, 354.0568))
	h.check(not london_net.is_point_in_water(london_track.path.sample(187.0).origin), "射线对齐河岸顶点时，岸外点仍是陆地")
	var lvl := LevelData.new()
	CityMaps.get_city("wuhan").configure(lvl)
	var net := MetroNetwork.new(lvl)
	var a := net.add_station(Vector2(339.4696, 351.7191), 0)
	var b := net.add_station(Vector2(1949.401, 260.723), 1)
	var c := net.add_station(Vector2(1244.843, 664.1528), 2)
	var same := net.route_survey([a,b,c], false, {"1>2": true})
	h.eq(same.water.size(), 2, "进入长江后原路折返，两次经过相同岸线仍分别计费")
	h.check(same.water.size() == 2 and same.water[0].y < same.water[1].x, "折返点在两次过江之间")
	var plan := net.plan_route([a,b,c], false, {"1>2": true}, Vector2i(0,4), [0,1])
	h.check(not plan.allowed(Vector2i(0,4)), "不能靠重叠的折返段绕过工程预算")


static func _edits(h: TestHarness) -> void:
	h.section("detours/edits")
	var lvl := LevelData.new()
	lvl.start_bridges = 1
	lvl.rivers = [_rect(414, 312, 110, 358), _rect(857, 0, 72, 1200)]
	var net := MetroNetwork.new(lvl)
	var a := net.add_station(Vector2(245, 480), 0)
	var b := net.add_station(Vector2(674, 480), 1)
	var c := net.add_station(Vector2(1160, 480), 2)
	var editor := LineEditor.new()
	editor.setup(net, lvl)
	_draw(editor, [a,c])
	var line := net.lines[0]
	var before := line.geometry.points
	var mid := line.geometry.sample(line.geometry.total_length * 0.42).origin
	editor.begin_gesture(mid)
	editor.move_gesture(b.pos)
	var preview := editor._plan(line, [a,b,c], false, [0,1])
	h.check(preview.allowed(Vector2i(1,0)) and preview.detours.has("0>1"), "插站前段绕湖，为后段留桥")
	editor.end_gesture(b.pos)
	h.eq(line.stops, [a,b,c], "绕行段可命中并插站")
	h.eq(line.geometry.points, preview.path.points, "两段试算与提交完全一致")
	h.eq(net.used_bridges(), 1, "插站只使用一座桥")
	h.check(not line.detours.has("0>2"), "已经拆除的站对不再保存折点")
	editor.undo()
	h.eq(line.geometry.points, before, "撤销插站精确恢复多折点原线")
	editor.free()

	lvl = LevelData.new()
	lvl.restricted_zones = [_rect(440, 400, 125, 203)]
	net = MetroNetwork.new(lvl)
	a = net.add_station(Vector2(200, 500), 0)
	b = net.add_station(Vector2(500, 200), 1)
	c = net.add_station(Vector2(800, 500), 2)
	editor = LineEditor.new()
	editor.setup(net, lvl)
	_draw(editor, [a,b,c,a])
	line = net.lines[0]
	h.check(line.is_loop and line.detours.has("2>0"), "闭环回程可单独绕开保护区")
	h.check(net.line_survey(line).blocked_index < 0, "闭环无穿越")
	var seam := editor._loop_handle_position(line)
	editor.begin_gesture(seam)
	editor.advance(LineEditor.DWELL_REMOVE_TIME + 0.1)
	editor.end_gesture(seam)
	h.check(not line.is_loop and line.detours.is_empty(), "拆环同时移除闭合段的折点")
	editor.begin_gesture(b.pos)
	editor.move_gesture(c.pos)
	editor.end_gesture(c.pos)
	h.eq(line.stops, [a,c,b], "交换站序后新站对寻找通道")
	h.check(line.detours.has("0>2") and net.line_survey(line).blocked_index == -1, "重排也不会穿越保护区")
	editor.undo()
	editor.begin_gesture(editor._handle_world_position(line, false))
	editor.move_gesture(b.pos)
	editor.advance(LineEditor.DWELL_REMOVE_TIME + 0.1)
	editor.end_gesture(b.pos)
	h.check(line.stops == [a,c] and line.detours.has("0>2"), "拖端点停留移站后自动绕行")
	editor.undo()
	editor.undo()
	h.check(line.is_loop and line.detours.has("2>0"), "撤销后恢复原闭环走向")
	editor.free()


static func _sealed(h: TestHarness) -> void:
	h.section("detours/sealed")
	for kind in ["zone", "water", "mountain"]:
		var lvl := LevelData.new()
		lvl.start_bridges = 0
		lvl.start_tunnels = 0
		var barriers: Array[PackedVector2Array] = [_rect(512, 0, 80, 670), _rect(558, 632, 91, 568)]
		var cause := ""
		match kind:
			"zone":
				lvl.restricted_zones = barriers
				lvl.restrictions = [["核心区","Core"], ["湿地","Wetland"]]
				cause = lvl.restriction_text(0)
			"water":
				lvl.rivers = barriers
				cause = Loc.t("桥", "bridge")
			"mountain":
				lvl.mountain_zones = barriers
				cause = Loc.t("隧道", "tunnel")
		var net := MetroNetwork.new(lvl)
		var a := net.add_station(Vector2(200, 412), 0)
		var b := net.add_station(Vector2(380, 412), 1)
		var c := net.add_station(Vector2(1220, 412), 2)
		var editor := LineEditor.new()
		editor.setup(net, lvl)
		var tips: Array[String] = []
		editor.toast_requested.connect(func(msg: String): tips.append(msg))
		_draw(editor, [a,b])
		var line := net.lines[0]
		var original := line.geometry.points
		editor.begin_gesture(editor._handle_world_position(line, false))
		editor.move_gesture(c.pos)
		editor.move_gesture(c.pos + Vector2.ONE)
		editor.end_gesture(c.pos)
		h.eq(tips.size(), 1, "持续悬停只提示一次 " + kind)
		h.check(not tips.is_empty() and tips.back().contains(Loc.t("无法建造", "Cannot build"))
			and tips.back().contains(cause), "不可达提示含具体原因 " + kind)
		h.check(line.geometry.points == original and line.stops == [a,b], "连成一片的障碍不可穿越 " + kind)
		h.eq(net.available_works(), Vector2i.ZERO, "失败不扣库存 " + kind)
		editor.undo()
		h.check(net.lines.is_empty(), "失败不挤占撤销记录 " + kind)
		editor.free()


static func _framing(h: TestHarness) -> void:
	h.section("detours/zoom")
	var city := CityMap.new()
	city.restricted_zones = [_rect(1060, 0, 280, 956)]
	var sim := _new_sim(city)
	var net := sim.network
	var a := net.add_station(Vector2(835, 588), 0)
	var b := net.add_station(Vector2(1630, 602), 1)
	var editor := LineEditor.new()
	editor.setup(net, sim.level)
	sim.current_camera_zoom = sim.camera_zoom_target()
	var original_spawn := sim.spawn_world_rect()
	_draw(editor, [a,b])
	sim.current_camera_zoom = sim.framed_zoom_target()
	h.check(sim.current_camera_zoom < 1.5, "绕到开局画面外的轨道需要拉远镜头")
	h.eq(sim.spawn_world_rect(), original_spawn, "临时拉远不扩大新站生成范围")
	var visible := sim.visible_world_rect()
	var fits := true
	for point in net.lines[0].geometry.points:
		fits = fits and visible.has_point(point)
	h.check(fits, "完整绕行可见")
	editor.undo()
	h.near(sim.framed_zoom_target(), 2.0, 0.001, "撤销后恢复原来开局比例")
	editor.free()


static func _new_sim(city: CityMap) -> Simulation:
	var lvl := LevelData.new()
	city.configure(lvl)
	lvl.development_mode = true
	lvl.start_coins = 30
	lvl.no_station_spawn = true
	lvl.endless = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 37
	return Simulation.new(MetroNetwork.new(lvl), lvl, rng)


static func _resume(h: TestHarness) -> void:
	h.section("detours/resume")
	var city := CityMap.new()
	city.is_custom = true
	city.id = "custom_detour"
	city.mountains = [_rect(708, 370, 180, 225)]
	city.start_tunnels = 0
	var sim := _new_sim(city)
	var net := sim.network
	var editor := LineEditor.new()
	editor.setup(net, sim.level)
	editor.simulation = sim
	var a := net.add_station(Vector2(400, 500), 0)
	var b := net.add_station(Vector2(1210, 500), 1)
	_draw(editor, [a,b])
	sim._auto_assign_new_lines()
	var line := net.lines[0]
	var train := line.trains[0]
	var initial := line.geometry.total_length * 0.55
	train.place_on_line(line, line.geometry.sample(initial).origin)
	var saved := NetworkCheckpoint.capture(sim, RunConfig.development(), city, 37, 1.0)
	var data: Dictionary = bytes_to_var(var_to_bytes(saved))
	h.check(NetworkCheckpoint.valid(data), "绕行折点和行车进度可序列化")
	var other := _new_sim(NetworkCheckpoint.saved_city(data))
	if NetworkCheckpoint.restore(other, data):
		var restored := other.network.lines[0]
		h.eq(restored.detours, line.detours, "存档保留折点")
		h.eq(restored.geometry.points, line.geometry.points, "读档无重新随机选路")
		h.eq(other.network.used_tunnels(), 0, "读档不穿山")
		for i in 60:
			sim.tick(1.0 / 60.0)
			other.tick(1.0 / 60.0)
		h.eq(restored.trains[0].dist, train.dist, "绕行途中续局保持行车里程")
		h.check(train.dist > initial and not net.is_mountain(line.geometry.sample(train.dist).origin), "列车在绕行轨道上前进")
	else:
		h.check(false, "恢复绕行存档")
	for bends in [{"1>0": line.detours["0>1"]}, {"0>1": PackedVector2Array([Vector2(NAN, 0)])},
			{"0>1": PackedVector2Array([Vector2(713, 232)])}, {"0>1": []}]:
		var bad := data.duplicate(true)
		bad.lines[0].detours = bends
		h.check(not NetworkCheckpoint.valid(bad), "拒绝错站对、非法坐标或非八向折点")
	var original := line.geometry.points
	sim.level.start_tunnels = 1
	editor._segment_line = line
	editor._segment_index = 0
	editor._apply_segment_tap()
	h.check(line.detours.is_empty() and net.used_tunnels() == 1, "取得隧道后可手动恢复直穿")
	h.check(train.legacy_active and train.legacy_geometry.points == original, "行驶中的车沿旧弯道收尾")
	var old := NetworkCheckpoint.capture(sim, RunConfig.development(), city, 37, 1.0)
	old.version = 2
	old.lines[0].erase("detours")
	var migrated := _new_sim(city)
	h.check(NetworkCheckpoint.restore(migrated, old), "没有折点字段的第二版存档仍可读")
	editor.undo()
	h.check(line.geometry.points == original and net.used_tunnels() == 0, "撤销改直同时回收隧道")
	editor.free()
