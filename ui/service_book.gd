extends "res://ui/transit_panel.gd"
## 解谜选关与成就收藏。选中的客流、目标星级只改变阅读与目标提示，不修改关卡。
const Milestones := preload("res://sim/milestones.gd")
const Diagram := preload("res://ui/service_diagram.gd")
var puzzle_index := 0
var wave_index := 0
var tier := 0
var legacy_records := false
var city_goals := false
var _selected := ["first", "paper"]
var _diagram := Diagram.new()
var _missions := {}
var _cities_cache := {}


func has_old_records() -> bool:
	return not Save.get_setting("legacy_puzzle_stars", {}).is_empty() or not Save.get_setting("legacy_puzzle_best", {}).is_empty()


func select_puzzle(index: int) -> void:
	puzzle_index = posmod(index, DispatchPuzzles.IDS.size())
	wave_index = 0
	var scores: Dictionary = Save.get_setting("puzzle_stars", {})
	tier = clampi(int(scores.get(DispatchPuzzles.IDS[puzzle_index], 0)), 0, 2)


func handle_book(action: String) -> bool:
	if action.begins_with("level/"):
		select_puzzle(int(action.get_slice("/", 1)))
	elif action.begins_with("wave/"):
		wave_index = int(action.get_slice("/", 1))
	elif action.begins_with("star/"):
		tier = int(action.get_slice("/", 1))
	elif action.begins_with("badge/"):
		_selected[int(city_goals)] = action.get_slice("/", 1)
	elif action in ["puzzles_next", "puzzles_prev"]:
		select_puzzle(puzzle_index + (1 if action == "puzzles_next" else -1))
	elif action in ["medal_next", "medal_prev"]:
		var keys := Milestones.CITIES.keys() if city_goals else Milestones.GOALS.keys()
		var i := keys.find(_selected[int(city_goals)])
		_selected[int(city_goals)] = keys[posmod(i + (1 if action == "medal_next" else -1), keys.size())]
	else:
		return false
	return true


