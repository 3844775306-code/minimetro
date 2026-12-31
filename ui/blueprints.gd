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
var _discard := false
var _note := ""


func open(editor: LineEditor, running: bool) -> void:
	plan = NetworkPlan.new(editor)
	resume = running
	active = true
	_map_rect = Rect2()
	_note = ""
	_drag = false
	_discard = false
	focus_key = ""
	hits.clear()


func _point(pos: Vector2) -> Vector2:
	return (pos - paper.position) * plan.net.level.world_size / paper.size


func _pick(pos: Vector2) -> Station:
	if not paper.has_point(pos):
		return null
	var radius := 39.0
	if h.touch_active:
		var unit := plan.net.level.world_size.x / paper.size.x
		radius = clampf(_text_floor * unit, 48.0, 84.0)
	return plan.net.station_at(_point(pos), radius)


func _visit(pos: Vector2) -> void:
	if plan.visit(_pick(pos)):
		var row := plan.current()
		if row.stops.size()==1 or not plan.candidates.is_empty():
			Audio.play("snap",row.stops.size()%4)


func input(event: InputEvent) -> String:
	var action := ""
	if _discard:
		if event is InputEventKey and event.pressed and not event.echo:
			action = "stay" if event.keycode==KEY_ESCAPE else nav_key(event)
		elif event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
			action = hit(event.position)
		if action in ["stay","discard"]:
			_discard = false
			focus_key = ""
			hits.clear()
			if action=="discard":
				active = false
				plan = null
				return "cancel"
		return ""
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: action = "cancel"
			KEY_ENTER, KEY_KP_ENTER: action = "build"
			KEY_BACKSPACE: action = "pop"
			KEY_Z: action = "redo" if event.shift_pressed else "undo"
			KEY_Y: action = "redo"
			KEY_LEFT: action = "prev"
			KEY_RIGHT: action = "next"
			KEY_N: action = "new"
			KEY_L: action = "loop"
			KEY_1, KEY_2, KEY_3: action = "pick%d" % (event.keycode - KEY_1)
			KEY_TAB: action = "pick%d" % posmod(int(plan.current().policy) + 1, 3)
	elif event is InputEventMouseMotion and _drag:
		_visit(event.position)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_drag = event.pressed and paper.has_point(event.position)
			if _drag:
				_note = ""
				_visit(event.position)
			elif event.pressed:
				action = hit(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			action = "pop"
	if action.is_empty():
		return ""
	_note = ""
	match action:
		"cancel", "build":
			_drag = false
			if action == "cancel" and plan.changed():
				_discard = true
				focus_key = "stay"
				hits.clear()
				return ""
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
		"redo": plan.redo()
		"pop": plan.shorten()
		"loop": plan.toggle_loop()
		"auto": plan.use_default()
		"bridge-", "bridge+", "tunnel-", "tunnel+":
			plan.adjust(0 if action.begins_with("bridge") else 1, 1 if action.ends_with("+") else -1)
		_:
			if action.begins_with("pick"):
				plan.choose(int(action.substr(4)))
	return ""


func draw(size: Vector2) -> void:
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO,vp),PAPER)
	rail_layout(Vector2(2400,1260),Vector2(1170,2350))
	var tall := narrow()
	_heading(tall)
	_map(r(37,257,1096,548) if tall else r(72,200,1440,720))
	_edit(tall)
	if tall:
		_choices(37,1077,1096,true)
		_resources(37,1775,1096,true)
	else:
		h.draw_line(at(1553,74),at(1553,1182),FAINT,2)
		_choices(1601,48,727,false)
		_resources(1601,697,727,false)
	finish_region()
	if _discard:
		_confirm_discard()
	else:
		focus_frame()


func _heading(tall: bool) -> void:
	var row := plan.current()
	var x := 37 if tall else 72
	var end := 1133 if tall else 1512
	var y := 127 if tall else 53
	tool_button("cancel",r(x,7 if tall else y,198,108),"back",Loc.t("返回","Back"),false,33)
	face(Loc.t("路网蓝图","Network plan"),r(x+224,5 if tall else y,545 if tall else 428,106),45)
	var start := x if tall else 763
	tool_button("prev",r(start,y,105,102),"prev")
	fill(r(start+113,y,296,102),row.color,18)
	mid(Loc.t("%d 线   ·   %d/%d", "L%d   ·   %d/%d") % [row.id+1,plan.selected+1,plan.rows.size()],
		r(start+124,y,274,102),33,on_route(row.color))
	tool_button("next",r(start+415,y,105,102),"next")
	tab_button("new",r(end-219,y,219,102),Loc.t("+ 新线","+ Line"),true,32)
	if tall:
		trailing(Loc.t("%d 站","Stops  %d") % row.stops.size(),r(847,13,276,95),31,MUTED)
		tool_button("undo",r(603,y,135,102),"undo")
		tool_button("redo",r(744,y,135,102),"redo")


