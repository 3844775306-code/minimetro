extends "res://ui/transit_panel.gd"
## 地图边缘常驻操作。锚定上下操作区，图标与交互区域不随世界相机缩放。
var editor: LineEditor
var watch := preload("res://ui/rider_watch.gd").new()
var tips := preload("res://tutorial/play_tips.gd").new()
var show_tips := true
var line_page := 0
var focus_id := -1
var highlight_id := -1
var manual := false
var lighting := 0 # 0 随时间，1 日景，2 夜景。只在当局生效。
var _stack := false
var bend_mode := false
var _label_origin := Vector2.INF
var placing := false
var build_shape := 0
var bridges := 0
var tunnels := 0
var _revision := -1
var _last_page := 0
var _labels := {}
var _label_zoom := -1.0
var _label_size := Vector2.ZERO
var _label_version := -1
var _tag_version := -1
var _tag_view := Vector2.ZERO
var _tag_canvas := Transform2D.IDENTITY
var _station_tags := {}
var _repeated_colors := false
var _honors: Array[Dictionary] = []
var _honor_age := 0.0
const STAMP_TIME := 0.38
const AWARD_TIME := 2.35
const PAGE := 7
const Workshop = preload("res://data/workshop.gd")


func advance(delta: float) -> void:
	var sim: Simulation = h.simulation
	if sim == null or h.mode_menu:
		return
	_advance_honors(delta)
	_refresh_alert(sim, delta)
	if watch.rider != null and not h.room.active and not h.blueprints.active and not editor.is_busy():
		watch.refresh(sim)
	if _revision != sim.network.version:
		_revision = sim.network.version
		var works := sim.network.used_works()
		bridges = works.x
		tunnels = works.y
		# 线路数又降回色板容量以内时，已经复用的颜色也要保留线号。
		var seen := {}
		_repeated_colors = false
		for line in sim.network.lines:
			if seen.has(line.color):
				_repeated_colors = true
				break
			seen[line.color] = true
	if show_tips and not sim.level.sandbox and sim.mission == null and not h.tutorial_active and not h.week_modal:
		# 暂停期间也可以布线。冻结提示倒计时，同时跟随已经完成的操作切换内容。
		tips.advance(sim, 0.0 if h.paused else delta, bridges)


## 警示只保存站号，撤销或重读路网后重新查询站点，绝不持有过期的车站对象。
var inspected_id := -1
var alert_id := -1
var _alert_age := 0.0
var _alert_hot := false

const TOP := 122.0
const FOOT := 136.0
const TOP_TALL := 257.0
const FOOT_TALL := 297.0


func inspected() -> Station:
	if inspected_id < 0 or h.network == null:
		return null
	return h.network.station_by_id(inspected_id)


func select_station(id: int) -> void:
	inspected_id = id
	if inspected() == null:
		inspected_id = -1
	hits.clear()
	h.queue_redraw()


func _refresh_alert(sim: Simulation, delta: float) -> void:
	_alert_age += delta
	if inspected_id >= 0 and inspected() == null:
		inspected_id = -1
	var peak: Station
	for station in sim.network.stations:
		if station.waiting.is_empty():
			continue
		if peak == null or station.waiting.size() > peak.waiting.size():
			peak = station
	var next := peak.id if peak != null else -1
	var urgent := peak != null and (peak.overload_timer > 0.0 or peak.waiting.size() >= peak.capacity)
	if urgent and (not _alert_hot or next != alert_id):
		_alert_age = 0.0
	_alert_hot = urgent
	alert_id = next


func toolbar_space(size: Vector2) -> Transform2D:
	if size.y <= size.x * 0.94:
		return Transform2D.IDENTITY
	var factor := minf(size.x / 1350.0, size.y / 2110.0)
	return Transform2D(0.0, Vector2.ONE * factor, 0.0, Vector2((size.x - 1350.0 * factor) / 2, 0))


## 自动镜头和站号避让共用安全区。选中车站、打开调度、改动库存不改变安全区。
func map_area(size: Vector2) -> Rect2:
	var tall := size.y > size.x * 0.94
	var k := toolbar_space(size).get_scale().x
	var top := (TOP_TALL + 272 if tall else TOP + 113) * k
	var mission: bool = h != null and h.simulation != null and h.simulation.mission != null
	var reserve: bool = mission or h != null and h.touch_active
	var low := (FOOT_TALL + 139 if tall else FOOT + (122 if reserve else 9)) * k
	if tall and h != null and h.simulation != null and not h.tutorial_active:
		var sim: Simulation = h.simulation
		var ratio := 0.0
		if sim.mission != null and not sim.mission.waves.is_empty():
			ratio = 1.0
		elif sim.mission == null and not sim.level.sandbox and sim.story == null:
			ratio = smoothstep(12.0, 22.0, float(sim.network.stations.size()))
		# 只从较长的竖屏预留候车或定向客流区域。人数变动、切换选中站不会改变镜头。
		low += clampf(size.y/k - 2270.0, 0.0, 342.0) * k * ratio
	return Rect2(32, top, size.x - 64, size.y - top - low)


func on_bar(pos: Vector2, size: Vector2) -> bool:
	var tall := size.y > size.x * 0.94
	var k := toolbar_space(size).get_scale().x
	return pos.y < (TOP_TALL if tall else TOP) * k or pos.y >= size.y - (FOOT_TALL if tall else FOOT) * k


func draw(size: Vector2) -> void:
	begin(size)
	origin = Vector2.ZERO
	var sim: Simulation = h.simulation
	if sim == null:
		return
	_stack = narrow()
	if (h.level.accessible_colors or _repeated_colors or sim.network.lines.size() >= 5 or focus_id >= 0) and not h.ending_focus:
		_line_labels(sim)
	if watch.rider != null and not h.game_over:
		var point := watch.point(h.heatmap)
		if point.is_finite():
			var screen: Vector2 = h.get_viewport().get_canvas_transform() * point
			h.draw_arc(screen, 25, 0, TAU, 36, INK, 8, true)
			h.draw_arc(screen, 25, 0, TAU, 36, GOLD, 5, true)
	var live: bool = not (h.tutorial_active or h.game_over or h.ending_focus or h.week_modal or h.settings_menu or h.shop_open or h.reports.active)
	if sim.mission != null and sim.mission.quota > 0 and not h.ending_focus and not h.game_over:
		_wave_markers(sim)
	if live and not editor.is_busy():
		_station_marker(sim)
	var xf := toolbar_space(size)
	if _stack:
		region(xf.origin, xf.get_scale().x)
		vp = Vector2(1350, size.y / xf.get_scale().x)
	_summary(sim)
	_route_chips(sim)
	var detail := inspected()
	if live and detail != null and not editor.is_busy():
		_station_bar(sim, detail)
	else:
		_toolbar(sim, live and _quoting())
	if live and _quoting():
		_quote()
		_touch_detail(sim)
	elif live:
		_overlays(sim)
		if _stack and not manual and not editor.is_busy():
			_portrait_details(sim)
	if _stack:
		for chip in h._line_chips:
			chip.rect = _space * (chip.rect as Rect2)
		for kind in h._stock_rects:
			h._stock_rects[kind] = _space * (h._stock_rects[kind] as Rect2)
		h._pause_rect = _space * (h._pause_rect as Rect2)
		h._settings_rect = _space * (h._settings_rect as Rect2)
		h._shop_button_rect = _space * (h._shop_button_rect as Rect2)
		for i in h._speed_rects.size():
			h._speed_rects[i] = _space * (h._speed_rects[i] as Rect2)
		vp = size
		finish_region()
	if live:
		_hover()