func _puzzles() -> void:
	var tall := narrow()
	var bg := rail_layout(Vector2(2400, 1350), Vector2(900, 1840))
	h.draw_rect(bg, PAPER)
	var heading := Loc.t("调度解谜", "Puzzles")
	if legacy_records:
		heading = Loc.t("旧版成绩", "Old records")
	nav_back(heading, 900 if tall else 2400)
	tool_button("builder", r(675, 11, 199, 90) if tall else r(2052, 20, 268, 100), "edit", Loc.t("自制关卡", "Editor"), false, 29)
	if has_old_records():
		var caption := Loc.t("本版成绩", "Current") if legacy_records else Loc.t("旧版成绩", "Records")
		tool_button("toggle_records", r(461, 11, 206, 90) if tall else r(1743, 20, 271, 100), "clock", caption, false, 28)
	var prefix := "legacy_" if legacy_records else ""
	var ratings: Dictionary = Save.get_setting(prefix + "puzzle_stars", {})
	var times: Dictionary = Save.get_setting(prefix + "puzzle_best", {})
	if _missions.is_empty():
		for id in DispatchPuzzles.IDS:
			_missions[id] = DispatchPuzzles.new(id)
	var m: DispatchPuzzles = _missions[DispatchPuzzles.IDS[puzzle_index]]
	var record := Loc.t("未通关", "Uncleared")
	if times.has(m.id):
		record = Loc.t("最快 %.1f 秒", "Best %.1f s") % times[m.id]
	elif ratings.has(m.id):
		record = Loc.t("已通关", "Cleared")
	_level_track(ratings, tall)
	var kicker := Loc.t("第 %02d 关", "Puzzle %02d") % (puzzle_index+1)
	var score := int(ratings.get(m.id, 0))
	var map := r(44, 605, 812, 406) if tall else r(1035, 383, 1280, 640)
	var left := 47 if tall else 86
	var span := 804 if tall else 848
	var top := 360 if tall else 391
	face(kicker, r(left, top, 370, 58), 29, TEAL)
	trailing(record, r(left+span-304, top, 304, 58), 28, MUTED)
	stars(at(left+span-399, top + 29), score, 21)
	face(m.title(), r(left-4, top+57, span, 89 if tall else 128), 62 if tall else 81)
	paragraph(m.brief(), r(left, top + (154 if tall else 203), span, 88 if tall else 152), 29 if tall else 35, MUTED)
	_diagram.draw(self, map, m, wave_index)
	_resources(m, map, tall)
	_wave_row(m, tall)
	var metrics := r(left, 1307 if tall else 767, span, 127)
	var items := [[Loc.t("有效送达", "Valid trips"), Loc.t("%d 人", "%d") % m.spec.goal]]
	if m.quota > 0:
		items.append([Loc.t("其中定向", "Directed"), Loc.t("%d 人", "%d") % m.quota])
	items.append([Loc.t("持续通车", "Connected"), Loc.t("%d 秒", "%d s") % int(DispatchPuzzles.HOLD)])
	var cell: float = metrics.size.x / items.size()
	rule(left, metrics.position.y - 7, left + span)
	for i in items.size():
		var x := metrics.position.x + cell*i
		if i > 0:
			h.draw_line(Vector2(x, metrics.position.y+27), Vector2(x, metrics.end.y-10), FAINT, 2.0)
		mid(items[i][0], Rect2(x+4, metrics.position.y+7, cell-8, 51), 28, MUTED, false)
		mid(items[i][1], Rect2(x+4, metrics.position.y+57, cell-8, 69), 41)
	var times_y := 1455 if tall else 926
	var limits := [m.spec.time, m.awards[0], m.awards[1]]
	face(Loc.t("目标时限", "Target time"), r(left, times_y, 323, 56), 29)
	var hint := Loc.t("通关上限 %d 秒", "Time limit %d s") % m.spec.time
	if legacy_records:
		hint = Loc.t("仅成绩为旧版，挑战使用本版规则", "Old record, current rules")
	trailing(hint, r(left + 290, times_y, span-290, 56), 24, MUTED)
	var wide := (span-28) / 3.0
	for i in 3:
		var box := r(left + i*(wide+14), times_y+70, wide, 103)
		hits["star/%d" % i] = box
		var active := tier == i
		fill(box, INK if active else MINT if box.has_point(mouse) else WHITE, 16, FAINT if not active else INK)
		for j in i+1:
			star(box.position + Vector2(65 + (j-i*0.5)*37, 52), 16, GOLD)
		mid(Loc.t("%d 秒", "%d s") % limits[i], box.grow_individual(-118, 0, -12, 0), 32, WHITE if active else INK)
	action_button(m.id, r(left, 1662 if tall else 1151, span, 120), Loc.t("进入布线", "Start planning"), false, 37)
	finish_region()


func _level_track(scores: Dictionary, tall: bool) -> void:
	var cols := 6 if tall else 12
	var step := 137.0 if tall else 187.0
	var first := at(108, 180) if tall else at(171, 214)
	for i in DispatchPuzzles.IDS.size():
		var id: String = DispatchPuzzles.IDS[i]
		var p := first + Vector2(step * (i % cols), 110 * (i/cols))
		var selected := i == puzzle_index
		var key := "level/%d" % i
		var box := Rect2(p - Vector2(step*0.48, 47), Vector2(step*0.96, 104 if tall else 166))
		hits[key] = box
		if i % cols != cols-1:
			h.draw_line(p, p+Vector2(step,0), FAINT, 6, true)
		var hot := box.has_point(mouse)
		if selected:
			h.draw_circle(p, 45, MINT, true, -1, true)
		h.draw_circle(p, 37 if selected else 32, TEAL if selected else MINT if hot else WHITE, true, -1, true)
		if not selected:
			h.draw_arc(p, 32, 0, TAU, 48, TEAL if hot else FAINT, 3, true)
		mid("%02d" % (i+1), Rect2(p-Vector2(34,32),Vector2(68,64)), 30, WHITE if selected else INK)
		if not tall:
			var m: DispatchPuzzles = _missions[id]
			mid(m.title(), Rect2(p + Vector2(-88,47),Vector2(176,49)), 28, TEAL if selected else INK, selected)
		var stars_won := int(scores.get(id, 0))
		if stars_won > 0:
			stars(p + Vector2(-27, 49 if tall else 114), stars_won, 11)
	if not tall:
		rule(80, 355, 2320)


