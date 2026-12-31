extends "res://ui/dispatch_state.gd"
## 调度室沿用地形图与真实站号。窄屏按同一坐标系将右栏移到地图下。
var _terrain := preload("res://view/terrain_ink.gd").new()
var _points := {}


func draw(size: Vector2) -> void:
	begin(size)
	markers.clear()
	var stack := narrow()
	var bg := rail_layout(Vector2(2400, 1230), Vector2(1300, 2290))
	h.draw_rect(bg, PAPER)
	_header(stack)
	if stack:
		origin = Vector2(-10, 122)
	if tab == TRIAL:
		_trial_plan()
	else:
		_map_heading()
		_map()
		_map_footer()
	if stack:
		origin = Vector2(-1168, 1124)
	else:
		h.draw_line(at(1284, 230), at(1284, 1128), FAINT, 2, true)
	match tab:
		TIMETABLE: _timetable()
		JOURNEY: _journey()
		FLOWS: _flows_panel()
		TRIAL: _results()
	if explaining or confirming or discarding:
		origin = Vector2.ZERO
		hits.clear()
		_confirmation(bg)
	elif trial != null and not trial.ended:
		for key in hits.keys():
			if key not in ["cancel", "close"]:
				hits.erase(key)
	finish_region()
	focus_frame()


func _header(stack: bool) -> void:
	var pending := not changes().is_empty()
	var exit_label := Loc.t("退出编辑", "Exit editor") if pending else Loc.t("返回路网", "Network")
	if trial != null and not trial.ended:
		exit_label = Loc.t("停止试跑", "Stop")
	tool_button("close", r(61, 41, 243, 100), "back", exit_label, false, 31)
	h.draw_line(at(317, 59), at(317, 124), FAINT, 2)
	face(Loc.t("调度室", "Dispatch"), r(363, 36, 318, 111), 54)
	var labels := [Loc.t("交路排班", "Service"), Loc.t("乘客行程", "Journeys"), Loc.t("起讫客流", "Flows"), Loc.t("试运营", "Trial")]
	var symbols := ["tune", "train", "flow", "chart"]
	for i in labels.size():
		var rect := r((75 if stack else 681) + (292 if stack else 309) * i, 164 if stack else 40, 273 if stack else 288, 100)
		hits["tab%d" % i] = rect
		if tab == i or rect.has_point(mouse):
			fill(rect, INK if tab == i else MINT, 16)
		glyph(symbols[i], rect.position + Vector2(51, 50), 41, BRIGHT if tab == i else TEAL)
		mid(labels[i], rect.grow_individual(-79, 0, -20, 0), 32, WHITE if tab == i else INK)
	trailing("%s   /   %s" % [h.map_name, sim.clock_text()], r(710 if stack else 1926, 48, 507 if stack else 391, 87), 31, TEAL)
	rule(76, 294 if stack else 177, 1226 if stack else 2324)


func _confirmation(bg: Rect2) -> void:
	h.draw_rect(bg, Color(INK, 0.52))
	var center_point := bg.get_center()
	if discarding:
		var box := Rect2(center_point-Vector2(555,270), Vector2(1110,540))
		fill(box, WHITE, 30)
		var corner := box.position + Vector2(58, 43)
		glyph("alert", corner + Vector2(31, 45), 55, RED)
		face(Loc.t("放弃 B 排班？", "Discard schedule B?"), Rect2(corner+Vector2(86,0),Vector2(892,92)),47)
		var text := Loc.t("还有 %d 条线路的排班未应用。放弃后将清除草稿和试运营结果，原路网保持不变。", "%d route(s) have unapplied changes. Discarding removes the draft and trial results. Live service stays unchanged.")
		paragraph(text % changes().size(), Rect2(corner+Vector2(3,135),Vector2(989,160)),36)
		action_button("dismiss",Rect2(corner+Vector2(0,326),Vector2(533,112)), Loc.t("继续编辑","Keep editing"),false,35)
		tab_button("discard",Rect2(corner+Vector2(561,326),Vector2(432,112)), Loc.t("放弃并返回","Discard and exit"),true,34,RED)
		return
	var size := Vector2(1110, 692 if confirming else 744)
	var box := Rect2(center_point - size * 0.5, size)
	fill(box, WHITE, 30)
	var a := box.position + Vector2(58, 45)
	var title := Loc.t("确认应用 B 排班", "Apply schedule B?") if confirming else Loc.t("同一批客流如何比较", "How this trial works")
	glyph("switch" if confirming else "info", a + Vector2(30, 43), 57, TEAL)
	face(title, Rect2(a + Vector2(91, 0), Vector2(889, 86)), 45)
	if confirming:
		var ids := PackedStringArray()
		var edits := changes()
		for id in edits:
			ids.append(str(int(id) + 1))
		face(Loc.t("调整 %d 条线路", "Changing %d route(s)") % ids.size(), Rect2(a + Vector2(0, 127), Vector2(972, 73)), 36, TEAL)
		face(Loc.t("线路  %s", "Lines  %s") % "  /  ".join(ids), Rect2(a + Vector2(0, 202), Vector2(991, 65)), 29)
		paragraph(Loc.t("将草稿中的交路、间隔、停站和高峰安排写入本局，随后返回路网。试运营中的时间、金币与客流不会带回。", "The draft replaces train assignments, headways, stop patterns and rush service. You will return to the network. Trial time, cash and passengers stay in the trial."),
			Rect2(a + Vector2(0, 302), Vector2(992, 163)), 33)
		button("dismiss", Rect2(a + Vector2(0, 481), Vector2(383, 107)), Loc.t("继续编辑", "Keep editing"), false, 32)
		action_button("confirm", Rect2(a + Vector2(418, 481), Vector2(575, 107)), Loc.t("确认并返回路网", "Apply and return"), false, 35)
	else:
		paragraph(Loc.t("A 沿用现有排班，B 使用全部线路的草稿。两边从同一时刻出发，站点固定，接收完全相同的新乘客。任意一边超载，两边同时停止。\n\n换乘重新计时，未上车的等待也计入平均候车。净收益为票款减去按时分摊的维护费，不含补贴。试跑不消耗库存，也不写入存档。",
			"A keeps the live schedule. B uses all edited routes. Stops and arrivals are identical. Both start together and stop if either overloads.\n\nWaiting includes transfers and unfinished queues. Net income is fares minus prorated maintenance, excluding grants. Trials never spend live stock or write to saves."),
			Rect2(a + Vector2(0, 134), Vector2(991, 370)), 33)
		action_button("dismiss", Rect2(a + Vector2(0, 531), Vector2(992, 107)), Loc.t("返回试运营", "Back to trial"), false, 34)


