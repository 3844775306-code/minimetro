extends "res://ui/transit_panel.gd"
## 设计器和试玩共享同一张地形与同一套选址规则。
const Workshop := preload("res://data/workshop.gd")
const ITEMS := [
	["lines", "线路", "Lines"], ["trains", "列车", "Trains"], ["express", "快车", "Express"],
	["carriages", "车厢", "Carriages"], ["hubs", "换乘中心", "Interchanges"],
	["bridges", "桥梁", "Bridges"], ["tunnels", "隧道", "Tunnels"],
]
var draft: Dictionary
var shape := 0
var tab := 0
var amount := 8
var dragging := -1
var start := Vector2.ZERO
var paper := Rect2()
var net: MetroNetwork
var _land := preload("res://view/terrain_ink.gd").new()
var _view := Rect2()
var _pick_radius := 25.0
var _undo := []
var _redo := []
var _salt := 710
var _confirm := ""
var _saved := {}
var _resume := false
var _coverage_key := []
var _coverage := {}


func open(city_id: String, for_puzzle := false) -> void:
	if Game.design.is_empty() or Workshop.validated(Game.design).is_empty():
		Game.design = Workshop.create(city_id, for_puzzle)
	draft = Game.design
	if for_puzzle:
		draft.puzzle = true
		draft.unlimited = false
	_confirm = ""
	dragging = -1
	_saved = Workshop.load_design(Game.design_slot)
	_resume = not NetworkCheckpoint.load_slot("sandbox").is_empty()
	_refresh()


func _refresh() -> void:
	net = MetroNetwork.new(Workshop.terrain(draft.city, draft.get("terrain", {})))
	_view = Rect2()
	_coverage_key.clear()
	Game.design = draft


func _keep() -> void:
	_undo.append(draft.duplicate(true))
	if _undo.size() > 80:
		_undo.pop_front()
	_redo.clear()


func _swap(source: Array, target: Array) -> void:
	if source.is_empty():
		return
	target.append(draft.duplicate(true))
	draft = source.pop_back()
	_refresh()


func rename(value: String) -> void:
	_keep()
	draft.name = value.left(16)


func _point(pos: Vector2) -> Vector2:
	return ((pos - paper.position) / paper.size * net.level.world_size).round()


func _pos(stop: Array) -> Vector2:
	return paper.position + Vector2(stop[0], stop[1]) * paper.size / net.level.world_size


func _nearest(pos: Vector2) -> int:
	var best := _pick_radius
	var selected := -1
	for i in draft.stops.size():
		var distance := _pos(draft.stops[i]).distance_to(pos)
		if distance < best:
			best = distance
			selected = i
	return selected


func _place(pos: Vector2, index := -1) -> void:
	var pt := _point(pos)
	var reason := Workshop.site_error(net, draft.stops, pt, index)
	if reason != "":
		h.show_toast(reason)
		return
	_keep()
	if index >= 0:
		draft.stops[index] = [int(pt.x), int(pt.y), draft.stops[index][2]]
	else:
		draft.stops.append([int(pt.x), int(pt.y), shape])


