extends "res://ui/dispatch_state.gd"
## 调度室沿用地形图与真实站号。窄屏按同一坐标系将右栏移到地图下。
var _terrain := preload("res://view/terrain_ink.gd").new()
var _points := {}


func draw(size: Vector2) -> void:
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	markers.clear()
	var stack := narrow()
	if stack:
		fit_region(Vector2(1300, 2290))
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
	if stack:
		finish_region()


func _header(stack: bool) -> void:
	var pending := not changes().is_empty()
	var exit_label := Loc.t("放弃草稿", "Discard") if pending else Loc.t("返回地图", "Back")
	if trial != null and not trial.ended:
		exit_label = Loc.t("停止", "Stop")
	button("close", r(77, 47, 220, 89), exit_label, false, 27)
	label(Loc.t("调度室", "Dispatch"), r(338, 36, 318, 111), 51)
	var labels := [Loc.t("交路排班", "Service"), Loc.t("乘客行程", "Journeys"), Loc.t("起讫客流", "Flows"), Loc.t("试运营", "Trial")]
	for i in labels.size():
		button("tab%d" % i, r((75 if stack else 734) + (292 if stack else 312) * i, 170 if stack else 47,
			274 if stack else 288, 89), labels[i], tab == i, 29, INK)
	right("%s   %s" % [sim.weekday_name(), sim.clock_text()], r(770 if stack else 1994, 48, 447 if stack else 323, 87), 30, TEAL)
	rule(76, 294 if stack else 177, 1226 if stack else 2324)


func _map_heading() -> void:
	var title := ""
	var detail := ""
	match tab:
		TIMETABLE:
			if line != null:
				fill(r(82, 207, 199, 85), line.color, 18)
				center(Loc.t("%d 号线", "Line %d") % (line.id+1), r(87, 207, 189, 85), 30, on_route(line.color))
				label(Loc.t("%d 站   ·   %d 列车   ·   %.1f 公里", "%d stops   ·   %d trains   ·   %.1f km") % [
					line.stops.size(), line.trains.size(), line.geometry.total_length / 100.0], r(319, 207, 665, 85), 29)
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


func _map() -> void:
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
	label(Loc.t("列车交路", "Train assignment"), r(1335, 203, 582, 67), 37)
	right(Loc.t("草稿  ·  %d 条改动", "Draft  ·  %d changed") % count, r(1890, 203, 428, 67), 25, TEAL)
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
	button("tab03", r(1599, 1019, 321, 105), Loc.t("对比试运营", "Compare A/B"), true, 27, INK)
	button("apply", r(1939, 1019, 380, 105), Loc.t("应用方案", "Apply draft"), true, 30, TEAL if issue == "" else MUTED)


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


## 只修改一列车时，在同一站序上对齐展示两案的实际服务区间。
func _comparison_diagram(row: Array) -> void:
	var route: MetroLine = row[0]
	var car: int = row[3]
	var n := route.stops.size()
	if n < 2 or car < 0:
		return
	rule(106, 566, 1212)
	center(Loc.t("交路范围", "Span"), r(91, 615, 147, 72), 24, MUTED)
	for j in 2:
		var data: Dictionary = row[j+1]
		var span := route.bounds(data.sections[car])
		var x := 288 if j == 0 else 783
		var dx := 402.0 / (n - 1)
		var x1 := x + dx * span.x
		var x2 := x + dx * span.y
		h.draw_line(at(x, 651), at(x+402, 651), FAINT, 9, true)
		h.draw_line(at(x1, 651), at(x2, 651), route.color, 12, true)
		for i in n:
			var edge := i == span.x or i == span.y
			if not edge and dx < 15:
				continue
			var point := at(x + dx*i, 651)
			var tint := INK if i >= span.x and i <= span.y else FAINT
			h.draw_circle(point, 15 if edge else 9, tint, true, -1, true)
			h.draw_circle(point, 10 if edge else 5, WHITE, true, -1, true)
		for k in 2:
			var at_x := clampf(x1 if k == 0 else x2, x + 24.0, x + 376.0)
			var y := 582 if k == 0 else 671
			center("#%02d" % (route.stops[span[k]].id+1), r(at_x-51, y, 102, 50), 23, INK)


