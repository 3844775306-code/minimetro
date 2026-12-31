extends RefCounted
const Mask := preload("res://view/tunnel_mask.gd")


static func run(h: TestHarness) -> void:
	_partial(h)
	_terrain(h)
	_changes(h)
	_framing(h)
	_passengers(h)
	_progress(h)
	_feedback(h)
	_touch_targets(h)


static func _feedback(h: TestHarness) -> void:
	h.section("visual/feedback")
	var fx := FxLayer.new()
	var pos := Vector2(31,75)
	fx.spawn_snap(pos)
	h.eq(fx._rings.size(),1,"合法落点只加一圈")
	fx._process(0.12)
	h.check(fx._rings.is_empty(),"吸附反馈在 120 毫秒内结束")
	fx.spawn_overload(pos)
	h.eq(fx._rings.size(),1,"风险提醒进入队列")
	fx.reduce_motion = true
	fx.spawn_overload(pos)
	fx.spawn_snap(pos)
	h.check(fx._rings.is_empty(),"切换减少动态效果会清除和阻止扩散环")
	fx.spawn_delivery(pos,1)
	fx.spawn_delivery(pos,3)
	h.check(fx._texts.size()==1 and fx._texts[0].count==4,"减少动态效果仍保留合并后的送达数")
	fx.free()
	h.eq(Shape.Kind.size(),12,"站点、车厢与站台图集覆盖全部 12 种形状")


static func _touch_targets(h: TestHarness) -> void:
	h.section("visual/touch")
	var panel := preload("res://ui/transit_panel.gd").new(null)
	panel.hits = {"left":Rect2(3,6,25,22), "right":Rect2(44,6,28,22), "discard":Rect2(98,5,24,20)}
	panel.vp = Vector2(180,90)
	h.eq(panel.touch_hit(Vector2(30,16),1),"left","空隙靠左时选择左边")
	h.eq(panel.touch_hit(Vector2(42,16),1),"right","空隙靠右时选择右边")
	h.eq(panel.touch_hit(Vector2(24,16),1),"left","直接命中优先")
	h.eq(panel.touch_hit(Vector2(12,39),1,Rect2(0,35,180,40)),"","地图范围不被菜单抢占")
	h.eq(panel.touch_hit(Vector2(110,28),1),"","不扩张丢弃操作")
	h.eq(panel.touch_hit(Vector2(110,20),1),"discard","原确认按钮仍然可用")
	panel.direct_only["right"] = true
	h.eq(panel.touch_hit(Vector2(42,16),1),"","确认覆盖时不响应按钮边缘空隙")
	h.eq(panel.touch_hit(Vector2(50,16),1),"right","确认覆盖仍可点明示区域")


static func _progress(h: TestHarness) -> void:
	h.section("visual/city-progress")
	const Medals := preload("res://sim/milestones.gd")
	const Style := preload("res://ui/rail_style.gd")
	var stats := Medals.new()
	for key in Medals.GOALS.keys() + Medals.CITIES.keys():
		h.check(Style.ICONS.has(Style.MEDAL_ICONS.get(key, "")), "手册中的徽章有对应图标 " + key)
	for id in Medals.CITIES:
		var columns := 3 if id == "wuhan" else 2 if id == "beijing" else 1
		var empty := stats.city_progress(id)
		h.eq(empty.parts.size(), columns, "各城市显示独立目的地 " + id)
		h.eq(empty.remaining, columns * Medals.targets(id)[0], "空局显示到一星实际人数 " + id)
	stats.counters = {"city": 199, "0": 72, "1": 60, "2": 59}
	var before := stats.counters.duplicate()
	h.eq(stats.city_progress("chongqing").remaining, 81, "穿山线路只计已送达乘客")
	h.eq(stats.city_progress("wuhan").remaining, 1, "汉口多送达不能抵扣武昌的缺口")
	h.eq(stats.city_progress("beijing").remaining, 68, "进出城的缺口相加")
	h.eq(stats.counters, before, "查看差额不会改动本局数据")
	stats.counters = {"0": 128, "1": 87, "2": 0}
	var progress := stats.city_progress("beijing")
	h.eq(progress.parts[0][1], 87, "进城与出城顺序")
	h.eq(progress.remaining, 13, "足够的出城客流不抵扣进城缺口")
	stats.counters = {"0": 60, "1": 70, "2": 80}
	h.eq(stats.city_progress("wuhan").remaining, 0, "三镇满星不出现负数")
	stats.counters = {"0": 6, "1": 6, "2": 7}
	h.eq(stats.city_progress("wuhan").remaining, 41, "获得一星后改为累计通往二星的差额")


