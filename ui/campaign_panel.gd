extends "res://ui/transit_panel.gd"
## 线路图旁的年代轴也充当历史节点选择器。只有明确确认后，回退才会更新续局。
const Book := preload("res://data/campaigns.gd")
const District := preload("res://sim/districts.gd")
const Events := preload("res://sim/city_events.gd")
const TINTS := [Color("#146F73"), Color("#B35A26"), Color("#62509D")]
var active := false
var choosing := false
var _municipalities := {}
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
	choosing = false
	focus_key = ""
	if _municipalities.is_empty():
		for key in Book.CITIES:
			_municipalities[key] = CityMaps.get_city(key)
	feedback = ""
	hits.clear()
	resume = play_after
	sim = world
	_select(id if Book.CITIES.has(id) else "wuhan")


func _select(id: String) -> void:
	city = _municipalities[id]
	feedback = ""
	_rect = Rect2()
	confirm = -1
	live = NetworkCheckpoint.load_slot(Book.slot(id)) if sim == null else {}
	if not live.is_empty() and (live.city != id or live.mode != "campaign" or not live.has("story")):
		live = {}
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


func _cycle(step: int) -> void:
	var ids := Book.CITIES.keys()
	_select(ids[posmod(ids.find(city.id) + step, ids.size())])