## 仅用横向地图在竖屏留下的空白。放大、拖线、提示遮挡或高度不足时整组收起。
func _portrait_details(sim: Simulation) -> void:
	if sim.level.sandbox or sim.story != null or watch.rider != null:
		return
	var mission := sim.mission
	if mission != null and (mission.waves.is_empty() or mission.id not in DispatchPuzzles.IDS or h.toast_left > 0):
		return
	if mission == null and (alert_id < 0 or sim.network.stations.size() < 16):
		return
	var board: Rect2 = (_space.affine_inverse() * h.get_viewport().get_canvas_transform()) * Rect2(Vector2.ZERO, sim.level.world_size)
	var limit := _extra_y() - 27.0
	if limit - board.end.y < 380:
		return
	var y := limit - 338.0
	var dim := LIGHT if h.is_night else MUTED
	var ink := WHITE if h.is_night else INK
	var title := Loc.t("候车较多的车站", "Busy stops")
	var hint := Loc.t("点选车站放大", "Tap a stop to zoom")
	if mission != null:
		title = Loc.t("定向客流", "Rider groups")
		hint = Loc.t("点选批次查看任务", "Tap a group for details")
	face(title, Rect2(46, y, 640, 85), 41, ink)
	trailing(hint, Rect2(696, y, 605, 85), 34, dim)
	if mission != null:
		_portrait_groups(mission, y + 95)
		return
	var busy: Array[Station] = []
	for st in sim.network.stations:
		if st.waiting.is_empty():
			continue
		var i := 0
		while i < busy.size() and busy[i].waiting.size() >= st.waiting.size():
			i += 1
		if i < 3:
			busy.insert(i, st)
			if busy.size() > 3:
				busy.pop_back()
	for i in busy.size():
		var st := busy[i]
		var box := Rect2(43 + 427*i, y+95, 410, 214)
		hits["locate/%d" % st.id] = box
		var selected := inspected_id == st.id
		var tint := RED if st.waiting.size() >= st.capacity else TEAL
		fill(box, MINT if selected or box.has_point(mouse) else WHITE, 18, TEAL if selected else FAINT, 3)
		station_icon(box.position + Vector2(55, 55), st.shape, 24, tint)
		face(Loc.t("%02d 站", "Stop %02d") % (st.id + 1), box.grow_individual(-105, -12, -72, -114), 41)
		glyph("target", box.position + Vector2(356, 55), 42, MUTED)
		var count := Loc.t("%d 人候车", "%d waiting") % st.waiting.size()
		face(count, box.grow_individual(-31, -91, -20, -47), 46, tint)
		var ratio := clampf(float(st.waiting.size()) / maxi(1, st.capacity), 0, 1)
		fill(Rect2(box.position + Vector2(32, 175), Vector2(346, 11)), FAINT, 5)
		fill(Rect2(box.position + Vector2(32, 175), Vector2(346*ratio, 11)), tint, 5)


func _portrait_groups(m: DispatchPuzzles, y: float) -> void:
	var step := 1281.0 / m.waves.size()
	var next := m.next_group()
	for i in m.waves.size():
		var row: Array = m.waves[i]
		var box := Rect2(43 + step*i, y, step-17, 214)
		hits["group/%d" % i] = box
		var selected := i == next
		fill(box, INK if selected else MINT if box.has_point(mouse) else WHITE, 18, TEAL if selected else FAINT, 3)
		mid(time_string(row[0]), box.grow_individual(-10,-5,-10,-142), 37, BRIGHT if selected else TEAL)
		mid("%02d → %02d" % [row[1]+1, row[2]+1], box.grow_individual(-10,-69,-10,-68), 44, WHITE if selected else INK)
		var count := Loc.t("%d 人", "%d riders") % row[3] if i >= m.wave else Loc.t("已到 %d / %d", "%d / %d arrived") % [m.arrived[i], row[3]]
		mid(count, box.grow_individual(-10,-140,-10,-9), 34, LIGHT if selected else MUTED, false)


func _station_marker(sim: Simulation) -> void:
	var station := inspected()
	var pinned := station != null
	if not pinned and sim.mission == null and alert_id >= 0:
		station = sim.network.station_by_id(alert_id)
	if station == null or not pinned and not _alert_hot and station.waiting.size() < 5:
		return
	var canvas: Transform2D = h.get_viewport().get_canvas_transform()
	var where := canvas * station.pos
	var ratio := canvas.get_scale().x
	var tint := (Style.RED_LIGHT if h.is_night else RED) if _alert_hot and station.id == alert_id else (BRIGHT if h.is_night else TEAL)
	var radius := (Shape.STATION_RADIUS + (19 if station.is_hub() else 13)) * ratio
	if pinned:
		h.draw_arc(where, radius + 3.0, 0, TAU, 52, WHITE, 7.0, true)
		h.draw_arc(where, radius + 3.0, 0, TAU, 52, tint, 4.0, true)
	elif station.overload_timer == 0.0:
		h.draw_arc(where, radius, 0, TAU, 52, tint, 3.5, true)
	if not h.reduce_motion and _alert_hot and _alert_age < 0.32 and station.id == alert_id:
		var t := _alert_age / 0.32
		h.draw_arc(where, radius + 36 * t, 0, TAU, 60, Color(tint, 1.0 - t), 5, true)


func _strip(top: float, height: float, color: Color) -> void:
	var margin := _space.origin.x / _space.get_scale().x if _stack else 0.0
	h.draw_rect(Rect2(-margin, top, vp.x + margin * 2, height), color)


## 单复数跟随取整后的读数，避免实际速率为小数时出现 “1 trips”。
static func rate_text(value: float, development: bool) -> String:
	var amount := "%.0f" % value
	if development:
		return Loc.t("%s 金 / 30 秒", "%s gold / 30s") % amount
	return Loc.t("%s 人 / 30 秒", "%s trip / 30s" if amount == "1" else "%s trips / 30s") % amount


func _summary(sim: Simulation) -> void:
	var high := TOP_TALL if _stack else TOP
	_strip(0, high, INK)
	var dim := Style.LIGHT
	var n := sim.network.stations.size()
	var custom := sim.mission != null
	var status: String = h.map_name
	if custom:
		status = sim.mission.title()
	var title_box := Rect2(38, 10, 435 if _stack else 399, 107)
	if not h.tutorial_active:
		tool_button("leave", Rect2(12, 11, 98, 102), "back", "", true, 40)
		title_box = Rect2(124, 10, 291 if _stack else 308, 107)
	if sim.story != null:
		status += "   /   " + str(sim.story.Book.YEARS[sim.story.phase])
	face(status, title_box, 51 if _stack else 44, WHITE)
	var pause_x := vp.x - (816 if _stack else 753)
	if not h.tutorial_active:
		var lamp := Rect2(pause_x - 112, 13, 98, 98)
		tool_button("light", lamp, "moon" if h.is_night else "sun", "", true, 43)
		if lighting == 0:
			h.draw_circle(lamp.position + Vector2(79, 21), 6.0, BRIGHT, true, -1, true)
	if not _stack and not h.tutorial_active:
		h.draw_line(Vector2(462, 32), Vector2(462, 90), Color(LIGHT, 0.29), 2.0)
		var caption := Loc.t("第 %d 周   %s", "W%d   %s") % [sim.week_index, sim.weekday_name()]
		if sim.challenge_limit > 0:
			caption = Loc.t("城市挑战","Challenge")
		if custom:
			caption = Loc.t("全网候车  %d", "Waiting  %d") % sim.network.total_waiting()
		face(caption, Rect2(501, 12, 275, 98), 30, dim, false)
	if h.tutorial_active:
		_lesson_heading(pause_x)
	elif custom:
		_mission_heading(sim)
	else:
		var left := 37.0 if _stack else 793.0
		var y := 133 if _stack else 12
		var span: float = 1260 if _stack else pause_x - left - 119
		var fields := [
			Loc.t("送达  %d", "Trips  %d") % sim.delivered,
			Loc.t("车站  %d", "Stops  %d") % n,
		]
		if sim.challenge_limit > 0:
			fields = [Loc.t("送达 %d/%d", "Trips %d/%d") % [sim.delivered,sim.challenge_target],
				Loc.t("剩余 %s", "Left %s") % time_string(sim.challenge_limit - sim.elapsed)]
		elif sim.level.sandbox:
			fields.append(Loc.t("%d 人 / 分", "%d / min") % sim.level.sandbox_flow)
		elif h.endless_mode:
			fields.append(rate_text(h.throughput, sim.is_development()))
		elif sim.is_development():
			fields.append(Loc.t("票款  %d", "Fares  %d") % sim.coins_earned)
		elif sim.level.urban:
			fields.append(sim.stage_name())
		if _stack:
			fields.push_front(Loc.t("城市挑战","Challenge") if sim.challenge_limit > 0 else Loc.t("第 %d 周", "Week %d") % sim.week_index)
			rule(37, 127, vp.x - 37, DEEP)
		var slot: float = span / fields.size()
		for i in fields.size():
			face(fields[i], Rect2(left + i * slot, y, slot - 22, 98), 39 if _stack else 30, BRIGHT if i == fields.size() - 1 and (h.endless_mode or sim.challenge_limit > 0) else WHITE)
	var clock_box := Rect2(pause_x, 15, 266, 96)
	h._pause_rect = clock_box
	hits["pause"] = clock_box
	fill(clock_box, BRIGHT if h.paused else DEEP.lightened(0.12) if clock_box.has_point(mouse) else DEEP, 15)
	var ink := INK if h.paused else BRIGHT
	glyph("play" if h.paused else "pause", clock_box.position + Vector2(51, 48), 44, ink)
	mid(sim.clock_text(), clock_box.grow_individual(-84, 0, -13, 0), 43 if _stack else 37, INK if h.paused else WHITE)
	h._speed_rects.clear()
	var step := 129 if _stack else 109
	for i in 3:
		var item := Rect2(pause_x + 279 + step * i, 14, step - 4, 98)
		var chosen := is_equal_approx(float(h.speed), i + 1.0)
		hits["speed%d" % (i + 1)] = item
		h._speed_rects.append(item)
		if chosen or item.has_point(mouse):
			fill(item.grow(-4), DEEP, 13)
		mid("%d×" % (i + 1), item, 42 if _stack else 34, BRIGHT if chosen else LIGHT, chosen)
	h._settings_rect = Rect2(vp.x - 119, 12, 100, 100)
	tool_button("settings", h._settings_rect, "tune", "", true, 40)