func _stop_header(route: MetroLine) -> void:
	fill(r(82, 207, 199, 85), route.color, 18)
	mid(Loc.t("%d 号线", "Line %d") % (route.id+1), r(87, 207, 189, 85), 33, on_route(route.color))
	var source := sim.network.station_by_id(source_id)
	if source != null and route.has_station(source):
		face(Loc.t("第 %02d 站", "Stop %02d") % (source.id+1), r(319, 204, 286, 89), 38)
		face(Loc.t("%d 人候车", "%d waiting") % source.waiting.size(), r(606, 206, 305, 87), 34, RED if source.waiting.size() >= source.capacity else TEAL)
	else:
		face(Loc.t("%d 站   ·   %d 列车   ·   %.1f 公里", "%d stops   ·   %d trains   ·   %.1f km") % [
			route.stops.size(), route.trains.size(), route.geometry.total_length / 100.0], r(319, 207, 663, 85), 30)


func _map_heading() -> void:
	var title := ""
	var detail := ""
	match tab:
		TIMETABLE:
			if line != null:
				_stop_header(line)
				chevron("prev", r(1037, 207, 86, 86), false)
				chevron("next", r(1142, 207, 86, 86), true)
				return
			title = Loc.t("尚未开通线路", "No routes yet")
		JOURNEY:
			title = Loc.t("行程预览", "Trip preview")
			detail = Loc.t("点选车站查看候车乘客", "Select a stop to inspect its queue")
		FLOWS:
			title = Loc.t("出行方向", "Trip directions")
			detail = Loc.t("箭头指向目的地，线宽表示人数", "Arrows show direction, width shows rider count")
	label(title, r(82, 202, 528, 94), 38)
	right(detail, r(585, 202, 650, 94), 24, MUTED)


