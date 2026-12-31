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
	focus_key = ""
	hits.clear()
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
	focus_key = ""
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
	var tall := narrow()
	rail_layout(Vector2(2400,1200),SHEET)
	fill(r(14,14,1232,2282) if tall else r(56,36,2288,1128),PAPER,29)
	_header(tall)
	match tab:
		0: _stations()
		1: _lines()
		2: _accounts()
		3: _management()
		4: _goals()
		5: _mission_report()
	finish_region()
	focus_frame()


func _header(tall: bool) -> void:
	var dev := sim.is_development()
	var left := 60 if tall else 123
	var end := 1200 if tall else 2278
	var top := 38 if tall else 78
	var space := end-left
	if _has_mission():
		tab_button("timetable",r(left,top,392 if tall else 332,103),Loc.t("关卡任务","Objectives"),tab==5,32)
	elif sim.milestones.enabled:
		tab_button("goals",r(left,top,392 if tall else 332,103),Loc.t("城市挑战","City goals"),tab==4,32)
	else:
		glyph("chart",at(left+36,top+49),57,TEAL)
		face(Loc.t("运营报告","Reports"),r(left+91,top,265,102),40)
	var actions := [["stations",Loc.t("客流","Demand")],["routes",Loc.t("线路","Routes")]]
	if dev:
		actions.append_array([["weekly",Loc.t("周报","Weekly")],["manage",Loc.t("建设调度","Manage")],["room",Loc.t("调度室","Dispatch")]])
	var offset := left if tall else left+350
	var span := space if tall else space-368-(555 if dev or sim.level.sandbox else 296)
	var pitch := float(span+11)/actions.size()
	for i in actions.size():
		var box := r(offset+pitch*i,166 if tall else top,pitch-11,109 if tall else 103)
		tab_button(actions[i][0],box,actions[i][1],tab==i and i<4,31,TEAL)
	if dev or sim.level.sandbox:
		var slot := r(488,top,333,103) if tall else r(end-545,top,260,103)
		tool_button("save",slot,"save",Loc.t("手动存档","Save"),false,31)
	var back := r(851,top,349,103) if tall else r(end-268,top,268,103)
	tab_button("close",back,Loc.t("返回地图","Back to map"),true,31)
	rule(left,300 if tall else 218,end)
	if tall:
		origin = Vector2(-80,87)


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


## 同一局的十项运营指标与城市挑战。历史最佳和解谜记录仍在大厅手册中查看。
const RUN_GOALS := ["first", "hundred", "thousand", "loop", "served",
	"engineer", "transfer", "happy", "fares", "peak"]


func _goals() -> void:
	var id := sim.level.city_id
	if id not in Milestones.CITIES or not sim.milestones.enabled:
		return
	var tall := narrow()
	var values: Dictionary = sim.milestones.measure(sim)
	var rank := Milestones.rank_for(id, values[id])
	var progress: Dictionary = sim.milestones.city_progress(id)
	var city := CityMaps.get_city(id).display_name()
	var name := Milestones.title(id)
	var detail := Milestones.detail(id, values[id])
	var gap := Loc.t("本局已满星", "All stars earned")
	if rank < 3:
		var tier := Milestones.star_name(rank + 1)
		gap = Loc.t("距%s还差 %d 人" % [tier, progress.remaining], "%d more for %s" % [progress.remaining, tier])
	if tall:
		face(city + "   /   " + name, r(140, 247, 770, 95), 48)
		stars(at(1068, 294), rank, 32)
		paragraph(detail, r(142, 354, 700, 105), 35, INK)
		face(gap, r(142, 455, 700, 76), 38, TEAL)
		Style.city_art(h, id, r(851, 379, 429, 143))
		_city_bars(progress, r(140, 556, 1140, 107))
		rule(140, 719, 1280)
	else:
		face(city, r(140, 266, 358, 107), 72)
		stars(at(543, 322), rank, 32)
		face(name, r(142, 390, 598, 77), 44, TEAL)
		paragraph(detail, r(142, 488, 592, 115), 34, INK)
		face(gap, r(142, 618, 592, 73), 38)
		_city_bars(progress, r(142, 710, 591, 106))
		Style.city_art(h, id, r(140, 889, 600, 200))
		h.draw_line(at(796, 292), at(796, 1089), FAINT, 2.0)
	var sheet := r(140, 755, 1140, 1426) if tall else r(851, 266, 1410, 854)
	var gutter := 61.0 if tall else 72.0
	var w := (sheet.size.x - gutter) * 0.5
	var dy := sheet.size.y / 5.0
	for i in RUN_GOALS.size():
		var pos := sheet.position + Vector2((w+gutter)*(i%2), dy*(i/2))
		var key: String = RUN_GOALS[i]
		_run_goal(key, values[key], Rect2(pos, Vector2(w, dy)), tall)


