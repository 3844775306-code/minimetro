extends "res://ui/transit_panel.gd"
## 线路图旁的年代轴也充当历史节点选择器。只有明确确认后，回退才会更新续局。
const Book := preload("res://data/campaigns.gd")
const District := preload("res://sim/districts.gd")
const Events := preload("res://sim/city_events.gd")
const TINTS := [Color("#146F73"), Color("#B35A26"), Color("#62509D")]
var active := false
var resume := false
var city: CityMap
var sim: Simulation
var selected := 0
var confirm := -1
var live := {}
var archive := {}
var feedback := ""
var _ink := preload("res://view/terrain_ink.gd").new()
var _rect := Rect2()


func open(id: String, world: Simulation = null, play_after := false) -> void:
	active = true
	feedback = ""
	hits.clear()
	resume = play_after
	sim = world
	_select(id if Book.CITIES.has(id) else "wuhan")


func _select(id: String) -> void:
	city = CityMaps.get_city(id)
	feedback = ""
	_rect = Rect2()
	confirm = -1
	live = NetworkCheckpoint.load_slot(Book.slot(id)) if sim == null else {}
	if sim == null and live.is_empty() and NetworkCheckpoint.slot_exists(Book.slot(id)):
		feedback = Loc.t("续局不可用。请检查版本或重访历史节点。", "Run unavailable. Check version or revisit a checkpoint.")
	archive.clear()
	for i in 3:
		var data := NetworkCheckpoint.load_slot(Book.slot(id, i))
		if not data.is_empty() and data.city == id and data.mode == "campaign" and data.story.phase == i:
			archive[i] = data
	selected = sim.story.phase if sim != null else int(live.story.phase) if not live.is_empty() else 0


func _primary() -> String:
	if confirm >= 0:
		return "restore"
	if sim == null:
		return "continue" if not live.is_empty() and live.story.status != "won" else "start"
	match sim.story.status:
		"choice": return "normal"
		"clear": return "advance"
		"won": return "menu"
		"lost": return "retry"
	return "close"


