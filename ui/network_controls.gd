extends "res://ui/transit_panel.gd"
## 地图边缘常驻操作。锚定视口四角，图标与交互区域不随世界相机缩放。
var editor: LineEditor
var watch := preload("res://ui/rider_watch.gd").new()
var tips := preload("res://tutorial/play_tips.gd").new()
var show_tips := true
var line_page := 0
var focus_id := -1
var highlight_id := -1
var manual := false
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
const PAGE := 7
const Workshop = preload("res://data/workshop.gd")


func advance(delta: float) -> void:
	var sim: Simulation = h.simulation
	if sim == null or h.mode_menu:
		return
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


func draw(size: Vector2) -> void:
	begin(size)
	var sim: Simulation = h.simulation
	if sim == null:
		return
	if (h.level.accessible_colors or _repeated_colors or sim.network.lines.size() >= 5 or focus_id >= 0) and not h.ending_focus:
		_line_labels(sim)
	if watch.rider != null and not h.game_over:
		var point := watch.point(h.heatmap)
		if point.is_finite():
			var screen: Vector2 = h.get_viewport().get_canvas_transform() * point
			h.draw_arc(screen, 25, 0, TAU, 36, INK, 8, true)
			h.draw_arc(screen, 25, 0, TAU, 36, GOLD, 5, true)
	_stack = narrow()
	if sim.mission != null and sim.mission.quota > 0 and not h.ending_focus and not h.game_over:
		_wave_markers(sim)
	if _stack:
		_portrait(sim)
		return
	_inventory(sim)
	_summary(sim)
	_toolbar(sim)
	if h.tutorial_active or h.game_over or h.ending_focus or h.week_modal or h.shop_open or h.settings_menu or h.reports.active:
		return
	button("atlas", Rect2(vp.x - 631, 25, 194, 82), Loc.t("线路图", "Map G"), false, 26)
	button("blueprint", Rect2(vp.x - 631, 123, 194, 82), Loc.t("蓝图 P", "Plans P"), false, 26)
	if focus_id >= 0:
		button("unfocus", Rect2(vp.x - 226, 222, 194, 82), Loc.t("%d 线  ×", "Line %d  ×") % (focus_id + 1), true, 25, INK)
	if manual and focus_id == -1:
		button("zoom_reset", Rect2(vp.x - 226, 222, 194, 82), Loc.t("自动视野", "Auto view"), true, 24)
	if sim.mission != null:
		_mission(sim)
	else:
		var title: String = _title(sim)
		if sim.story != null:
			button("campaign", Rect2(vp.x*0.5-359, 28, 718, 84), title, true, 28, INK)
		else:
			if h.paused:
				title += Loc.t("   ·   暂停布线中", "   ·   Paused")
			# 夜间河面与地图边框仍是浅色，按实际字宽铺底，平移后也能读清地名。
			var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, h._scaled_size(31)).x
			var dark: bool = h.paused or h.is_night
			var badge := Rect2(Vector2.ZERO, Vector2(clampf(width + 66, 176, 584), 78))
			badge.position = Vector2((vp.x - badge.size.x) * 0.5, 30)
			fill(badge, Color(INK if dark else WHITE, 0.94), 35)
			center(title, badge.grow_individual(-29, 0, -29, 0), 31, WHITE if dark else INK)
		var bulletin := sim.city.events.headline(sim.elapsed)
		if not bulletin.is_empty():
			var banner := Rect2(vp.x * 0.5 - 336, 122, 672, 65)
			fill(banner, INK, 28)
			h.draw_circle(banner.position + Vector2(34, 32), 9, GOLD, true, -1, true)
			center(bulletin, banner.grow_individual(-53, 0, -24, 0), 23, WHITE)
		if placing and sim.level.sandbox:
			_palette()
		elif h.touch_active and h.paused:
			_edit_tools(false)
			if watch.rider != null and h.toast_left <= 0:
				_watch(115.0)
		elif watch.rider != null and h.toast_left <= 0:
			_watch()
		elif h.heatmap and h.toast_left <= 0:
			_heat_key()
		elif show_tips and not tips.message().is_empty() and h.toast_left <= 0:
			_tip(tips.message())
	_compare()
	_hover()