func _resources(m: DispatchPuzzles, map: Rect2, tall: bool) -> void:
	var tokens := []
	for k in ["lines", "trains", "bridges", "tunnels", "express", "carriages", "hubs"]:
		var stock := int(m.spec.get(k, 0))
		if stock > 0:
			var caption: String = {
				"lines": Loc.t("线", "Lines"), "trains": Loc.t("列车", "Trains"),
				"bridges": Loc.t("桥", "Bridges"), "tunnels": Loc.t("隧道", "Tunnels"),
				"express": Loc.t("快车", "Express"), "carriages": Loc.t("车厢", "Cars"), "hubs": Loc.t("枢纽", "Hubs")
			}[k]
			tokens.append("%s %d" % [caption, stock])
	var name := "   /   ".join(tokens)
	var w := minf(map.size.x - 40, font.get_string_size(name,HORIZONTAL_ALIGNMENT_LEFT,-1,28).x + 131)
	var tag := Rect2(map.position + Vector2(16,11), Vector2(w, 58 if tall else 67))
	fill(tag, INK, 13)
	glyph("route", Vector2(tag.position.x + 37,tag.get_center().y), 36, BRIGHT)
	face(name, tag.grow_individual(-79, 0, -21, 0), 25 if tall else 28, WHITE, false)


func _wave_row(m: DispatchPuzzles, tall: bool) -> void:
	var area := r(44, 1024, 812, 255) if tall else r(1035, 1042, 1280, 232)
	if m.waves.is_empty():
		fill(area, MINT, 20)
		glyph("map", area.position + Vector2(85,area.size.y/2), 74, TEAL)
		face(Loc.t("先布线，再发车", "Plan before departure"), area.grow_individual(-165, -22, -25, -134), 36)
		paragraph(Loc.t("开局暂停，开始调度后计时。满足线路条件后，送达的乘客才计入目标。", "Start paused. The clock runs when service starts. Trips count only after route requirements are met."),
			area.grow_individual(-165,-112,-33,-20), 28)
		return
	face(Loc.t("定向客流", "Rider groups"), area.grow_individual(0, 0, -501, -158), 34)
	trailing(Loc.t("虚线表示乘客去向", "Dashes show demand"), area.grow_individual(-345, 0, 0, -158), 26, MUTED)
	var w := (area.size.x+14) / m.waves.size()
	for i in m.waves.size():
		var row: Array = m.waves[i]
		var box := Rect2(area.position.x + w*i, area.end.y-155, w-14, 155)
		hits["wave/%d" % i] = box
		var chosen := wave_index == i
		fill(box, INK if chosen else MINT if box.has_point(mouse) else WHITE, 16, INK if chosen else FAINT)
		var center_point := box.get_center()
		mid(time_string(row[0]), box.grow_individual(-6, -5, -6, -96), 30, BRIGHT if chosen else TEAL)
		mid("%02d → %02d" % [row[1]+1, row[2]+1], box.grow_individual(-5, -56, -5, -52), 31, WHITE if chosen else INK)
		mid(Loc.t("%d 人", "%d riders") % row[3], Rect2(center_point.x - 82, box.end.y - 54, 164, 49), 25, LIGHT if chosen else MUTED, false)


## 收藏页上的图章与实际勋章共用同一组阈值。四种底色对应未获星、铜、银和金。
const _METALS := [Color("#CCD9D1"), Color("#F0A56C"), Color("#BBE4D9"), Color("#F6C45F")]
const _SHADOWS := [Color("#7D9996"), Color("#B05E37"), Color("#508D83"), Color("#B36E29")]


