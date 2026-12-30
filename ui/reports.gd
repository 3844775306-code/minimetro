extends "res://ui/transit_panel.gd"
## 运营面板只在暂停时打开。小地图与车站诊断共享同一组站点，不依赖相机缩放。
var active := false
var tab := 0
var line_page := 0
var history_index := 0
var dispatching := false
var managed: MetroLine
var feedback := ""
var failed := false
var selected: Station
var sim: Simulation
var markers := {}
var _marker_radius := 42.0
const SHEET := Vector2(1260, 2310)
var _series: Array[float] = []
var _info := {}
var _terrain := preload("res://view/terrain_ink.gd").new()
var _map_rect := Rect2()
const ROWS := 7
const ORIGIN := Color("#AF4D22")
var group_index := -1
const Milestones := preload("res://sim/milestones.gd")


func open(simulation: Simulation, station: Station = null) -> void:
	active = true
	sim = simulation
	tab = 0
	line_page = 0
	history_index = 0
	dispatching = false
	managed = null
	feedback = ""
	_map_rect = Rect2()
	_series = ServiceReport.forecast(sim)
	select(station if station != null else ServiceReport.busiest(sim.network))


func _has_mission() -> bool:
	return sim != null and sim.mission != null and sim.mission.id in DispatchPuzzles.IDS


func show_mission() -> void:
	if _has_mission():
		tab = 5
		group_index = sim.mission.next_group()


func close() -> void:
	active = false
	hits.clear()
	markers.clear()
	selected = null
	managed = null
	sim = null


func select(station: Station) -> void:
	selected = station
	if managed == null or (station != null and not managed.has_station(station)):
		if station != null and not station.line_ids.is_empty():
			managed = sim.network.line_by_id(station.line_ids[0])
		elif not sim.network.lines.is_empty() and managed == null:
			managed = sim.network.lines[0]
	feedback = ""
	_info = ServiceReport.inspect(sim, station) if station != null else {}


func click(point: Vector2) -> String:
	var action := hit(point)
	if action.is_empty() and tab in [0, 3]:
		var best := _marker_radius
		var nearest: Station
		for st in markers:
			var distance := point.distance_to(markers[st])
			if distance < best:
				best = distance
				nearest = st
		if nearest != null:
			select(nearest)
	if tab == 5 and action.begins_with("group/"):
		group_index = int(action.get_slice("/", 1))
		return ""
	if sim.is_development() and _manage_action(action):
		return ""
	match action:
		"stations": tab = 0
		"routes": tab = 1
		"weekly": tab = 2
		"goals": tab = 4
		"timetable": show_mission()
		"busy": select(ServiceReport.busiest(sim.network))
		"previous": cycle(-1)
		"next": cycle(1)
		_: return action
	return ""


func cycle(direction: int) -> void:
	feedback = ""
	if tab == 5:
		if not sim.mission.waves.is_empty():
			group_index = posmod(group_index + direction, sim.mission.waves.size())
		return
	if tab == 3 and dispatching:
		var lines := sim.network.lines
		if not lines.is_empty():
			_select_line(lines[posmod(lines.find(managed) + direction, lines.size())])
		return
	match tab:
		0, 3:
			var stops := sim.network.stations
			if not stops.is_empty():
				select(stops[posmod(stops.find(selected) + direction, stops.size())])
		1:
			line_page = posmod(line_page + direction, maxi(1, ceili(sim.network.lines.size() / float(ROWS))))
		2:
			history_index = posmod(history_index + direction, sim.ops.history.size() + 1)


func draw(size: Vector2) -> void:
	begin(size)
	mask_screen()
	if narrow():
		_compact_header()
	else:
		_header()
	match tab:
		0: _stations()
		1: _lines()
		2: _accounts()
		3: _management()
		4: _goals()
		5: _mission_report()
	if narrow():
		finish_region()


func _header() -> void:
	fill(r(70, 45, 2260, 1110), PAPER, 28.0)
	if _has_mission():
		button("timetable", r(140, 95, 370, 90), Loc.t("关卡任务 Q", "Objectives Q"), tab == 5)
	elif sim.milestones.enabled:
		button("goals", r(140, 95, 370, 90), Loc.t("城市挑战", "City goals"), tab == 4)
	else:
		label(Loc.t("运营", "Reports"), r(140, 94, 358, 95), 50)
	button("stations", r(538, 95, 214, 90), Loc.t("客流", "Demand"), tab == 0)
	button("routes", r(768, 95, 202, 90), Loc.t("线路", "Routes"), tab == 1)
	if sim.is_development():
		button("weekly", r(986, 95, 190, 90), Loc.t("周报", "Weekly"), tab == 2)
		button("manage", r(1192, 95, 222, 90), Loc.t("建设调度", "Manage"), tab == 3)
		button("room", r(1431, 95, 218, 90), Loc.t("调度室 D", "Dispatch D"), true, 25, TEAL)
	if sim.is_development() or sim.level.sandbox:
		button("save", r(1670, 95, 302, 90), Loc.t("手动存档", "Save game"))
	button("close", r(1996, 95, 268, 90), Loc.t("返回地图", "Back"), true, 28, INK)
	rule(136, 223, 2264)