func _city_bars(progress: Dictionary, box: Rect2) -> void:
	var parts: Array = progress.parts
	var gap := 30.0
	var width := (box.size.x + gap) / parts.size() - gap
	var limit: int = progress.goal
	for i in parts.size():
		var p := box.position + Vector2(i*(width+gap), 0)
		var value: int = parts[i][1]
		var label_box := Rect2(p, Vector2(width, 68))
		var tint := TEAL if value >= limit else INK
		var tally := "%d / %d" % [value, limit]
		if width < 220:
			face(parts[i][0], Rect2(p, Vector2(width, 38)), 25, MUTED, false)
			face(tally, Rect2(p+Vector2(0, 38), Vector2(width, 50)), 31, tint)
		else:
			face(parts[i][0], Rect2(p, Vector2(width*0.46, 68)), 31, MUTED, false)
			trailing(tally, label_box.grow_individual(-width*0.47,0,0,0), 41, tint, true)
		_progress_strip(Rect2(p + Vector2(0, box.size.y-12), Vector2(width,12)), value, limit, TEAL)


func _run_goal(key: String, count: int, box: Rect2, tall: bool) -> void:
	var earned := Milestones.rank_for(key, count)
	var limit := Milestones.next_target(key, count)
	var p := box.position
	var w := box.size.x
	var disabled := key == "fares" and not sim.is_development()
	var tint := GOLD if earned == 3 else TEAL if earned > 0 else MUTED
	var y := 47.0 if tall else 32.0
	var size := 38 if tall else 34
	glyph(Style.MEDAL_ICONS[key], p + Vector2(25, y), 48 if tall else 41, tint)
	var name_box := Rect2(p + Vector2(65, y-32), Vector2(w-247 if tall else w-432, 64))
	face(Milestones.title(key), name_box, size, MUTED if disabled else INK)
	stars(p + Vector2(w-147 if tall else w-330, y), earned, 24 if tall else 20)
	var status := Loc.t("已满星", "Complete") if earned == 3 else "%d / %d" % [count, limit]
	if disabled:
		status = Loc.t("仅限发展模式", "Development only")
	var number := Rect2(p + Vector2(0, 161), Vector2(w, 62)) if tall else Rect2(p + Vector2(w-204, 0), Vector2(204, 64))
	trailing(status, number, 34 if tall else 31, MUTED if disabled else TEAL, true)
	var detail := Milestones.detail(key, count)
	if tall:
		paragraph(detail, Rect2(p+Vector2(0,92), Vector2(w,79)), 31)
	else:
		face(detail, Rect2(p+Vector2(0,68), Vector2(w,57)), 28, MUTED, false)
	var bar := Rect2(p+Vector2(0, box.size.y-40), Vector2(w, 9))
	_progress_strip(bar, count, limit, GOLD if earned == 3 else TEAL)


func _progress_strip(box: Rect2, value: int, limit: int, tint: Color) -> void:
	var radius := box.size.y*0.5
	fill(box, FAINT, radius)
	if value <= 0 or limit <= 0:
		return
	box.size.x = maxf(1.0, box.size.x * minf(1.0, float(value) / limit))
	fill(box, tint, minf(radius, box.size.x * 0.5))