func _map(comparison := []) -> void:
	var rect := r(80, 316, 1160, 580)
	var scale := rect.size / sim.level.world_size
	fill(rect, WHITE, 24, FAINT)
	if rect != _map_rect:
		_terrain.build(sim.level, DrawUtil.rounded_rect(rect, 24), rect.position, scale)
		_map_rect = rect
	_terrain.draw(h)
	_points.clear()
	for st in sim.network.stations:
		var p := rect.position + scale * st.pos
		_points[st.id] = p
		if tab == JOURNEY or (tab == TIMETABLE and line != null and line.has_station(st)):
			markers[st] = _space * p
	pick_radius = 37.0 * _space.get_scale().x
	var emphasis := {}
	for route in sim.network.lines:
		_ink(route, 0.0, route.geometry.total_length, rect, scale, 6.0, Color(route.color, 0.15 if tab == FLOWS else 0.31))
	if tab == TIMETABLE and line != null:
		var span := _span()
		var offsets := line.geometry.stop_offsets
		_ink(line, offsets[span.x], line.geometry.total_length if line.is_loop else offsets[span.y], rect, scale, 11, line.color)
		emphasis[line.stops[span.x].id] = TEAL
		emphasis[line.stops[span.y].id] = RED
	elif tab == JOURNEY and not person.is_empty():
		if not trip.is_empty():
			for stage in trip.legs:
				var route := sim.network.line_by_id(stage.line)
				if route == null:
					continue
				for i in range(1, stage.stops.size()):
					var first := route.index_of(sim.network.station_by_id(stage.stops[i-1]))
					var last := route.index_of(sim.network.station_by_id(stage.stops[i]))
					var a := mini(first, last)
					var b := maxi(first, last)
					if b - a == 1:
						_ink(route, route.geometry.stop_offsets[a], route.geometry.stop_offsets[b], rect, scale, 11, route.color)
					elif route.is_loop:
						_ink(route, route.geometry.stop_offsets[b], route.geometry.total_length, rect, scale, 11, route.color)
				emphasis[stage.from] = TEAL
			emphasis[trip.destination] = RED
		if person.station != null:
			emphasis[person.station.id] = GOLD
	if tab == TRIAL and not comparison.is_empty():
		var route: MetroLine = comparison[0]
		var spec_b: Dictionary = comparison[2]
		var section := route.bounds(spec_b.sections.get(comparison[3], Train.FULL))
		var marks := route.geometry.stop_offsets
		_ink(route, 0, route.geometry.total_length, rect, scale, 9, Color(route.color, 0.47))
		_ink(route, marks[section.x], route.geometry.total_length if route.is_loop else marks[section.y], rect, scale, 13, route.color)
		emphasis[route.stops[section.x].id] = TEAL
		emphasis[route.stops[section.y].id] = RED
		if not route.is_loop and comparison[3] >= 0:
			var spec_a: Dictionary = comparison[1]
			var from := route.bounds(spec_a.sections[comparison[3]])
			for axis in 2:
				var old_id := route.stops[from[axis]].id
				if not emphasis.has(old_id):
					emphasis[old_id] = MUTED
	if tab in [TRIAL, TIMETABLE] and _points.has(source_id):
		var p: Vector2 = _points[source_id]
		h.draw_circle(p, 34, Color(GOLD, 0.33), true, -1, true)
		h.draw_arc(p, 32, 0, TAU, 40, GOLD, 4, true)
		if not emphasis.has(source_id):
			emphasis[source_id] = GOLD
	# 固定站点与列车先占位，再给起终点和其他站号找空位。
	var reserved: Array[Rect2] = []
	var labels: Array = emphasis.keys()
	for st in sim.network.stations:
		var p: Vector2 = _points[st.id]
		var radius := 27.0 if emphasis.has(st.id) else 14.0
		reserved.append(Rect2(p, Vector2.ZERO).grow(radius))
		if emphasis.has(st.id):
			h.draw_circle(p, 25.0, WHITE, true, -1, true)
			h.draw_arc(p, 21, 0, TAU, 36, emphasis[st.id], 5, true)
		station_icon(p, st.shape, 12 if emphasis.has(st.id) else 9, Color(INK, 0.48) if tab == FLOWS else INK)
		if not emphasis.has(st.id) and tab == TIMETABLE and line != null and line.stops.size() <= 14 and line.has_station(st):
			labels.append(st.id)
	if tab == TIMETABLE and line != null:
		for train in line.trains:
			var hot := train.id == train_id
			var xf := train.visible_track(line).sample(train.dist)
			reserved.append(_vehicle(rect.position + xf.origin * scale, xf.x * train.dir, hot))
	elif tab == JOURNEY and not person.is_empty() and person.train != null:
		var train: Train = person.train
		var xf := train.visible_track(person.line).sample(train.dist)
		reserved.append(_vehicle(rect.position + xf.origin * scale, xf.x * train.dir, true))
	elif tab == FLOWS:
		_arrows(rect, scale)
	for id: int in labels:
		var p: Vector2 = _points[id]
		var radius := 27.0 if emphasis.has(id) else 14.0
		var badge := _place_number(p, id + 1, radius, rect.grow(-8), reserved)
		if badge.has_area():
			reserved.append(badge.grow(4))
			var edge := p.clamp(badge.position, badge.end)
			if p.distance_to(edge) > radius + 8.0:
				h.draw_line(p + p.direction_to(edge) * radius, badge.get_center(), MUTED, 2.5, true)
			fill(badge, INK, 10)
			center(str(id + 1), badge, 20, WHITE)


## 优先贴近本站。极密的自制地图上，宁可省略无处放置的普通站号也不遮挡可点击的站点。
static func _place_number(p: Vector2, number: int, radius: float, area: Rect2, reserved: Array[Rect2]) -> Rect2:
	var size := Vector2(36 if number < 10 else 50, 33)
	for extra in [0.0, 20.0, 40.0, 64.0]:
		var gap: float = radius + 2.0 + extra
		var dx := gap + size.x * 0.5
		var dy := gap + size.y * 0.5
		var side := size.x * 0.5 + 5.0
		for offset: Vector2 in [Vector2(side, -dy), Vector2(-side, -dy), Vector2(side, dy), Vector2(-side, dy),
				Vector2(0, -dy), Vector2(0, dy), Vector2(dx, 0), Vector2(-dx, 0),
				Vector2(dx, -dy), Vector2(-dx, -dy), Vector2(dx, dy), Vector2(-dx, dy)]:
			var box := Rect2(p + offset - size * 0.5, size)
			if not area.encloses(box):
				continue
			var fits := true
			for used in reserved:
				if box.intersects(used):
					fits = false
					break
			if fits:
				return box
	return Rect2()


func _vehicle(p: Vector2, direction: Vector2, selected: bool) -> Rect2:
	var a := p - direction * 10.0
	var b := p + direction * 10.0
	h.draw_line(a, b, INK, 17 if selected else 12, true)
	h.draw_line(a, b, GOLD if selected else WHITE, 11 if selected else 6, true)
	h.draw_circle(b, 6.0, INK, true, -1, true)
	return Rect2(a, b - a).abs().grow(11)


func _ink(route: MetroLine, start: float, end: float, rect: Rect2, scale: Vector2, width: float, color: Color) -> void:
	var points := PackedVector2Array()
	for p in route.geometry.points_between(start, end):
		points.append(rect.position + p * scale)
	if points.size() > 1:
		h.draw_polyline(points, color, width, true)