func _compact_header() -> void:
	fit_region(SHEET)
	fill(r(14, 14, 1232, 2282), PAPER, 30.0)
	if _has_mission():
		button("timetable", r(60, 53, 404, 92), Loc.t("关卡任务", "Objectives"), tab == 5)
	elif sim.milestones.enabled:
		button("goals", r(60, 53, 404, 92), Loc.t("城市挑战", "City goals"), tab == 4)
	else:
		label(Loc.t("运营", "Reports"), r(60, 54, 403, 89), 46)
	if sim.is_development() or sim.level.sandbox:
		button("save", r(509, 53, 331, 92), Loc.t("手动存档", "Save game"))
	button("close", r(870, 53, 330, 92), Loc.t("返回地图", "Back"), true, 28, INK)
	var width := 209 if sim.is_development() else 558
	button("stations", r(60, 171, width, 92), Loc.t("客流", "Demand"), tab == 0)
	button("routes", r(84 + width, 171, width, 92), Loc.t("线路", "Routes"), tab == 1)
	if sim.is_development():
		button("weekly", r(526, 171, width, 92), Loc.t("周报", "Weekly"), tab == 2)
		button("manage", r(759, 171, width, 92), Loc.t("建设调度", "Manage"), tab == 3)
		button("room", r(991, 171, width, 92), Loc.t("调度室", "Dispatch"), true, 25, TEAL)
	rule(60, 299, 1200)
	origin = Vector2(-80, 87)


## 竖屏把地图旁的诊断或调度面板放到下半页，按钮和小地图坐标都保留屏幕命中区。
func _detail_area() -> void:
	if narrow():
		finish_region()
		var k := minf(vp.x / SHEET.x, vp.y / SHEET.y)
		var corner := (vp - SHEET * k) * 0.5 + Vector2(77, 1220) * k
		region(corner - Vector2(1338, 244) * k * 1.2, k * 1.2)


func _mission_report() -> void:
	var m := sim.mission
	label(m.title(), r(145, 252, 706, 86), 44)
	var elapsed := Loc.t("已用 %.1f 秒", "Played %.1fs") % sim.elapsed
	right(elapsed, r(842, 257, 428, 77), 30, MUTED)
	_mini_map(r(140, 352, 1140, 570))
	body(m.brief(), r(153, 951, 1114, 136), 29, INK)
	_detail_area()
	var x := 1342
	label(Loc.t("通关条件", "Objectives"), r(x, 250, 450, 74), 35)
	right(Loc.t("已送达 %d / %d", "Trips %d / %d") % [m.progress, m.spec.goal], r(x+450, 250, 460, 74), 30, TEAL)
	var rule_text := Loc.t("满足线路规则并全网通车才计数。完成时须连续通车 8 秒。", "Trips count with a valid connected network. Stay connected for 8s at the finish.")
	if m.quota:
		rule_text = Loc.t("全网通车后开始计数。保持通车 8 秒，送达表中全部定向客。定向客也计入总人数。", "Keep all stops connected for 8s. Each listed rider must arrive and also counts towards the total.")
	body(rule_text, r(x, 343, 902, 128), 27, MUTED)
	for i in 3:
		var t: int = m.spec.time if i == 0 else m.awards[i-1]
		var sx := x + 307 * i
		var available := sim.elapsed <= t + 0.00001
		fill(r(sx, 486, 287, 92), MINT if available else FAINT, 18)
		stars(at(sx+36, 532), i+1, 19)
		right(Loc.t("%d 秒", "%ds") % t, r(sx+146, 500, 118, 62), 27, INK if available else MUTED)
	if m.waves.is_empty():
		label(Loc.t("运营状态", "Service"), r(x, 634, 340, 64), 30)
		right(m.status(), r(x+325, 634, 576, 64), 26, TEAL if m.condition == "" else RED)
		rule(x, 725, x+904)
		label(Loc.t("调度建议", "Planning tip"), r(x, 770, 904, 71), 32)
		body(m.help(), r(x, 850, 900, 205), 29, INK)
		return
	label(Loc.t("定向时刻表", "Rider groups"), r(x, 608, 432, 64), 32)
	right(Loc.t("已到站 %d / %d", "Arrived %d / %d") % [m.commuting, m.quota], r(x+435, 608, 468, 64), 28, TEAL)
	for i in m.waves.size():
		var batch: Array = m.waves[i]
		var y := 687 + 87 * i
		var row := r(x, y, 907, 76)
		hits["group/%d" % i] = row
		var current := group_index == i
		var finished: bool = m.arrived[i] == batch[3]
		var in_transit := i < m.wave
		fill(row, MINT if current or row.has_point(mouse) else WHITE, 15.0, TEAL if current else FAINT)
		label(time_string(batch[0]), r(x+22, y, 136, 76), 28, INK if not finished else MUTED)
		center("%02d" % (batch[1]+1), r(x+182, y, 75, 76), 29, ORIGIN)
		center("→", r(x+257, y, 84, 76), 31, MUTED)
		center("%02d" % (batch[2]+1), r(x+341, y, 75, 76), 29, TEAL)
		var status := Loc.t("已送达", "Arrived") if finished else Loc.t("已进站", "Released") if in_transit else Loc.t("未发出", "Scheduled")
		right(status, r(x+432, y, 244, 76), 24, TEAL if finished else MUTED)
		right("%d / %d" % [m.arrived[i], batch[3]], r(x+705, y, 169, 76), 28, TEAL if finished else INK)
	label(Loc.t("点选一批客流，地图会标出橙色起点和绿色终点。", "Select a row to see the orange origin and teal destination."), r(x, 1047, 910, 57), 23, MUTED)