func toolbar_space(size: Vector2) -> Transform2D:
	if size.y <= size.x * 0.94:
		return Transform2D.IDENTITY
	var factor := minf(size.x / 1350.0, (size.y - 1080.0) / 790.0)
	return Transform2D(0.0, Vector2.ONE * factor, 0.0, Vector2((size.x - 1350.0 * factor) / 2, 0))


func _title(sim: Simulation) -> String:
	if sim.story != null:
		var k := sim.story.phase
		var pause := "Ⅱ  " if h.paused else ""
		return pause + Loc.t("%d 年   ·   送达 %d/%d   ·   剩 %d 小时    任务 ›", "%d   ·   %d/%d riders   ·   %d h left    Goals ›") % [
			sim.story.Book.YEARS[k], sim.delivered - sim.story.initial, sim.story.Book.goal(sim.level.city_id,k), sim.story.remaining(sim)]
	return h.map_name + ("   /   " + sim.stage_name() if sim.level.urban else "")


func _portrait(sim: Simulation) -> void:
	var original := vp
	var placement := toolbar_space(vp)
	var factor := placement.get_scale().x
	region(placement.origin, factor)
	vp = Vector2(1350, original.y / factor)
	_inventory(sim)
	_summary(sim)
	_toolbar(sim)
	# 旧版快捷按钮仍从 HUD 读取矩形，必须与命中表同样变换。
	for chip in h._line_chips:
		chip.rect = _space * (chip.rect as Rect2)
	for kind in h._stock_rects:
		h._stock_rects[kind] = _space * (h._stock_rects[kind] as Rect2)
	h._pause_rect = _space * (h._pause_rect as Rect2)
	h._settings_rect = _space * (h._settings_rect as Rect2)
	if sim.is_development():
		h._shop_button_rect = _space * (h._shop_button_rect as Rect2)
	for i in h._speed_rects.size():
		h._speed_rects[i] = _space * (h._speed_rects[i] as Rect2)
	if not h.tutorial_active and not h.game_over and not h.ending_focus and not h.week_modal and not h.settings_menu and not h.shop_open and not h.reports.active:
		button("atlas", Rect2(717, 25, 194, 82), Loc.t("线路图", "Map"), false, 25)
		button("blueprint", Rect2(717, 123, 194, 82), Loc.t("蓝图", "Plans"), false, 25)
		if focus_id >= 0:
			button("unfocus", Rect2(1130, 463, 194, 82), Loc.t("%d 线  ×", "Line %d  ×") % (focus_id+1), true, 25, INK)
		elif manual:
			button("zoom_reset", Rect2(1130, 463, 194, 82), Loc.t("自动视野", "Auto view"), true, 24)
		if sim.mission != null:
			_mission(sim)
		else:
			var status: String = _title(sim) + (Loc.t("   ·   暂停布线中", "   ·   Paused") if h.paused and sim.story == null else "")
			if sim.story != null:
				hits["campaign"] = Rect2(104, 238, 1142, 145)
			fill(Rect2(104, 238, 1142, 145), INK, 22)
			center(status, Rect2(144, 248, 1060, 64), 35, WHITE)
			var sub := sim.city.events.headline(sim.elapsed)
			if sub.is_empty() and sim.story != null:
				sub = Loc.t("轻点查看目标、事件和历史节点", "Tap for targets and checkpoints")
			if sub.is_empty():
				sub = Loc.t("双指缩放或平移，单指拖动布线", "Pinch or pan with two fingers. Drag with one to build.")
			center(sub, Rect2(144, 313, 1060, 61), 24, MINT)
			if placing and sim.level.sandbox:
				_palette()
			elif h.paused:
				_edit_tools(false)
				if watch.rider != null:
					_watch(115.0)
			elif watch.rider != null:
				_watch()
			elif h.heatmap:
				_heat_key()
			elif show_tips and not tips.message().is_empty():
				_tip(tips.message())
		if sim.mission != null and not h.paused:
			_edit_tools(false)
	_compare()
	vp = original
	finish_region()
	if not h.tutorial_active and not h.game_over and not h.ending_focus:
		_hover()