func _trial_plan() -> void:
	label(Loc.t("同局试运营", "Service trial"), r(82, 203, 779, 89), 42)
	button("tab00", r(888, 207, 350, 85), Loc.t("编辑 B 方案", "Edit plan B"), false, 27)
	var edits := changes()
	var rows := _comparisons(edits)
	var start := compare_page * 3
	var running := trial != null and not trial.ended
	fill(r(80, 329, 1160, 446), WHITE, 24, FAINT)
	label(Loc.t("线路", "Route"), r(107, 356, 130, 64), 24, MUTED)
	label(Loc.t("A   当前运营", "A   Current"), r(273, 353, 435, 68), 28, INK)
	label(Loc.t("B   调度草稿", "B   Draft"), r(768, 353, 432, 68), 28, TEAL)
	rule(106, 440, 1212)
	for i in range(start, mini(rows.size(), start + 3)):
		var row: Array = rows[i]
		var route: MetroLine = row[0]
		var y := 453 + 104*(i - start)
		fill(r(107, y+12, 113, 67), route.color, 18)
		center(str(route.id+1), r(107, y+12, 113, 67), 25, on_route(route.color))
		for j in 2:
			var x := 273 if j == 0 else 768
			var data: Dictionary = row[j+1]
			label(_describe(data), r(x, y, 449, 47), 24, INK if j == 0 else TEAL)
			label(_duty_text(data, row[3], route.stops.size()), r(x, y+44, 449, 43), 23, MUTED)
		if i - start < 2 and i+1 < rows.size():
			rule(106, y+94, 1212)
	if rows.size() == 1:
		_comparison_diagram(rows[0])
	elif rows.is_empty():
		center(Loc.t("先在地图上建一条线，再来调整排班。", "Build a route on the map before scheduling."), r(128, 513, 1054, 145), 28, MUTED)
	var summary := Loc.t("B 与 A 相同，可先编辑排班再对比", "Identical schedules. Edit service to compare.") if edits.is_empty() else \
		Loc.t("共 %d 条线路有调整，全部纳入试运营", "Changed routes in this trial · %d") % edits.size()
	if rows.size() > 3:
		chevron("prev", r(920, 786, 87, 87), false)
		chevron("next", r(1149, 786, 87, 87), true)
		center("%d / %d" % [compare_page+1, ceili(rows.size()/3.0)], r(1014, 790, 128, 80), 25)
	label(summary, r(82, 793, 814 if rows.size() > 3 else 1156, 74), 26, MUTED if edits.is_empty() else TEAL)
	for i in Trial.DURATIONS.size():
		button("duration%d" % i, r(81+393*i, 899, 371, 85), Loc.t("%d 秒", "%d s") % Trial.DURATIONS[i], i == duration, 27, INK)
	if running:
		button("cancel", r(81, 1014, 1157, 109), Loc.t("停止试运营", "Stop trial"), true, 31, RED)
	else:
		button("start", r(81, 1014, 1157, 109), Loc.t("开始试运营", "Start trial") if trial == null else Loc.t("重新试运营", "Run again"), true, 31)


func _results() -> void:
	label(Loc.t("运营对照", "Comparison"), r(1335, 205, 558, 85), 39)
	if trial == null:
		var text := Loc.t("从当前进度复制两份存档，A 保持原排班，B 使用草稿。\n\n固定车站，两边接收相同的新乘客。若一边因超载结束，两边同时停止计时。\n\n试运营不会推进原局、消耗库存或写入正式存档。", "A and B start from two copies of this game. A keeps the current service, B uses your draft.\n\nStops are fixed. Both receive identical arrivals and stop together if either fails.\n\nThe trial does not advance the live game, spend its resources or write saves.")
		body(text, r(1337, 349, 971, 495), 31, INK)
		if feedback != "":
			body(feedback, r(1337, 927, 973, 175), 28, RED if failed else TEAL)
		return
	var progress := float(trial.elapsed_ticks) / trial.target_ticks
	right("%.1f / %d s" % [trial.elapsed_ticks / 60.0, trial.target_ticks / 60], r(1890, 205, 420, 85), 28, TEAL)
	fill(r(1338, 308, 976, 15), FAINT, 7)
	fill(r(1338, 308, maxf(16, 976 * progress), 15), TEAL, 7)
	if not trial.ended:
		center(Loc.t("同步模拟中   %d%%", "Running both plans   %d%%") % roundi(progress*100), r(1337, 516, 978, 98), 35, TEAL)
		return
	var caption := Loc.t("新增 %d 人，客流相同", "Same arrivals in both plans · %d") % trial.arrivals
	if trial.stopped >= 0:
		caption = Loc.t("%s 超载，两侧同时提前结束", "%s overloaded. Both stopped early.") % ["A","B","A+B"][trial.stopped]
	label(caption, r(1335, 350, 978, 73), 26, RED if trial.stopped >= 0 else TEAL)
	var labels := [Loc.t("指标", "Measure"), "A", "B", Loc.t("变化", "B − A")]
	label(labels[0], r(1338, 431, 303, 57), 25, MUTED)
	for i in range(1, 4):
		right(labels[i], r(1660 + (i-1)*222, 431, 195, 57), 25, MUTED)
	var metrics := [["wait", Loc.t("平均候车 / 秒", "Mean wait / s"), -1, 2],
		["delivered", Loc.t("送达人数", "Delivered"), 1, 0],
		["waiting", Loc.t("期末候车", "Still waiting"), -1, 0],
		["fare", Loc.t("票款", "Fares"), 1, 0],
		["expense", Loc.t("维护费", "Maintenance"), -1, 2],
		["net", Loc.t("运营净收益", "Net income"), 1, 2]]
	for i in metrics.size():
		var key: String = metrics[i][0]
		var y := 492 + 68*i
		var a: float = trial.results[0][key]
		var b: float = trial.results[1][key]
		var change := snappedf(b - a, 0.01)
		var accent := MUTED if is_zero_approx(change) else (TEAL if change * metrics[i][2] > 0 else RED)
		rule(1336, y, 2318)
		label(metrics[i][1], r(1337, y, 310, 67), 25)
		for j in 3:
			var value: float = [a,b,change][j]
			var text := ("+" if value > 0 and j == 2 else "") + ("%.*f" % [metrics[i][3], value])
			right(text, r(1660 + j * 222, y, 195, 67), 26, accent if j == 2 else INK)
	body(Loc.t("每次候车单独计时，含期末未上车的等待。净收益为票款减去按时分摊的维护费，不含补贴。", "Mean waiting includes unfinished queues. Net income is fares less prorated maintenance, excluding grants."),
		r(1338, 918, 979, 81), 22)
	button("apply", r(1337, 1021, 978, 101), Loc.t("仅应用 B 的排班", "Apply B schedule only"), true, 29, INK)
