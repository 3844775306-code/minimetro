extends RefCounted
const Mask := preload("res://view/tunnel_mask.gd")


static func run(h: TestHarness) -> void:
	_partial(h)
	_terrain(h)
	_changes(h)


static func _partial(h: TestHarness) -> void:
	h.section("visual/partial")
	var level := LevelData.new()
	var net := MetroNetwork.new(level)
	var a := net.add_station(Vector2(200,500), 0)
	var b := net.add_station(Vector2(1750,500), 1)
	var c := net.add_station(Vector2(440,500), 2)
	var d := net.add_station(Vector2(1120,500), 1)
	var e := net.add_station(Vector2(1300,500), 3)
	var f := net.add_station(Vector2(630,500), 4)
	var paths := [[a,b],[d,c],[f,e]]
	for pair in paths:
		var line := net.create_line()
		line.add_stop(pair[0])
		line.add_stop(pair[1])
	net.touch()
	var track := net.lines[0].geometry.track()
	h.near(track.total_length, 1550, 0.01, "显示分轨不改变里程")
	h.near(track.sample(125).origin.y, 500, 0.01, "非共线部分保持在原位")
	h.near(track.sample(1280).origin.y, 500, 0.01, "离开重叠区回到中心")
	h.check(track.sample(430).origin.y < 493.0, "局部并线数量变化时贯通轨道不挤回中心")
	var controls := preload("res://ui/network_controls.gd")
	var canvas := Transform2D(0.0, Vector2(1.5, 1.5), 0.0, Vector2(-180, -73))
	var cells: Dictionary = controls._track_cells(net, canvas)
	var center_screen := canvas * Vector2(870, 500)
	h.check(controls._covers_track(Rect2(center_screen - Vector2(30, 25), Vector2(60, 50)), cells), "线号避开平移缩放后的轨道")
	h.check(not controls._covers_track(Rect2(center_screen - Vector2(30, 121), Vector2(60, 50)), cells), "轨道旁的空白区域可放线号")
	var editor := LineEditor.new()
	editor.setup(net,level)
	for i in 3:
		var line := net.lines[i]
		var center := Vector2(870, 500)
		var point := line.geometry.track().sample(line.geometry.nearest_distance(center)).origin
		h.near(point.y, 486 + 14 * i, 0.1, "相反方向保持视觉分轨顺序")
		h.eq(editor._line_hit(point).get("line"), line, "局部并线可被独立命中")
		var copy := line.geometry.clone()
		h.eq(copy.track().points, line.geometry.track().points, "收尾列车沿原有分轨行驶")
	editor.focus_id = net.lines[1].id
	h.eq(editor._line_hit(Vector2(870, 502)).get("line"), net.lines[1], "聚焦后可定向编辑")
	var train := Train.new()
	train.line_version = net.lines[0].version
	train.dist = 670
	train.carriages = 1
	net.lines[0].trains.append(train)
	for part in [Vector2(870, 500), Vector2(810, 500)]:
		editor.begin_gesture(part)
		h.eq(editor._segment_line, net.lines[1], "聚焦轨道可穿过邻线列车及车厢选取")
		editor.cancel_gesture()
	editor.focus_id = -1
	editor.begin_gesture(Vector2(870, 486))
	h.eq(editor._fleet_train, train, "退出聚焦后可调车")
	editor.cancel_gesture()
	level.mountain_zones = [PackedVector2Array([Vector2(800,400), Vector2(930,400), Vector2(930,590), Vector2(800,590)])]
	editor.begin_gesture(Vector2(870, 486))
	h.eq(editor._segment_line, net.lines[0], "看不见的车不遮挡轨道选择")
	editor.cancel_gesture()
	editor.free()
	net.remove_line(net.lines[2])
	net.remove_line(net.lines[1])
	h.eq(net.lines[0].geometry.track(), net.lines[0].geometry, "其他线移除后清除局部轨道")
	var reverse := net.create_line()
	reverse.add_stop(b)
	reverse.add_stop(a)
	var branch := net.create_line()
	branch.add_stop(c)
	branch.add_stop(d)
	net.touch()
	h.near(net.lines[0].geometry.track().sample(640).origin.y, 486, 0.1, "完整共线和局部共线混合时左线让出中间")
	h.near(reverse.geometry.track().sample(910).origin.y, 514, 0.1, "反方向完整共线留在右侧")
	h.near(branch.geometry.track().sample(400).origin.y, 500, 0.1, "中途汇入的线路占据中间")
	h.near(reverse.geometry.track().sample(200).origin.y, 507, 0.1, "局部重合以外仍按两线排布")