func _arrows(rect: Rect2, scale: Vector2) -> void:
	var first := flow_page * PAGE
	var order := range(first, mini(first + PAGE, flow_rows.size()))
	if not order.has(highlight):
		return
	order.erase(highlight)
	order.append(highlight)
	for index in order:
		var row: Dictionary = flow_rows[index]
		var a: Vector2 = rect.position + row.a * scale
		var b: Vector2 = rect.position + row.b * scale
		var hot: bool = index == highlight
		var tint := TEAL if hot else Color(INK, 0.38)
		var width := 3.0 + 12.0 * sqrt(float(row.count) / flow_rows[0].count)
		var path := PackedVector2Array()
		if a.distance_to(b) < 5.0:
			for i in 31:
				path.append(a + Vector2(0,-35) + Vector2.from_angle(PI * 0.5 + TAU * i / 34) * 35)
		else:
			var offset := a.direction_to(b).orthogonal() * minf(138.0, a.distance_to(b) * 0.24)
			var bend := (a + b) * 0.5 + offset
			bend = bend.clamp(rect.position + Vector2(18,18), rect.end - Vector2(18,18))
			for i in 31:
				var t := i / 30.0
				path.append(a.lerp(bend, t).lerp(bend.lerp(b, t), t))
		if hot:
			h.draw_polyline(path, WHITE, width + 6, true)
		h.draw_polyline(path, tint, width, true)
		var tip := path[21]
		var shaft := path[19].direction_to(tip)
		h.draw_colored_polygon(PackedVector2Array([tip + shaft * 13, tip - shaft * 12 + shaft.orthogonal()*15,
			tip - shaft * 12 - shaft.orthogonal()*15]), INK if hot else tint)
		dot(a, 14 if hot else 9, tint)
		dot(b, 14 if hot else 9, RED if hot else tint)
		if hot:
			var tag := Rect2(path[11] - Vector2(50, 25), Vector2(100, 50))
			fill(tag, INK, 20)
			center(str(row.count), tag, 27, WHITE)


func _map_footer() -> void:
	match tab:
		TIMETABLE:
			if line == null:
				body(Loc.t("返回地图连接至少两站，投放列车后即可设置交路。", "Connect two stops and deploy trains to set up service."), r(84, 977, 1148, 128), 30)
				return
			if train_id < 0:
				label(Loc.t("暂无可排班的常规列车", "No regular trains available"), r(84, 956, 1148, 100), 32, MUTED)
				return
			chevron("car-", r(80, 935, 90, 90), false)
			chevron("car+", r(542, 935, 90, 90), true)
			var section: Vector2i = spec.sections[train_id]
			var title := Loc.t("%d 号车 · ", "Train %d · ") % (train_id + 1)
			title += Loc.t("全程", "Full") if section == Train.FULL else Loc.t("区间", "Short")
			center(title, r(173, 933, 362, 92), 30)
			button("full", r(686, 935, 224, 90), Loc.t("跑全程", "Full route"), section == Train.FULL, 25)
			button("suggest", r(928, 935, 311, 90), Loc.t("选繁忙区间", "Busy section"), false, 25)
			var hint := Loc.t("金色为选中列车。绿色圈是起点，红色圈是终点，数字为全网站号。", "Gold marks the train. Green is the start and red is the end. Labels are stop IDs.")
			if endpoint >= 0:
				hint = Loc.t("请在图中点选本线的折返车站", "Choose a turnback on the highlighted line")
			body(hint, r(86, 1054, 1144, 87), 24, TEAL if endpoint >= 0 else MUTED)
		JOURNEY: _riders()
		FLOWS:
			button("waiting", r(80, 943, 261, 90), Loc.t("正在候车", "Waiting"), waiting, 26)
			button("delivered", r(355, 943, 261, 90), Loc.t("累计送达", "Delivered"), not waiting, 26)
			button("area", r(699, 943, 260, 90), Loc.t("按区域", "By area"), regional, 26, INK)
			button("station", r(973, 943, 266, 90), Loc.t("按站点", "By stop"), not regional, 26, INK)
			var hint := Loc.t("按实际送达站统计，换乘只算一次。", "Actual arrival stops. Transfers do not count as extra trips.")
			if waiting:
				hint = Loc.t("同形目的站按当前路线推算。另有 %d 名乘客尚无明确落点。", "Shape destinations are estimated. %d riders have no known endpoint.") % book.unresolved
			body(hint, r(85, 1059, 1150, 83), 23)