func _emblem(p: Vector2, radius: float, key: String, rank: int) -> void:
	var metal: Color = _METALS[rank]
	var edge: Color = _SHADOWS[rank]
	var center := INK if rank in [1, 2] else Color("#614119") if rank == 3 else Color("#4D6A6C")
	h.draw_circle(p + Vector2.DOWN * radius * 0.06, radius * 1.023, center, true, -1, true)
	h.draw_circle(p, radius * 1.02, center, true, -1, true)
	var rim := PackedVector2Array()
	var colors := PackedColorArray()
	var steps := 80 if radius > 100 else 40
	for j in steps:
		var dir := Vector2.from_angle(j*TAU/steps)
		var fraction := 0.5 + 0.5 * dir.dot(Vector2(0.52,0.854))
		rim.append(p + dir*radius)
		colors.append(Color("#FFF5D2").lerp(metal, fraction*2) if fraction < 0.5 else metal.lerp(edge, 2*fraction-1))
	h.draw_polygon(rim, colors)
	var count := 48 if radius > 100 else 32
	var ticks := PackedVector2Array()
	for j in count:
		var ray := Vector2.from_angle(j*TAU/count)*radius
		ticks.append(p + ray*0.95)
		ticks.append(p + ray*(0.85 if j%4 == 0 else 0.90))
	h.draw_multiline(ticks, Color(center, 0.78), maxf(1.3, radius*0.017), true)
	h.draw_circle(p, radius * 0.81, center, true, -1, true)
	h.draw_arc(p, radius*0.75, 0, TAU, steps, metal, maxf(1.4,radius*0.012), true)
	var symbol: String = Style.MEDAL_ICONS[key]
	glyph(symbol, p - Vector2.DOWN*radius*0.145, radius*1.02, metal)
	for i in 3:
		var pos := p + Vector2((i-1)*0.275, 0.48-abs(i-1)*0.065)*radius
		if i < rank:
			star(pos, 0.135*radius, Color("#FFE09A"))
		else:
			glyph("star", pos, 0.237*radius, metal)


func _honors() -> void:
	var best: Dictionary = Save.get_setting("honors", {})
	var goals: Dictionary = Milestones.CITIES if city_goals else Milestones.GOALS
	var complete := Milestones.total(best, goals)
	var tall := narrow()
	var bg := rail_layout(Vector2(2400, 1320), Vector2(900, 1760))
	h.draw_rect(bg, PAPER)
	nav_back(Loc.t("成就手册", "Medals"), 900 if tall else 2400)
	button("awards", r(411, 12, 216, 86) if tall else r(1688, 22, 297, 94), Loc.t("运营成就", "Milestones"), not city_goals, 30, INK)
	button("challenges", r(642, 12, 226, 86) if tall else r(2005, 22, 314, 94), Loc.t("城市挑战", "City goals"), city_goals, 30, INK)
	var key: String = _selected[int(city_goals)]
	var ids := goals.keys()
	var active := ids.find(key)
	var grid := r(31, 216, 838, 688) if tall else r(70, 329, 1217, 914)
	var head := r(46, 113, 803, 100) if tall else r(96, 169, 1169, 138)
	face(Loc.t("城市挑战", "City goals") if city_goals else Loc.t("运营成就", "Milestones"), head, 36 if tall else 48)
	star(Vector2(head.end.x - 242, head.get_center().y), 28, GOLD)
	trailing(Loc.t("%d / %d 星", "%d / %d stars") % [complete, goals.size()*3], head.grow_individual(-head.size.x + 198, 0, 0, 0), 32, TEAL, true)
	if city_goals and _cities_cache.is_empty():
		for id in Milestones.CITIES:
			_cities_cache[id] = CityMaps.get_city(id)
	var cell := grid.size / Vector2(4,3)
	for i in ids.size():
		var id: String = ids[i]
		var box := Rect2(grid.position + cell * Vector2(i%4, i/4), cell).grow(-6 if tall else -12)
		var rank := Milestones.rank_for(id, int(best.get(id,0)))
		var chosen := i == active
		hits["badge/" + id] = box
		if chosen or box.has_point(mouse):
			fill(box, MINT if chosen else WHITE, 22, TEAL if chosen else FAINT, 3)
		var caption := Milestones.title(id)
		if city_goals:
			caption = _cities_cache[id].display_name()
		_emblem(box.get_center() - Vector2(0, 25 if tall else 29), 63 if tall else 86, id, rank)
		mid(caption, box.grow_individual(-6, -box.size.y + (65 if tall else 77), -6, -5), 27 if tall else 31, TEAL if chosen else INK, chosen)
	var right := r(32, 925, 836, 796) if tall else r(1344, 205, 976, 1043)
	_medal_detail(right, key, int(best.get(key, 0)), tall)
	finish_region()