func _stations() -> void:
	var net := sim.network
	var count := 0
	for st in net.stations:
		if st.waiting.size() >= st.capacity or st.overload_timer > 0:
			count += 1
	var title := Loc.t("%d 站    暂无满载", "%d stops    None full") % net.stations.size()
	if count > 0:
		title = Loc.t("%d 站满载    请优先疏导", "At capacity   %d   ·   Act now") % count
	elif net.total_waiting() > 0:
		title = Loc.t("%d 人正在候车","%d riders waiting") % net.total_waiting()
	glyph("alert" if count>0 else "flow",at(179,293),55,RED if count>0 else TEAL)
	face(title, r(232,241,621,100),34,RED if count>0 else INK)
	if not net.stations.is_empty():
		tab_button("busy",r(898,244,379,95),Loc.t("最拥挤站","Busiest stop"),false,31)
	_mini_map(r(140,360,1140,570))
	var ops := sim.ops
	var stats := [
		[Loc.t("全网候车","Waiting"),str(net.total_waiting())],
		[Loc.t("平均等车","Mean wait"),"%.1f s" % ops.mean_wait() if ops.boardings else "—"],
		[Loc.t("平均行程","Mean trip"),"%.1f s" % ops.mean_journey() if ops.trips else "—"],
		[Loc.t("满意度","Satisfied"),"%d%%" % ops.satisfaction() if ops.trips else "—"],
	]
	for i in stats.size():
		var x := 151 + i*286
		if i>0:
			h.draw_line(at(x-23,967),at(x-23,1098),FAINT,2)
		face(stats[i][0],r(x,955,255,69),27,MUTED,false)
		face(stats[i][1],r(x,1023,254,87),43,TEAL if i==0 else INK)
	_detail_area()
	if selected != null:
		_station_info()
	else:
		glyph("grid",at(1799,440),116,TEAL)
		mid(Loc.t("还没有车站","No stations yet"),r(1340,534,918,93),43)
		mid(Loc.t("返回地图，点「加站」放下第一站。","Use Stops on the map to place your first station."),r(1340,646,918,90),29,MUTED,false)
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
	var title := "%s   #%02d" % [Shape.landmark_name(selected.shape), selected.id+1]
	var area := sim.city.area_name(selected)
	if not area.is_empty():
		title += "   ·   "+area
	station_icon(at(1379,291),selected.shape,28)
	face(title,r(1436,244,580,96),37)
	tool_button("previous",r(2027,240,110,103),"prev")
	tool_button("next",r(2149,240,110,103),"next")
	var busy: bool = f.cause!="ok"
	var accent := RED if busy else TEAL
	fill(r(1338,359,922,191),Color("#F7E4D5") if busy else MINT,18)
	glyph("alert" if busy else "check",at(1394,411),43,accent)
	face(ServiceReport.diagnosis(f),r(1434,373,582,73),31,accent)
	tool_button("locate",r(2023,366,216,84),"focus",Loc.t("定位","Find"),false,29)
	paragraph(ServiceReport.advice(f),r(1372,453,854,87),27,INK)
	var eta := Loc.t("无班次","No train") if f.eta<0 else Loc.t("已到站","At stop") if f.eta==0 else "≈ %d s" % f.eta
	var stats := [
		[Loc.t("候车 / 容量","Queue / limit"),"%d / %d" % [f.queue,f.capacity]],
		[Loc.t("最长候车","Longest wait"),"%d s" % f.longest],
		[Loc.t("预计到站","Next arrival"),eta],
	]
	for i in stats.size():
		var x := 1354+i*303
		face(stats[i][0],r(x,564,286,60),26,MUTED,false)
		face(stats[i][1],r(x,622,285,68),35,accent if i==0 else INK)
	var destination := Loc.t("暂无候车乘客","No waiting riders")
	if f.target>=0:
		destination = Loc.t("最多人前往%s（%d 人）","Top destination   %s (%d)") % [Shape.landmark_name(f.target),f.target_count]
	if not f.specific.is_empty():
		destination += Loc.t("   ·   蓝圈标出 %d 个指定目的站","   ·   %d exact stops in blue") % f.specific.size()
	face(destination,r(1354,698,898,65),26,MUTED,false)
	rule(1341,778,2253)