func _mission_stop(st: Station, pos: Vector2) -> void:
	var m := sim.mission
	var color := INK
	if group_index >= 0 and group_index < m.waves.size():
		var batch: Array = m.waves[group_index]
		if st.id == batch[1]:
			color = ORIGIN
		elif st.id == batch[2]:
			color = TEAL
	var rad := 34 if color != INK else 26
	h.draw_circle(pos, rad + 4, WHITE, true, -1, true)
	h.draw_circle(pos, rad, color, true, -1, true)
	center("%02d" % (st.id+1), Rect2(pos-Vector2(rad-3,rad), Vector2(2*rad-6,2*rad)), 26, WHITE)
	station_icon(pos + Vector2(0, -rad-23), st.shape, 15, INK, WHITE)


func _goals() -> void:
	var id := sim.level.city_id
	if id not in Milestones.CITIES:
		return
	var tall := narrow()
	var city := CityMaps.get_city(id)
	var values: Dictionary = sim.milestones.measure(sim)
	var count: int = values[id]
	var rank := Milestones.rank_for(id, count)
	var tint := TEAL if rank > 0 else INK
	var rect := r(140, 264, 1140, 371) if tall else r(143, 264, 2106, 227)
	fill(rect, MINT if rank == 3 else WHITE, 22, FAINT)
	label(city.display_name() + "   ·   " + Milestones.title(id), r(186, 290, 766, 89), 44, tint)
	stars(at(998, 335), rank, 33)
	label(Milestones.detail(id, count), r(188, 393, 1026 if tall else 1210, 64), 28, MUTED)
	var status := Loc.t("本局满星", "All stars") if rank == 3 else Loc.t("本局进度", "This run")
	if tall:
		label(status, r(188, 483, 268, 99), 28, tint)
	else:
		right(status, r(1450, 286, 744, 76), 25, tint)
	right(sim.milestones.city_status(id), r(482, 483, 744, 99) if tall else r(1450, 366, 744, 99), 35, tint)
	var keys := ["first", "hundred", "thousand", "loop", "served", "engineer", "transfer", "happy", "fares", "peak"]
	for i in keys.size():
		var key: String = keys[i]
		var n: int = values[key]
		var goal := Milestones.next_target(key, n)
		var earned := Milestones.rank_for(key, n)
		var x := 140 + (i % 2) * 586 if tall else 144 + (i % 5) * 426
		var y := 693 + (i / 2) * 294 if tall else 526 + (i / 5) * 297
		var w := 554 if tall else 403
		fill(r(x, y, w, 263), WHITE, 16, GOLD if earned == 3 else FAINT)
		label(Milestones.title(key), r(x + 25, y + 15, w - 50, 65), 32)
		body(Milestones.detail(key, n), r(x + 25, y + 89, w - 50, 84), 24)
		stars(at(x + 45, y + 211), earned, 21)
		var mark := Loc.t("满星", "Complete") if earned == 3 else "%d / %d" % [n, goal]
		right(mark, r(x + 175, y + 174, w - 201, 77), 28, TEAL if earned > 0 else MUTED)


func _stations() -> void:
	var info := Loc.t("%s  ·  %d 站   点选查看压力", "%s  ·  %d stops   Select a stop")
	label(info % [sim.stage_name(), sim.network.stations.size()], r(148, 261, 738, 67), 30)
	if not sim.network.stations.is_empty():
		button("busy", r(921, 248, 358, 84), Loc.t("定位最拥挤站", "Busiest stop"), false, 25)
	_mini_map(r(140, 352, 1140, 570))
	var ops := sim.ops
	var stats := [
		[Loc.t("全网候车", "Waiting"), str(sim.network.total_waiting())],
		[Loc.t("平均等车", "Mean wait"), "%.1f s" % ops.mean_wait() if ops.boardings else "—"],
		[Loc.t("平均行程", "Mean trip"), "%.1f s" % ops.mean_journey() if ops.trips else "—"],
		[Loc.t("满意度", "Satisfied"), "%d%%" % ops.satisfaction() if ops.trips else "—"],
	]
	for i in stats.size():
		var x := 146 + i * 286
		label(stats[i][0], r(x, 960, 262, 51), 23, MUTED)
		label(stats[i][1], r(x, 1018, 262, 72), 38)
	_detail_area()
	if selected != null:
		_station_info()
	elif sim.level.sandbox:
		center(Loc.t("返回地图，点「加站」或按 B 放下第一站", "Use Stops or press B on the map to place a station"), r(1340, 355, 915, 285), 30, MUTED)
	_forecast()