func _lesson_heading(pause_x: float) -> void:
	var left := 35 if _stack else 493
	var right_edge := vp.x - 33 if _stack else pause_x - 42
	var y := 131 if _stack else 9
	var step: int = h.tutorial_step + 1
	var total: int = maxi(1, h.tutorial_total)
	face("%02d / %02d" % [mini(step, total), total], Rect2(left, y, 189, 96), 39 if _stack else 34, BRIGHT)
	face(h.tutorial_title, Rect2(left+210, y, right_edge-left-467, 96), 41 if _stack else 37, WHITE)
	var skip := Rect2(right_edge - 240, y - 8, 240, 113)
	tool_button("skip", skip, "next", Loc.t("跳过", "Skip"), true, 34)
	h._tutorial_skip_rect = _space * skip
	var progress := clampf(float(step) / total, 0.0, 1.0)
	var bottom := TOP_TALL if _stack else TOP
	h.draw_rect(Rect2(0, bottom-7, vp.x, 7), DEEP)
	h.draw_rect(Rect2(0, bottom-7, vp.x*progress, 7), BRIGHT)


func _mission_heading(sim: Simulation) -> void:
	var m := sim.mission
	var left := 30 if _stack else 798
	var y := 135 if _stack else 12
	var grade := m.rating(sim.elapsed)
	var remain := float(m.spec.time) - sim.elapsed
	var span := vp.x - 64 if _stack else vp.x - 1675
	var height := 95
	face(Loc.t("送达  %d / %d", "Trips  %d / %d") % [m.progress, m.spec.goal], Rect2(left, y, span * 0.33, height), 39 if _stack else 32, WHITE)
	var v := Rect2(left + span * 0.35, y, span * 0.22, height)
	mid(time_string(remain), v, 51 if _stack else 42, Style.RED_LIGHT if remain <= 24 else BRIGHT)
	var x := left + span * 0.62
	var end: int = m.spec.time if grade == 1 else m.awards[grade - 2]
	for i in 3:
		star(Vector2(x + i * 42, y + 49), 20, GOLD if i < grade else Color("#67828C"))
	var caption := Loc.t("限 %d 秒", "%ds") % end
	if m.id in DispatchPuzzles.IDS and Game.puzzle_target > 0:
		var limit: int = m.spec.time if Game.puzzle_target == 1 else m.awards[Game.puzzle_target-2]
		caption = Loc.t("%d星 %d秒", "%d★ %ds") % [Game.puzzle_target, limit]
	trailing(caption, Rect2(x + 109, y, span * 0.38 - 109, height), 34 if _stack else 25, Style.RED_LIGHT if grade < Game.puzzle_target else LIGHT)


func _title(sim: Simulation) -> String:
	if sim.story != null:
		var k := sim.story.phase
		var pause := "Ⅱ  " if h.paused else ""
		return pause + Loc.t("%d 年   ·   送达 %d/%d   ·   剩 %d 小时    任务 ›", "%d   ·   %d/%d riders   ·   %d h left    Goals ›") % [
			sim.story.Book.YEARS[k], sim.delivered - sim.story.initial, sim.story.Book.goal(sim.level.city_id,k), sim.story.remaining(sim)]
	return h.map_name + ("   /   " + sim.stage_name() if sim.level.urban else "")


## 中间栏位避开最多七个线路按钮和右侧候车提醒。提示与图例共用它，不压住南侧路网。
static func _ribbon(size: Vector2, tall: bool) -> Rect2:
	if tall:
		return Rect2(62, 407, 1226, 102)
	var width := minf(1120, size.x - 1280)
	return Rect2((size.x + 273 - width) * 0.5, TOP + 14, width, 92)


func _watch(rect: Rect2) -> void:
	if editor.is_busy():
		return
	fill(rect, INK, 20)
	hits["watch"] = rect.grow_individual(0, 0, -100, 0)
	station_icon(Vector2(rect.position.x + 57, rect.get_center().y), watch.rider.target_shape, 17, GOLD, INK)
	mid(watch.label, rect.grow_individual(-93, 0, -122, 0), 33 if _stack else 26, WHITE)
	var close := Rect2(rect.end.x-100, rect.position.y, 100, rect.size.y)
	hits["unpin"] = close
	center("×", close, 35, WHITE)


## 报价占用车站图上方已有的提示栏。整个拖动过程中位置不变，手指换边时不跳动。
func _quoting() -> bool:
	return editor != null and not h.tutorial_active and editor.state in [LineEditor.State.DRAFT, LineEditor.State.SEGMENT] \
		and not editor.works_hint.is_empty()


func _works_box() -> Rect2:
	if _stack:
		return Rect2(24, TOP_TALL + 140, 1302, 118)
	return Rect2(763, TOP + 14, vp.x - 787, 92)