func _forecast() -> void:
	var peak := float(_series.max())
	var highest := _series.find(peak)
	var text := Loc.t("未来 24 小时 · 人/分钟", "Next 24h · riders/min")
	if sim.mission != null:
		text = Loc.t("基础客流 · 不含突发事件", "Base demand · no events")
	face(text, r(1348, 793, 514, 60), 27)
	var event := sim.city.events.headline(sim.elapsed)
	if event.is_empty():
		event = sim.city.events.upcoming(sim.elapsed)
	if event.is_empty():
		event = Loc.t("峰值 %.1f", "Peak %.1f") % peak
	trailing(event, r(1850, 793, 402, 60), 25, TEAL)
	var path := PackedVector2Array()
	for i in _series.size():
		var p := at(1388.0 + i * 33.9, 1015.0 - 135.0 * _series[i] / maxf(peak, 0.001))
		path.append(p)
		if i % 6 == 0:
			h.draw_line(at(1388.0 + i * 33.9, 869), at(1388.0 + i * 33.9, 1015), FAINT, 2.0)
			mid(sim.clock_text(i), r(1322 + i * 33.9, 1028, 132, 56), 24, MUTED)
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
	face(Loc.t("第 %d 周  ·  线路运营", "Week %d  ·  Route performance") % week, r(148, 252, 694 if narrow() else 1200, 88), 36)
	if pages > 1:
		var edge := 864 if narrow() else 1830
		chevron("previous", r(edge, 252, 84, 84), false)
		chevron("next", r(edge + 330, 252, 84, 84), true)
		mid("%d / %d" % [line_page + 1, pages], r(edge + 90, 252, 232, 84), 26)
	var columns := [Loc.t("线路", "Route"), Loc.t("车站", "Stops"), Loc.t("列车", "Trains"),
		Loc.t("载客 / 座位", "Load / seats"), Loc.t("上车", "Boarded"), Loc.t("送达", "Trips")]
	if dev:
		columns.append_array([Loc.t("票款", "Fares"), Loc.t("维护", "Upkeep"), Loc.t("净收入", "Net")])
	var width := 2116.0 / columns.size()
	if not narrow():
		for i in columns.size():
			mid(columns[i], r(141 + i * width, 355, width - 8, 70), 28, MUTED)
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
		mid(values[0], chip, 26, on_route(line.color))
		for j in range(1, values.size()):
			var tint := INK
			if j == 2 and line.trains.is_empty():
				tint = RED
			if dev and j == 8:
				tint = RED if stats.fare < stats.maintenance else TEAL
			if narrow():
				var col := 351 + (j - 1) % 4 * 229
				var row := y + 7 + (j - 1) / 4 * 102
				mid(columns[j], r(col, row, 214, 45), 26, MUTED)
				mid(values[j], r(col, row + 44, 214, 51), 32, tint)
			else:
				mid(values[j], r(141 + j * width, y, width - 8, 79), 30, tint)
	if lines.is_empty():
		var empty_box := r(154,807 if narrow() else 610,1108 if narrow() else 2090,115)
		glyph("route",empty_box.get_center()-Vector2(0,143),115,TEAL)
		mid(Loc.t("等待首条线路","Waiting for your first route"),empty_box,40)
		empty_box.position.y += 124
		mid(Loc.t("连接两站后，这里会显示线路数据。", "Link two stations to see route data."), empty_box, 31, MUTED)
	var note := Loc.t("点击行可调度线路。上车包含换乘，票款归最后一程，净收入已扣累计维护费，未扣购置费。", "Select a row to manage service. Fares go to the last leg. Net excludes purchases and deducts upkeep.") if dev else Loc.t("上车包含换乘。送达计入乘客搭乘的最后一条线。", "Boardings include transfers. Trips count on the final route only.")
	if narrow():
		paragraph(note, r(153, 2032, 1112, 138), 26, MUTED)
	else:
		face(note, r(154, 1026, 2088, 78), 24, MUTED)