func _timetable() -> void:
	var issue := problem()
	var count := changes().size()
	face(Loc.t("列车交路", "Train service"), r(1335, 203, 344, 67), 41)
	right(Loc.t("草稿  ·  %d 线改动", "Draft  ·  %d changed") % count, r(1679, 203, 271, 67), 25, TEAL)
	for j in 2:
		var key := "undo" if j == 0 else "redo"
		var box := r(1979 + j*177, 190, 162, 82)
		var title := Loc.t("撤销","Undo") if j == 0 else Loc.t("重做","Redo")
		if (_undo if j == 0 else _redo).is_empty():
			mid(title, box, 27, MUTED, false)
		else:
			tool_button(key, box, key, title, false, 27)
	if line == null:
		center(Loc.t("没有可排班的线路", "No routes to schedule"), r(1335, 448, 986, 108), 31, MUTED)
		return
	var span := _span()
	if not line.is_loop and train_id >= 0:
		for axis in 2:
			var x := 1334 + axis * 508
			button("stop%d-" % axis, r(x, 287, 90, 88), "−")
			button("stop%d+" % axis, r(x+389, 287, 90, 88), "+")
			var name := Loc.t("起点", "Start") if axis == 0 else Loc.t("终点", "End")
			button("stop%d" % axis, r(x+98, 287, 282, 88), "%s   #%02d" % [name, line.stops[span[axis]].id+1],
				endpoint == axis, 28, TEAL if axis == 0 else RED)
	else:
		center(Loc.t("环线保持整圈运营", "Loops always run a full circuit") if line.is_loop else Loc.t("配车后可设区间", "Add trains first"), r(1334, 287, 984, 88), 29, MUTED)
	label(Loc.t("同向发车间隔", "Minimum headway"), r(1336, 404, 439, 87), 29)
	button("gap-", r(1842, 404, 90, 87), "−")
	button("gap+", r(2228, 404, 90, 87), "+")
	var gap := Loc.t("自动", "Auto") if not spec.headway else Loc.t("%d 秒", "%d s") % spec.headway
	center(gap, r(1943, 402, 270, 90), 32, TEAL)
	var labels := [Loc.t("站站停", "Local"), Loc.t("隔站快车", "Rapid"), Loc.t("自选跳停", "Custom")]
	for i in 3:
		var key: String = MetroLine.SERVICES[i]
		button(key, r(1334 + 334*i, 527, 317, 81), labels[i], spec.service == key, 26, INK)
	label(Loc.t("高峰增援", "Rush service"), r(1335, 635, 328, 61), 30)
	right(Loc.t("备用普通车 %d 列", "%d spare trains") % sim.inventory_trains, r(1740, 635, 576, 61), 24, MUTED)
	var choice := "off" if not spec.peak else ("boost" if spec.tide == 0 else ("out" if spec.tide > 0 else "in"))
	var keys := ["off", "boost"] if line.is_loop else ["off", "boost", "out", "in"]
	var labels2 := [Loc.t("关闭", "Off"), Loc.t("普通加班", "Extra"),
		Loc.t("早 → 末站", "AM → last"), Loc.t("早 → 首站", "AM → first")]
	for i in keys.size():
		var w := 500 if line.is_loop else 250
		button(keys[i], r(1334+i*w, 704, w-15, 84), labels2[i], keys[i] == choice, 25)
	var hint := Loc.t("起点、终点可点选后在图上指定。至少保留一列全程车。发车间隔在端点、区间折返站或环线首站生效。", "Pick a start or end on the map. Keep one full train. Headways apply at terminals, turnbacks and loop starts.")
	if spec.tide != 0:
		var start := line.stops[0 if spec.tide > 0 else -1].id + 1
		var end := line.stops[-1 if spec.tide > 0 else 0].id + 1
		hint = Loc.t("工作日早峰 #%02d → #%02d，晚峰反向。顺向间隔缩短 30%%，有余车时加开单程班次，到终点回库。",
			"Weekday AM #%02d → #%02d, PM reversed. Headways shorten 30%% that way. A spare makes a one-way run.") % [start, end]
	elif spec.peak:
		hint = Loc.t("高峰从库存调出一列普通车，优先在拥挤、缺车的地方发车。平峰靠站清客再回库。", "A spare starts at an underserved stop at rush hour. It unloads at the next stop after the peak.")
	body(hint, r(1338, 819, 980, 113), 24)
	if feedback != "":
		label(feedback, r(1336, 931, 981, 67), 25, RED if failed else TEAL)
	elif issue != "":
		label(issue, r(1336, 931, 981, 67), 25, RED)
	else:
		label(Loc.t("可跨线路编辑 B 方案，先试运营再决定是否应用", "Edit B across routes, then test before applying"), r(1336, 931, 981, 67), 24, TEAL)
	button("reset", r(1333, 1019, 247, 105), Loc.t("重置草稿", "Reset draft"), false, 27)
	button("apply", r(1599, 1019, 300, 105), Loc.t("应用方案", "Apply draft"), false, 28)
	action_button("tab03", r(1920, 1019, 399, 105), Loc.t("对比试运营", "Compare A/B"), false, 30)


func _riders() -> void:
	if person.is_empty():
		body(Loc.t("可直接轻点地图上的站台、车头或车厢内的乘客图标。", "Tap a passenger on a platform or in a train to inspect their trip."), r(85, 960, 1142, 123), 27)
		return
	chevron("prev", r(82, 944, 87, 87), false)
	chevron("next", r(1147, 944, 87, 87), true)
	var index: int = person.group.find(person.passenger)
	var start := clampi(index - 4, 0, maxi(0, person.group.size() - 9))
	for i in range(start, mini(start + 9, person.group.size())):
		var rect := r(190 + (i-start)*105, 945, 93, 85)
		var chosen := i == index
		hits["rider%d" % i] = rect
		fill(rect, TEAL if chosen else WHITE, 18, TEAL if rect.has_point(mouse) else FAINT)
		station_icon(rect.get_center(), person.group[i].target_shape, 18, WHITE if chosen else INK, TEAL if chosen else WHITE)
	var tag := Loc.t("站台候车", "On platform") if person.station != null else Loc.t("车内乘客", "On board")
	label("%s   ·   %d / %d" % [tag, index+1, person.group.size()], r(90, 1051, 666, 77), 25, MUTED)
	var watching: bool = h.controls.watch.rider == person.passenger
	button("watch", r(787, 1049, 447, 86), Loc.t("取消追踪", "Unpin") if watching else Loc.t("在地图上追踪", "Track on map"), true, 27, TEAL)


