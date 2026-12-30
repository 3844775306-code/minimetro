extends RefCounted
## 地形、编辑手势、经济与旧版续局共用的回归样例。


static func run(h: TestHarness) -> void:
	_intervals(h)
	_works(h)
	_protected(h)
	_economy(h)
	_migrate(h)
	_atlas(h)


static func _rect(x: float, y: float, w: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x+w, y), Vector2(x+w, y+height), Vector2(x, y+height)])


static func _intervals(h: TestHarness) -> void:
	h.section("terrain/crossings")
	var lvl := LevelData.new()
	lvl.rivers = [_rect(390, 200, 150, 600), _rect(488, 350, 72, 200)]
	var net := MetroNetwork.new(lvl)
	var a := Vector2(200, 500)
	var b := Vector2(800, 500)
	var cross := net.segment_survey(a, b)
	h.eq(cross.cost(), Vector2i(1, 0), "交汇的水面合成一座桥")
	h.eq(cross.water, [Vector2(190, 360)], "精确岸线里程")
	lvl.rivers = [PackedVector2Array([Vector2(300, 250), Vector2(700, 250), Vector2(700, 680),
		Vector2(610, 680), Vector2(610, 320), Vector2(380, 320), Vector2(380, 680), Vector2(300, 680)])]
	h.eq(net.segment_survey(a,b).cost(), Vector2i(2,0), "蜿蜒河道上岸再下水算两座桥")
	lvl.mountain_zones = [_rect(322, 260, 305, 519)]
	h.eq(net.segment_survey(a,b).cost(), Vector2i(2,1), "两水之间的山脊另计隧道")
	lvl.rivers = [_rect(450, 200, 68, 600)]
	h.eq(net.segment_survey(a,b).cost(), Vector2i(1,2), "山峡中水面覆盖山体，两侧隧道独立")
	lvl.rivers = []
	lvl.mountain_zones = [_rect(287, 348, 313, 160), _rect(509, 432, 100, 84)]
	h.eq(net.segment_survey(Vector2(200,300),b).cost(), Vector2i(0,1), "曲线穿过相连山体只占一条")
	lvl.mountain_zones = [_rect(566, 300, 1.5, 470)]
	h.eq(net.segment_survey(a,b).cost(), Vector2i(0,1), "窄岭不被采样步长跳过")
	lvl.rivers = [_rect(420, 200, 60, 650)]
	var backtrack: Array[Station] = [
		net.add_station(Vector2(200, 500), 0), net.add_station(Vector2(880, 500), 1),
		net.add_station(Vector2(302, 500), 2), net.add_station(Vector2(760, 500), 0)]
	var repeated := net.route_survey(backtrack, false, {})
	h.eq(repeated.cost(), Vector2i(3, 3), "同一路段折返时，三次过河穿山各自计费")
	h.check(repeated.water.size() == 3 and repeated.water[0].y < repeated.water[1].x
		and repeated.water[1].y < repeated.water[2].x, "重复岸线的各段里程按行车顺序递增")


static func _works(h: TestHarness) -> void:
	h.section("terrain/budget")
	var lvl := LevelData.new()
	lvl.rivers = [_rect(376, 0, 58, 1200)]
	lvl.mountain_zones = [_rect(583, 0, 102, 1200)]
	lvl.start_bridges = 3
	var net := MetroNetwork.new(lvl)
	var a := net.add_station(Vector2(200, 400), 0)
	var b := net.add_station(Vector2(800, 400), 1)
	var c := net.add_station(Vector2(815, 720), 2)
	var editor := LineEditor.new()
	editor.setup(net, lvl)
	var messages := []
	editor.toast_requested.connect(func(msg): messages.append(msg))
	for budget in [Vector2i(3, 0), Vector2i(0, 3), Vector2i.ZERO]:
		lvl.start_bridges = budget.x
		lvl.start_tunnels = budget.y
		editor.begin_gesture(a.pos)
		editor.move_gesture(b.pos)
		editor.end_gesture(b.pos)
		h.eq(net.lines.size(), 0, "工程不可抵用 %s" % str(budget))
		h.eq(net.available_works(), budget, "失败不占库存")
	h.eq(messages.size(), 3, "缺桥、缺隧道、两者都缺均告知")
	h.check(messages[0] != messages[1] and messages[1] != messages[2], "缺口分开提示")
	lvl.start_bridges = 2
	lvl.start_tunnels = 1
	editor.begin_gesture(a.pos)
	editor.move_gesture(b.pos)
	editor.move_gesture(c.pos)
	editor.move_gesture(a.pos)
	editor.end_gesture(a.pos)
	h.eq(net.used_works(), Vector2i.ONE, "一段同时收费")
	h.check(not net.lines[0].is_loop, "缺隧道不能闭环")
	h.eq(net.lines[0].stops, [a,b,c], "拒绝闭环保留已画线路")
	var layer := BridgeLayer.new()
	layer.setup(net)
	layer._rebuild()
	h.eq(layer.markings.marks.size(), 2, "一座桥两处桥台")
	h.eq(layer.markings.portals.size(), 2, "一条隧道两个洞口")
	layer.free()
	editor.begin_gesture(editor._handle_world_position(net.lines[0], false))
	editor.move_gesture(a.pos)
	editor.end_gesture(a.pos)
	h.check(not net.lines[0].is_loop, "单独重试闭环仍被拒绝")
	editor.undo()
	h.check(net.lines.is_empty(), "失败的闭环不占撤销记录")
	h.eq(net.used_works(), Vector2i.ZERO, "撤销同时回收桥梁与隧道")
	lvl.start_tunnels = 2
	editor.begin_gesture(a.pos)
	for st in [b,c,a]:
		editor.move_gesture(st.pos)
	editor.end_gesture(a.pos)
	h.check(net.lines[0].is_loop, "工程够时可闭环")
	h.eq(net.used_works(), Vector2i(2,2), "回程单独收费")
	net.remove_line(net.lines[0])
	h.eq(net.used_works(), Vector2i.ZERO, "拆线释放全部工程")
	editor.free()