func _medal_detail(box: Rect2, key: String, value: int, tall: bool) -> void:
	var limits := Milestones.targets(key)
	var rank := Milestones.rank_for(key, value)
	var cap := Milestones.next_target(key, value)
	var step := scene_progress("badge/%s" % key)
	fill(box, WHITE, 25, FAINT)
	var p := box.position
	var x := p.x + (38 if tall else 58)
	var w := box.size.x - (76 if tall else 116)
	var height := 230 if tall else 363
	var title := Milestones.title(key)
	if city_goals:
		title = "%s  /  %s" % [_cities_cache[key].display_name(), title]
	var pos := p + Vector2(146,124) if tall else p + Vector2(box.size.x * 0.5,195)
	_emblem(pos, (89.0 if tall else 148.0) * (0.96+0.04*step), key, rank)
	if tall:
		stars(p + Vector2(316, 79), rank, 28)
		face(title, Rect2(p + Vector2(287,116),Vector2(500,93)), 45)
	else:
		stars(p + Vector2(box.size.x*0.5-76, height + 35), rank, 30)
		mid(title, Rect2(x, p.y+height+84, w, 91), 56)
	var top := p.y + (226 if tall else 555)
	mid(Milestones.detail(key, value), Rect2(x,top,w,73), 31 if tall else 34, INK, false)
	var next := Loc.t("已满星", "All stars earned")
	if rank < 3:
		next = Loc.t("距%s还差 %d" % [Milestones.star_name(rank+1), cap-value], "%d more for %s" % [cap-value, Milestones.star_name(rank+1)])
	face(next, Rect2(x,top+89,w*0.65,71), 33, TEAL)
	trailing("%d / %d" % [value, cap], Rect2(x+w*0.64,top+89,w*0.36,71), 36, INK, true)
	fill(Rect2(x,top+177,w,19), FAINT, 9)
	if value > 0:
		var part := w*clampf(float(value)/cap,0,1)*(0.80+0.20*step)
		fill(Rect2(x,top+177,maxf(part,3),19), GOLD if rank == 3 else TEAL, 9)
	for i in 3:
		var col := w/3.0
		var cx := x + (i+0.5)*col
		for j in i+1:
			var mark := Vector2(cx + (j - i*0.5)*39, top+252)
			star(mark, 19, GOLD if i < rank else TEAL if i == rank else Color("#B8C5BE"))
		mid(str(limits[i]), Rect2(cx-col*0.5,top+279,col,66), 36, TEAL if i == rank else INK)
		if i > 0:
			h.draw_line(Vector2(cx-col*0.5,top+235), Vector2(cx-col*0.5,top+332), FAINT, 2)
	var foot := Rect2(x,box.end.y - (162 if tall else 112), w, 89)
	if city_goals:
		action_button("challenge_" + key, foot, Loc.t("前往%s挑战", "Play in %s") % _cities_cache[key].display_name(), false, 32)
	elif key in ["stars", "puzzles"]:
		action_button("puzzles", foot, Loc.t("前往调度解谜", "Open puzzles"), false, 32)
	else:
		var hint := Loc.t("常规运营单局最佳　·　按 I 再按 5 查看本局", "Best regular run. Press I, then 5 for progress.")
		if h.touch_active or tall:
			hint = Loc.t("常规单局最佳　·　局内点「运营 → 城市挑战」", "Best regular run. Reports → City goals")
		mid(hint, foot, 26, MUTED, false)
	if tall and city_goals:
		mid(Loc.t("常规运营中点「运营 → 城市挑战」查看进度", "Regular service. Reports → City goals"), Rect2(x,box.end.y-72,w, 59), 25, MUTED, false)