func _accounts() -> void:
	var ops := sim.ops
	var current := history_index == 0
	var w: Dictionary = ops.week if current else ops.history[history_index-1]
	var maintenance := roundi(w.maintenance) if current else int(w.paid)
	var net: int = w.fare+w.bonus-w.fleet-w.construction-maintenance
	var tall := narrow()
	var x := 141 if tall else 140
	var wide := 1138 if tall else 997
	var subtitle := Loc.t("第 %d 周  ·  进行中","Week %d  ·  In progress") if current else Loc.t("第 %d 周  ·  已结算","Week %d  ·  Closed")
	face(subtitle % w.number, r(x,246,708 if tall else 948,98),39)
	if not ops.history.is_empty():
		var edge := 889 if tall else 1871
		tool_button("next",r(edge,235,111,110),"prev")
		tool_button("previous",r(edge+282,235,111,110),"next")
		mid("%d / %d" % [history_index+1,ops.history.size()+1],r(edge+114,246,165,89),28,MUTED)
	var y := 381
	var end := x+wide
	fill(r(x,y,wide,204),INK,21)
	face(Loc.t("截至目前结余","Net to date") if current else Loc.t("本周结余","Net this week"),r(x+41,y+20,wide*0.5,67),28,LIGHT,false)
	face("%+d" % net,r(x+38,y+78,wide*0.5-28,104),55,Style.RED_LIGHT if net<0 else BRIGHT)
	trailing(Loc.t("可用余额","Available now"),r(end-wide*0.46,y+20,wide*0.46-42,67),28,LIGHT)
	trailing(str(sim.coins-sim.reserved_refund),r(end-wide*0.46,y+78,wide*0.46-42,104),50,WHITE,true)
	var entries := [[Loc.t("票款收入","Fares"),w.fare], [Loc.t("任务补贴","Grant"),w.bonus],
		[Loc.t("车辆采购","Vehicles"),-w.fleet], [Loc.t("建设净支出","Net construction"),-w.construction],
		[Loc.t("待扣维护费","Accrued upkeep") if current else Loc.t("已付维护费","Upkeep paid"),-maintenance]]
	var unit := 120 if tall else 97
	for i in entries.size():
		var top := y+236+i*unit
		var amount: int = entries[i][1]
		var tone := RED if amount<0 else TEAL if amount>0 else MUTED
		face(entries[i][0],r(x+25,top,wide*0.61,unit),31,INK,false)
		trailing("%+d" % amount if amount else "0",r(end-wide*0.37,top,wide*0.37-28,unit),35,tone,true)
		rule(x,top+unit,end)
	if tall:
		y += 888
	else:
		x = 1214
		wide = 1045
	var insight: String = ops.spend_label(history_index)
	glyph("ledger",at(x+43,y+46),61,TEAL)
	face(insight,r(x+112,y-7,wide-124,108),37)
	var height := 367 if tall else 292
	var top := y+131
	fill(r(x,top,wide,height),MINT,20)
	var task := Loc.t("周目标已达成","Goal reached") if w.complete else Loc.t("本周任务","Weekly goal") if current else Loc.t("未达成目标","Goal missed")
	face(task,r(x+39,top+14,wide*0.55,81),34,TEAL)
	trailing(Loc.t("奖励  %d 金币","Grant  %d coins") % Operations.CONTRACT_BONUS[int(w.contract)],r(x+wide*0.54,top+14,wide*0.46-37,81),27,TEAL)
	face(ops.contract_text(w),r(x+39,top+100,wide-81,81),31)
	if tall:
		_progress_strip(r(x+39,top+205,wide-81,14),ops.contract_value(w),ops.contract_target(w),TEAL)
	var satisfaction := "%d%%" % Operations.satisfaction_percent(w.happy,w.rides) if w.rides>0 else "—"
	face(Loc.t("送达 %d 人    满意度 %s","Trips %d    Satisfaction %s") % [w.rides,satisfaction],r(x+39,top+height-107,wide-81,83),30,MUTED,false)
	y = top+height+37
	face(Loc.t("结算规则","How it works"),r(x,y,wide,65),30)
	paragraph(Loc.t("45 秒内送达且换乘不超过 2 次计为满意。每周按在役时长计费，每线 2、列车 4、快车 6、车厢 1。维护费最多扣到余额为零，补贴不计入排行。","Satisfied riders arrive within 45s with at most 2 transfers. Weekly rates are 2 per route, 4 per train, 6 per express and 1 per carriage, prorated by time in service. Upkeep cannot overdraw the account. Grants do not count toward scores."),r(x,y+85,wide-10,265 if tall else 185),27)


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
			feedback = Loc.t("资金不足   ·   还需 %d 金币", "Short by %d coins") % maxi(0, cost - sim.coins + sim.reserved_refund)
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
	tab_button("districts", r(141, 246, 308, 81), Loc.t("站区升级", "Stations"), not dispatching, 28)
	tab_button("dispatch", r(465, 246, 307, 81), Loc.t("列车调度", "Service"), dispatching, 28)
	trailing(Loc.t("可用资金   %d", "Balance   %d") % (sim.coins - sim.reserved_refund), r(789, 248, 485, 76), 30, TEAL)
	_mini_map(r(140, 352, 1140, 570))
	if dispatching:
		_dispatch_panel()
	else:
		_station_panel()
	if not feedback.is_empty():
		fill(r(1338, 1028, 922, 77), Color("#F8E1D7") if failed else MINT, 16)
		mid(feedback, r(1354, 1032, 890, 69), 24, RED if failed else TEAL)