func _mini_map(rect: Rect2) -> void:
	var net := sim.network
	fill(rect, Color("#E9ECE4"), 20.0)
	var scale := rect.size / sim.level.world_size
	if _map_rect != rect:
		_map_rect = rect
		markers.clear()
		_terrain.build(sim.level, DrawUtil.rounded_rect(rect, 20), rect.position, scale)
	_marker_radius = 42.0 * _space.get_scale().x
	_terrain.draw(h)
	for line in net.lines:
		if line.stops.size() < 2:
			continue
		var path := PackedVector2Array()
		for p in line.geometry.track().points:
			path.append(rect.position + p * scale)
		if path.size() >= 2:
			var dimmed := tab == 3 and dispatching and line != managed
			h.draw_polyline(path, Color(line.color, 0.20) if dimmed else line.color,
				8.0 if tab == 3 and dispatching and not dimmed else 6.0, true)
	for st in net.stations:
		var pos: Vector2 = rect.position + st.pos * scale
		markers[st] = _space * pos
		if tab == 5:
			_mission_stop(st, pos)
			continue
		if tab == 3:
			if not dispatching and st.district >= 0:
				var tint: Color = Simulation.Districts.COLORS[st.district]
				h.draw_circle(pos, 19.0 + st.development * 0.10, Color(tint, 0.24), true, -1, true)
				h.draw_arc(pos, 18.0, 0, TAU, 28, tint, 4.0, true)
			elif dispatching and managed != null and managed.has_station(st):
				var skip := managed.pattern_skips(managed.stops.find(st))
				h.draw_circle(pos, 23.0, WHITE, true, -1, true)
				if skip:
					for k in 6:
						var start := k * TAU / 6.0
						h.draw_arc(pos, 21.0, start, start + 0.66, 6, RED, 6.5, true)
				else:
					h.draw_arc(pos, 21.0, 0, TAU, 28, managed.color, 6.0, true)
		var load: float = st.waiting.size() / float(st.capacity)
		var ink := RED if load >= 1.0 else (Color("#996106") if load >= 0.65 else INK)
		h.draw_circle(pos, 15.0, WHITE, true, -1.0, true)
		h.draw_arc(pos, 14.0, 0, TAU, 28, FAINT, 3.0, true)
		if load > 0.0:
			h.draw_arc(pos, 14.0, -PI / 2, -PI / 2 + minf(1.0, load) * TAU, 28, ink, 5.5, true)
		if st.shape == Shape.Kind.RING:
			h.draw_arc(pos, 6.5, 0.0, TAU, 20, ink, 3.0, true)
		elif st.shape == Shape.Kind.CIRCLE:
			h.draw_circle(pos, 7.0, ink, true, -1.0, true)
		else:
			h.draw_colored_polygon(DrawUtil.offset(Shape.polygon(st.shape, 9.5), pos), ink)
		if tab == 0 and _info.get("specific", {}).has(st.id):
			h.draw_arc(pos, 22, 0, TAU, 32, Color("#0673BA"), 5, true)
		if st == selected:
			h.draw_arc(pos, 26.0, 0, TAU, 36, TEAL, 5.0, true)
			h.draw_arc(pos, 31.0, 0, TAU, 36, WHITE, 3.0, true)


func _station_info() -> void:
	var f := _info
	var title := "%s   #%02d" % [Shape.landmark_name(selected.shape), selected.id + 1]
	var region := sim.city.area_name(selected)
	if not region.is_empty():
		title += "   ·   " + region
	label(title, r(1350, 248, 676, 86), 38)
	chevron("previous", r(2050, 244, 88, 88), false)
	chevron("next", r(2162, 244, 88, 88), true)
	var eta := Loc.t("无班次", "No train") if f.eta < 0 else (Loc.t("已到站", "At stop") if f.eta == 0 else "≈ %d s" % f.eta)
	var busy: bool = f.cause != "ok"
	var stats := [
		[Loc.t("候车 / 容量", "Queue / limit"), "%d / %d" % [f.queue, f.capacity]],
		[Loc.t("最长候车", "Longest wait"), "%d s" % f.longest],
		[Loc.t("预计到站", "Next arrival"), eta],
	]
	for i in stats.size():
		var x := 1354 + i * 303
		label(stats[i][0], r(x, 354, 281, 51), 23, MUTED)
		label(stats[i][1], r(x, 409, 272, 64), 32, RED if i == 0 and busy else INK)
	var destination := Loc.t("暂无候车乘客", "No waiting riders")
	if f.target >= 0:
		destination = Loc.t("最多人前往%s（%d 人）", "Top destination  %s (%d)") % [Shape.landmark_name(f.target), f.target_count]
	if not f.specific.is_empty():
		destination += Loc.t("   ·   蓝圈标出 %d 个指定目的站", "   ·   %d exact stops in blue") % f.specific.size()
	label(destination, r(1354, 489, 898, 59), 24, MUTED)
	fill(r(1340, 565, 918, 202), Color("#F6EADB") if busy else MINT, 15.0)
	label(ServiceReport.diagnosis(f), r(1372, 577, 852, 63), 28, RED if busy else TEAL)
	body(ServiceReport.advice(f), r(1372, 648, 852, 112), 24, INK)