func _quote() -> void:
	var row := _works_box()
	var data := editor.works_quote
	var blocked := editor.works_blocked or data.is_empty()
	var tint := RED if blocked else INK
	var title := Loc.t("无法建造", "Cannot build")
	var symbol := "alert"
	if not blocked:
		symbol = "switch" if data.detour else "check"
		if data.detour:
			title = Loc.t("自动绕行", "Rerouted")
		elif data.attached:
			title = Loc.t("已接入本站", "Stop connected")
		elif editor.hover_station != null:
			title = Loc.t("可接入本站", "Ready to connect")
		else:
			title = Loc.t("规划走向", "Track preview")
	fill(row, tint, 15)
	var status := Rect2(891, TOP_TALL + 14, 435, 110) if _stack else Rect2(row.position, Vector2(331, row.size.y))
	if _stack:
		fill(status, tint, 15)
	else:
		var a := status.end - Vector2(0, 22)
		h.draw_line(a, Vector2(a.x, status.position.y + 22), Color(WHITE, 0.35), 2.0)
		row = row.grow_individual(-status.size.x, 0, 0, 0)
	var accent := WHITE if blocked else BRIGHT
	glyph(symbol, Vector2(status.position.x + (67 if _stack else 47), status.get_center().y), 49 if _stack else 43, accent)
	mid(title, status.grow_individual(-93 if _stack else -80, 0, -35 if _stack else -20, 0), 42 if _stack else 33, accent)
	if blocked:
		mid(editor.works_hint.trim_prefix(Loc.t("无法建造 · ", "Cannot build · ")), row.grow_individual(-24, 0, -24, 0), 38 if _stack else 31, WHITE)
		return
	var metrics := "%.2f km   /   %.1f s" % [data.length, data.seconds]
	if data.has_base:
		metrics += "  (%+.1f)" % data.difference
	var unit := row.size.x / (5.0 if data.has("coins") else 4.0)
	var left := row.position.x + 2.0 * unit
	mid(metrics, Rect2(row.position, Vector2(unit * 2 - 10, row.size.y)), 36 if _stack else 30, WHITE)
	for i in (3 if data.has("coins") else 2):
		var cell := Rect2(left + unit * i, row.position.y, unit, row.size.y)
		var value := ""
		if i == 2:
			value = "%+d" % int(data.coins)
		else:
			value = str(data.cost[i])
			if data.delta[i] != 0:
				value += "  (%+d)" % data.delta[i]
		glyph(["bridge", "hill", "coin"][i], Vector2(cell.position.x + 36, cell.get_center().y), 46, GOLD if i == 2 else LIGHT)
		face(value, cell.grow_individual(-78, 0, -11, 0), 39 if _stack else 32, WHITE)


func _touch_detail(sim: Simulation) -> void:
	if not _stack or manual or not editor.touch_mode or h.reduce_motion:
		return
	var canvas: Transform2D = h.get_viewport().get_canvas_transform()
	var board := (_space.affine_inverse() * canvas) * Rect2(Vector2.ZERO, sim.level.world_size)
	var top := _works_box().end.y
	var room := board.position.y - top
	if room < 348:
		return
	var station := editor.hover_station
	var point := station.pos if station != null else editor.cursor
	if not Rect2(Vector2.ZERO, sim.level.world_size).has_point(point):
		return
	var box := Rect2(51, top + (room - 308) * 0.5, 1248, 308)
	fill(box, INK, 21)
	var tile := Rect2(box.position + Vector2(12, 12), Vector2(784, 284))
	h.track_detail.show_at(_space * tile, point, canvas.get_scale().x, editor, h.is_night)
	var nearest := station == null
	if nearest:
		station = sim.network.station_at(point, INF)
	var info := Rect2(box.position + Vector2(828, 22), Vector2(396, 267))
	mid(Loc.t("落点放大   3×", "Close-up   3×"), Rect2(info.position, Vector2(info.size.x, 64)), 37, LIGHT, false)
	if station == null:
		return
	var title := Loc.t("%02d 站", "Stop %02d") % (station.id + 1)
	var subtitle := Shape.landmark_name(station.shape)
	if nearest:
		title = Loc.t("最近 %02d 站", "Nearest %02d") % (station.id + 1)
		subtitle = "%.2f km" % (station.pos.distance_to(point) / 100.0)
	station_icon(info.position + Vector2(60, 132), station.shape, 35, BRIGHT, INK)
	mid(title, Rect2(info.position+Vector2(115, 70), Vector2(265, 122)), 60, WHITE)
	mid(subtitle, Rect2(info.position+Vector2(0, 198), Vector2(info.size.x, 65)), 39, BRIGHT, false)


## 时间、工程与费用在同一处比较。库存始终可见，方案只临时占用常规导航栏。
func _strategies(box: Rect2) -> void:
	var entries := editor.comparison
	if entries.is_empty():
		var can_compare := editor.state == LineEditor.State.DRAFT or editor.hover_station != null
		var note := Loc.t("全线用量（本次变化）", "Route totals (change)")
		if editor.works_blocked:
			note = Loc.t("调整走向后重试", "Try a different path")
		var left := box.size.x * 0.44
		face(note, Rect2(box.position + Vector2(17,0), Vector2(left-40, box.size.y)), 36 if _stack else 30, MUTED, false)
		if can_compare:
			var ctrl := box.grow_individual(-left, -4, -2, -4)
			if editor.touch_mode and editor.network.strategy < 0:
				fill(ctrl, TEAL, 15)
				tool_button("compare_0", ctrl, "switch", Loc.t("另一指轻点，比较走向", "Compare with a second finger"), true, 36)
			elif not editor.touch_mode:
				trailing(Loc.t("Tab / 滚轮   比选走向", "Tab / wheel   Compare routes"), ctrl.grow(-12), 32, TEAL, true)
		return
	var wide := false
	if _stack and not manual and editor.touch_mode:
		var canvas: Transform2D = _space.affine_inverse() * h.get_viewport().get_canvas_transform()
		var board := canvas * Rect2(Vector2.ZERO, editor.level.world_size)
		wide = vp.y - FOOT_TALL - board.end.y > 620
	if wide:
		# 长竖屏用地图与库存之间的空间。三种走向各用一整行，避免指尖盖住数据。
		_compare_footer(entries, box)
		box = Rect2(45, vp.y - FOOT_TALL - 508, 1260, 478)
		var head := Rect2(box.position - Vector2(0, 83), Vector2(box.size.x, 76))
		face(Loc.t("比选走向", "Route options"), head, 42, WHITE if h.is_night else INK)
		trailing(Loc.t("另一指轻点切换", "Tap with a second finger"), head, 34, LIGHT if h.is_night else MUTED)
	var width := box.size.x if wide else box.size.x / entries.size()
	for i in entries.size():
		var selected := i == editor.network.strategy
		var rect := Rect2(box.position + Vector2(i * width, 0), Vector2(width - 9, box.size.y))
		if wide:
			rect = Rect2(box.position + Vector2(0, i * 162), Vector2(width, 149))
		var item: Dictionary = entries[i]
		if editor.touch_mode:
			hits["compare_%d" % i] = rect
		fill(rect, INK if selected else WHITE, 15, TEAL if selected else FAINT, 4 if selected else 2)
		var ink := WHITE if selected else INK
		var primary := BRIGHT if selected else TEAL
		var high := rect.size.y if wide else rect.size.y * 0.49
		var title := Rect2(rect.position + Vector2(17, 1), Vector2(291 if wide else width * 0.36, high))
		if selected or wide:
			if selected:
				glyph("check", Vector2(title.position.x + (34 if wide else 14), title.get_center().y), 50 if wide else 29, primary)
			title = title.grow_individual(-76 if wide else -36, 0, 0, 0)
		face(LineEditor.Planner.title(i), title, 42 if wide else 34 if _stack else 28, primary)
		var metrics := Rect2(rect.position + Vector2(width*0.41, 1), Vector2(width*0.59-28, high))
		if wide:
			metrics = Rect2(rect.position + Vector2(310, 0), Vector2(387, high))
		trailing("%.2f km · %.1f s" % [item.length, item.seconds], metrics, 39 if wide else 32 if _stack else 25, ink)
		var pad := 763 if wide else 17
		var count := 3 if item.has("coins") else 2
		var unit := (width - pad - 24) / count
		for j in count:
			var cell := Rect2(rect.position.x + pad + j * unit, rect.position.y + (0 if wide else high-1), unit - 3, high)
			glyph(["bridge", "hill", "coin"][j], Vector2(cell.position.x + 19, cell.get_center().y), 49 if wide else 38 if _stack else 32, LIGHT if selected else MUTED)
			var cost := "%+d" % int(item.coins) if j == 2 else str(item.cost[j])
			face(cost, cell.grow_individual(-53 if wide else -48, 0, 0, 0), 42 if wide else 35 if _stack else 27, ink)