func _station_panel() -> void:
	var rules := Simulation.Districts
	for i in 4:
		var count := 0
		for st in sim.network.stations:
			if st.district == i:
				count += 1
		var x := 146 + i * 286
		h.draw_circle(at(x + 13, 982), 12, rules.COLORS[i], true, -1, true)
		face("%s  %d" % [rules.name_for(i), count], r(x + 41, 948, 232, 68), 24)
	paragraph(Loc.t("点地图选站。通车和换乘会吸引新地标，拥堵会放慢开发。", "Select a stop. Reliable service attracts new landmarks. Crowding slows development."),
		r(147, 1032, 1124, 80), 23)
	_detail_area()
	if selected == null:
		return
	var st := selected
	var title := "#%02d   %s" % [st.id + 1, Shape.landmark_name(st.shape)]
	face(title, r(1345, 246, 658, 83), 37)
	chevron("previous", r(2050, 244, 88, 88), false)
	chevron("next", r(2162, 244, 88, 88), true)
	fill(r(1338, 352, 922, 194), WHITE, 20.0, FAINT)
	var tint: Color = rules.COLORS[st.district] if st.district >= 0 else TEAL
	face(rules.name_for(st.district), r(1375, 364, 378, 64), 28, tint)
	trailing(Loc.t("开发度   %d / 100", "Development   %d / 100") % floori(st.development),
		r(1745, 364, 470, 64), 23)
	fill(r(1375, 440, 842, 12), FAINT, 6.0)
	if st.development > 0.1:
		fill(r(1375, 440, maxf(12.0, 8.42 * st.development), 12), tint, 6.0)
	var kind := rules.site(sim.level, st.id)
	var info := rules.detail(st.district) if not kind else rules.site_name(kind) + "   ·   " + rules.site_info(kind)
	face(info, r(1375, 467, 842, 60), 26, MUTED)
	var options := [
		["platform", Loc.t("增设站台", "Add platform"), Loc.t("每批可同时上下客 %d 人", "Riders per group   %d") % st.platforms],
		["transfer", Loc.t("换乘通道", "Transfer link"), Loc.t("每批停靠 %.2f 秒，换乘更快", "%.2f s per group") % st.service_interval()],
		["capacity", Loc.t("扩建候车厅", "Waiting hall"), Loc.t("候车 %d / %d 人，每级增加 4 人", "Queue %d / %d · +4 places per level") % [st.waiting.size(), st.capacity]],
	]
	for i in options.size():
		var row: Array = options[i]
		var y := 569 + 150 * i
		fill(r(1338, y, 922, 133), WHITE, 18, FAINT)
		face(row[1], r(1375, y + 9, 547, 57), 27)
		face(row[2], r(1375, y + 66, 561, 53), 25, MUTED)
		var cost := st.upgrade_price(row[0])
		var box := r(1952, y + 24, 274, 85)
		if cost == 0:
			mid(Loc.t("已满级", "Max level"), box, 25, TEAL)
		else:
			tab_button("upgrade_" + row[0], box, Loc.t("升级   %d 金币", "Upgrade   %d") % cost, cost <= sim.coins-sim.reserved_refund, 27)
	if feedback.is_empty():
		face(Loc.t("设施永久保留，换乘中心可额外增加 6 个候车位。", "Upgrades stay at this stop. A hub adds 6 more waiting spaces."),
			r(1345, 1032, 901, 72), 25, MUTED)