func _journey() -> void:
	label(Loc.t("乘客行程", "Journey"), r(1332, 203, 574, 73), 40)
	if person.is_empty():
		var notice := Loc.t("还没有乘客，请先运行一段时间。", "No passengers yet. Run service for a while.")
		body(feedback if feedback != "" else notice, r(1336, 352, 980, 160), 30)
		return
	var p: Passenger = person.passenger
	var origin_id := book.origin_id(p)
	var to: int = trip.get("destination", p.destination_id)
	var source := "#%02d" % (origin_id+1) if origin_id >= 0 else "–"
	var arrival := "#%02d" % (to+1) if to >= 0 else "?"
	var title := Loc.t("指定终点", "Fixed stop") if p.destination_id >= 0 else Loc.t("预计终点", "Predicted")
	right(title, r(1904, 210, 407, 67), 25, TEAL)
	fill(r(1332, 302, 983, 174), WHITE, 26, FAINT)
	station_icon(at(1404, 389), p.target_shape, 28)
	label("%s  →  %s" % [source, arrival], r(1471, 315, 440, 90), 42)
	label(Shape.landmark_name(p.target_shape), r(1474, 400, 440, 57), 23, MUTED)
	var eta := Loc.t("等待连通", "No route") if trip.is_empty() else Loc.t("约 %.1f 秒", "~ %.1f s") % trip.eta
	right(eta, r(1869, 324, 396, 121), 37, TEAL if not trip.is_empty() else RED)
	var status := ""
	if person.station != null:
		status = Loc.t("在 #%02d 候车 %.1f 秒", "Waiting at #%02d for %.1f s") % [person.station.id + 1, maxf(0, sim.elapsed - p.queued_at)]
	else:
		status = Loc.t("%d 线 · %d 号车", "L%d · Train %d") % [person.line.id + 1, person.train.id + 1]
		if trip.has("here"):
			status += Loc.t("   停靠 #%02d", "   At #%02d") % (trip.here + 1)
		elif trip.has("next"):
			status += Loc.t("   下一站 #%02d", "   Next #%02d") % (trip.next + 1)
	status += Loc.t("   已换乘 %d 次", "   Transfers %d") % p.transfers
	label(status, r(1337, 487, 970, 69), 25, MUTED)
	if trip.is_empty():
		var notice := Loc.t("目前没有可达班次。请检查线路的接驳和配车。", "No service reaches this destination. Check routes and trains.")
		if person.train != null and (person.train.relocating or person.train.legacy_active):
			notice = Loc.t("列车正在调动或完成旧线行程，到站后重新规划。", "This train is moving to another route. Check after arrival.")
		body(notice, r(1338, 630, 965, 200), 28, RED)
		return
	var first := trip_page * 4
	for i in range(first, mini(first + 4, trip.legs.size())):
		var leg: Dictionary = trip.legs[i]
		var route := sim.network.line_by_id(leg.line)
		var y := 579 + (i - first) * 110
		var color := route.color if route != null else TEAL
		var badge := Loc.t("%d 线", "L%d") % (route.id + 1) if route != null else Loc.t("轮渡", "Ferry")
		fill(r(1338, y+7, 151, 77), color, 17)
		center(badge, r(1343, y+7, 141, 77), 27, on_route(color))
		var service := Loc.t("快车", "Rapid") if leg.limited else Loc.t("全程", "Full")
		if leg.line == Routing.FERRY_ID:
			service = Loc.t("渡江", "Crossing")
		elif leg.span != Train.FULL:
			service = Loc.t("区间", "Short")
		label("#%02d → #%02d   ·   %s" % [leg.from + 1, leg.to + 1, service], r(1520, y, 488, 88), 29)
		right(Loc.t("候 %.1f + 乘 %.1f 秒", "Wait %.1f + ride %.1fs") % [leg.wait, leg.ride], r(1984, y, 331, 88), 22, MUTED)
		rule(1338, y+98, 2314)
	if trip.legs.is_empty():
		var message := Loc.t("本站下车", "Get off here") if trip.has("here") else Loc.t("下一站到达目的地", "Get off at the next stop")
		label(message, r(1341, 652, 960, 85), 32, TEAL)
	if trip.legs.size() > 4:
		button("trip_page", r(2045, 1033, 269, 86), Loc.t("更多换乘", "More legs"), false, 25)
	var note := Loc.t("按当前班次、候车和换乘估算，实际拥挤会影响到达时间。", "Estimates include waits and transfers. Crowding can change actual times.")
	body(feedback if feedback != "" else note, r(1336, 1036, 685 if trip.legs.size() > 4 else 974, 105), 24)


func _flows_panel() -> void:
	label(Loc.t("热门出行方向", "Top journeys"), r(1334, 208, 767, 75), 39)
	right(Loc.t("人数", "Riders"), r(2115, 213, 189, 68), 24, MUTED)
	if flow_rows.is_empty():
		var notice := Loc.t("还没有可定位的候车需求。", "No waiting trips with known endpoints.") if waiting else Loc.t("有乘客抵达后，这里会显示实际出行方向。", "Completed trips will appear here.")
		body(notice, r(1343, 443, 961, 198), 28)
		return
	var first := flow_page * PAGE
	for i in range(first, mini(first + PAGE, flow_rows.size())):
		var row: Dictionary = flow_rows[i]
		var y := 315 + (i - first)*113
		var box := r(1332, y, 980, 97)
		hits["pair%d" % i] = box
		fill(box, MINT if i == highlight or box.has_point(mouse) else WHITE, 20, TEAL if i == highlight else FAINT)
		center("%02d" % (i+1), r(1341, y, 93, 97), 24, MUTED)
		label("%s  →  %s" % [row.from, row.to], r(1463, y, 680, 90), 29)
		right(str(row.count), r(2132, y, 146, 91), 31, TEAL)
		fill(r(1463, y+78, maxf(10, 607.0 * row.count / flow_rows[0].count), 6), TEAL if i == highlight else SKY, 3)
	chevron("prev", r(1336, 1025, 87, 87), false)
	chevron("next", r(2225, 1025, 87, 87), true)
	center("%d / %d" % [flow_page+1, ceili(flow_rows.size() / float(PAGE))], r(1460, 1026, 727, 86), 27)