func _forecast() -> void:
	var peak := float(_series.max())
	var highest := _series.find(peak)
	var text := Loc.t("未来 24 小时 · 人/分钟", "Next 24h · riders/min")
	if sim.mission != null:
		text = Loc.t("基础客流 · 不含突发事件", "Base demand · no events")
	label(text, r(1348, 793, 534, 60), 25)
	var event := sim.city.events.headline(sim.elapsed)
	if event.is_empty():
		event = sim.city.events.upcoming(sim.elapsed)
	if event.is_empty():
		event = Loc.t("峰值 %.1f", "Peak %.1f") % peak
	right(event, r(1850, 793, 402, 60), 22, TEAL)
	var path := PackedVector2Array()
	for i in _series.size():
		var p := at(1388.0 + i * 33.9, 1015.0 - 135.0 * _series[i] / maxf(peak, 0.001))
		path.append(p)
		if i % 6 == 0:
			h.draw_line(at(1388.0 + i * 33.9, 869), at(1388.0 + i * 33.9, 1015), FAINT, 2.0)
			center(sim.clock_text(i), r(1322 + i * 33.9, 1028, 132, 56), 21, MUTED)
	if peak > 0.0:
		var area := path.duplicate()
		area.append(at(2201.6, 1015))
		area.append(at(1388, 1015))
		h.draw_colored_polygon(area, Color(TEAL, 0.11))
	h.draw_polyline(path, TEAL, 6.0, true)
	if peak > 0.0:
		dot(path[highest], 12.0, RED)
	dot(path[0], 9.0, TEAL)


func _lines() -> void:
	var dev := sim.is_development()
	var lines := sim.network.lines
	var pages := maxi(1, ceili(lines.size() / float(ROWS)))
	var week: int = sim.ops.week.number
	label(Loc.t("第 %d 周  ·  线路运营", "Week %d  ·  Route performance") % week, r(148, 252, 694 if narrow() else 1200, 88), 36)
	if pages > 1:
		var edge := 864 if narrow() else 1830
		chevron("previous", r(edge, 252, 84, 84), false)
		chevron("next", r(edge + 330, 252, 84, 84), true)
		center("%d / %d" % [line_page + 1, pages], r(edge + 90, 252, 232, 84), 26)
	var columns := [Loc.t("线路", "Route"), Loc.t("车站", "Stops"), Loc.t("列车", "Trains"),
		Loc.t("载客 / 座位", "Load / seats"), Loc.t("上车", "Boarded"), Loc.t("送达", "Trips")]
	if dev:
		columns.append_array([Loc.t("票款", "Fares"), Loc.t("维护", "Upkeep"), Loc.t("净收入", "Net")])
	var width := 2116.0 / columns.size()
	if not narrow():
		for i in columns.size():
			center(columns[i], r(141 + i * width, 355, width - 8, 70), 25, MUTED)
	for i in ROWS:
		var index := line_page * ROWS + i
		if index >= lines.size():
			break
		var line: MetroLine = lines[index]
		var y := 377 + i * 233 if narrow() else 437 + i * 82
		var rect := r(140, y, 1140, 214) if narrow() else r(141, y, 2116, 79)
		if narrow() or i % 2 == 0:
			fill(rect, WHITE, 12.0)
		var aboard := 0
		var seats := 0
		for train in line.trains:
			aboard += train.riders.size()
			seats += train.capacity
		var stats := sim.ops.line_report(line.id)
		var values := ["#%02d" % (line.id + 1), str(line.stops.size()), str(line.trains.size()),
			"%d / %d" % [aboard, seats], str(stats.boarded), str(stats.rides)]
		if dev:
			values.append_array([str(stats.fare), "%.1f" % stats.maintenance, "%+.1f" % (stats.fare - stats.maintenance)])
		var chip := r(165, y + 65, 160, 84) if narrow() else r(141 + width * 0.5 - 71, y + 10, 142, 59)
		if dev:
			hits["manage_line_%d" % line.id] = rect
			if rect.has_point(mouse):
				fill(rect, MINT, 12.0)
		fill(chip, line.color, 15.0)
		center(values[0], chip, 26, on_route(line.color))
		for j in range(1, values.size()):
			var tint := INK
			if j == 2 and line.trains.is_empty():
				tint = RED
			if dev and j == 8:
				tint = RED if stats.fare < stats.maintenance else TEAL
			if narrow():
				var col := 351 + (j - 1) % 4 * 229
				var row := y + 7 + (j - 1) / 4 * 102
				center(columns[j], r(col, row, 214, 45), 23, MUTED)
				center(values[j], r(col, row + 44, 214, 51), 29, tint)
			else:
				center(values[j], r(141 + j * width, y, width - 8, 79), 27, tint)
	if lines.is_empty():
		center(Loc.t("连接两站后，这里会显示线路数据。", "Link two stations to see route data."), r(154, 612, 1108 if narrow() else 2090, 100), 34, MUTED)
	var note := Loc.t("点击行可调度线路。上车包含换乘，票款归最后一程，净收入已扣累计维护费，未扣购置费。", "Select a row to manage service. Fares go to the last leg. Net excludes purchases and deducts upkeep.") if dev else Loc.t("上车包含换乘。送达计入乘客搭乘的最后一条线。", "Boardings include transfers. Trips count on the final route only.")
	if narrow():
		body(note, r(153, 2032, 1112, 138), 26, MUTED)
	else:
		label(note, r(154, 1026, 2088, 78), 24, MUTED)