func _watch(lift := 0.0) -> void:
	if editor.is_busy():
		return
	var rect := Rect2(vp.x * 0.5 - 542, vp.y - (238 if _stack else 120) - lift, 1084, 92)
	fill(rect, INK, 20)
	hits["watch"] = rect.grow_individual(0, 0, -100, 0)
	station_icon(rect.position + Vector2(57, 46), watch.rider.target_shape, 17, GOLD, INK)
	center(watch.label, rect.grow_individual(-93, 0, -122, 0), 26, WHITE)
	var close := Rect2(rect.end.x-100, rect.position.y, 100, 92)
	hits["unpin"] = close
	center("×", close, 35, WHITE)


func _compare() -> void:
	if editor == null or editor.state not in [LineEditor.State.DRAFT, LineEditor.State.SEGMENT] or h.tutorial_active:
		return
	var entries := editor.comparison
	var pointer := mouse
	if editor.touch_mode:
		pointer = _space.affine_inverse() * (h.get_viewport().get_canvas_transform() * editor.cursor)
	var x := 33.0 if pointer.x > vp.x * 0.5 else vp.x - 613.0
	var y := 551.0 if _stack else 238.0
	if entries.is_empty():
		if editor.touch_mode and editor.network.strategy < 0 and editor.state == LineEditor.State.DRAFT:
			button("compare_0", Rect2(x, y, 580, 99), Loc.t("另一指轻点这里比选走向", "Tap with a second finger to compare"), true, 25, INK)
		return
	for i in entries.size():
		var selected := i == editor.network.strategy
		var rect := Rect2(x, y + 107 * i, 580, 99)
		if editor.touch_mode:
			hits["compare_%d" % i] = rect
		fill(rect, INK if selected else WHITE, 17, FAINT)
		label(LineEditor.Planner.title(i), rect.grow_individual(-21, -4, -261, -50), 23, MINT if selected else TEAL)
		if selected:
			var toggle := Loc.t("另一指点选", "Second tap") if editor.touch_mode else Loc.t("Tab / 滚轮切换", "Tab / wheel")
			right(toggle, rect.grow_individual(-305, -4, -21, -50), 21, GOLD)
		label(entries[i], rect.grow_individual(-21, -45, -21, -5), 23, WHITE if selected else INK)


func display_lines(sim: Simulation) -> int:
	return maxi(PAGE, sim.network.lines.size()) if sim.level.unlimited else sim.level.start_lines