func _describe(settings: Dictionary) -> String:
	var pattern: String = [Loc.t("站站停", "Local"), Loc.t("快车", "Rapid"), Loc.t("自选", "Custom")][MetroLine.SERVICES.find(settings.service)]
	var gap := Loc.t("自动", "Auto") if not settings.headway else "%d s" % settings.headway
	var peak := Loc.t("常规", "Base")
	if settings.peak:
		peak = Loc.t("加班", "Extra")
	if settings.tide:
		peak = Loc.t("早→末", "AM→end") if settings.tide > 0 else Loc.t("早→首", "AM→start")
	var shorts := 0
	for span in settings.sections.values():
		shorts += int(span != Train.FULL)
	return Loc.t("%s · %s · %s · 区间 %d", "%s · %s · %s · %d short") % [pattern, gap, peak, shorts]


func _duty_text(settings: Dictionary, car: int, stops: int) -> String:
	if car < 0:
		return Loc.t("%d 站 · 可排班 %d 列", "%d stops · %d assigned") % [stops, settings.sections.size()]
	var span: Vector2i = settings.sections[car]
	var detail := Loc.t("全程", "Full route") if span == Train.FULL else "#%02d ↔ #%02d" % [span.x + 1, span.y + 1]
	return Loc.t("%d 号车   %s", "Train %d   %s") % [car + 1, detail]


## 多条线路或多列车改动逐项翻看。试跑始终采用全部草稿，地图明确标出 B 的区间。
func _trial_plan() -> void:
	var edits := changes()
	var rows := _comparisons(edits)
	if rows.is_empty():
		face(Loc.t("尚未开通线路", "No routes yet"), r(82, 203, 1100, 89), 43)
		_map()
		paragraph(Loc.t("先在地图上建一条线，再来调整排班。", "Build a route on the map before scheduling."), r(86, 968, 1106, 139), 32)
		return
	compare_page = clampi(compare_page, 0, rows.size()-1)
	var row: Array = rows[compare_page]
	var route: MetroLine = row[0]
	_stop_header(route)
	if rows.size() > 1:
		chevron("prev", r(931, 207, 86, 86), false)
		chevron("next", r(1149, 207, 86, 86), true)
		mid("%d / %d" % [compare_page+1, rows.size()], r(1019, 211, 128, 79), 26)
	else:
		tool_button("tab00", r(953, 206, 284, 88), "edit", Loc.t("编辑排班", "Edit service"), false, 27)
	_map(row)
	for i in 2:
		var y := 919 + i * 107
		var data: Dictionary = row[i+1]
		var tint := INK if i == 0 else TEAL
		var letter := "A" if i == 0 else "B"
		var caption := Loc.t("原排班", "Current") if i == 0 else Loc.t("试排班", "Draft")
		fill(r(82, y + 13, 75, 73), tint, 13)
		mid(letter, r(82, y + 13, 75, 73), 35, WHITE)
		face(caption, r(183, y, 179, 98), 30, tint)
		face(_duty_text(data, row[3], route.stops.size()), r(365, y, 412, 98), 29, tint)
		trailing(_describe(data), r(792, y, 449, 98), 26, MUTED)
		if i == 0:
			rule(178, y + 103, 1237)