func input(event: InputEvent) -> String:
	var action := ""
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: action = "back"
			KEY_ENTER, KEY_KP_ENTER: action = "play"
			KEY_Z: action = "redo" if event.shift_pressed else "undo"
			KEY_Y: action = "redo"
			KEY_S: action = "save" if event.ctrl_pressed else ""
	elif event is InputEventMouseButton:
		if not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and dragging >= 0:
			if paper.has_point(event.position) and start.distance_to(event.position) > 8:
				_place(event.position, dragging)
			elif start.distance_to(event.position) <= 8:
				shape = draft.stops[dragging][2]
			dragging = -1
			return ""
		if not event.pressed or dragging >= 0:
			return ""
		if paper.has_point(event.position) and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			_confirm = ""
			var i: int = _nearest(event.position)
			if shape < 0 or event.button_index == MOUSE_BUTTON_RIGHT:
				if i >= 0:
					_keep()
					draft.stops.remove_at(i)
			elif i < 0:
				_place(event.position)
			else:
				dragging = i
				start = event.position
			return ""
		if event.button_index == MOUSE_BUTTON_LEFT:
			action = hit(event.position)
	if action == "":
		return ""
	if dragging >= 0:
		dragging = -1
		return ""
	if _confirm != action:
		_confirm = ""
	if (action == "save" and not _saved.is_empty() and _saved.design != draft) \
			or (action == "load" and not _saved.is_empty() and _saved.design != draft) \
			or (action == "play" and not draft.puzzle and _resume):
		if _confirm == "":
			_confirm = action
			return ""
	_confirm = ""
	match action:
		"back": return "back"
		"share_puzzle": return "share_puzzle"
		"resume": return "load_sandbox"
		"play":
			var error := Workshop.play_error(draft)
			if error != "":
				h.show_toast(error)
				return ""
			return "puzzle_workshop" if draft.puzzle else "sandbox"
		"name": h.show_name_editor(draft.name)
		"save":
			if Workshop.save_design(Game.design_slot, draft):
				_saved = Workshop.load_design(Game.design_slot)
				h.show_toast(Loc.t("已保存到本机的设计槽 %d", "Saved to local design %d") % Game.design_slot)
			else:
				h.show_toast(Loc.t("未能保存设计", "Design could not be saved"))
		"load":
			if not _saved.is_empty():
				_keep()
				draft = _saved.design.duplicate(true)
				_refresh()
		"slot_prev", "slot_next":
			Game.design_slot = 1 + posmod(Game.design_slot - 1 + (-1 if action == "slot_prev" else 1), Workshop.SLOTS)
			_saved = Workshop.load_design(Game.design_slot)
		"undo": _swap(_undo, _redo)
		"redo": _swap(_redo, _undo)
		"clear":
			_keep()
			draft.stops.clear()
		"less": amount = maxi(3, amount - 1)
		"more": amount = mini(60, amount + 1)
		"random", "prev", "next":
			_keep()
			if action != "random":
				var index := posmod(CityMaps.index_of(draft.city) + (-1 if action == "prev" else 1), CityMaps.all().size())
				draft.erase("terrain")
				draft.city = CityMaps.all()[index].id
				_refresh()
			_salt += 1
			draft.stops = Workshop.generate(draft.city, amount, _salt, draft.get("terrain", {}))
		"sandbox", "puzzle":
			if draft.puzzle != (action == "puzzle"):
				_keep()
				draft.puzzle = action == "puzzle"
				draft.unlimited = not draft.puzzle
			tab = 0
		"settings": tab = 0
		"stock": tab = 1
		"limit":
			_keep()
			draft.unlimited = not draft.unlimited
		_:
			if action.begins_with("shape_"):
				shape = int(action.trim_prefix("shape_"))
			elif action.begins_with("rule_"):
				_keep()
				draft.rule = action.trim_prefix("rule_")
			elif action.left(1) in ["+", "-"]:
				var key := action.substr(1)
				var limits: Array = Workshop.LIMITS[key]
				_keep()
				draft[key] = clampi(draft[key] + (1 if action[0] == "+" else -1) * limits[2], limits[0], limits[1])
	return ""


func draw(size: Vector2) -> void:
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	var stack := narrow()
	var k := minf(vp.x / 1480, vp.y / 2480)
	var anchor := (vp - Vector2(1480, 2480) * k) * 0.5
	_pick_radius = 25.0
	if stack:
		region(anchor - Vector2(54, 0) * k, k)
	button("back", r(106, 43, 168, 84), Loc.t("返回", "Back"))
	label(Loc.t("线路工坊", "Workshop"), r(318, 32, 390, 104), 54)
	button("name", r(718, 43, 412, 84), draft.name if draft.name != "" else Loc.t("给设计命名", "Name design"), false, 26)
	if draft.puzzle:
		button("share_puzzle", r(1150, 43, 332, 84), Loc.t("校验并分享", "Verify & share"), true, 26, TEAL)
	elif _resume:
		button("resume", r(1150, 43, 332, 84), Loc.t("继续上次沙盒", "Resume sandbox"), true, 26, TEAL)
	if not stack:
		_kind()
	rule(106, 154, 1482 if stack else 2294)
	chevron("prev", r(106, 177, 76, 76), false)
	center(net.level.title, r(190, 174, 292, 79), 34, TEAL)
	chevron("next", r(488, 177, 76, 76), true)
	button("less", r(644, 177, 76, 76), "−")
	center(str(amount), r(716, 177, 85, 76), 29)
	button("more", r(800, 177, 76, 76), "+")
	button("random", r(890, 177, 182, 76), Loc.t("随机布站", "Shuffle"), false, 25)
	button("clear", r(1086, 177, 120, 76), Loc.t("清空", "Clear"), false, 24)
	button("undo", r(1220, 177, 124, 76), Loc.t("撤销", "Undo"), false, 24)
	button("redo", r(1358, 177, 124, 76), Loc.t("重做", "Redo"), false, 24)
	_map()
	if stack:
		paper = _space * paper
		_pick_radius = 25.0 * k
		finish_region()
		var f := k * 1.1
		region(anchor + Vector2(740, 1174) * k - Vector2(1912, 0) * f, f)
		_kind()
	button("settings", r(1530, 177, 370, 76), Loc.t("客流与规则", "Flow & rules"), tab == 0)
	button("stock", r(1920, 177, 374, 76), Loc.t("建设资源", "Resources"), tab == 1)
	if tab == 0:
		_rules()
	else:
		_stock()
	_files()
	if stack:
		finish_region()