func _inventory(sim: Simulation) -> void:
	var net := sim.network
	var total := display_lines(sim)
	var used := net.lines.size()
	var box := Rect2(30, 25, 658, 180)
	fill(box, Color(WHITE, 0.93), 22.0, Color(INK, 0.13))
	h._line_chips.clear()
	var pages := maxi(1, ceili(float(total) / PAGE))
	line_page = mini(line_page, pages - 1)
	if pages > 1 and used > _last_page and used > (line_page + 1) * PAGE:
		line_page = (used - 1) / PAGE
	_last_page = used
	var title := Loc.t("线路 %d/%d", "Routes %d/%d") % [used, total]
	if sim.level.unlimited:
		title = Loc.t("线路 %d/∞", "Lines %d/∞") % used
	if pages > 1:
		title = Loc.t("换页 %d/%d", "Page %d/%d") % [line_page + 1, pages]
		button("line_page", Rect2(45, 38, 152, 58), title, false, 20)
	else:
		center(title, Rect2(45, 38, 152, 58), 21, MUTED)
	for i in PAGE:
		var index := i + PAGE * line_page
		if index >= total:
			break
		var target := Rect2(207 + 67 * i, 33, 66, 67)
		if index < used:
			var line: MetroLine = net.lines[index]
			var color := line.color
			fill(target.grow(-5), color, 15.0, INK if target.has_point(mouse) else Color.TRANSPARENT)
			center(str(line.id + 1), target.grow(-9), 23, on_route(color))
			h._line_chips.append({"id": line.id, "rect": target})
		else:
			h.draw_arc(target.get_center(), 16, 0.0, TAU, 30, FAINT.darkened(0.14), 3.0, true)
	h.draw_line(Vector2(51, 105), Vector2(667, 105), FAINT, 1.5)
	h._stock_rects.clear()
	var items := ["train", "carriage", "interchange", "express"]
	if not sim.level.rivers.is_empty() or sim.level.start_bridges > 0:
		items.append("bridge")
	if not sim.level.mountain_zones.is_empty():
		items.append("tunnel")
	var compact := items.size() > 5
	var left := 40.0
	for i in items.size():
		var kind: String = items[i]
		var value := int(h.stock_counts.get(kind, 0))
		var width := (97 if i < 4 else 125) if compact else (124 if i < 4 else 142)
		var rect := Rect2(left, 109, width, 90)
		var active := value > 0 or i >= 4
		if rect.has_point(mouse):
			fill(rect.grow(-4), MINT, 14.0)
		h._draw_stock_icon(kind, Vector2(left + (31 if compact else 39), 154), active)
		var amount := str(value)
		if kind == "bridge":
			amount = "%d/%d" % [bridges, sim.level.start_bridges]
		elif kind == "tunnel":
			amount = "%d/%d" % [tunnels, sim.level.start_tunnels]
		if (kind == "bridge" and net.reserve.x > 0) or (kind == "tunnel" and net.reserve.y > 0):
			var held := net.reserve.x if kind == "bridge" else net.reserve.y
			center(Loc.t("留%d", "Hold %d") % held, Rect2(left+43, 171, width-43, 24), 17, TEAL)
		if sim.level.unlimited:
			amount = "∞"
		var pad := 57 if compact else 67
		center(amount, Rect2(left + pad, 118, rect.size.x - pad - 5, 66), 25, INK if active else Color("#899397"))
		left += width
		if i < 4:
			h._stock_rects[kind] = rect
		else:
			hits[kind + "s"] = rect