func _results() -> void:
	var running := trial != null and not trial.ended
	var edited := changes().size()
	face(Loc.t("同一批客流", "Same arrivals"), r(1335, 205, 390, 85), 41)
	for i in Trial.DURATIONS.size():
		button("duration%d" % i, r(1742 + 198*i, 202, 180, 87), Loc.t("%d 秒", "%d s") % Trial.DURATIONS[i], i == duration, 29, INK)
	if trial == null:
		var summary := Loc.t("全部 %d 条改动一并试跑", "Testing all %d edited routes") % edited if edited > 0 else Loc.t("当前两份排班相同", "Schedules are identical")
		fill(r(1336, 340, 983, 287), INK, 23)
		glyph("switch", at(1421, 435), 74, BRIGHT)
		face(summary, r(1506, 371, 780, 116), 41, WHITE)
		face(Loc.t("从 %s 同时出发，比较未来 %d 秒", "Start at %s and compare %d seconds") % [sim.clock_text(), Trial.DURATIONS[duration]], r(1380, 492, 895, 92), 31, LIGHT, false)
		paragraph(Loc.t("A 保留现有排班。B 使用全部线路的草稿。两边车站固定，新增乘客相同，任一边超载就一起停止。", "A keeps the current service. B uses your drafts. Both have the same stops and arrivals. They stop together if either overloads."),
			r(1339, 689, 960, 174), 33, INK)
		if feedback != "":
			paragraph(feedback, r(1339, 894, 960, 99), 28, RED if failed else TEAL)
		else:
			face(Loc.t("不会推进原局、消耗库存或改写存档。", "Live time, stock and saves stay unchanged."), r(1339, 901, 965, 74), 28, TEAL)
		if line != null:
			tool_button("why", r(1330, 1014, 298, 111), "info", Loc.t("试跑说明", "Details"), false, 29)
			action_button("start", r(1652, 1014, 666, 111), Loc.t("开始试运营", "Start trial"), false, 35)
		return
	var progress := float(trial.elapsed_ticks) / trial.target_ticks
	if running:
		fill(r(1336, 373, 983, 442), INK, 24)
		mid(Loc.t("同步模拟中", "Simulating both plans"), r(1360, 417, 932, 82), 36, WHITE)
		mid("%d%%" % floori(progress * 100), r(1380, 508, 894, 122), 86, BRIGHT)
		fill(r(1407, 692, 840, 17), DEEP, 7)
		fill(r(1407, 692, maxf(16, 840 * progress), 17), BRIGHT, 7)
		mid("%.1f / %d s" % [trial.elapsed_ticks / 60.0, trial.target_ticks / 60], r(1371, 731, 908, 52), 28, LIGHT)
		button("cancel", r(1337, 1014, 981, 111), Loc.t("停止试运营", "Stop trial"), true, 31, RED)
		return
	_trial_graph()
	var caption := Loc.t("两侧各新增 %d 人", "%d identical new arrivals") % trial.arrivals
	if trial.stopped >= 0:
		caption = Loc.t("%s 超载，两侧在 %.1f 秒同时结束", "%s overloaded. Both stopped at %.1f s.") % [["A","B","A+B"][trial.stopped], trial.elapsed_ticks/60.0]
	face(caption, r(1336, 536, 663, 54), 26, RED if trial.stopped >= 0 else TEAL)
	trailing(Loc.t("全网数据", "Network totals"), r(1999, 536, 317, 54), 25, MUTED)
	var metrics := [["delivered", Loc.t("送达人数", "Delivered"), 1, 0],
		["wait", Loc.t("平均候车 / 秒", "Mean wait / s"), -1, 2],
		["waiting", Loc.t("期末候车", "Still waiting"), -1, 0],
		["fare", Loc.t("票款", "Fares"), 1, 0],
		["expense", Loc.t("维护费", "Maintenance"), -1, 2],
		["net", Loc.t("净收益", "Net income"), 1, 2]]
	face(Loc.t("指标", "Measure"), r(1338, 589, 303, 55), 26, MUTED, false)
	for i in 3:
		trailing(["A", "B", Loc.t("变化", "B − A")][i], r(1660 + i*222, 589, 195, 55), 26, MUTED, true)
	for i in metrics.size():
		var key: String = metrics[i][0]
		var y := 649 + 56*i
		var a: float = trial.results[0][key]
		var b: float = trial.results[1][key]
		# 用展示精度下的数字相减，让玩家可直接核算表内差额。
		var change := snappedf(snappedf(b, 0.01) - snappedf(a, 0.01), 0.01)
		var accent := MUTED if is_zero_approx(change) else (TEAL if change * metrics[i][2] > 0 else RED)
		rule(1336, y, 2318)
		face(metrics[i][1], r(1337, y, 310, 56), 26, INK, false)
		for j in 3:
			var value: float = [a,b,change][j]
			var text := ("+" if value > 0 and j == 2 else "") + ("%.*f" % [metrics[i][3], value])
			trailing(text, r(1660 + j * 222, y, 195, 56), 27, accent if j == 2 else INK, j == 2)
	tool_button("why", r(1329, 1014, 298, 111), "info", Loc.t("试跑说明", "Details"), false, 29)
	if edited > 0:
		action_button("apply", r(1652, 1014, 666, 111), Loc.t("应用 B 排班", "Apply schedule B"), false, 34)
	else:
		action_button("tab000", r(1652, 1014, 666, 111), Loc.t("编辑 B 排班", "Edit schedule B"), false, 34)


func _trial_graph() -> void:
	var seconds := float(trial.elapsed_ticks) / 60.0
	var a := int(trial.results[0].delivered)
	var b := int(trial.results[1].delivered)
	var delta := b - a
	var noun := Loc.t("送达相同", "Same delivered") if delta == 0 else (Loc.t("多送达", "more") if delta > 0 else Loc.t("少送达", "fewer"))
	var stamp := "%.1f" % seconds if trial.stopped >= 0 else str(roundi(seconds))
	var caption := Loc.t("%s 秒内%s", "%s s  /  %s") % [stamp, noun]
	fill(r(1336, 321, 983, 206), INK, 20)
	face(caption, r(1372, 344, 376, 59), 30, LIGHT, false)
	face(Loc.t("%d 人", "%d riders") % absi(delta), r(1369, 399, 370, 105), 66, Style.RED_LIGHT if delta < 0 else BRIGHT)
	var t := scene_progress("result/%s" % trial.get_instance_id(), 0.32)
	for j in 2:
		var count := a if j == 0 else b
		var y := 347 + 77*j
		var tint := WHITE if j == 0 else BRIGHT
		mid("A" if j == 0 else "B", r(1761, y, 54, 70), 32, tint)
		var wide := 307.0 * count / maxi(1, maxi(a, b))
		fill(r(1838, y+20, 307, 30), DEEP, 6)
		if wide > 0:
			h.draw_rect(r(1838, y+20, wide * (1.0 - pow(1.0-t, 3)), 30), tint)
		trailing(str(count), r(2150, y, 133, 70), 34, tint, true)