func _kind() -> void:
	button("sandbox", r(1530, 43, 370, 84), Loc.t("自由沙盒", "Sandbox"), not draft.puzzle, 30, INK)
	button("puzzle", r(1920, 43, 374, 84), Loc.t("关卡编辑", "Puzzle editor"), draft.puzzle, 30, INK)


func _map() -> void:
	paper = r(106, 273, 1376, 688)
	fill(paper, WHITE, 24, FAINT)
	var scale: Vector2 = paper.size / net.level.world_size
	if _view != paper:
		_land.build(net.level, DrawUtil.rounded_rect(paper, 24), paper.position, scale)
		_view = paper
	_land.draw(h)
	var area := Rect2(paper.position + Workshop.AREA.position * scale, Workshop.AREA.size * scale)
	var frame := DrawUtil.closed(DrawUtil.rounded_rect(area, 14))
	for i in frame.size() - 1:
		h.draw_dashed_line(frame[i], frame[i+1], Color(INK, 0.38), 2, 11)
	var key := [draft.city, draft.puzzle, draft.rule, draft.bridges, draft.tunnels, hash(draft.stops), Loc.t("中", "EN")]
	if _coverage_key != key:
		_coverage_key = key
		_coverage = Workshop.coverage(draft, net.level)
	var hover := _nearest(mouse)
	for i in draft.stops.size():
		var stop: Array = draft.stops[i]
		var pos := _pos(stop)
		if i == dragging or i == hover:
			h.draw_circle(pos, 24, Color(GOLD if shape >= 0 else RED, 0.42), true, -1, true)
		if not _coverage.is_empty():
			var group: int = _coverage.groups[i]
			var ink: Color = [TEAL, RED, Color("#6B5794"), Color("#AC6205")][group % 4]
			h.draw_arc(pos, 22, 0, TAU, 40, ink, 4, true)
			center(str(group + 1), Rect2(pos + Vector2(16, -39), Vector2(40, 34)), 22, ink)
		station_icon(pos, stop[2], 14)
	if paper.has_point(mouse) and shape >= 0 and (hover == -1 or dragging >= 0):
		var valid := Workshop.site_error(net, draft.stops, _point(mouse), dragging).is_empty()
		station_icon(mouse, draft.stops[dragging][2] if dragging >= 0 else shape, 16, TEAL if valid else RED)
	fill(r(130, 294, 208, 63), WHITE, 20)
	center(Loc.t("%d 座车站", "%d stations") % draft.stops.size(), r(130, 294, 208, 63), 26, TEAL)
	for i in Shape.Kind.size():
		var rect := r(106 + i * 100, 986, 89, 82)
		hits["shape_%d" % i] = rect
		fill(rect, TEAL if i == shape else (MINT if rect.has_point(mouse) else WHITE), 17, FAINT)
		station_icon(rect.get_center(), i, 18, WHITE if i == shape else INK, TEAL if i == shape else WHITE)
	button("shape_-1", r(1306, 986, 176, 82), Loc.t("橡皮擦", "Erase"), shape < 0, 28, RED)
	var hint := Loc.t("点空地设站，拖动改位置，点已有站吸取形状。换城市会重新布站，可撤销。", "Tap land to add. Drag to move. Tap a stop to sample. Changing city reshuffles stops. Undo to restore.")
	if not _coverage.is_empty():
		label(_coverage.message, r(106, 1101, 1376, 72), 28, RED)
		return
	if shape == -1:
		hint = Loc.t("点选车站删除。选择任意形状可退出橡皮擦。", "Tap a station to erase it. Select a shape to exit.")
	body(hint, r(106, 1101, 1376, 72), 25)


func _step(key: String, title: String, y: int) -> void:
	label(title, r(1540, y, 425, 65), 27)
	button("-" + key, r(1986, y, 88, 65), "−")
	center(str(draft[key]), r(2074, y, 130, 65), 29, TEAL)
	button("+" + key, r(2204, y, 88, 65), "+")