func _compare_footer(entries: Array[Dictionary], box: Rect2) -> void:
	var selected := editor.network.strategy
	if selected < 0 or selected >= entries.size():
		return
	var base := entries[LineEditor.Planner.SHORTEST]
	var row := entries[selected]
	var title := Loc.t("全线用量（本次变化）", "Route totals (change)")
	var values := Loc.t("已选最短距离", "Shortest route selected")
	if selected != LineEditor.Planner.SHORTEST:
		title = Loc.t("比最短路线", "Vs shortest route")
		values = "%+.2f km     %+.1f s" % [row.length - base.length, row.seconds - base.seconds]
		if row.has("coins"):
			values += Loc.t("     余额 %+d", "     Cash %+d") % (row.coins - base.coins)
	face(title, Rect2(box.position + Vector2(19, 0), Vector2(512, box.size.y)), 37, MUTED)
	trailing(values, box.grow_individual(-555, 0, -26, 0), 41, TEAL, true)


func display_lines(sim: Simulation) -> int:
	return maxi(PAGE, sim.network.lines.size()) if sim.level.unlimited else sim.level.start_lines


func _route_chips(sim: Simulation) -> void:
	var net := sim.network
	var total := display_lines(sim)
	var used := net.lines.size()
	var pages := maxi(1, ceili(float(total) / PAGE))
	line_page = mini(line_page, pages - 1)
	if pages > 1 and used > _last_page and used > (line_page + 1) * PAGE:
		line_page = (used - 1) / PAGE
	_last_page = used
	h._line_chips.clear()
	var y := TOP_TALL + 14.0 if _stack else TOP + 14.0
	var stride := 92.0 if _stack else 74.0
	var slots := clampi(total - line_page * PAGE, 0, PAGE)
	var base := 219.0 if _stack else 206.0
	var box := Rect2(24, y, base + slots * stride - 10, stride + 18)
	fill(box, Color(WHITE, 0.98), 15, FAINT, 1.6)
	var title := Loc.t("线路 %d/%d", "Lines %d/%d") % [used, total]
	if sim.level.unlimited:
		title = Loc.t("线路 %d/∞", "Lines %d/∞") % used
	if pages > 1:
		title = Loc.t("换页 %d/%d", "Page %d/%d") % [line_page + 1, pages]
	var counter := Rect2(35, y + 6, base - 40, stride + 6)
	if pages > 1:
		hits["line_page"] = counter
		fill(counter, MINT, 12)
	mid(title, counter.grow(-7), 31 if _stack else 26, TEAL if pages > 1 else INK)
	for i in slots:
		var index := i + PAGE * line_page
		var target := Rect2(base + i * stride, y + 9, stride, stride)
		var pos := target.get_center()
		if index < used:
			var line: MetroLine = net.lines[index]
			var radius := stride * 0.403
			if target.has_point(mouse) or focus_id == line.id:
				h.draw_arc(pos, radius + 5, 0, TAU, 48, INK, 3.5, true)
			h.draw_circle(pos, radius, line.color, true, -1, true)
			mid(str(line.id + 1), target.grow(-8), 36 if _stack else 29, on_route(line.color))
			h._line_chips.append({"id": line.id, "rect": target})
		else:
			h.draw_arc(pos, stride * 0.24, 0.0, TAU, 36, FAINT.darkened(0.12), 3.0, true)


func _inventory(sim: Simulation, box: Rect2) -> void:
	var net := sim.network
	h._stock_rects.clear()
	var items := ["train", "carriage", "interchange", "express"]
	if not sim.level.rivers.is_empty() or sim.level.start_bridges > 0:
		items.append("bridge")
	if not sim.level.mountain_zones.is_empty():
		items.append("tunnel")
	var unit := box.size.x / (4 + (items.size() - 4) * 1.4)
	var left := box.position.x
	for i in items.size():
		var kind: String = items[i]
		var value := int(h.stock_counts.get(kind, 0))
		var width := unit if i < 4 else 1.4 * unit
		var rect := Rect2(left, box.position.y, width, box.size.y)
		var active := value > 0 or i >= 4 or sim.level.unlimited
		if rect.has_point(mouse):
			fill(rect.grow(-4), MINT, 12)
		var amount := str(value)
		var held := 0
		if kind == "bridge":
			amount = "%d/%d" % [bridges, sim.level.start_bridges]
			held = net.reserve.x
		elif kind == "tunnel":
			amount = "%d/%d" % [tunnels, sim.level.start_tunnels]
			held = net.reserve.y
		if sim.level.unlimited:
			amount = "∞"
		var mark := rect.position + Vector2(unit * 0.33, rect.size.y * 0.5)
		var k := 1.48 if _stack else 1.08
		h.draw_set_transform_matrix(_space * Transform2D(0.0, Vector2.ONE * k, 0.0, mark))
		h._draw_stock_icon(kind, Vector2.ZERO, active)
		h.draw_set_transform_matrix(_space)
		var value_box := rect.grow_individual(-unit * 0.6, 0, -4, 0)
		if held > 0:
			mid(Loc.t("留%d", "Hold %d") % held, value_box.grow_individual(0, -box.size.y * 0.59, 0, 0), 24 if _stack else 20, TEAL)
			value_box.size.y *= 0.75
		mid(amount, value_box, 39 if _stack else 28, INK if active else MUTED, active)
		left += width
		if i < 4:
			h._stock_rects[kind] = rect
		else:
			hits[kind + "s"] = rect