func _summary(sim: Simulation) -> void:
	var box := Rect2(vp.x - 417, 25, 387, 180)
	fill(box, Color(WHITE, 0.93), 22.0, Color(INK, 0.13))
	if sim.mission != null and sim.mission.id in DispatchPuzzles.IDS:
		var m := sim.mission
		var grade := m.rating(sim.elapsed)
		var deadline: int = m.spec.time if grade == 1 else m.awards[grade - 2]
		var heading := Loc.t("第 %02d 关", "Puzzle %02d") % (DispatchPuzzles.IDS.find(m.id) + 1)
		label(heading, Rect2(box.position + Vector2(27, 14), Vector2(157, 56)), 26)
		stars(box.position + Vector2(224, 42), grade, 21)
		var target := Loc.t("%d 星时限  %d 秒", "%d-star limit  %ds") % [grade, deadline]
		center(target, Rect2(box.position + Vector2(16, 73), Vector2(355, 44)), 25, TEAL)
		center(Loc.t("已用 %.1f 秒", "Played %.1fs") % sim.elapsed, Rect2(box.position + Vector2(16, 121), Vector2(355, 44)), 24, MUTED)
		return
	var c := box.position + Vector2(54, 53)
	var hour := sim.hour_of_day()
	h.draw_arc(c, 29.0, 0, TAU, 48, INK, 3.5, true)
	h.draw_line(c, c + Vector2.UP.rotated(hour / 12 * TAU) * 17, INK, 4.0, true)
	h.draw_line(c, c + Vector2.UP.rotated(fposmod(hour, 1) * TAU) * 23, TEAL, 3.0, true)
	var stamp := "%s   %s" % [sim.weekday_name(), sim.clock_text()]
	right(stamp, Rect2(box.position + Vector2(106, 20), Vector2(252, 60)), 27)
	var primary := Loc.t("已送达  %d", "Trips  %d") % sim.delivered
	var caption := Loc.t("第 %d 周   ·   %d 站", "Week %d   ·   %d stops") % [sim.ops.week.number, sim.network.stations.size()]
	if sim.level.sandbox:
		caption = Loc.t("沙盒   ·   %d 站   ·   %d 人/分", "Sandbox   ·   %d stops   ·   %d/min") % [sim.network.stations.size(), sim.level.sandbox_flow]
	elif h.endless_mode:
		primary = (Loc.t("%.0f 金币 / 30 秒", "%.0f coins / 30s") if h.development_mode else Loc.t("%.0f 人 / 30 秒", "%.0f trips / 30s")) % h.throughput
		caption = Loc.t("总送达  %d", "Total  %d") % sim.delivered
	elif sim.mission != null:
		primary = Loc.t("全网候车  %d 人", "Waiting  %d") % sim.network.total_waiting()
		caption = Loc.t("自制关卡", "Custom puzzle") if sim.mission.id == "workshop" else Loc.t("调度解谜   %02d", "Puzzle   %02d") % (DispatchPuzzles.IDS.find(sim.mission.id) + 1)
	elif h.development_mode:
		primary = Loc.t("累计票款  %d", "Total fares  %d") % sim.coins_earned
		caption = Loc.t("第 %d 周   ·   送达 %d 人", "Week %d   ·   %d trips") % [sim.ops.week.number, sim.delivered]
	right(primary, Rect2(box.position + Vector2(21, 77), Vector2(338, 51)), 27, TEAL)
	right(caption, Rect2(box.position + Vector2(21, 130), Vector2(338, 38)), 20, MUTED)


func _toolbar(sim: Simulation) -> void:
	var y := vp.y - 120.0
	if not h.tutorial_active:
		button("reports", Rect2(30, y, 164, 92), Loc.t("运营", "Reports"), true, 26, INK)
		button("heatmap", Rect2(206, y, 166, 92), Loc.t("客流 H", "Flow H"), h.heatmap, 24, TEAL)
	if sim.level.sandbox:
		button("build", Rect2(384, y, 191, 92), Loc.t("完成", "Done") if placing else Loc.t("加站 B", "Stops B"), placing, 26)
	if sim.is_development():
		h._shop_button_rect = Rect2(384, y, 208, 92)
		button("shop", h._shop_button_rect, Loc.t("商店  %d", "Shop  %d") % sim.coins, false, 24)
	h._speed_rects.clear()
	var x := vp.x - 580.0
	h._pause_rect = Rect2(x, y, 104, 92)
	button("pause", h._pause_rect, "", h.paused, 27, TEAL)
	var c: Vector2 = h._pause_rect.get_center()
	if h.paused:
		h.draw_colored_polygon(PackedVector2Array([c + Vector2(-12, -18), c + Vector2(19, 0), c + Vector2(-12, 18)]), WHITE)
	else:
		for k in [-1, 1]:
			h.draw_rect(Rect2(c + Vector2(k * 10 - 5, -17), Vector2(10, 34)), INK)
	for i in 3:
		var rect := Rect2(x + 117 + i * 110, y, 98, 92)
		h._speed_rects.append(rect)
		button("speed%d" % (i + 1), rect, "%d×" % (i + 1), is_equal_approx(h.speed, i + 1), 27, INK)
	h._settings_rect = Rect2(vp.x - 131.0, y, 101, 92)
	button("settings", h._settings_rect, "")
	c = h._settings_rect.get_center()
	h.draw_arc(c, 13, 0, TAU, 28, INK, 8.0, true)
	for i in 8:
		var ray := Vector2.from_angle(i * TAU / 8)
		h.draw_line(c + ray * 15, c + ray * 22, INK, 5.5, true)