func input(event: InputEvent) -> String:
	var action := ""
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		action = hit(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ENTER, KEY_KP_ENTER: action = _primary()
			KEY_LEFT, KEY_RIGHT:
				if sim == null and confirm < 0:
					var ids := Book.CITIES.keys()
					_select(ids[posmod(ids.find(city.id) + (1 if event.keycode == KEY_RIGHT else -1), ids.size())])
			KEY_ESCAPE, KEY_C:
				if confirm >= 0:
					action = "cancel"
				elif sim == null or sim.story.status == "":
					action = "close"
				elif sim.story.status in ["lost", "won"]:
					action = "menu"
	if action == "":
		return ""
	hits.clear()
	if action.begins_with("city/"):
		_select(action.get_slice("/", 1))
	elif action == "restart":
		confirm = 0
	elif action.begins_with("history/"):
		confirm = int(action.get_slice("/", 1))
	elif action == "cancel":
		confirm = -1
	else:
		return action
	return ""


func draw(size: Vector2) -> void:
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	var stack := narrow()
	if stack:
		fit_region(Vector2(1260, 2340))
	var x := 81 if not stack else 65
	var in_game := sim != null
	var status: String = sim.story.status if in_game else ""
	var home := in_game and status != ""
	button("menu" if home else "close", r(x, 46, 198, 86), Loc.t("选城", "Cities") if home else Loc.t("返回", "Back"))
	label(Loc.t("城市战役", "City campaigns"), r(x + 236, 25, 595, 118), 50)
	right(Book.limits(city.id), r(x + 707, 45, 425, 85), 26, TEAL)
	rule(x, 173, x + 1132)
	label(city.display_name() + "    /    " + Book.name_for(city.id), r(x, 194, 1132, 89), 47)
	_map(r(x, 303, 1132, 566))
	if in_game:
		_map_notes(x)
	else:
		var cleared: Dictionary = Save.get_setting("campaigns", {})
		var i := 0
		for id in Book.CITIES:
			var box := r(x + (i % 4) * 286, 896 + (i / 4) * 88, 273, 77)
			button("city/" + id, box, CityMaps.get_city(id).display_name(), city.id == id, 27, INK)
			if int(cleared.get(id, 0)) == 3:
				h.draw_circle(box.end - Vector2(18, 18), 7, GOLD, true, -1, true)
			i += 1
	if stack:
		origin.y += 1154
	var col := 1308 if not stack else 65
	var w := 1008 if not stack else 1132
	if in_game:
		_detail(col, w)
	else:
		_index(col, w)
	if not feedback.is_empty():
		var row := 775 if status == "choice" else 916 if not in_game else 934
		fill(r(col, row, w, 85), RED)
		center(feedback, r(col + 9, row+3, w - 18, 80), 25, WHITE)
	if stack:
		finish_region()
	if confirm >= 0:
		_confirm()


func _map(rect: Rect2) -> void:
	if _rect != rect:
		var level := LevelData.new()
		city.configure(level)
		_ink.build(level, DrawUtil.rounded_rect(rect, 26, 10), rect.position, rect.size / CityMaps.WORLD_SIZE)
		_rect = rect
	fill(rect, Color("#E6EAE0"), 26)
	var scale := rect.size.x / CityMaps.WORLD_SIZE.x
	for i in 24:
		for j in 12:
			h.draw_circle(rect.position + Vector2(i + 0.5, j + 0.5) * 47, 2, Color("#CED5CC"))
	_ink.draw(h)
	var sites: Array = Book.CITIES[city.id][7]
	if city.id == "wuhan":
		h.draw_dashed_line(rect.position + sites[1] * scale, rect.position + sites[4] * scale, TEAL, 5, 10)
	if sim != null:
		for line in sim.network.lines:
			var pts := PackedVector2Array()
			for pt in line.geometry.points:
				pts.append(rect.position + pt * scale)
			if pts.size() >= 2:
				h.draw_polyline(pts, line.color, 8, true)
	for i in sites.size():
		var k := 0 if i < 4 else 1 if i < 7 else 2
		var pt: Vector2 = rect.position + sites[i] * scale
		if sim != null and k > selected:
			h.draw_arc(pt, 11, 0, TAU, 32, Color(MUTED, 0.36), 3, true)
			continue
		if sim != null and i == Book.HUBS[selected]:
			h.draw_arc(pt, 31, 0, TAU, 40, GOLD, 6, true)
		h.draw_circle(pt, 22, WHITE, true, -1, true)
		h.draw_circle(pt, 18, TINTS[k], true, -1, true)
		center(str(i + 1), Rect2(pt - Vector2(18, 20), Vector2(36, 40)), 19, WHITE)
	fill(Rect2(rect.position + Vector2(22, 22), Vector2(223, 58)), INK, 12)
	center(Loc.t("分期站址", "Station plan") if sim == null else str(Book.YEARS[selected]) + "   /   0%d" % (selected + 1),
		Rect2(rect.position + Vector2(27, 22), Vector2(213, 58)), 24, WHITE)


func _index(x: int, w: int) -> void:
	var completed: int = clampi(Save.get_setting("campaigns", {}).get(city.id, 0), 0, 3)
	label(Loc.t("沿用同一张路网", "One growing network"), r(x, 37, w - 200, 96), 47)
	right("%02d  /  03" % completed, r(x + w - 187, 43, 187, 86), 32, TEAL)
	rule(x, 173, x + w)
	body(Book.pitch(city.id), r(x, 207, w, 102), 32, INK)
	h.draw_line(at(x+23, 378), at(x+23, 726), FAINT, 8)
	for i in 3:
		var y := 338 + i * 172
		dot(at(x+23, y+39), 22, TINTS[i], TINTS[i] if completed > i else PAPER)
		label(str(Book.YEARS[i]) + "    " + Book.phase(i), r(x+81, y-2, w-356, 79), 37, TINTS[i])
		label(Loc.t("%d 站通车  ·  本期送达 %d 人  ·  限时 %d 小时", "%d stops  ·  %d deliveries  ·  %d h") % [
			Book.COUNTS[i], Book.goal(city.id, i), Book.HOURS[i]], r(x+81, y+77, w-103, 59), 26, MUTED)
		if archive.has(i):
			button("history/%d" % i, r(x+w-242, y, 242, 78), Loc.t("重访节点", "Revisit"), false, 25)
	rule(x, 875, x+w)
	body(Loc.t("每期开局自动存档，发生事件时暂停等你决策。", "Each period starts with a checkpoint. Incidents pause play for your decision."),
		r(x, 902, w, 101), 26)
	var ongoing := _primary() == "continue"
	var text := Loc.t("从 1990 年出发", "Start in 1990")
	if ongoing:
		text = Loc.t("继续 %d 年的建设", "Continue in %d") % Book.YEARS[selected]
		button("restart", r(x+w-295, 1035, 295, 107), Loc.t("重新开始", "Restart"))
	button(_primary(), r(x, 1035, w - (316 if ongoing else 0), 107), text, true, 34)


func _map_notes(x: int) -> void:
	var hub: int = Book.HUBS[selected]
	var kind := District.site(sim.level, hub)
	label("#%02d   %s" % [hub + 1, District.site_name(kind)], r(x, 896, 431, 71), 34, TINTS[selected])
	right(District.site_info(kind), r(x + 439, 902, 690, 64), 26, MUTED)
	var note := Book.pitch(city.id)
	if city.id == "wuhan" and selected > 0:
		note = Loc.t("2 ↔ 5 号站为汉江轮渡码头。每岸每 6 小时发一班，每次 5 人。已有 %d 人渡江。", "Stops 2 and 5 are ferry piers. Five seats every 6 h from each bank. %d crossings.") % sim.story.crossed
	body(note, r(x, 1003, 1132, 132), 28, INK)


func _detail(x: int, w: int) -> void:
	var c := sim.story
	var title := Book.phase(selected)
	var tint: Color = TINTS[selected]
	var desc := Loc.t("接通所有站点，保持双向服务。达标并处理完事件后进入下一期。", "Serve every stop in both directions. Meet the targets and finish the incident.")
	match c.status:
		"choice":
			title = Events.title(c.incident(sim))
			tint = RED
			match c.incident(sim):
				"closure":
					desc = Loc.t("2 号站封闭。列车不停靠，暂停新增客流和超载倒计时。", "Stop 2 closes. Trains pass through. New arrivals and the overload timer pause.")
				"control":
					desc = Loc.t("一条运营线路将全线限速至 55%。可加派列车或调整交路。", "One line is restricted to 55% speed. Add trains or change their service.")
				"repair":
					desc = Loc.t("一座桥要检修，桥上限速至 45%。其余路段正常通行。", "A bridge is under repair. Trains slow to 45% on this crossing only.")
		"lost":
			title = Loc.t("本期未达标", "Period incomplete")
			tint = RED
			desc = Loc.t("已到建设期限。可以回到下方节点，调整仍未通车的区段。", "Time ran out. Revisit a checkpoint and improve the remaining links.")
			if c.failure_id >= 0:
				desc = Loc.t("%d 号站持续超载。回到历史节点，给这一段加车或增设换乘。", "Stop %d stayed overcrowded. Revisit a checkpoint and add service or a transfer.") % (c.failure_id + 1)
		"clear":
			title = Loc.t("本期目标达成", "Period complete")
			desc = Loc.t("下一期开放 3 站，追加 12 金和 1 列车。既有路网、列车和乘客继续运营。", "Next period adds 3 stops, 12 coins and 1 train. Your network and riders carry over.")
		"won":
			title = Loc.t("三期全部完成", "Campaign complete")
			desc = Loc.t("这张网累计送达 %d 人，满意度 %d%%。可以重访任一历史节点。", "%d passengers delivered with %d%% satisfaction. Revisit any period.") % [sim.delivered, sim.ops.satisfaction()]
		_:
			if sim.city.events.active != "":
				desc = sim.city.events.headline(sim.elapsed)
			elif c.decision < 0:
				desc = Loc.t("保持双向通车。本期第 18 小时将有运营事件，届时自动暂停。", "Serve every stop both ways. An incident will pause play in hour 18.")
	label(title, r(x, 39, w-290, 95), 47, tint)
	right(Loc.t("剩 %d 小时", "%d h left") % c.remaining(sim), r(x+w-282, 50, 282, 71), 30)
	rule(x, 173, x+w)
	body(desc, r(x, 205, w, 140), 32, INK)
	var goals := [
		[Loc.t("双向通车", "Connected stops"), c.linked, Book.COUNTS[selected]],
		[Loc.t("本期送达", "Period deliveries"), sim.delivered - c.initial, Book.goal(city.id, selected)],
		[Loc.t("到达 %d 号站", "Arrivals at stop %d") % (Book.HUBS[selected] + 1), c.visits, Book.VISITS[selected]],
	]
	for i in goals.size():
		var g: Array = goals[i]
		var y := 365 + i * 123
		label(g[0], r(x, y, w-270, 64), 31)
		right("%d  /  %d" % [g[1],g[2]], r(x+w-254, y, 254, 64), 32, TEAL)
		fill(r(x, y+80, w, 10), FAINT, 5)
		if g[1] > 0:
			fill(r(x, y+80, w * minf(1.0, float(g[1])/g[2]), 10), TEAL, 5)
	if c.status == "choice":
		label(Loc.t("应急预算  ·  持有 %d 金", "Emergency budget  ·  %d coins") % sim.coins, r(x, 765, w, 85), 32, INK)
		button("normal", r(x, 884, w, 105), Loc.t("常规处理   ·   22 小时   ·   免费", "Standard   ·   22 h   ·   free"), true, 31, INK)
		if sim.coins >= c.COST:
			button("quick", r(x, 1014, w, 107), Loc.t("加急处理   ·   5 小时   ·   10 金", "Expedite   ·   5 h   ·   10 coins"), true, 31)
		else:
			center(Loc.t("加急需要 10 金", "Need 10 coins to expedite"), r(x, 1014, w, 107), 28, MUTED)
		return
	label(Loc.t("回到历史节点", "Restore a checkpoint"), r(x, 745, w, 68), 26, MUTED)
	for i in 3:
		var box := r(x + i * (w+18)/3.0, 830, (w-36)/3.0, 88)
		if archive.has(i):
			button("history/%d" % i, box, str(Book.YEARS[i]), false, 31)
		else:
			fill(box, Color(FAINT, 0.46))
			center(str(Book.YEARS[i]), box, 31, MUTED)
	var call_to_action := Loc.t("回到地图", "Return to map")
	match c.status:
		"lost": call_to_action = Loc.t("重试本期", "Retry this period")
		"clear": call_to_action = Loc.t("进入 %d 年", "Continue to %d") % Book.YEARS[selected+1]
		"won": call_to_action = Loc.t("选择下一座城市", "Choose a city")
	button(_primary(), r(x, 1035, w, 107), call_to_action, true, 33, tint)


func _confirm() -> void:
	hits.clear()
	mask_screen()
	fit_region(Vector2(1220, 709))
	fill(r(64, 67, 1092, 575), PAPER, 36)
	label(Loc.t("回到 %d 年？", "Return to %d?") % Book.YEARS[confirm], r(140, 120, 940, 111), 50)
	body(Loc.t("将用当期开局的路网替换当前续局。已解锁的历史节点和通关记录会保留。", "This replaces the current run with the chosen checkpoint. Unlocked periods and completion records stay available."),
		r(140, 261, 940, 154), 32)
	button("cancel", r(140, 480, 366, 101), Loc.t("取消", "Cancel"))
	button("restore", r(530, 480, 552, 101), Loc.t("确认回退", "Restore checkpoint"), true, 32, INK)
	finish_region()