static func _protected(h: TestHarness) -> void:
	h.section("terrain/protected")
	var lvl := LevelData.new()
	lvl.start_bridges = 99
	lvl.start_tunnels = 99
	lvl.restricted_zones = [_rect(346, 334, 132, 99)]
	lvl.restrictions = [["遗址保护区", "Heritage site"]]
	var net := MetroNetwork.new(lvl)
	var editor := LineEditor.new()
	editor.setup(net, lvl)
	var messages := []
	editor.toast_requested.connect(func(msg): messages.append(msg))
	var a := net.add_station(Vector2(200, 200), 0)
	var b := net.add_station(Vector2(800, 510), 1)
	h.check(not net.station_site_clear(Vector2(387, 380)), "保护区禁止设站")
	h.check(not net.station_site_clear(Vector2(341, 345)), "站台边缘避开禁建区")
	h.eq(net.segment_survey(a.pos, b.pos).blocked_index, 0, "默认折向被挡")
	editor.begin_gesture(a.pos)
	editor.move_gesture(b.pos)
	editor.end_gesture(b.pos)
	var line := net.lines[0]
	h.check(line.is_segment_flipped(0), "新线改从另一侧转弯")
	h.eq(net.line_survey(line).blocked_index, -1, "提交的线路绕开禁区")
	editor._segment_line = line
	editor._segment_index = 0
	editor._apply_segment_tap()
	h.check(not line.detours.is_empty(), "手动翻折受阻时改走多个折点")
	h.eq(net.line_survey(line).blocked_index, -1, "手动翻折也不会穿过禁建区")
	net.remove_line(line)
	var p := net.add_station(Vector2(190, 380), 2)
	var q := net.add_station(Vector2(657, 380), 1)
	editor.begin_gesture(p.pos)
	editor.move_gesture(q.pos)
	editor.end_gesture(q.pos)
	h.eq(net.lines.size(), 1, "直线两侧有通道时自动绕开保护区")
	h.check(not net.lines[0].detours.is_empty() and net.line_survey(net.lines[0]).blocked_index < 0,
		"即使桥隧充足也不能直穿保护区")
	net.remove_line(net.lines[0])
	var via := net.add_station(Vector2(410, 150), 0)
	editor.begin_gesture(p.pos)
	editor.move_gesture(via.pos)
	editor.move_gesture(q.pos)
	editor.end_gesture(q.pos)
	line = net.lines[0]
	editor._segment_line = line
	editor._dwell_station = via
	editor._remove_segment_endpoint()
	h.eq(line.stops, [p,q], "删除中间站时自动绕行")
	h.eq(net.line_survey(line).blocked_index, -1, "删除中间站后依然避开保护区")
	editor.free()


static func _sim(city: CityMap) -> Simulation:
	var lvl := LevelData.new()
	city.configure(lvl)
	lvl.development_mode = true
	lvl.start_coins = 500
	var rng := RandomNumberGenerator.new()
	rng.seed = 137
	return Simulation.new(MetroNetwork.new(lvl), lvl, rng)