func input(event: InputEvent) -> String:
	var action := ""
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		focus_key = ""
		action = hit(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		action = nav_key(event)
		if action == "@focus":
			return ""
		if action == "":
			match event.keycode:
				KEY_ENTER, KEY_KP_ENTER:
					action = "city/" + city.id if choosing else _primary()
				KEY_LEFT, KEY_RIGHT:
					if sim == null and confirm < 0:
						_cycle(1 if event.keycode == KEY_RIGHT else -1)
				KEY_1, KEY_2, KEY_3:
					if sim == null and confirm < 0 and not choosing:
						action = "era/%d" % (event.keycode - KEY_1)
				KEY_ESCAPE, KEY_C:
					if confirm >= 0:
						action = "cancel"
					elif choosing:
						action = "cities"
					elif sim == null or sim.story.status == "":
						action = "close"
					elif sim.story.status in ["lost", "won"]:
						action = "menu"
	if action == "":
		return ""
	hits.clear()
	focus_key = ""
	if action == "cities":
		choosing = not choosing
	elif action in ["next", "prev"]:
		_cycle(1 if action == "next" else -1)
	elif action.begins_with("city/"):
		choosing = false
		_select(action.get_slice("/", 1))
	elif action.begins_with("era/"):
		selected = int(action.get_slice("/", 1))
	elif action == "restart" or (action == "start" and not live.is_empty()):
		confirm = 0
		focus_key = "cancel"
	elif action.begins_with("history/"):
		confirm = int(action.get_slice("/", 1))
		focus_key = "cancel"
	elif action == "cancel":
		confirm = -1
	else:
		return action
	return ""


func draw(size: Vector2) -> void:
	begin(size)
	var tall := narrow()
	if sim == null:
		var bg := rail_layout(Vector2(2400, 1320), Vector2(900, 1690))
		h.draw_rect(bg, PAPER)
		if choosing:
			_gallery(tall)
		else:
			_overview(tall, bg)
		finish_region()
	else:
		_live_view(tall)
	if confirm >= 0:
		_confirm()
	focus_frame()


func _gallery(tall: bool) -> void:
	nav_back(Loc.t("切换城市", "Choose city"), 900 if tall else 2400, "cities", Loc.t("返回战役", "Campaign"))
	var cols := 2 if tall else 4
	var grid := r(31, 140, 838, 1506) if tall else r(78, 188, 2244, 1070)
	var span := grid.size / Vector2(cols, 6 if tall else 3)
	var cleared: Dictionary = Save.get_setting("campaigns", {})
	var ids := Book.CITIES.keys()
	for i in ids.size():
		var id: String = ids[i]
		var model: CityMap = _municipalities[id]
		var box := Rect2(grid.position + span * Vector2(i % cols, i / cols), span).grow(-8 if tall else -14)
		var key := "city/" + id
		hits[key] = box
		var picked := city.id == id
		fill(box, MINT if picked or box.has_point(mouse) else WHITE, 18, TEAL if picked else FAINT, 4 if picked else 2)
		var inset := 20 if tall else 26
		var t := box.position + Vector2(inset, 11)
		title_face(model.display_name(), Rect2(t, Vector2(box.size.x - 174, 63)), 35 if tall else 40)
		var record := clampi(int(cleared.get(id, 0)), 0, 3)
		for j in 3:
			var at_point := Vector2(box.end.x - 94 + j * 29, t.y + 34)
			if j < record:
				h.draw_circle(at_point, 10, TEAL, true, -1, true)
			else:
				h.draw_arc(at_point, 9, 0, TAU, 24, MUTED, 2, true)
		if not tall:
			face(Book.name_for(id), Rect2(t + Vector2(0, 59), Vector2(box.size.x - 70, 57)), 27, MUTED, false)
		var w := box.size.x - 2.0 * inset
		Style.city_art(h, id, Rect2(box.position.x + inset, box.end.y - w/3.0 - inset, w, w/3.0))


func _overview(tall: bool, bg: Rect2) -> void:
	var width := 900 if tall else 2400
	nav_back(Loc.t("城市战役", "Campaign"), width, "close")
	var right_x := width - (25 if tall else 70)
	var index := Book.CITIES.keys().find(city.id)
	tool_button("cities", r(right_x - (432 if tall else 634), 19, 195 if tall else 255, 84 if tall else 106), "grid", Loc.t("切换城市", "Cities"), false, 27 if tall else 32)
	tool_button("prev", r(right_x - (234 if tall else 335), 19, 66 if tall else 98, 84 if tall else 106), "prev", "", false, 34)
	mid("%02d / %02d" % [index + 1, Book.CITIES.size()], r(right_x - (169 if tall else 239), 19, 102 if tall else 140, 84 if tall else 106), 25 if tall else 30)
	tool_button("next", r(right_x - (66 if tall else 98), 19, 66 if tall else 98, 84 if tall else 106), "next", "", false, 34)
	var total := 0
	for i in 3:
		if archive.has(i):
			total += 1
	var title := city.display_name()
	var alt := city.name_en.to_upper() if title == city.name_zh else city.name_zh
	if tall:
		face(title, r(48, 133, 378, 95), 68)
		trailing(Book.name_for(city.id), r(423, 138, 429, 91), 34, TEAL, true)
		paragraph(Book.pitch(city.id), r(52, 245, 799, 95), 31, INK)
		face(_limits(), r(54, 347, 430, 63), 26, TEAL)
		Style.city_art(h, city.id, r(482, 336, 368, 123))
	else:
		face(alt, r(93, 206, 724, 70), 32, TEAL)
		face(title, r(80, 266, 790, 171), 124)
		face(Book.name_for(city.id), r(90, 455, 721, 86), 48, INK)
		paragraph(Book.pitch(city.id), r(94, 558, 698, 138), 34, MUTED)
		glyph("route", at(116, 734), 48, TEAL)
		face(_limits(), r(163, 692, 617, 82), 31, TEAL)
		Style.city_art(h, city.id, r(80, 777, 736, 245))
	var map := r(38, 492, 824, 412) if tall else r(889, 198, 1428, 714)
	_map(map)
	_legend(map, tall)
	var y := 1010 if tall else 1061
	h.draw_rect(Rect2(bg.position.x, y, bg.size.x, bg.end.y - y), INK)
	var step := 263 if tall else 311
	var rail := at(164, 1075) if tall else at(205, 1149)
	h.draw_line(rail, rail + Vector2(2 * step, 0), Color(LIGHT, 0.56), 6, true)
	var score := clampi(Save.get_setting("campaigns", {}).get(city.id, 0), 0, 3)
	for i in 3:
		var p := rail + Vector2(step*i, 0)
		var tint := BRIGHT if selected == i else LIGHT
		var box := Rect2(p - Vector2(step * 0.47, 43), Vector2(step * 0.94, 197))
		hits["era/%d" % i] = box
		if box.has_point(mouse):
			h.draw_arc(p, 33, 0, TAU, 40, Color(WHITE, 0.6), 3, true)
		h.draw_circle(p, 24, INK, true, -1, true)
		h.draw_arc(p, 21 if selected == i else 15, 0, TAU, 36, tint, 6, true)
		if i < score:
			glyph("check", p, 28, tint)
		elif selected == i:
			h.draw_circle(p, 10, BRIGHT, true, -1, true)
		mid(str(Book.YEARS[i]), Rect2(p + Vector2(-110, 29), Vector2(220, 61)), 43, tint)
		mid(Book.phase(i), Rect2(p + Vector2(-step * 0.45, 95), Vector2(step * 0.90, 52)), 27 if tall else 28, tint, false)
	_era_actions(tall, total)


func _limits() -> String:
	var text := Book.limits(city.id)
	if int(Book.CITIES[city.id][4]) == 1:
		text = text.replace("1 bridges", "1 bridge")
	if city.start_tunnels > 0:
		text += Loc.t("  ·  %d 条隧道", "  ·  %d tunnel" if city.start_tunnels == 1 else "  ·  %d tunnels") % city.start_tunnels
	return text


func _legend(map: Rect2, tall: bool) -> void:
	var step := 167 if tall else 268
	var first := Vector2(map.position.x + 22, map.end.y + 53)
	var labels := [Loc.t("本期新增", "New"), Loc.t("前期站址", "Earlier"), Loc.t("后续站址", "Future")]
	for i in 3:
		var p := first + Vector2(step*i, 0)
		var tint: Color = [TEAL, INK, MUTED][i]
		if i == 2:
			h.draw_arc(p, 12, 0, TAU, 36, tint, 3, true)
		else:
			h.draw_circle(p, 14, tint, true, -1, true)
		face(labels[i], Rect2(p + Vector2(25,-36),Vector2(step-46,72)), 24 if tall else 29, MUTED, false)
	if city.id == "wuhan":
		var ferry := Loc.t("轮渡 02 ↔ 05", "Ferry 02 ↔ 05")
		trailing(ferry, Rect2(map.end.x - 257, first.y - 36, 251, 72), 24 if tall else 30, TEAL, true)
		h.draw_dashed_line(Vector2(map.end.x - (270 if tall else 328), first.y), Vector2(map.end.x - (192 if tall else 240), first.y), TEAL, 4, 10)
	else:
		trailing(Loc.t("枢纽  %02d 站", "Hub  %02d") % (int(Book.HUBS[selected]) + 1), Rect2(map.end.x - 279, first.y - 36, 279, 72), 25 if tall else 29, MUTED)


func _era_actions(tall: bool, total: int) -> void:
	var ongoing := _primary() == "continue"
	var current: int = int(live.story.phase) if ongoing else 0
	var preview := selected != current
	var label_a := Loc.t("阶段预览", "Preview") if preview else Loc.t("本期目标", "Objectives")
	var text := Loc.t("%s    /    %d 小时内", "%s    /    %d hours") % [label_a, Book.HOURS[selected]]
	var goals := Loc.t("%d 站双向通车，送达 %d 人", "%d stops linked, %d deliveries") % [Book.COUNTS[selected], Book.goal(city.id, selected)]
	var hub := Loc.t("其中 %d 人抵达 %02d 站", "Include %d arrivals at stop %02d") % [Book.VISITS[selected], Book.HUBS[selected] + 1]
	if not feedback.is_empty():
		hub = feedback
	var x := 56 if tall else 1067
	var y := 1263 if tall else 1095
	var wide := 788 if tall else 654
	face(text, r(x, y, wide, 53), 27, LIGHT, false)
	face(goals, r(x, y+53, wide, 74), 36 if tall else 39, WHITE)
	face(hub, r(x, y+131, wide, 52), 28, BRIGHT if feedback == "" else Style.RED_LIGHT, false)
	var cta := Loc.t("从 1990 年出发", "Start in 1990")
	if ongoing:
		cta = Loc.t("继续 %d 年的建设", "Continue in %d") % Book.YEARS[current]
	elif not live.is_empty():
		cta = Loc.t("重玩 1990 年", "Replay from 1990")
	var action := _primary()
	var action_box := r(54, 1466, 792, 105) if tall else r(1773, 1127 if total == 0 else 1090, 547, 116)
	action_button(action, action_box, cta, true, 34)
	if total > 0 or ongoing:
		var row := r(60, 1580, 780, 98) if tall else r(1780, 1211, 531, 91)
		if archive.has(selected):
			tool_button("history/%d" % selected, row, "clock", Loc.t("重访 %d 年开局", "Revisit %d") % Book.YEARS[selected], true, 28)
		elif ongoing:
			tool_button("restart", row, "undo", Loc.t("重新开始", "Restart"), true, 28)
		else:
			mid(Loc.t("选择已有节点可重访", "Select a saved year to revisit"), row, 25, LIGHT, false)


func _live_view(tall: bool) -> void:
	var bg := rail_layout(Vector2(2400, 1230), Vector2(1260, 2340))
	h.draw_rect(bg, PAPER)
	var x := 65 if tall else 81
	var status: String = sim.story.status
	var home := status != ""
	tool_button("menu" if home else "close", r(x-15, 41, 204, 98), "back",
		Loc.t("选城", "Cities") if home else Loc.t("返回", "Back"), false, 30)
	face(Loc.t("城市战役", "Campaign"), r(x + 227, 28, 417, 118), 48)
	trailing(_limits(), r(x + 665, 45, 465, 85), 26, TEAL)
	rule(x, 173, x + 1132)
	face(city.display_name() + "    /    " + Book.name_for(city.id), r(x, 192, 880, 94), 45)
	trailing(str(Book.YEARS[selected]), r(x+882, 198, 249, 86), 43, TEAL, true)
	_map(r(x, 303, 1132, 566))
	_map_notes(x)
	if tall:
		origin.y = 1154
	else:
		h.draw_line(at(1256, 52), at(1256, 1127), FAINT, 2.0)
	var col := 65 if tall else 1308
	var w := 1132 if tall else 1008
	_detail(col, w)
	if not feedback.is_empty():
		var row := 775 if status == "choice" else 934
		fill(r(col, row, w, 85), RED)
		mid(feedback, r(col + 9, row+3, w - 18, 80), 25, WHITE)
	finish_region()


func _map(rect: Rect2) -> void:
	if _rect != rect:
		var level := LevelData.new()
		city.configure(level)
		_ink.build(level, DrawUtil.rounded_rect(rect, 26, 10), rect.position, rect.size / CityMaps.WORLD_SIZE)
		_rect = rect
	fill(rect, WHITE, 26, FAINT)
	var scale := rect.size.x / CityMaps.WORLD_SIZE.x
	for i in 24:
		for j in 12:
			h.draw_circle(rect.position + Vector2(i + 0.5, j + 0.5) * 100 * scale, 1.75, Color(FAINT, 0.68))
	_ink.draw(h)
	var sites: Array = Book.CITIES[city.id][7]
	if sim != null:
		for line in sim.network.lines:
			var pts := PackedVector2Array()
			for p in line.geometry.track().points:
				pts.append(rect.position + p * scale)
			if pts.size() > 1:
				h.draw_polyline(pts, WHITE, 13, true)
				h.draw_polyline(pts, line.color, 8, true)
	if city.id == "wuhan" and (sim == null or selected > 0):
		var first: Vector2 = rect.position + sites[Book.FERRY.x] * scale
		var last: Vector2 = rect.position + sites[Book.FERRY.y] * scale
		h.draw_dashed_line(first, last, TEAL, 5.0, 11.0, true, true)
	var prior := int(Book.COUNTS[selected - 1]) if selected > 0 else 0
	var t := scene_progress("map/%s/%d" % [city.id, selected], 0.30)
	var big := rect.size.x > 1200
	var standard := 29.0 if big else 22.0
	for i in sites.size():
		var pt: Vector2 = rect.position + sites[i] * scale
		# 相邻站号（例如香港 09 / 10）等比收小，保留各自的真实地理中心。
		var radius := standard
		for j in sites.size():
			if i != j:
				var d := pt.distance_to(rect.position + sites[j] * scale)
				radius = minf(radius, (d - 10.0) * 0.5)
		if i >= Book.COUNTS[selected]:
			h.draw_circle(pt, radius * 0.6, WHITE, true, -1, true)
			h.draw_arc(pt, radius * 0.55, 0, TAU, 36, MUTED, 3, true)
			continue
		if i == Book.HUBS[selected]:
			h.draw_circle(pt, radius + 8, WHITE, true, -1, true)
			h.draw_arc(pt, radius + 6, 0, TAU, 38, GOLD, 4, true)
		var tint := TEAL if i >= prior else INK
		if i >= prior and t < 1.0:
			h.draw_arc(pt, radius + 40*t, 0, TAU, 40, Color(TEAL, 1.0-t), 5.0, true)
		h.draw_circle(pt, radius + 3, WHITE, true, -1, true)
		h.draw_circle(pt, radius, tint, true, -1, true)
		mid("%02d" % (i + 1), Rect2(pt - Vector2(radius, radius), Vector2.ONE * radius * 2), 26 if big else 20, WHITE)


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
	face(title, r(x, 39, w-290, 95), 47, tint)
	right(Loc.t("剩 %d 小时", "%d h left") % c.remaining(sim), r(x+w-282, 50, 282, 71), 30)
	rule(x, 173, x+w)
	paragraph(desc, r(x, 205, w, 140), 32, INK)
	var goals := [
		[Loc.t("双向通车", "Connected stops"), c.linked, Book.COUNTS[selected]],
		[Loc.t("本期送达", "Period deliveries"), sim.delivered - c.initial, Book.goal(city.id, selected)],
		[Loc.t("到达 %d 号站", "Arrivals at stop %d") % (Book.HUBS[selected] + 1), c.visits, Book.VISITS[selected]],
	]
	for i in goals.size():
		var g: Array = goals[i]
		var y := 365 + i * 123
		face(g[0], r(x, y, w-270, 64), 32, INK, false)
		trailing("%d  /  %d" % [g[1],g[2]], r(x+w-254, y, 254, 64), 35, TEAL if g[1] >= g[2] else RED if c.status == "lost" else INK, true)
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
	action_button(_primary(), r(x, 1035, w, 107), call_to_action, false, 34)


func _confirm() -> void:
	hits.clear()
	mask_screen()
	fit_region(Vector2(1220, 709))
	fill(r(64, 67, 1092, 575), PAPER, 36)
	face(Loc.t("回到 %d 年？", "Return to %d?") % Book.YEARS[confirm], r(140, 120, 940, 111), 50)
	body(Loc.t("将用当期开局的路网替换当前续局。已解锁的历史节点和通关记录会保留。", "This replaces the current run with the chosen checkpoint. Unlocked periods and completion records stay available."),
		r(140, 261, 940, 154), 32)
	button("cancel", r(140, 480, 366, 101), Loc.t("取消", "Cancel"))
	button("restore", r(530, 480, 552, 101), Loc.t("确认回退", "Restore checkpoint"), true, 32, INK)
	finish_region()