func _edit_tools(mission: bool) -> void:
	var x := vp.x * 0.5 - (540 if mission else 365)
	var y := vp.y - (238.0 if _stack else 120.0)
	button("undo", Rect2(x, y, 178, 92), Loc.t("撤销", "Undo"), false, 26)
	button("redo", Rect2(x + 190, y, 178, 92), Loc.t("重做", "Redo"), false, 26)
	button("bends", Rect2(x + 380, y, 304, 92), Loc.t("只移直段", "Shift segment"), bend_mode, 25, INK)
	if manual and focus_id != -1 and not mission:
		button("zoom_reset", Rect2(x + 702, y, 209, 92), Loc.t("自动视野", "Auto view"), true, 24)


func _palette() -> void:
	var x := vp.x * 0.5 - 555
	var y := vp.y - (238.0 if _stack else 120.0)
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


func _heat_key() -> void:
	var x := vp.x * 0.5 - 549
	var y := vp.y - (234.0 if _stack else 116.0)
	fill(Rect2(x, y, 1098, 84), Color(WHITE, 0.97), 21, FAINT)
	var titles := [Loc.t("通畅", "Light"), Loc.t("繁忙", "Busy"), Loc.t("拥挤", "Packed")]
	var tints := [Color("#008579"), Color("#E39B21"), Color("#D32E38")]
	for i in 3:
		h.draw_circle(Vector2(x + 36 + 127 * i, y + 42), 11.0 + 2.0 * i, tints[i], true, -1, true)
		label(titles[i], Rect2(x + 60 + 127 * i, y, 89, 84), 21)
	center(Loc.t("圆环看候车   线宽看近 30 秒客流   虚圈缺运力", "Rings · queue     Width · 30 s riders     Dashes · shortfall"),
		Rect2(x + 414, y, 657, 84), 21, MUTED)


func _tip(text: String) -> void:
	var x := vp.x * 0.5
	var box := Rect2(x - 571, vp.y - (238.0 if _stack else 120.0), 1142, 92)
	fill(box, Color(WHITE, 0.95), 20.0, FAINT)
	center(text, box.grow_individual(-22, 0, -100, 0), 24)
	var close := Rect2(box.end.x - 90, box.position.y, 90, 92)
	hits["dismiss"] = close
	center("×", close, 34, MUTED)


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
	var top := 463 * factor if _stack else 208.0
	var bottom := 256 * factor if _stack else 136.0
	var area := Rect2(7, top, vp.x - 14, vp.y - top - bottom)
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