func _accounts() -> void:
	var ops := sim.ops
	var current := history_index == 0
	var w: Dictionary = ops.week if current else ops.history[history_index - 1]
	var maintenance := roundi(w.maintenance) if current else int(w.paid)
	var net: int = w.fare + w.bonus - w.fleet - w.construction - maintenance
	var subtitle := Loc.t("第 %d 周  ·  进行中", "Week %d  ·  In progress") if current else Loc.t("第 %d 周  ·  已结算", "Week %d  ·  Closed")
	label(subtitle % w.number, r(148, 249, 696 if narrow() else 948, 90), 37)
	right(Loc.t("当前余额  %d", "Balance  %d") % sim.coins, r(148, 366, 1104, 90) if narrow() else r(1270, 249, 606, 90), 31, TEAL)
	if not ops.history.is_empty():
		var edge := 932 if narrow() else 1914
		chevron("next", r(edge, 249, 88, 88), false)
		chevron("previous", r(edge + 256, 249, 88, 88), true)
		center("%d / %d" % [history_index + 1, ops.history.size() + 1], r(edge + 88, 249, 168, 88), 26)
	if narrow():
		origin = Vector2(1, 215)
	fill(r(144, 365, 970, 710), WHITE, 20.0, FAINT)
	var entries := [[Loc.t("票款收入", "Fares"), w.fare], [Loc.t("任务补贴", "Grant"), w.bonus],
		[Loc.t("车辆采购", "Vehicles"), -w.fleet], [Loc.t("建设净支出", "Net construction"), -w.construction],
		[Loc.t("累计维护费（待扣）", "Accrued upkeep") if current else Loc.t("已付维护费", "Upkeep paid"), -maintenance]]
	for i in entries.size():
		var y := 400 + i * 96
		label(entries[i][0], r(194, y, 558, 76), 28)
		var amount: int = entries[i][1]
		right("%+d" % amount if amount else "0", r(770, y, 282, 76), 30, RED if amount < 0 else TEAL)
	rule(194, 914, 1056)
	label(Loc.t("预计结余", "Net to date") if current else Loc.t("本周结余", "Net"), r(194, 941, 554, 94), 33)
	right("%+d" % net, r(770, 941, 282, 94), 37, RED if net < 0 else TEAL)
	if narrow():
		origin = Vector2(-1076, 1002)
	fill(r(1160, 365, 1092, 328), MINT, 20.0)
	var completed: bool = w.complete
	var task := Loc.t("周目标已达成", "Weekly goal reached") if completed else (Loc.t("本周任务", "Weekly goal") if current else Loc.t("未达成目标", "Goal missed"))
	label(task, r(1206, 400, 657, 68), 32, TEAL)
	right(Loc.t("奖励  %d 金币", "Reward  %d coins") % Operations.CONTRACT_BONUS[int(w.contract)], r(1840, 400, 364, 68), 25, TEAL)
	label(ops.contract_text(w), r(1206, 484, 992, 68), 29)
	var satisfaction := "%d%%" % Operations.satisfaction_percent(w.happy, w.rides) if w.rides > 0 else "—"
	label(Loc.t("送达 %d 人    满意度 %s", "%d trips    Satisfaction %s") % [w.rides, satisfaction], r(1206, 580, 990, 68), 27, MUTED)
	label(Loc.t("结算规则", "How it works"), r(1170, 741, 1035, 64), 30)
	body(Loc.t("45 秒内送达且换乘不超过 2 次计为满意。每周按在役时长收取维护费，每线 2、列车 4、快车 6、车厢 1。余额最低为零。补贴不计入排行榜。",
		"Satisfied riders arrive within 45s with at most 2 transfers. Weekly upkeep by time in service is 2 per route, 4 per train, 6 per express and 1 per carriage. Balance cannot go below zero. Grants do not count for scores."),
		r(1170, 819, 1078, 273), 25)


# 发展模式：与客流报表共用选站、连线和地形。面板打开时模拟暂停。
func _select_line(line: MetroLine) -> void:
	if line == null:
		return
	managed = line
	if selected == null or not managed.has_station(selected):
		select(managed.stops[0])