func _toolbar(sim: Simulation, quote: bool) -> void:
	var y := vp.y - (FOOT_TALL if _stack else FOOT)
	_strip(y, vp.y - y, WHITE)
	rule(0, y, vp.x)
	h._shop_button_rect = Rect2()
	var w := 1298 if _stack else 806
	_inventory(sim, Rect2(25, y + 9, w, 111 if _stack else 118))
	if h.tutorial_active:
		var text := Rect2(34, y+139, vp.x-68, 144) if _stack else Rect2(927, y+5, vp.x-989, 124)
		if _stack:
			rule(28, y+128, vp.x-28)
		else:
			h.draw_line(Vector2(865, y+22), Vector2(865, y+114), FAINT, 2.0)
		var row_height := text.size.y * 0.54
		face(h.tutorial_body, text.grow_individual(0, 0, 0, -text.size.y+row_height), 46 if _stack else 35)
		face(h.tutorial_hint, text.grow_individual(0, -row_height, 0, 0), 40 if _stack else 29, TEAL, false)
		return
	if quote:
		var band := Rect2(24, y + 139, vp.x - 39, 143) if _stack else Rect2(873, y + 11, vp.x - 889, 114)
		if _stack:
			rule(28, y + 128, vp.x - 28)
		else:
			h.draw_line(Vector2(845, y + 22), Vector2(845, vp.y - 22), FAINT, 2)
		_strategies(band)
		return
	var actions := [
		["reports", "chart", Loc.t("运营", "Reports")],
		["heatmap", "flow", Loc.t("客流", "Flow")],
		["atlas", "map", Loc.t("线路图", "Map")],
		["blueprint", "route", Loc.t("蓝图", "Plans")],
	]
	if sim.level.sandbox:
		actions.append(["build", "edit", Loc.t("完成", "Done") if placing else Loc.t("加站", "Stops")])
	if sim.is_development():
		actions.append(["shop", "coin", Loc.t("商店 %d", "Shop %d") % sim.coins])
		actions.append(["room", "tune", Loc.t("调度室", "Dispatch")])
	var start := 24.0 if _stack else 876.0
	if _stack:
		rule(28, y + 128, vp.x - 28)
	else:
		h.draw_line(Vector2(845, y + 27), Vector2(845, vp.y - 27), FAINT, 2.0)
	var step := (vp.x - start - 26) / actions.size()
	for i in actions.size():
		var key: String = actions[i][0]
		var rect := Rect2(start + i * step, y + (140 if _stack else 14), step - 5, 142 if _stack else 108)
		var dark: bool = key == "room" or (key == "build" and placing) or (key == "heatmap" and h.heatmap)
		hits[key] = rect
		if key == "shop":
			h._shop_button_rect = rect
		var over := rect.has_point(mouse)
		if over or dark:
			fill(rect.grow(-2), (DEEP if over else INK) if dark else MINT, 16)
		var ink := WHITE if dark else INK
		var tint := BRIGHT if dark else TEAL if over else INK
		if _stack:
			glyph(actions[i][1], rect.get_center() - Vector2(0, 28), 47, tint)
			mid(actions[i][2], rect.grow_individual(-3, -77, -3, -6), 34, ink)
		else:
			var tw := minf(step - 86, h.strong_font.get_string_size(actions[i][2], HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x)
			var shift := (step - tw - 58) * 0.5
			glyph(actions[i][1], Vector2(rect.position.x + shift + 20, rect.get_center().y), 43, tint)
			face(actions[i][2], rect.grow_individual(-shift - 56, 0, -10, 0), 32, ink)


func _station_bar(sim: Simulation, station: Station) -> void:
	h._stock_rects.clear()
	h._shop_button_rect = Rect2()
	var y := vp.y - (FOOT_TALL if _stack else FOOT)
	_strip(y, vp.y - y, INK)
	var links := PackedStringArray()
	for id in station.line_ids:
		links.append(str(int(id) + 1))
	var locate := Rect2(26, y + 15, 430, 104)
	hits["locate"] = locate
	fill(locate, DEEP.lightened(0.1) if locate.has_point(mouse) else DEEP, 14)
	station_icon(Vector2(79, y + 67), station.shape, 24, BRIGHT, INK)
	face(Loc.t("%02d 站", "Stop %02d") % (station.id + 1), Rect2(130, y + 11, 158, 111), 39, WHITE)
	glyph("target", Vector2(317, y + 67), 37, BRIGHT)
	mid(Loc.t("定位", "Find"), Rect2(346, y + 12, 94, 110), 32, BRIGHT)
	var count := Loc.t("候车 %d 人", "Waiting  %d") % station.waiting.size()
	var subtitle := Loc.t("尚未接通", "Unlinked") if links.is_empty() else Loc.t("线路 %s", "Lines %s") % " / ".join(links)
	face(count, Rect2(497, y + 10, 292, 112), 39, Style.RED_LIGHT if station.waiting.size() >= station.capacity else WHITE)
	face(subtitle, Rect2(828, y + 9, 358 if _stack else 442, 115), 31, LIGHT, false)
	tool_button("close_station", Rect2(vp.x - 136, y + 8, 121, 120), "close", "", true, 43)
	var row := y + (149 if _stack else 16)
	var has_line := not links.is_empty()
	var width := 569 if _stack and has_line else 1256 if _stack else 426
	var edge := vp.x - (44 if _stack else 186)
	if has_line:
		var left := 47.0 if _stack else edge - width - 468.0
		tool_button("station_line", Rect2(left, row, 536 if _stack else 432, 108), "focus",
			Loc.t("聚焦 %d 号线", "Focus line %d") % (int(station.line_ids[0]) + 1), true, 34)
	var choose := sim.is_development() and has_line
	action_button("room" if choose else "reports", Rect2(edge - width, row, width, 110),
		Loc.t("查看调度方案", "Open dispatch") if choose else Loc.t("查看运营报告", "Station report"), true, 34)


func _overlays(sim: Simulation) -> void:
	var row := TOP_TALL + 16.0 if _stack else TOP + 15.0
	var right_box := Rect2(vp.x - 462, row, 435, 106 if _stack else 89)
	var selected := inspected() != null
	var mission := sim.mission != null
	var has_watch := watch.rider != null
	var tools: bool = (mission or (_stack or h.touch_active) and h.paused) and not selected
	if focus_id >= 0:
		var route_box := right_box
		if manual:
			route_box.size.x -= 225
			button("zoom_reset", right_box.grow_individual(-224, 0, 0, 0), Loc.t("自动视野", "Auto view"), true, 27)
		button("unfocus", route_box, Loc.t("%d 号线  ×", "Line %d  ×") % (focus_id + 1), true, 29, INK)
	elif manual:
		button("zoom_reset", right_box, Loc.t("自动视野", "Auto view"), true, 29)
	elif not selected and not mission and alert_id >= 0 and not editor.is_busy():
		var peak := sim.network.station_by_id(alert_id)
		if peak != null:
			var target := "inspect/%d" % alert_id
			hits[target] = right_box
			var pos := right_box.get_center()
			fill(right_box, MINT if right_box.has_point(mouse) else WHITE, 14, FAINT)
			h.draw_circle(Vector2(right_box.position.x + 34, pos.y), 10, RED if _alert_hot else TEAL, true, -1, true)
			mid(Loc.t("#%02d    %d 人候车", "#%02d    %d waiting") % [alert_id + 1, peak.waiting.size()],
				right_box.grow_individual(-49, 0, -52, 0), 36 if _stack else 30)
			glyph("next", Vector2(right_box.end.x - 31, pos.y), 34)
	var ribbon := _ribbon(vp, _stack)
	var regular := not mission and sim.story == null
	if mission:
		_mission(sim)
	elif sim.story != null:
		button("campaign", ribbon, _title(sim), true, 30, INK)
	if placing and sim.level.sandbox:
		_palette()
	elif not selected and not editor.is_busy():
		if tools:
			_edit_tools(mission and h.paused)
		if has_watch:
			var low := Rect2(vp.x * 0.5 - 542, _extra_y() - (107 if tools else 0), 1084, 92)
			_watch(ribbon if regular else low)
			return
	if not regular or editor.is_busy() or h.toast_left > 0:
		return
	var msg := sim.city.events.headline(sim.elapsed)
	if h.heatmap:
		_heat_key(ribbon)
	elif msg.is_empty() and show_tips and not selected and not tips.message().is_empty():
		_tip(tips.message(), ribbon)
	elif not msg.is_empty() or h.paused and not h.tutorial_active:
		if msg.is_empty():
			msg = Loc.t("暂停布线中", "Planning paused")
		var span := minf(ribbon.size.x, 923 if _stack else 698)
		var badge := Rect2(ribbon.get_center() - Vector2(span * 0.5, 40), Vector2(span, 80))
		fill(badge, Color(INK, 0.92), 16)
		mid(msg, badge.grow(-8), 35 if _stack else 28, WHITE)


func _mission(sim: Simulation) -> void:
	var m := sim.mission
	var warning := m.condition in ["cost", "loop", "center", "hubs", "twins"]
	var rect := Rect2(34, 398, 1282, 119) if _stack else Rect2(794, TOP + 13, vp.x - 1290, 96)
	if not manual and focus_id < 0 and not _stack:
		rect.size.x += 452
	if m.id in DispatchPuzzles.IDS:
		var q := Rect2(rect.position, Vector2(211, rect.size.y))
		button("timetable", q, Loc.t("任务 Q", "Goals Q"), true, 30, INK)
		rect = rect.grow_individual(-230, 0, 0, 0)
	fill(rect, WHITE, 14, FAINT)
	var inset := rect.grow_individual(-25, 0, -25, 0)
	var status := m.status()
	var extra := m.summary(sim.elapsed) if m.quota > 0 else m.brief()
	var upper := Rect2(inset.position, Vector2(inset.size.x, inset.size.y * 0.5))
	face(status, upper, 33 if _stack else 26, RED if warning else TEAL)
	upper.position.y += upper.size.y
	face(extra, upper, 31 if _stack else 25, MUTED, false)
	if h.paused and inspected_id < 0 and not editor.is_busy():
		var y := _extra_y()
		var play := Rect2(vp.x * 0.5 + 166, y, 402, 96)
		button("dispatch", play, Loc.t("开始调度", "Start service") if sim.elapsed == 0 else Loc.t("继续调度", "Resume service"), true, 32)


func _extra_y() -> float:
	return vp.y - (FOOT_TALL + 116 if _stack else FOOT + 112)


func _edit_tools(mission: bool) -> void:
	var x := vp.x * 0.5 - (540 if mission else 365)
	var y := _extra_y()
	button("undo", Rect2(x, y, 178, 92), Loc.t("撤销", "Undo"), false, 34 if _stack else 28)
	button("redo", Rect2(x + 190, y, 178, 92), Loc.t("重做", "Redo"), false, 34 if _stack else 28)
	button("bends", Rect2(x + 380, y, 304, 92), Loc.t("只移直段", "Shift segment"), bend_mode, 33 if _stack else 27, INK)


func _palette() -> void:
	var x := vp.x * 0.5 - 555
	var y := _extra_y()
	fill(Rect2(x, y, 1110, 92), WHITE, 18, FAINT)
	for i in Shape.Kind.size():
		var rect := Rect2(x + 6 + i * 91.5, y + 4, 87.5, 84)
		hits["build_%d" % i] = rect
		var selected := i == build_shape
		if selected or rect.has_point(mouse):
			fill(rect, TEAL if selected else MINT, 16)
		station_icon(rect.get_center(), i, 18, WHITE if selected else INK, TEAL if selected else WHITE)
	var pt: Vector2 = (h.get_viewport().get_canvas_transform().affine_inverse() * (_space * mouse)).round()
	if not Workshop.AREA.has_point(pt):
		return
	var allowed: bool = h.simulation.network.station_site_clear(pt) and h.simulation.network.station_at(pt, Workshop.MIN_GAP - 0.001) == null
	station_icon(mouse, build_shape, 17, TEAL if allowed else RED)


func _heat_key(box: Rect2) -> void:
	fill(box, Color(WHITE, 0.97), 16, FAINT)
	var titles := [Loc.t("通畅", "Light"), Loc.t("繁忙", "Busy"), Loc.t("拥挤", "Packed")]
	var tints := [Color("#008579"), Color("#E39B21"), Color("#D32E38")]
	var slot := box.size.x * 0.132
	for i in 3:
		var x := box.position.x + slot * i
		h.draw_circle(Vector2(x + 34, box.get_center().y), 10.0 + 2.0 * i, tints[i], true, -1, true)
		face(titles[i], Rect2(x + 57, box.position.y, slot - 60, box.size.y), 32 if _stack else 26)
	var key := Loc.t("环看候车   线宽看 30 秒客流   虚圈缺运力", "Queue rings  ·  30s flow width  ·  Dashes need trains")
	mid(key, box.grow_individual(-slot * 3, 0, -18, 0), 30 if _stack else 25, MUTED, false)


func _tip(text: String, box: Rect2) -> void:
	fill(box, Color(WHITE, 0.95), 17.0, FAINT)
	mid(text, box.grow_individual(-22, 0, -100, 0), 34 if _stack else 27)
	var close := Rect2(box.end.x - 90, box.position.y, 90, box.size.y)
	hits["dismiss"] = close
	mid("×", close, 39, MUTED)


func _wave_markers(sim: Simulation) -> void:
	var m := sim.mission
	var pick := m.next_group()
	if pick < 0 and not h.paused:
		return
	var batch: Array = m.waves[pick] if pick >= 0 else []
	var factor := toolbar_space(vp).get_scale().x
	_layout_station_tags(sim.network, h.get_viewport().get_canvas_transform(), factor)
	for st in sim.network.stations:
		var color := INK
		if pick >= 0:
			if st.id == batch[1]:
				color = Color("#AF4D22")
			elif st.id == batch[2] or (pick >= m.wave and pick + 1 < m.waves.size() \
					and m.waves[pick + 1][0] == batch[0] and st.id == m.waves[pick + 1][2]):
				color = TEAL
		if (not h.paused and color == INK) or not _station_tags.has(st.id):
			continue
		var rect: Rect2 = _station_tags[st.id]
		fill(rect, color, 11 * factor, WHITE, 2.5 * factor)
		center("%02d" % (st.id + 1), rect, roundi(25 * factor), WHITE)


## 批次切换或暂停时保持站号位置。镜头、路网变化后重新寻找不遮挡轨道的空位。
func _layout_station_tags(net: MetroNetwork, canvas: Transform2D, factor: float) -> void:
	if _tag_version == net.version and _tag_view == vp and _tag_canvas.is_equal_approx(canvas):
		return
	_tag_view = vp
	_tag_canvas = canvas
	_tag_version = net.version
	_station_tags.clear()
	var cells := _track_cells(net, canvas)
	var size := Vector2(58, 39) * factor
	var gap := maxf(28 * factor, 45 * canvas.get_scale().x)
	var dx := gap + size.x * 0.5
	var dy := gap + size.y * 0.5
	var offsets := [Vector2(0, dy), Vector2(-dx, 0), Vector2(dx, 0), Vector2(0, -dy),
		Vector2(-dx, dy), Vector2(dx, dy), Vector2(-dx, -dy), Vector2(dx, -dy),
		Vector2(0, dy * 1.48), Vector2(0, -dy * 1.48), Vector2(-dx * 1.4, 0), Vector2(dx * 1.4, 0)]
	var area := map_area(vp)
	var taken: Array[Rect2] = []
	for entry in _labels.values():
		taken.append(entry[0])
	for st in net.stations:
		var pos := canvas * st.pos
		if not Rect2(Vector2.ZERO, vp).has_point(pos):
			continue
		var fallback := Rect2(pos + Vector2(0, dy if pos.y + dy < area.end.y else -dy) - size * 0.5, size)
		var best := INF
		for offset: Vector2 in offsets:
			var rect := Rect2(pos + offset - size * 0.5, size)
			if not area.encloses(rect):
				continue
			var cost := 1.0 if _covers_track(rect.grow(8), cells) else 0.0
			for used in taken:
				if rect.intersects(used):
					cost += 2
			for other in net.stations:
				if other != st and rect.grow(gap).has_point(canvas * other.pos):
					cost += 3
			if cost < best:
				fallback = rect
				best = cost
			if best == 0:
				break
		if best != INF:
			_station_tags[st.id] = fallback
			taken.append(fallback.grow(6))


func _hover() -> void:
	if editor.is_busy() and not h.tutorial_active:
		return
	if editor.touch_mode and (editor.hover_station == null or editor.hover_station != inspected()):
		return
	var name: String = h.hover_landmark
	var position: Vector2 = h.hover_screen + Vector2(36, -90)
	var stock: String = h.stock_icon_at(mouse)
	if hits.get("bridges", Rect2()).has_point(mouse):
		stock = "bridge"
	if hits.get("tunnels", Rect2()).has_point(mouse):
		stock = "tunnel"
	if hits.get("light", Rect2()).has_point(mouse):
		name = [Loc.t("跟随时钟 · 点按切换日景", "Auto · Switch to day"),
			Loc.t("日景 · 点按切换夜景", "Day · Switch to night"),
			Loc.t("夜景 · 点按跟随时钟", "Night · Follow clock")][lighting]
		position = Vector2(mouse.x - 98, TOP + 14)
	elif hits.get("leave", Rect2()).has_point(mouse):
		name = Loc.t("离开本局", "Leave run")
		position = Vector2(mouse.x, TOP + 14)
	elif stock != "":
		var names := {"train": Loc.t("列车拖到线路", "Train to route"),
			"express": Loc.t("快车拖到线路", "Express to route"),
			"interchange": Loc.t("换乘中心拖到车站", "Hub to stop"),
			"carriage": Loc.t("车厢拖到列车", "Carriage to train"),
			"bridge": Loc.t("已用桥梁 / 总数 · 点开蓝图预留", "Bridges used / total · Tap to reserve"),
			"tunnel": Loc.t("已用隧道 / 总数 · 点开蓝图预留", "Tunnels used / total · Tap to reserve")}
		name = names[stock]
		position = Vector2(mouse.x - 100, vp.y - 214)
	if name.is_empty():
		return
	var scale := toolbar_space(vp).get_scale().x
	var px := roundi(36 * scale) if _stack else 26
	var height := 75.0 * scale if _stack else 65.0
	var width := clampf(font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 59, 149, vp.x * 0.82)
	if _stack:
		if not stock.is_empty():
			position = Vector2(mouse.x - width * 0.5, vp.y - (FOOT_TALL + 102) * scale)
		elif hits.get("light", Rect2()).has_point(mouse) or hits.get("leave", Rect2()).has_point(mouse):
			position = Vector2(mouse.x - width * 0.5, TOP_TALL * scale + 16)
		else:
			position = h.hover_screen + Vector2(74, -height - 68)
	position.x = clampf(position.x, 14, vp.x - width - 14)
	position.y = clampf(position.y, 14, vp.y - height - 16)
	var rect := Rect2(position, Vector2(width, height))
	fill(rect, Color("#943933") if h.hover_error and stock.is_empty() else INK, 15 * scale)
	mid(name, rect.grow_individual(-19, 0, -19, 0), px, WHITE, false)


## 让出周报、施工和警告提示所在的栏位，等玩家回到地图再展示星级。
func queue_honor(title: String, rank: int) -> void:
	_honors.append({"title":title, "rank":clampi(rank,1,3)})


func _can_stamp() -> bool:
	return h.toast_left <= 0.0 and not h.tutorial_active and not h.ending_focus \
			and h.active_panel() == self and not editor.is_busy() and watch.rider == null


func _advance_honors(delta: float) -> void:
	if _honors.is_empty() or not _can_stamp():
		return
	if _honor_age == 0.0:
		Audio.play("stamp")
	_honor_age += delta
	if _honor_age >= AWARD_TIME:
		_honors.pop_front()
		_honor_age = 0.0


func draw_honor(size: Vector2) -> void:
	if _honors.is_empty() or not _can_stamp():
		return
	var card := _honors[0]
	var box := toolbar_space(size) * _ribbon(size, narrow())
	var unit := box.size.y
	fill(box,INK,18.0,WHITE,2.5)
	var t := 1.0 if h.reduce_motion else clampf(_honor_age/STAMP_TIME,0,1)
	var pop := 1.0 + sin(t*PI)*0.38
	for i in 3:
		var radius := unit*0.24*(pop if i+1==card.rank else 1.0)
		var p := box.position + Vector2(0.58+0.62*i,0.5)*unit
		star(p,radius,GOLD if i<card.rank else Color("#577078"))
	var label := Loc.t("达成  ·  ","Earned  ·  ") + str(card.title)
	var rect := box.grow_individual(-unit*2.4,0,-unit*0.32,0)
	mid(label,rect,roundi(unit*0.39),WHITE)


func toast(size: Vector2) -> void:
	h.receipt_rect = Rect2()
	if _quoting() and editor.is_busy():
		return
	vp = size
	font = h.font
	if h.receipt_week > 0:
		if h.settings_menu or h.shop_open or h.reports.active or h.mode_menu or editor.is_busy():
			return
		var ribbon := toolbar_space(size) * _ribbon(size, narrow())
		var icon := ribbon.size.y*0.47
		h.receipt_rect = ribbon
		fill(ribbon,INK,16,WHITE)
		glyph("ledger",ribbon.position+Vector2(icon,ribbon.size.y/2),icon,BRIGHT)
		glyph("go",ribbon.end-Vector2(icon,ribbon.size.y/2),icon,BRIGHT)
		mid(h.toast_text,ribbon.grow_individual(-2*icon,0,-2*icon,0),53 if narrow() else 29,WHITE)
		return
	if h.simulation != null and not (h.mode_menu or h.settings_menu or h.tutorial_active or h.reports.active or h.shop_open) \
			and h.simulation.mission == null and h.simulation.story == null and (watch.rider == null or inspected_id >= 0):
		var box := toolbar_space(size) * _ribbon(size, narrow())
		fill(box, INK, 16.0, Color(WHITE, 0.75))
		mid(h.toast_text, box.grow_individual(-32, 0, -32, 0), 61 if narrow() else 28, WHITE)
		return
	var rect := Rect2(vp.x * 0.5 - 543, vp.y - 252, 1086, 88)
	if narrow():
		rect = Rect2(vp.x * 0.08, vp.y - 670, vp.x * 0.84, 140)
	elif h.touch_active or h.mode_menu or h.simulation != null and h.simulation.mission != null:
		rect.position.y -= 111
	if watch.rider != null and inspected_id < 0 and not editor.is_busy():
		rect.position.y -= 215 if narrow() else 115
	fill(rect, INK, 19.0, Color(WHITE, 0.75))
	center(h.toast_text, rect.grow_individual(-35, 0, -35, 0), 49 if narrow() else 26, WHITE)

## 只在布局或相机变化时重建屏幕网格，线号优先放在轨道之间的空白处。
const INK_CELL := 16.0


static func _track_cells(net: MetroNetwork, canvas: Transform2D) -> Dictionary:
	var cells := {}
	for line in net.lines:
		var points := line.geometry.track().points
		for i in range(1, points.size()):
			var a := canvas * points[i - 1] / INK_CELL
			var b := canvas * points[i] / INK_CELL
			var steps := maxi(1, ceili(a.distance_to(b)))
			for j in steps:
				cells[Vector2i(a.lerp(b, float(j) / steps).floor())] = true
	return cells


static func _covers_track(box: Rect2, cells: Dictionary) -> bool:
	var start := Vector2i((box.position / INK_CELL).floor())
	var end := Vector2i((box.end / INK_CELL).ceil())
	for x in range(start.x, end.x):
		for y in range(start.y, end.y):
			if cells.has(Vector2i(x, y)):
				return true
	return false


## 在最长可用区间侧面引出线号，避开站点、端点手柄和已用标记。
## 所有偏移均为屏幕像素，不改世界几何或列车命中范围。
func _line_labels(sim: Simulation) -> void:
	var canvas: Transform2D = h.get_viewport().get_canvas_transform()
	var net := sim.network
	var zoom := canvas.get_scale().x
	if _label_version != net.version or absf(zoom - _label_zoom) > 0.005 or _label_size != vp or not _label_origin.is_equal_approx(canvas.origin):
		_label_origin = canvas.origin
		_label_version = net.version
		_label_zoom = zoom
		_label_size = vp
		_labels.clear()
		var occupied: Array[Rect2] = [h._tl_rect, h._tr_rect, h._bl_rect, h._br_rect]
		if narrow():
			occupied.append(toolbar_space(vp) * Rect2(50, 214, 1250, 252))
		else:
			occupied.append(Rect2(vp.x * 0.5 - 472, 21, 944, 184) if sim.mission != null else Rect2(vp.x * 0.5 - 335, 27, 670, 160))
		var cells := _track_cells(net, canvas)
		for st in net.stations:
			var c: Vector2 = canvas * st.pos
			occupied.append(Rect2(c - Vector2.ONE * (34 * zoom), Vector2(78, 68) * zoom))
		for line in net.lines:
			var geo := line.geometry
			if not geo.is_drawable():
				continue
			var best := -INF
			for i in range(1, geo.points.size()):
				var a: Vector2 = canvas * geo.points[i - 1]
				var b: Vector2 = canvas * geo.points[i]
				var span := a.distance_to(b)
				if span < 55 or span < best:
					continue
				var offset := (geo.cumulative[i - 1] + geo.cumulative[i]) * 0.5
				var mid: Vector2 = canvas * geo.track().sample(offset).origin
				var unit := a.direction_to(b).orthogonal()
				for side in [-49, 49, -75, 75]:
					var c: Vector2 = mid + unit * side
					var box := Rect2(c - Vector2(29, 24), Vector2(58, 48))
					var blocked := not Rect2(8, 8, vp.x - 16, vp.y - 16).encloses(box)
					for region in occupied:
						if region.intersects(box):
							blocked = true
							break
					if not blocked and not _covers_track(box.grow(6), cells):
						best = span
						_labels[line.id] = [box, mid]
						break
			if _labels.has(line.id):
				occupied.append(_labels[line.id][0])
	for line in net.lines:
		if not _labels.has(line.id) or (highlight_id >= 0 and highlight_id != line.id):
			continue
		var box: Rect2 = _labels[line.id][0]
		var mid: Vector2 = _labels[line.id][1]
		h.draw_line(mid, box.get_center(), line.color, 3.5, true)
		fill(box, WHITE, 12.0, line.color, 4.0)
		center(str(line.id + 1), box.grow(-4), 22)