## 同一条带绕行的线路先后经过三个规模。站点和离站很远的折点都必须留在操作栏之间。
static func _framing(h: TestHarness) -> void:
	h.section("visual/map-frame")
	var controls := preload("res://ui/network_controls.gd").new(null)
	var gestures := preload("res://input/map_gestures.gd").new()
	var level := LevelData.new()
	var net := MetroNetwork.new(level)
	var camera := Camera2D.new()
	var sizes := [Vector2(2400, 1200), Vector2(2400, 1350), Vector2(2880, 1200),
		Vector2(2400, 2290), Vector2(2400, 5193)]
	var a := net.add_station(Vector2(1020, 590), 0)
	var b := net.add_station(Vector2(1320, 590), 1)
	var line := net.create_line()
	line.add_stop(a)
	line.add_stop(b)
	line.detours[LineGeometry.segment_key(a.id, b.id)] = PackedVector2Array([Vector2(1020, 94), Vector2(1320, 94)])
	line.rebuild()
	net.touch()
	for n in [7, 23, 60]:
		while net.stations.size() < n:
			var i := net.stations.size()
			net.add_station(Vector2(95 + i % 10 * 244, 102 + i / 10 * 199), i % 5)
		var version := net.version
		for size: Vector2 in sizes:
			var safe := controls.map_area(size)
			gestures.follow(camera, net, size, 2.2, false, 0.016, safe, true)
			var pos := camera.position
			var zoom := camera.zoom
			var in_bounds := true
			for station in net.stations:
				var screen := (station.pos - pos) * zoom + size * 0.5
				if not safe.has_point(screen) or controls.on_bar(screen, size):
					in_bounds = false
			for point in line.geometry.track().points:
				in_bounds = in_bounds and safe.has_point((point - pos) * zoom + size * 0.5)
			h.check(in_bounds, "%d 站与绕行轨道不进入控件区域 %s" % [n, size])
			gestures.follow(camera, net, size, 0.3, true, 1.0, safe, true)
			h.check(camera.position == pos and camera.zoom == zoom, "画线时相机静止")
		h.eq(net.version, version, "切换横竖屏不修改路网")
	# 竖屏可见范围超出城市高度时，需要临时居中。转回原尺寸后仍应停在原城区。
	gestures.manual = true
	gestures.zoom = 2.55
	for point: Vector2 in [Vector2(425,204), Vector2(1975,996)]:
		gestures.center = point
		gestures.fit(camera,Vector2(2400,1350),level.world_size)
		h.eq(camera.position,point,"横屏局部视野")
		gestures.fit(camera,Vector2(2400,5193),level.world_size)
		h.eq(camera.position.y,level.world_size.y*0.5,"竖屏临时居中")
		gestures.fit(camera,Vector2(2400,1350),level.world_size)
		h.eq(camera.position,point,"横竖屏往返后恢复原来视野")
	camera.free()


static func _passengers(h: TestHarness) -> void:
	h.section("visual/queue-summary")
	var net := MetroNetwork.new(LevelData.new())
	var st := net.add_station(Vector2(680, 610), 0)
	for i in 6:
		st.waiting.append(Passenger.new(1, 0.0, st.pos))
	var p := st.pos + PassengerLayer._slot_offset(0)
	h.check(PassengerLayer.aggregate(st, true, -1), "远景合并长队")
	h.check(PassengerLayer.pick(net, p, false, false, true) == null, "隐藏的乘客不能拦截操作")
	h.eq(PassengerLayer.pick(net, p, false, false, true, st.id), st.waiting.front(), "点站展开后能追踪具体乘客")
	h.eq(PassengerLayer.pick(net, p, false, false), st.waiting.front(), "近景恢复逐人显示")
	h.check(PassengerLayer.pick(net, p, true, true, true, st.id) == null, "热图只展示人数")
	st.waiting.pop_back()
	h.check(not PassengerLayer.aggregate(st, true, -1), "短队列保留目的地图标")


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