func _manage_action(action: String) -> bool:
	if action.begins_with("manage_line_"):
		_select_line(sim.network.line_by_id(int(action.trim_prefix("manage_line_"))))
		dispatching = true
		tab = 3
		feedback = ""
		return true
	if action == "manage":
		tab = 3
		feedback = ""
		return true
	if tab != 3:
		return false
	failed = false
	if action.begins_with("upgrade_") and selected != null:
		var kind := action.trim_prefix("upgrade_")
		var cost := selected.upgrade_price(kind)
		if sim.upgrade_station(selected, kind):
			select(selected)
			feedback = Loc.t("设施升级完成   ·   支出 %d 金币", "Upgrade complete   ·   %d coins") % cost
		else:
			failed = true
			feedback = Loc.t("资金不足   ·   还需 %d 金币", "Short by %d coins") % maxi(0, cost - sim.coins)
		return true
	if action.begins_with("pattern_") and managed != null:
		if sim.set_service(managed, action.trim_prefix("pattern_")):
			select(selected)
			feedback = Loc.t("已更新停站方案", "Stopping pattern updated")
		return true
	match action:
		"districts", "dispatch":
			dispatching = action == "dispatch"
			if dispatching:
				_select_line(managed)
			feedback = ""
		"peak":
			if managed != null:
				sim.set_peak_service(managed, not managed.peak_enabled)
				feedback = Loc.t("复运后执行高峰安排", "Peak plan takes effect when service resumes")
		"skip":
			if managed != null and sim.toggle_skip(managed, selected):
				select(selected)
				feedback = Loc.t("已更新自选跳停表", "Custom stops updated")
		_: return false
	return true


func _management() -> void:
	if not sim.is_development():
		return
	button("districts", r(141, 246, 308, 81), Loc.t("站区升级", "Stations"), not dispatching, 28)
	button("dispatch", r(465, 246, 307, 81), Loc.t("列车调度", "Service"), dispatching, 28)
	right(Loc.t("可用资金   %d", "Balance   %d") % sim.coins, r(789, 248, 485, 76), 30, TEAL)
	_mini_map(r(140, 352, 1140, 570))
	if dispatching:
		_dispatch_panel()
	else:
		_station_panel()
	if not feedback.is_empty():
		fill(r(1338, 1028, 922, 77), Color("#F8E1D7") if failed else MINT, 16)
		center(feedback, r(1354, 1032, 890, 69), 24, RED if failed else TEAL)


func _station_panel() -> void:
	var rules := Simulation.Districts
	for i in 4:
		var count := 0
		for st in sim.network.stations:
			if st.district == i:
				count += 1
		var x := 146 + i * 286
		h.draw_circle(at(x + 13, 982), 12, rules.COLORS[i], true, -1, true)
		label("%s  %d" % [rules.name_for(i), count], r(x + 41, 948, 232, 68), 24)
	body(Loc.t("点地图选站。通车和换乘会吸引新地标，拥堵会放慢开发。", "Select a stop. Reliable service attracts new landmarks. Crowding slows development."),
		r(147, 1032, 1124, 80), 23)
	_detail_area()
	if selected == null:
		return
	var st := selected
	var title := "#%02d   %s" % [st.id + 1, Shape.landmark_name(st.shape)]
	label(title, r(1345, 246, 658, 83), 37)
	chevron("previous", r(2050, 244, 88, 88), false)
	chevron("next", r(2162, 244, 88, 88), true)
	fill(r(1338, 352, 922, 194), WHITE, 20.0, FAINT)
	var tint: Color = rules.COLORS[st.district] if st.district >= 0 else TEAL
	label(rules.name_for(st.district), r(1375, 364, 378, 64), 28, tint)
	right(Loc.t("开发度   %d / 100", "Development   %d / 100") % floori(st.development),
		r(1745, 364, 470, 64), 23)
	fill(r(1375, 440, 842, 12), FAINT, 6.0)
	if st.development > 0.1:
		fill(r(1375, 440, maxf(12.0, 8.42 * st.development), 12), tint, 6.0)
	var kind := rules.site(sim.level, st.id)
	var info := rules.detail(st.district) if not kind else rules.site_name(kind) + "   ·   " + rules.site_info(kind)
	label(info, r(1375, 467, 842, 60), 23, MUTED)
	var options := [
		["platform", Loc.t("增设站台", "Add platform"), Loc.t("每批可同时上下客 %d 人", "Riders per group   %d") % st.platforms],
		["transfer", Loc.t("换乘通道", "Transfer link"), Loc.t("每批停靠 %.2f 秒，换乘更快", "%.2f s per group") % st.service_interval()],
		["capacity", Loc.t("扩建候车厅", "Waiting hall"), Loc.t("候车 %d / %d 人，每级增加 4 人", "Queue %d / %d · +4 places per level") % [st.waiting.size(), st.capacity]],
	]
	for i in options.size():
		var row: Array = options[i]
		var y := 569 + 150 * i
		fill(r(1338, y, 922, 133), WHITE, 18, FAINT)
		label(row[1], r(1375, y + 9, 547, 57), 27)
		label(row[2], r(1375, y + 66, 561, 53), 22, MUTED)
		var cost := st.upgrade_price(row[0])
		var box := r(1952, y + 24, 274, 85)
		if cost == 0:
			center(Loc.t("已满级", "Max level"), box, 25, TEAL)
		else:
			button("upgrade_" + row[0], box, Loc.t("升级   %d 金币", "Upgrade   %d") % cost, cost <= sim.coins, 24)
	if feedback.is_empty():
		label(Loc.t("设施永久保留，换乘中心可额外增加 6 个候车位。", "Upgrades stay at this stop. A hub adds 6 more waiting spaces."),
			r(1345, 1032, 901, 72), 22, MUTED)