func _confirm_discard() -> void:
	hits.clear()
	mask_screen()
	modal_layout(Vector2(1080,630),60)
	fill(r(0,0,1080,630),PAPER,30)
	glyph("route",at(105,123),72,TEAL)
	face(Loc.t("放弃蓝图？","Discard these plans?"),r(180,64,823,117),50)
	paragraph(Loc.t("本次规划和预留调整尚未施工。放弃后原路网、资金与库存保持不变。","Your routes and reserves have not been applied. Discarding the plan leaves the network, funds and stock unchanged."),r(75,220,930,204),34)
	tab_button("stay",r(66,448,468,121),Loc.t("继续规划","Keep editing"),true,34,TEAL)
	tab_button("discard",r(554,448,455,121),Loc.t("放弃蓝图","Discard plan"),true,34,RED)
	focus_frame()
	finish_region()


func _map(rect: Rect2) -> void:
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
			mid(str(seq + 1), index_rect, 21, WHITE)


func _mark_works(survey: TerrainSurvey, rect: Rect2, scale: Vector2) -> void:
	for kind in 2:
		for span in (survey.water if kind == 0 else survey.tunnels):
			for offset in [span.x, span.y]:
				var at_point := survey.path.sample(offset)
				var p := rect.position + at_point.origin * scale
				var side := at_point.y * 11.0
				var tip := at_point.x * (7.0 if offset == span.x else -7.0) if kind == 1 else Vector2.ZERO
				h.draw_polyline(PackedVector2Array([p - side, p + tip, p + side]), INK, 4.0, true)


func _edit(tall: bool) -> void:
	var row := plan.current()
	var y := 831 if tall else 956
	if not tall:
		face(Loc.t("%d 站","Stops  %d") % row.stops.size(),r(76,y,162,101),32)
		tool_button("undo",r(244,y,201,101),"undo",Loc.t("撤销","Undo"),false,30)
		tool_button("redo",r(458,y,207,101),"redo",Loc.t("重做","Redo"),false,30)
	var start := 37 if tall else 688
	var span := 370 if tall else 280
	tab_button("pop",r(start,y,span-15,109),Loc.t("退一站","Trim last"),false,32)
	tab_button("loop",r(start+span,y,span-15,109),Loc.t("拆开环线","Open loop") if row.loop else Loc.t("连接成环","Close loop"),row.loop,31,TEAL)
	tab_button("delete",r(start+span*2,y,span-15,109),Loc.t("移除此线","Remove line"),false,31)
	var issue := _note if _note!="" else plan.error()
	var x := 38 if tall else 72
	var box := r(x,y+132,1096 if tall else 1440,94 if tall else 120)
	var hint := Loc.t("点选或拖过车站。点首站闭环，确认前不会改变路网。","Tap or drag between stops. Tap the first stop to close a loop. Confirm to build.")
	glyph("alert" if issue!="" else "info",box.position+Vector2(29,32),45,RED if issue!="" else TEAL)
	paragraph(issue if issue!="" else hint,box.grow_individual(-72,0,-13,0),30,RED if issue!="" else MUTED)