func _rules() -> void:
	_step("flow", Loc.t("每分钟乘客", "Riders per minute"), 286)
	if draft.puzzle:
		_step("time", Loc.t("时限（秒）", "Time limit (s)"), 368)
		_step("goal", Loc.t("送达目标", "Delivery target"), 450)
		for i in Workshop.RULES.size():
			var key: String = Workshop.RULES[i]
			var names: Array = Workshop.LABELS[i]
			button("rule_" + key, r(1530 + i % 3 * 258, 545 + i / 3 * 86, 248, 74),
				Loc.t(names[0], names[1]), draft.rule == key, 24)
		var brief: Array = Workshop.BRIEFS[Workshop.RULES.find(draft.rule)]
		body(Loc.t(brief[0], brief[1]), r(1540, 735, 744, 106), 26, INK)
		label(Loc.t("提前 10 秒得二星，提前 24 秒得三星。", "Finish 10s early for two stars or 24s for three.") if draft.rule == "free" else Loc.t("所有关卡需保持全网通车 8 秒。", "Keep the whole network connected for 8s."), r(1540, 836, 744, 52), 24, TEAL)
	else:
		button("limit", r(1530, 402, 764, 85), Loc.t("建设资源无限", "Unlimited supply") if draft.unlimited else Loc.t("使用自定资源", "Use fixed supply"), draft.unlimited, 29)
		var tips := [
			Loc.t("从空地图起步或先排好车站，运营中仍可加站。", "Start blank or plan your stops. Add more during play."),
			Loc.t("把客流调为 0，专心画图。没有周奖励或拥堵判负。", "Set flow to zero for design only. No weekly offers or overload losses."),
			Loc.t("保留禁建和桥隧规则。试玩不计分，也不解锁成就。", "Terrain still matters. No ranks or achievements in the workshop."),
		]
		for i in 3:
			dot(at(1556, 554 + i * 110), 10, TEAL)
			body(tips[i], r(1590, 532 + i * 110, 691, 104), 25)


func _stock() -> void:
	if not draft.puzzle:
		button("limit", r(1530, 274, 764, 69), Loc.t("无限供应  ·  点击改为限量", "Unlimited  ·  Tap for fixed stock") if draft.unlimited else Loc.t("限量供应  ·  点击改为无限", "Fixed supply  ·  Tap for unlimited"), draft.unlimited, 25)
		if draft.unlimited:
			body(Loc.t("无限供应时可任意铺线、架桥、穿山和加车。每列车仍最多加挂 3 节车厢。", "Unlimited routes, works and vehicles. Each train still takes at most three extra carriages."),
				r(1540, 405, 740, 270), 28)
			return
	for i in ITEMS.size():
		_step(ITEMS[i][0], Loc.t(ITEMS[i][1], ITEMS[i][2]), (288 if draft.puzzle else 357) + i * 75)


func _files() -> void:
	rule(1530, 903, 2294)
	chevron("slot_prev", r(1530, 922, 74, 74), false)
	var name := Loc.t("空", "Empty")
	if not _saved.is_empty():
		var d: Dictionary = _saved.design
		name = d.name if d.name != "" else Workshop.source(d).display_name()
		name += "  ·  %d" % d.stops.size()
	center(Loc.t("设计 %d  /  %s", "Slot %d  /  %s") % [Game.design_slot, name], r(1608, 922, 594, 74), 26)
	chevron("slot_next", r(2220, 922, 74, 74), true)
	button("save", r(1530, 1018, 184, 84), Loc.t("保存", "Save"), _confirm == "save", 27, RED)
	if not _saved.is_empty():
		button("load", r(1728, 1018, 184, 84), Loc.t("读取", "Load"), _confirm == "load", 27, RED)
	button("play", r(1926, 1018, 368, 84), Loc.t("试玩关卡", "Test puzzle") if draft.puzzle else Loc.t("进入沙盒", "Play sandbox"), true, 29, RED if _confirm == "play" else TEAL)
	var warning := Loc.t("设计与续局独立，仅存本机。", "Designs and runs are saved separately on this device.")
	match _confirm:
		"save": warning = Loc.t("再次点击保存，覆盖这份设计。", "Tap Save again to overwrite this design.")
		"load": warning = Loc.t("再次点击读取，替换草稿。", "Tap Load again to replace the draft.")
		"play": warning = Loc.t("再次点击进入，新进度将替换上次沙盒续局。", "Tap again to start a new run and replace the sandbox save.")
	center(warning, r(1530, 1114, 764, 54), 22, MUTED if _confirm == "" else RED)