func _dispatch_panel() -> void:
	face(Loc.t("点地图选站   ·   红色虚线圈标出快车跳过的站", "Select a stop   ·   Dashed rings show stops skipped by rapid trains"),
		r(145, 954, 1120, 62), 25)
	paragraph(Loc.t("每 2.5 公里收 1 金币，桥加收 2，隧道加收 %d。拆除可收回已付工程款。",
		"Construction costs 1 coin per 2.5 km, +2 per bridge, +%d per tunnel. Removal returns paid capital.") % (5 if sim.level.city_id == "chongqing" else 3),
		r(146, 1030, 1124, 85), 22)
	_detail_area()
	var line := managed
	if line == null:
		mid(Loc.t("先在地图上连接两座车站", "Connect two stops to begin"), r(1338, 571, 919, 90), 30, MUTED)
		return
	var chip := r(1340, 249, 177, 78)
	fill(chip, line.color, 16.0)
	mid(Loc.t("%d 号线", "Line %d") % (line.id + 1), chip, 28, on_route(line.color))
	var info := Loc.t("%d 站   ·   %.1f 公里   ·   工程款 %d", "%d stops   ·   %.1f km   ·   Capital %d")
	face(info % [line.stops.size(), line.geometry.total_length / 100, line.capital], r(1540, 249, 468, 78), 23)
	chevron("previous", r(2050, 244, 88, 88), false)
	chevron("next", r(2162, 244, 88, 88), true)
	var labels := [Loc.t("站站停", "Local"), Loc.t("隔站快车", "Rapid"), Loc.t("自选跳停", "Custom")]
	for i in 3:
		var mode: String = MetroLine.SERVICES[i]
		tab_button("pattern_" + mode, r(1340 + i * 311, 353, 294, 84), labels[i], line.service == mode, 26)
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
	face(status, r(1342, 456, 910, 62), 25, TEAL)
	paragraph(Loc.t("保留一列慢车。其余快车提速 14%，保留端点、换乘站和枢纽。", "One local stays in service. Rapid trains run 14% faster and call at terminals, transfers and hubs."),
		r(1343, 523, 910, 82), 25, MUTED)
	fill(r(1338, 618, 922, 155), WHITE, 18.0, FAINT)
	var focus := Loc.t("请点选本线车站", "Select a stop on this line")
	var detail := Loc.t("点击地图即可切换", "Choose a stop on the map")
	if selected != null and line.has_station(selected):
		focus = "#%02d   %s" % [selected.id + 1, Shape.landmark_name(selected.shape)]
		var skipped := line.pattern_skips(line.stops.find(selected))
		detail = Loc.t("快车跳过，慢车停靠", "Local service only") if skipped else Loc.t("全部车次停靠", "All services call")
		if line.can_skip(selected) and line.service == "custom":
			tab_button("skip", r(1911, 653, 308, 84), Loc.t("恢复停靠", "Restore stop") if skipped else Loc.t("设为跳停", "Skip stop"), false, 24)
		else:
			var text := Loc.t("切至自选可修改", "Use Custom to edit") if line.can_skip(selected) else Loc.t("必停站", "Required stop")
			trailing(text, r(1850, 649, 368, 92), 26, MUTED)
	face(focus, r(1374, 630, 480, 66), 27)
	face(detail, r(1374, 697, 506, 53), 25, MUTED)
	fill(r(1338, 794, 922, 211), WHITE, 18.0, FAINT)
	var depot := Loc.t("库存 %d 列", "%d in depot") % sim.inventory_trains
	if extra:
		depot = Loc.t("加班车在线", "Extra in service")
	face(Loc.t("高峰加班车 +", "Peak extra +") + "   ·   " + depot, r(1375, 812, 590, 69), 26)
	tab_button("peak", r(1976, 813, 240, 75), Loc.t("已启用", "Enabled") if line.peak_enabled else Loc.t("启用", "Enable"), line.peak_enabled, 24)
	paragraph(Loc.t("工作日 06:30–10:00 和 16:30–20:00 从库存加开一列普通车，平峰到站清客回库。",
		"Weekdays 06:30–10:00 and 16:30–20:00. Dispatch one spare train, then unload at the next stop and return it."),
		r(1375, 895, 840, 98), 25, MUTED)
	if feedback.is_empty():
		face(Loc.t("线路已有车且库存充足时自动加开，按在役时长计维护费。", "Requires active service and a spare. Upkeep applies while in service."),
			r(1345, 1032, 901, 72), 25, MUTED)