static func _economy(h: TestHarness) -> void:
	h.section("terrain/economy")
	var flat := _sim(CityMaps.get_city("london"))
	h.eq(ShopCatalog.items(flat.level).size(), 6, "平原地图不售隧道")
	h.check(not flat.purchase("tunnel") and flat.coins == 500, "平原不能购买隧道")
	var sim := _sim(CityMaps.get_city("chongqing"))
	h.eq(ShopCatalog.items(sim.level).size(), 7, "山地商店可单独购买隧道")
	var original := sim.level.start_tunnels
	h.check(sim.purchase("tunnel"), "可购买")
	h.eq(sim.level.start_tunnels, original + 1, "隧道入库")
	h.eq(sim.shop_price("tunnel"), 50, "隧道独立涨价")
	h.eq(sim.shop_price("bridge"), 30, "桥梁价格不受影响")
	h.eq(sim.ops.week.construction, 40, "计入工程支出")
	sim.apply_upgrade("tunnel")
	h.eq(sim.level.start_tunnels, original + 2, "周奖励入库")
	var rolled := false
	var flat_rolled := false
	for i in 60:
		for card in sim._roll_cards():
			rolled = rolled or card.id == "tunnel"
		for card in flat._roll_cards():
			flat_rolled = flat_rolled or card.id == "tunnel"
	h.check(rolled and not flat_rolled, "按地形过滤周奖励")
	sim.apply_upgrade("tunnel")
	sim.apply_upgrade("tunnel")
	h.eq(sim.level.start_tunnels, sim.level.max_tunnels, "周卡不超上限")
	sim.network.add_station(Vector2(670, 530), 0)
	var data := NetworkCheckpoint.capture(sim, RunConfig.development(), CityMaps.get_city("chongqing"), 137, 1.0)
	var copy := _sim(NetworkCheckpoint.saved_city(data))
	h.check(NetworkCheckpoint.restore(copy, data), "山城进度恢复")
	h.eq(copy.level.start_tunnels, sim.level.start_tunnels, "隧道额度可存档")
	h.eq(copy.shop_price("tunnel"), 50, "隧道购买次数可存档")


static func _migrate(h: TestHarness) -> void:
	h.section("terrain/checkpoint")
	var city := CityMaps.legacy_city("beijing")
	var old := _sim(city)
	old.network.add_station(Vector2(1215, 610), 0)
	var data := NetworkCheckpoint.capture(old, RunConfig.development(), city, 101, 1.0)
	data.erase("layout")
	data.version = 1
	data.limits.pop_back()
	h.check(NetworkCheckpoint.valid(data), "旧版存档仍可读")
	var source := NetworkCheckpoint.saved_city(data)
	h.eq(source.layout_version, 1, "旧版使用存档时期的地形")
	var loaded := _sim(source)
	h.check(NetworkCheckpoint.restore(loaded, data), "旧存档可续局")
	h.eq(loaded.network.restricted_at(Vector2(1215, 610)), -1, "旧站不会落入新禁区")
	var current := _sim(CityMaps.get_city("beijing"))
	h.eq(current.network.restricted_at(Vector2(1215, 610)), 0, "新局启用新地形")
	var saved := NetworkCheckpoint.capture(loaded, RunConfig.development(), source, 101, 1.0)
	h.eq(NetworkCheckpoint.saved_city(saved).layout_version, 1, "旧局重存后仍保留原版地形")
	h.check(NetworkCheckpoint.valid(saved), "迁移后结构合法")
	saved.limits[2] = -1
	h.check(not NetworkCheckpoint.valid(saved), "拒绝负隧道额度")
	var old_harbour := _sim(CityMaps.legacy_city("hongkong"))
	h.eq(old_harbour.level.station_margin, 220.0, "旧香港保留原扩站边界")
	h.eq(old_harbour.level.station_water_clearance, 36.0, "旧香港保留原岸线间距")
	var new_harbour := _sim(CityMaps.get_city("hongkong"))
	h.eq(new_harbour.level.station_margin, 178.0, "新香港使用更宽的设站区域")


static func _atlas(h: TestHarness) -> void:
	h.section("terrain/atlas")
	for city in CityMaps.all():
		if city.is_custom:
			continue
		h.check(city.landmarks.size() >= 3, "地名标记 " + city.id)
		h.eq(city.mountains.is_empty(), city.start_tunnels == 0, "地形与库存对应 " + city.id)
		h.eq(city.restricted_zones.size(), city.restrictions.size(), "每个禁区有原因 " + city.id)
		for area in city.mountains + city.restricted_zones:
			h.check(not Geometry2D.triangulate_polygon(area).is_empty(), "地块轮廓合法 " + city.id)
		for area in city.restricted_zones:
			for river in city.rivers:
				h.check(Geometry2D.intersect_polygons(area, river).is_empty(), "保护区在岸上 " + city.id)