func _mission(sim: Simulation) -> void:
	var m := sim.mission
	var dy := 212.0 if _stack else 0.0
	var box := Rect2(vp.x * 0.5 - 468, dy + 25, 936, 176 if h.paused else 134)
	if _stack:
		box = Rect2(50, dy + 25, 1250, 219 if h.paused else 163)
	fill(box, Color(WHITE, 0.97), 22.0, FAINT)
	var left := box.position.x + 32
	var remaining := float(m.spec.time) - sim.elapsed
	if _stack and m.id in DispatchPuzzles.IDS:
		label(m.title(), Rect2(left, dy + 35, 350, 83), 35)
		button("timetable", Rect2(left + 370, dy + 35, 242, 83), Loc.t("任务 Q", "Goals Q"), true, 30, INK)
	elif m.id in DispatchPuzzles.IDS:
		label(m.title(), Rect2(left, dy + 40, 245, 58), 29)
		button("timetable", Rect2(left + 254, dy + 37, 176, 64), Loc.t("任务 Q", "Goals Q"), true, 24, INK)
	else:
		label(m.title(), Rect2(left, dy + 40, 427, 58), 29)
	var trips := Loc.t("送达 %d / %d", "%d / %d trips") % [m.progress, m.spec.goal]
	center(trips, Rect2(left + 640, dy + 35, 315, 83) if _stack else Rect2(left + 442, dy + 40, 249, 58), 32 if _stack else 26, TEAL)
	right(time_string(remaining), Rect2(left + 965, dy + 35, 220, 83) if _stack else Rect2(left + 709, dy + 40, 162, 58), 38 if _stack else 32, RED if remaining <= 24 else INK)
	var warnings := m.condition in ["cost", "loop", "center", "hubs", "twins"]
	var status := Rect2(left, dy + 120, 625 if m.quota else 1185, 60) if _stack else Rect2(left, dy + 95, 464 if m.quota else 848, 53)
	label(m.status(), status, 29 if _stack else 24, RED if warnings else MUTED)
	if m.quota:
		var next := Rect2(left + 637, dy + 120, 548, 60) if _stack else Rect2(left + 475, dy + 95, 396, 53)
		right(m.summary(sim.elapsed), next, 29 if _stack else 24, TEAL)
	if h.paused:
		label(m.brief(), Rect2(left, dy + 180, 1185, 51) if _stack else Rect2(left, dy + 146, 870, 44), 27 if _stack else 22, MUTED)
		var play := Rect2(vp.x * 0.5 - 328, vp.y - 120, 656, 92)
		if h.touch_active or _stack:
			_edit_tools(true)
			play = Rect2(vp.x * 0.5 + 166, vp.y - (238.0 if _stack else 120.0), 374, 92)
		button("dispatch", play, Loc.t("开始调度", "Start service") if sim.elapsed == 0 else Loc.t("继续调度", "Resume service"), true, 29)


func _hover() -> void:
	var name: String = h.hover_landmark
	var position: Vector2 = h.hover_screen + Vector2(36, -90)
	var stock: String = h.stock_icon_at(mouse)
	if hits.get("bridges", Rect2()).has_point(mouse):
		stock = "bridge"
	if hits.get("tunnels", Rect2()).has_point(mouse):
		stock = "tunnel"
	if stock != "" and not h.ui_ghost_at(mouse):
		var names := {"train": Loc.t("列车拖到线路", "Train to route"),
			"express": Loc.t("快车拖到线路", "Express to route"),
			"interchange": Loc.t("换乘中心拖到车站", "Hub to stop"),
			"carriage": Loc.t("车厢拖到列车", "Carriage to train"),
			"bridge": Loc.t("已用桥梁 / 总数 · 点开蓝图预留", "Bridges used / total · Tap to reserve"),
			"tunnel": Loc.t("已用隧道 / 总数 · 点开蓝图预留", "Tunnels used / total · Tap to reserve")}
		name = names[stock]
		position = Vector2(mouse.x - 100, 217)
	if name.is_empty():
		return
	var width := clampf(font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 52, 130, 760)
	position.x = clampf(position.x, 14, vp.x - width - 14)
	position.y = clampf(position.y, 14, vp.y - 78)
	var rect := Rect2(position, Vector2(width, 62))
	fill(rect, Color("#943933") if h.hover_error and stock.is_empty() else INK, 15)
	center(name, rect.grow_individual(-16, 0, -16, 0), 21, WHITE)


func toast(size: Vector2) -> void:
	vp = size
	font = h.font
	var rect := Rect2(vp.x * 0.5 - 543, vp.y - 117, 1086, 88)
	if narrow():
		rect = Rect2(vp.x * 0.08, vp.y - 670, vp.x * 0.84, 140)
	elif h.touch_active or h.mode_menu or h.simulation != null and h.simulation.mission != null:
		rect.position.y -= 111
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