func _choices(x: int, y: int, w: int, tall: bool) -> void:
	face(Loc.t("比选走向","Compare routes"),r(x,y,w-294,86),37)
	tab_button("auto",r(x+w-267,y,267,90),Loc.t("默认拖线","Default drag"),plan.strategy==-1,26)
	var gap := 166 if tall else 146
	var base := plan.current().plan as TerrainSurvey
	var compare := base != null and plan.candidates.size()==3
	var seconds := _seconds(base) if compare else 0.0
	var chosen: int = plan.current().policy
	for i in 3:
		var box := r(x,y+112+i*gap,w,gap-12)
		var key := "pick%d" % i
		hits[key] = box
		var active_row := i==chosen
		var fg := TEAL if active_row else INK
		fill(box,MINT if active_row or box.has_point(mouse) else WHITE,17,TEAL if active_row else FAINT,3)
		var pos := box.position
		glyph(["route","bridge","clock"][i],pos+Vector2(51,box.size.y*0.5),46,fg)
		face(Planner.title(i),Rect2(pos+Vector2(98,8),Vector2(w*0.38,55)),31,fg)
		var metrics := Loc.t("点选至少两个站点","Select two stops to compare")
		if plan.candidates.size()==3:
			var option := plan.candidates[i]
			var works := option.cost()
			var duration := _seconds(option)
			metrics = Loc.t("%.2f 公里    %.1f 秒    桥 %d    隧 %d","%.2f km    %.1fs    Bridges %d    Tunnels %d") % [option.path.total_length/100.0,duration,works.x,works.y]
			var delta: Array[String] = []
			if compare and not active_row and absf(duration-seconds)>=0.05:
				delta.append(Loc.t("%+.1f 秒","%+.1fs") % (duration-seconds))
			if plan.sim.is_development():
				delta.append(_cost_label(plan.quote(option)))
			elif compare and not active_row:
				var difference := works - base.cost()
				if difference.x: delta.append(Loc.t("桥 %+d","Bridge %+d") % difference.x)
				if difference.y: delta.append(Loc.t("隧 %+d","Tunnel %+d") % difference.y)
			if delta.is_empty() and active_row:
				delta.append(Loc.t("已选择","Selected"))
			trailing("   ".join(delta),Rect2(pos+Vector2(0.49*w,8),Vector2(w*0.51-27,55)),28,fg,true)
		elif plan.current().stops.size() >= 2:
			metrics = Loc.t("没有符合配额的走向","No route within limits")
		face(metrics,Rect2(pos+Vector2(99,68),Vector2(w-117,box.size.y-76)),31 if tall else 26,MUTED,false)
	var setting := Planner.title(plan.strategy) if plan.strategy>=0 else Loc.t("默认","Default")
	var note := Loc.t("施工后拖线偏好   ·   %s","After building   ·   Drag mode   %s") % setting
	if plan.candidates.size()==3 and plan.candidates[0].path.points==plan.candidates[1].path.points and plan.candidates[1].path.points==plan.candidates[2].path.points:
		note = Loc.t("三种走向相同    ·    拖线 %s","Same geometry    ·    Drag  %s") % setting
	face(note,r(x+2,y+117+gap*3,w-6,65),28,MUTED,false)


func _cost_label(due: int) -> String:
	if due<0:
		return Loc.t("返还 %d 金","Refund %d") % -due
	if due==0:
		return Loc.t("无需补款","No extra cost")
	return Loc.t("支付 %d 金","Pay %d") % due


func _seconds(survey: TerrainSurvey) -> float:
	return Routing.journey_seconds(Routing.leg_seconds(survey.path,plan.net.level,survey))


func _resources(x: int, y: int, w: int, tall: bool) -> void:
	var works := plan.used()
	var cap := plan.total()
	rule(x,y,x+w)
	face(Loc.t("占用 / 总量","Used / total"),r(x+7,y+15,w*0.55,66),31)
	trailing(Loc.t("预留工程","In reserve"),r(x+w*0.56,y+15,w*0.42,66),31,INK,true)
	for axis in 2:
		var top := y+90+axis*102
		var key := "bridge" if axis==0 else "tunnel"
		var label_text := Loc.t("桥梁","Bridges") if axis==0 else Loc.t("隧道","Tunnels")
		var amount := "∞" if plan.net.level.unlimited else str(cap[axis])
		glyph("bridge" if axis==0 else "hill",at(x+31,top+48),48,TEAL)
		face("%s   %d / %s" % [label_text,works[axis],amount],r(x+88,top,w*0.53-101,97),31)
		var box := r(x+w*0.55,top,w*0.45,99)
		if plan.net.level.unlimited:
			trailing(Loc.t("不限量","Unlimited"),box,31,TEAL)
		else:
			flat_step(key+"-",key+"+",str(plan.reserve[axis]),box,34)
	var summary := Loc.t("施工后剩余  ·  桥 %d    隧 %d","After build   ·   %d bridges    %d tunnels") % [cap.x-works.x,cap.y-works.y]
	if plan.net.level.unlimited:
		summary = Loc.t("库存不限，蓝图不占用施工资源","Unlimited stock")
	elif plan.sim.is_development():
		var due := plan.balance()
		summary = Loc.t("全网%s    结余 %d 金","Network    %s     Balance %d") % [_cost_label(due),plan.sim.coins-due]
	var ok := plan.error().is_empty()
	mid(summary,r(x,y+300,w,89),30,INK if ok else RED)
	var rect := r(x,y+398,w,139 if tall else 108)
	if ok:
		action_button("build",rect,Loc.t("确认施工","Build network"),false,36)
	else:
		tab_button("build",rect,Loc.t("检查蓝图","Review issue"),true,35,RED)
