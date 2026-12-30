extends "res://ui/transit_panel.gd"
## 全屏蓝图与相机、真实路网相互独立。点选和连续拖动共用同一套站点拾取。
const NetworkPlan := preload("res://input/network_plan.gd")
const Planner := preload("res://model/route_planner.gd")
var plan: NetworkPlan
var active := false
var resume := false
var paper := Rect2()
var _map_rect := Rect2()
var _land := preload("res://view/terrain_ink.gd").new()
var _drag := false
var _note := ""


func open(editor: LineEditor, running: bool) -> void:
	plan = NetworkPlan.new(editor)
	resume = running
	active = true
	_map_rect = Rect2()
	_note = ""
	_drag = false


func _point(pos: Vector2) -> Vector2:
	return (pos - paper.position) * plan.net.level.world_size / paper.size


func _pick(pos: Vector2) -> Station:
	if not paper.has_point(pos):
		return null
	return plan.net.station_at(_point(pos), 48.0 if h.touch_active else 39.0)


func input(event: InputEvent) -> String:
	var action := ""
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: action = "cancel"
			KEY_ENTER, KEY_KP_ENTER: action = "build"
			KEY_BACKSPACE: action = "pop"
			KEY_Z: action = "undo"
			KEY_LEFT: action = "prev"
			KEY_RIGHT: action = "next"
			KEY_N: action = "new"
			KEY_L: action = "loop"
			KEY_1, KEY_2, KEY_3: action = "pick%d" % (event.keycode - KEY_1)
			KEY_TAB: action = "pick%d" % posmod(int(plan.current().policy) + 1, 3)
	elif event is InputEventMouseMotion and _drag:
		plan.visit(_pick(event.position))
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_drag = event.pressed and paper.has_point(event.position)
			if _drag:
				_note = ""
				plan.visit(_pick(event.position))
			elif event.pressed:
				action = hit(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			action = "pop"
	if action.is_empty():
		return ""
	_note = ""
	match action:
		"cancel", "build":
			if action == "build":
				_note = plan.commit()
				if _note != "":
					return ""
			active = false
			plan = null
			return action
		"prev", "next": plan.select(plan.selected + (1 if action == "next" else -1))
		"new":
			if not plan.add_route():
				_note = Loc.t("请先完成当前草稿，或检查线路名额", "Finish the draft and check spare lines.")
		"delete": plan.remove_route()
		"undo": plan.undo()
		"pop": plan.shorten()
		"loop": plan.toggle_loop()
		"auto": plan.strategy = -1
		"bridge-", "bridge+", "tunnel-", "tunnel+":
			plan.adjust(0 if action.begins_with("bridge") else 1, 1 if action.ends_with("+") else -1)
		_:
			if action.begins_with("pick"):
				plan.choose(int(action.substr(4)))
	return ""


func draw(size: Vector2) -> void:
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	var stack := narrow()
	var tall := vp.y >= 1.46 * vp.x
	var top := minf(vp.x / 1584, vp.y / 2620)
	var lower := minf(vp.x / 890, (vp.y - top * 1170.0) / 1140.0)
	var start := (vp.y - top * 1170 - lower * 1140) * 0.5
	if tall:
		region(Vector2((vp.x - 1584 * top) * 0.5, start), top)
	elif stack:
		fit_region(Vector2(1584, 1820))
	_heading()
	_map()
	_edit()
	if tall:
		finish_region()
		region(Vector2((vp.x - 720 * lower) * 0.5, start + top * 1170), lower)
		_choices(0, 12)
		_resources(0, 596, true)
	else:
		_choices(72 if stack else 1600, 1180 if stack else 52)
		_resources(824 if stack else 1600, 1180 if stack else 640, stack)
	if stack:
		finish_region()


func _heading() -> void:
	var row := plan.current()
	button("cancel", r(72, 53, 166, 86), Loc.t("放弃", "Cancel"))
	label(Loc.t("路网蓝图", "Network plan"), r(282, 38, 482, 110), 54)
	chevron("prev", r(798, 51, 86, 86), false)
	fill(r(900, 52, 266, 86), row.color, 20)
	center(Loc.t("%d 线  ·  %d/%d", "L%d  ·  %d/%d") % [row.id + 1, plan.selected + 1, plan.rows.size()],
		r(913, 52, 240, 86), 30, on_route(row.color))
	chevron("next", r(1182, 51, 86, 86), true)
	button("new", r(1292, 52, 220, 86), Loc.t("+ 新线", "+ Line"), true, 28, INK)


func _map() -> void:
	var rect := r(72, 178, 1440, 720)
	paper = _space * rect
	var scale := rect.size / plan.net.level.world_size
	fill(rect, WHITE, 24, FAINT)
	if _map_rect != rect:
		_land.build(plan.net.level, DrawUtil.rounded_rect(rect, 24), rect.position, scale)
		_map_rect = rect
	_land.draw(h)
	var current := plan.current()
	for selected in [false, true]:
		for i in plan.rows.size():
			var row: Dictionary = plan.rows[i]
			if (i == plan.selected) != selected or row.plan == null:
				continue
			var tint: Color = row.color
			if not row.plan.allowed(plan.total() - plan.reserve - plan.used(i)):
				tint = RED
			var points := PackedVector2Array()
			for p in row.plan.path.points:
				points.append(rect.position + p * scale)
			if points.size() < 2:
				continue
			if selected:
				h.draw_polyline(points, WHITE, 18.0, true)
			h.draw_polyline(points, Color(tint, 1.0 if selected else 0.44), 10.0 if selected else 8.0, true)
			if selected:
				_mark_works(row.plan, rect, scale)
	var hovered := _pick(_space * mouse)
	for st in plan.net.stations:
		var center_pos := rect.position + st.pos * scale
		var seq: int = current.stops.find(st)
		if hovered == st or seq == current.stops.size() - 1 and seq >= 0:
			h.draw_circle(center_pos, 25, Color(GOLD, 0.64), true, -1, true)
		station_icon(center_pos, st.shape, 14, INK, WHITE)
		if seq >= 0:
			var index_rect := Rect2(center_pos + Vector2(10, -42), Vector2(40, 32))
			fill(index_rect, INK, 12)
			center(str(seq + 1), index_rect, 20, WHITE)


func _mark_works(survey: TerrainSurvey, rect: Rect2, scale: Vector2) -> void:
	for kind in 2:
		for span in (survey.water if kind == 0 else survey.tunnels):
			for offset in [span.x, span.y]:
				var at_point := survey.path.sample(offset)
				var p := rect.position + at_point.origin * scale
				var side := at_point.y * 11.0
				var tip := at_point.x * (7.0 if offset == span.x else -7.0) if kind == 1 else Vector2.ZERO
				h.draw_polyline(PackedVector2Array([p - side, p + tip, p + side]), INK, 4.0, true)


func _edit() -> void:
	var row := plan.current()
	label(Loc.t("%d 站  ·  %s", "%d stops  ·  %s") % [row.stops.size(),
		Loc.t("环线", "Loop") if row.loop else Loc.t("往返", "Shuttle")], r(74, 929, 300, 88), 31)
	button("undo", r(400, 928, 192, 86), Loc.t("撤销", "Undo"))
	button("pop", r(608, 928, 226, 86), Loc.t("退一站", "Trim last"))
	button("loop", r(850, 928, 246, 86), Loc.t("拆开环线", "Open loop") if row.loop else Loc.t("连接成环", "Close loop"), row.loop)
	button("delete", r(1112, 928, 400, 86), Loc.t("从蓝图移除此线", "Remove from plan"), false, 27, RED)
	var issue := _note if _note != "" else plan.error()
	if issue != "":
		label(issue, r(76, 1040, 1428, 90), 30, RED)
	else:
		body(Loc.t("点选或拖过车站，按站序联合规划。选方案可重算整条线。点首站闭环，按 Tab 切换。\n所有线路一起施工。确认前不扣费，放弃后原路网不变。",
			"Tap or drag across stops in order. Select a plan to reroute the whole line. Tap the first stop to close a loop. Tab cycles plans. Nothing is built until you confirm."),
			r(76, 1044, 1428, 112), 26)


func _choices(x: int, y: int) -> void:
	label(Loc.t("比选走向", "Compare routes"), r(x, y, 404, 64), 37)
	button("auto", r(x+433, y, 287, 68), Loc.t("拖线用默认", "Default drag"), plan.strategy == -1, 24, INK)
	for i in 3:
		var rect := r(x, y + 98 + 144 * i, 720, 128)
		var chosen: bool = plan.current().policy == i
		hits["pick%d" % i] = rect
		fill(rect, MINT if chosen or rect.has_point(mouse) else WHITE, 22, TEAL if chosen else FAINT, 3)
		label(Planner.title(i), rect.grow_individual(-26, -6, -400, -67), 28, TEAL if chosen else INK)
		var metrics := Loc.t("按顺序选择至少两个站点", "Select at least two stops in order")
		if not plan.candidates.is_empty():
			var candidate := plan.candidates[i]
			var seconds := Routing.journey_seconds(Routing.leg_seconds(candidate.path, plan.net.level, candidate))
			var works := candidate.cost()
			metrics = Loc.t("%.2f 公里    %.1f 秒    桥 %d    隧 %d", "%.2f km    %.1f s    Bridges %d    Tunnels %d") % [
				candidate.path.total_length / 100.0, seconds, works.x, works.y]
			if plan.sim.is_development():
				right(Loc.t("施工 %+d 金", "Cost %+d") % plan.quote(candidate),
					rect.grow_individual(-350, -6, -25, -67), 25, TEAL)
		elif plan.current().stops.size() >= 2:
			metrics = Loc.t("没有符合现有配额的走向", "No route within limits")
		label(metrics, rect.grow_individual(-26, -58, -20, -11), 25, MUTED)
	var setting := Planner.title(plan.strategy) if plan.strategy >= 0 else Loc.t("默认", "Default")
	var hint := Loc.t("确认后，普通拖线沿用%s", "After confirmation, dragging uses %s") % setting
	if plan.candidates.size() == 3 and plan.candidates[0].path.points == plan.candidates[1].path.points \
			and plan.candidates[1].path.points == plan.candidates[2].path.points:
		hint = Loc.t("三种方案走向相同   ·   拖线偏好  %s", "Same route for all three  ·  Drag  %s") % setting
	label(hint, r(x, y + 520, 720, 50), 23, MUTED)


func _resources(x: int, y: int, stack: bool) -> void:
	label(Loc.t("预留工程", "Hold in reserve"), r(x, y, 420, 62), 35)
	var works := plan.used()
	var cap := plan.total()
	for axis in 2:
		var top := y + 73 + axis * 91
		var key := "bridge" if axis == 0 else "tunnel"
		var name := Loc.t("桥梁", "Bridges") if axis == 0 else Loc.t("隧道", "Tunnels")
		var amount := "∞" if plan.net.level.unlimited else str(cap[axis])
		label("%s   %d / %s" % [name, works[axis], amount], r(x, top, 323, 80), 28)
		if plan.net.level.unlimited:
			right(Loc.t("不限量", "Unlimited"), r(x+376, top, 344, 80), 25, TEAL)
			continue
		button(key + "-", r(x+348, top, 99, 78), "−")
		center(str(plan.reserve[axis]), r(x+449, top, 164, 78), 31, TEAL)
		button(key + "+", r(x+621, top, 99, 78), "+")
	rule(x, y + 264, x + 720)
	var summary := Loc.t("施工后剩余  ·  桥 %d    隧 %d", "After build  ·  %d bridges    %d tunnels") % [
		cap.x - works.x, cap.y - works.y]
	if plan.net.level.unlimited:
		summary = Loc.t("库存不限，蓝图不占用施工资源", "Unlimited stock")
	if plan.sim.is_development():
		summary = Loc.t("全网施工 %+d 金    结余 %d 金", "Net cost  %+d     Balance  %d") % [plan.balance(), plan.sim.coins - plan.balance()]
	var ok := plan.error().is_empty()
	center(summary, r(x, y+269, 720, 83), 27, INK if ok else RED)
	button("build", r(x, y+366, 720, 126 if stack else 112),
		Loc.t("确认施工", "Build network") if ok else Loc.t("检查蓝图", "Check plans"), true, 33, TEAL if ok else RED)