static func _terrain(h: TestHarness) -> void:
	h.section("visual/mask")
	var level := LevelData.new()
	level.world_size = Vector2(320,180)
	level.mountain_zones = [PackedVector2Array([Vector2(-20,30), Vector2(290,30), Vector2(220,160), Vector2(25,120)])]
	level.rivers = [PackedVector2Array([Vector2(110,-5),Vector2(155,-5),Vector2(140,190),Vector2(85,190)])]
	var mask := Mask.raster(level)
	h.check(mask.get_pixel(65,73).r > 0.9, "车厢入山时遮挡")
	h.check(mask.get_pixel(120,73).r < 0.1, "山水重叠处优先用桥，车不隐藏")
	h.check(mask.get_pixel(283,132).r < 0.1, "洞外可见")
	var errors := 0
	for x in range(4,315,7):
		for y in range(3,180,5):
			var p := Vector2(x + 0.5,y + 0.5)
			if TerrainSurvey.distance_to(p,level.mountain_zones) > 0.0 and mask.get_pixel(x,y).r > 0.9:
				errors += 1
	h.eq(errors, 0, "斜边遮罩与地形一致")
	level = LevelData.new()
	var mission := DispatchPuzzles.new("ridge")
	mission.configure(level)
	var net := MetroNetwork.new(level)
	mission.populate(net)
	h.check(not net.is_mountain(Vector2(1160, 785)), "山口保留平地")
	h.eq(net.segment_survey(net.stations[1].pos, net.stations[3].pos).tunnels.size(), 1, "穿山消耗一条隧道")
	var plan := net.plan_route([net.stations[1], net.stations[3]], false, {}, Vector2i.ZERO, [0])
	h.check(plan.allowed(Vector2i.ZERO) and not plan.detours.is_empty(), "无隧道时能改道绕山")
	var tunnel := net.create_line()
	tunnel.add_stop(net.stations[1])
	tunnel.add_stop(net.stations[3])
	var local := net.create_line()
	local.add_stop(net.stations[0])
	local.add_stop(net.stations[1])
	net.touch()
	var ink := BridgeLayer.Markings.new()
	ink.rebuild(net)
	h.eq(ink.portals.size(), 2, "穿山线路的两个洞门")
	ink.rebuild(net, Vector2.ZERO, Vector2.ONE, local.id)
	h.eq(ink.portals.size(), 0, "聚焦普通线时隐藏邻线洞门")
	ink.rebuild(net, Vector2.ZERO, Vector2.ONE, tunnel.id)
	h.eq(ink.bores.size(), 1, "聚焦穿山线路保留隧道")


static func _changes(h: TestHarness) -> void:
	h.section("visual/track-animation")
	var a := Vector2(10,50)
	var b := Vector2(240,50)
	var c := Vector2(460,50)
	var before := PackedVector2Array([a,b])
	var after := PackedVector2Array([a,b,c])
	var parts := LineLayer.changed_parts(before, after)
	h.eq(parts.head, before, "保留已铺设区段")
	h.eq(parts.fresh, PackedVector2Array([b,c]), "从已有端点延伸")
	parts = LineLayer.changed_parts(after, before)
	h.eq(parts.old, PackedVector2Array([b,c]), "撤去尾部区段")
	parts = LineLayer.changed_parts(PackedVector2Array([b,c]), after)
	h.eq(parts.fresh, PackedVector2Array([b,a]), "首端延伸从里向外")