func _dispatch_panel() -> void:
	label(Loc.t("点地图选站   ·   红色虚线圈标出快车跳过的站", "Select a stop   ·   Dashed rings show stops skipped by rapid trains"),
		r(145, 954, 1120, 62), 25)
	body(Loc.t("每 2.5 公里收 1 金币，桥加收 2，隧道加收 %d。拆除可收回已付工程款。",
		"Construction costs 1 coin per 2.5 km, +2 per bridge, +%d per tunnel. Removal returns paid capital.") % (5 if sim.level.city_id == "chongqing" else 3),
		r(146, 1030, 1124, 85), 22)
	_detail_area()
	var line := managed
	if line == null:
		center(Loc.t("先在地图上连接两座车站", "Connect two stops to begin"), r(1338, 571, 919, 90), 30, MUTED)
		return
	var chip := r(1340, 249, 177, 78)
	fill(chip, line.color, 16.0)
	center(Loc.t("%d 号线", "Line %d") % (line.id + 1), chip, 28, on_route(line.color))
	var info := Loc.t("%d 站   ·   %.1f 公里   ·   工程款 %d", "%d stops   ·   %.1f km   ·   Capital %d")
	label(info % [line.stops.size(), line.geometry.total_length / 100, line.capital], r(1540, 249, 468, 78), 23)
	chevron("previous", r(2050, 244, 88, 88), false)
	chevron("next", r(2162, 244, 88, 88), true)
	var labels := [Loc.t("站站停", "Local"), Loc.t("隔站快车", "Rapid"), Loc.t("自选跳停", "Custom")]
	for i in 3:
		var mode: String = MetroLine.SERVICES[i]
		button("pattern_" + mode, r(1340 + i * 311, 353, 294, 84), labels[i], line.service == mode, 26)
	var fast := 0
	var locals := 0
	var extra := false
	for t in line.trains:
		if t.peak_extra:
			extra = true
		if not t.relocating and not t.legacy_active:
			if line.limited(t):
				fast += 1
			else:
				locals += 1
	var status := Loc.t("慢车 %d   ·   快车 » %d", "Local %d   ·   Rapid » %d") % [locals, fast]
	if fast == 0 and line.service != "local":
		status += Loc.t("   ·   至少两列车才分快慢", "   ·   Needs two active trains")
	label(status, r(1342, 456, 910, 62), 25, TEAL)
	body(Loc.t("保留一列慢车。其余快车提速 14%，保留端点、换乘站和枢纽。", "One local stays in service. Rapid trains run 14% faster and call at terminals, transfers and hubs."),
		r(1343, 523, 910, 82), 22, MUTED)
	fill(r(1338, 618, 922, 155), WHITE, 18.0, FAINT)
	var focus := Loc.t("请点选本线车站", "Select a stop on this line")
	var detail := Loc.t("点击地图即可切换", "Choose a stop on the map")
	if selected != null and line.has_station(selected):
		focus = "#%02d   %s" % [selected.id + 1, Shape.landmark_name(selected.shape)]
		var skipped := line.pattern_skips(line.stops.find(selected))
		detail = Loc.t("快车跳过，慢车停靠", "Local service only") if skipped else Loc.t("全部车次停靠", "All services call")
		if line.can_skip(selected) and line.service == "custom":
			button("skip", r(1911, 653, 308, 84), Loc.t("恢复停靠", "Restore stop") if skipped else Loc.t("设为跳停", "Skip stop"), false, 24)
		else:
			var text := Loc.t("切至自选可修改", "Use Custom to edit") if line.can_skip(selected) else Loc.t("必停站", "Required stop")
			right(text, r(1850, 649, 368, 92), 23, MUTED)
	label(focus, r(1374, 630, 480, 66), 27)
	label(detail, r(1374, 697, 506, 53), 22, MUTED)
	fill(r(1338, 794, 922, 211), WHITE, 18.0, FAINT)
	var depot := Loc.t("库存 %d 列", "%d in depot") % sim.inventory_trains
	if extra:
		depot = Loc.t("加班车在线", "Extra in service")
	label(Loc.t("高峰加班车 +", "Peak extra +") + "   ·   " + depot, r(1375, 812, 590, 69), 26)
	button("peak", r(1976, 813, 240, 75), Loc.t("已启用", "Enabled") if line.peak_enabled else Loc.t("启用", "Enable"), line.peak_enabled, 24)
	body(Loc.t("工作日 06:30–10:00 和 16:30–20:00 从库存加开一列普通车，平峰到站清客回库。",
		"Weekdays 06:30–10:00 and 16:30–20:00. Dispatch one spare train, then unload at the next stop and return it."),
		r(1375, 895, 840, 98), 22, MUTED)
	if feedback.is_empty():
		label(Loc.t("线路已有车且库存充足时自动加开，按在役时长计维护费。", "Requires active service and a spare. Upkeep applies while in service."),
			r(1345, 1032, 901, 72), 22, MUTED)
