extends "res://ui/transit_panel.gd"
## 主菜单、城市索引、调度室和续局页。所有操作经统一的命中表返回 Main。
const Milestones := preload("res://sim/milestones.gd")
const CampaignBook := preload("res://data/campaigns.gd")
const BRAND := preload("res://art/railweft.svg")
const INDIGO := Color("#534384")
var city_goals := false
var page := ""
var studio
var city_page := 0
var puzzle_page := 0
var legacy_records := false
var slots := {}
var _city: CityMap
var _preview: MetroNetwork
const TerrainInk := preload("res://view/terrain_ink.gd")
var _terrain := TerrainInk.new()
var _markings := BridgeLayer.Markings.new()
var _water_gaps: Array[PackedVector2Array] = []
var _thumbnails := {}
var preview_routes := false
var _preview_rect := Rect2()
var _preview_accessible := false


func reload_slots() -> void:
	slots.clear()
	for slot in ["auto", "manual"]:
		var data := NetworkCheckpoint.load_slot(slot)
		if not data.is_empty():
			slots[slot] = data


func draw(size: Vector2) -> void:
	begin(size)
	match page:
		"puzzles": _puzzles()
		"workshop": studio.draw(size)
		"honors": _honors()
		"cities": _cities()
		"resume": _resume()
		_: _home()
	if narrow() and page in ["puzzles", "honors", "cities", "resume"]:
		finish_region()


func _board(title: String, description: String, extent := Vector2(1170, 2110)) -> void:
	if not narrow():
		banner(title, description)
		return
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	fit_region(extent)
	button("back", r(45, 40, 188, 92), Loc.t("返回", "Back"))
	label(title, r(278, 32, extent.x - 323, 105), 52)
	body(description, r(48, 161, extent.x - 96, 102), 29)
	rule(45, 280, extent.x - 45)


func _home() -> void:
	if h.menu_cities.is_empty():
		return
	var city: CityMap = h.menu_cities[h.city_index]
	var config: RunConfig = h.menu_config
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	if narrow():
		_narrow_home(city, config)
		return
	h.draw_texture_rect(BRAND, r(106, 32, 334, 125), false)
	button("workshop", r(646, 52, 292, 86), Loc.t("线路工坊", "Workshop"))
	_medal_button(r(962, 52, 372, 86))
	if not slots.is_empty():
		button("resume", r(1406, 52, 316, 86), Loc.t("继续运营", "Resume"), true, 29, INK)
	button("tutorial", r(1746, 52, 310, 86), Loc.t("操作教程", "Tutorial"))
	button("settings", r(2080, 52, 214, 86), Loc.t("设置", "Settings"))
	rule(106, 184, 2294)
	_hero(city, config)
	_service(config)
	rule(106, 1020, 2294)
	_links()


func _narrow_home(city: CityMap, config: RunConfig) -> void:
	var k := minf(vp.x / 1390, vp.y / 2390)
	# 细长屏将上下多出的空间分给常用操作。命中和绘制沿用同一组矩形。
	var extra := clampf((vp.y / k - 2390) / 5.0, 0, 61)
	var anchor := (vp - Vector2(1390, 2390 + extra * 5) * k) * 0.5
	region(anchor, k)
	h.draw_texture_rect(BRAND, r(74, 23 + extra * 0.4, 340, 127), false)
	button("settings", r(1089, 42, 220, 94 + extra), Loc.t("设置", "Settings"))
	button("tutorial", r(762, 42, 309, 94 + extra), Loc.t("操作教程", "Tutorial"))
	button("workshop", r(74, 166 + extra, 358, 94 + extra), Loc.t("线路工坊", "Workshop"))
	_medal_button(r(450, 166 + extra, 500, 94 + extra))
	if not slots.is_empty():
		button("resume", r(968, 166 + extra, 341, 94 + extra), Loc.t("继续运营", "Resume"), true, 29, INK)
	else:
		button("choose_city", r(968, 166 + extra, 341, 94 + extra), Loc.t("选择城市", "Select city"))
	finish_region()
	region(anchor + Vector2(-33, 70 + extra * 2) * k, k)
	_hero(city, config)
	finish_region()
	region(anchor + Vector2(78, 1090 + extra * 2) * k - Vector2(1444, 224) * k * 1.44, k * 1.44)
	_service(config)
	finish_region()
	region(anchor, k)
	_links(true, extra)
	finish_region()


func _medal_button(rect: Rect2) -> void:
	var history: Dictionary = Save.get_setting("honors", {})
	var score := Milestones.total(history, Milestones.GOALS) + Milestones.total(history, Milestones.CITIES)
	var possible := 3 * (Milestones.GOALS.size() + Milestones.CITIES.size())
	button("honors", rect, "")
	var c := rect.get_center()
	right(Loc.t("成就", "Medals"), Rect2(rect.position, Vector2(rect.size.x * 0.43, rect.size.y)), 29)
	star(c + Vector2(10, 0), 20, GOLD)
	label("%d / %d" % [score, possible], Rect2(c + Vector2(44, -26), Vector2(rect.size.x * 0.5 - 63, 52)), 26, INK)


func _hero(city: CityMap, config: RunConfig) -> void:
	var hero := r(106, 236, 1240, 610)
	_draw_preview(city, hero)
	chevron("prev", r(124, 492, 98, 98), false)
	chevron("next", r(1230, 492, 98, 98), true)
	var city_rect := r(135, 260, 282, 72)
	hits["cities"] = city_rect
	fill(city_rect, MINT if city_rect.has_point(mouse) else WHITE, 34.0, FAINT)
	center(Loc.t("城市  %02d / %02d", "City  %02d / %02d") % [h.city_index + 1, h.menu_cities.size()],
		r(150, 260, 208, 72), 25)
	for k in 4:
		h.draw_rect(Rect2(at(369 + (k % 2) * 14, 284 + (k / 2) * 14), Vector2(10, 10)), TEAL)
	var difficulty := [Loc.t("轻松", "Easy"), Loc.t("适中", "Medium"), Loc.t("进阶", "Hard"), Loc.t("挑战", "Expert")]
	fill(r(1058, 260, 254, 72), WHITE, 34.0)
	for i in 4:
		var bar_height := 13.0 + i * 6.0
		fill(r(1088 + i * 17, 311 - bar_height, 11, bar_height), city.accent if i < city.difficulty else FAINT, 4.0)
	center(Loc.t("自建", "Custom") if city.is_custom else difficulty[clampi(city.difficulty - 1, 0, 3)],
		r(1162, 261, 128, 70), 24)
	hits["city_title"] = r(106, 855, 1228, 120)
	label(city.display_name(), r(108, 854, 444, 124), 68, city.accent)
	label(city.rule_text(), r(580, 857, 760, 64), 29)
	var supply := [7, 7] if config.manager else [city.start_lines, city.start_trains]
	var stock := Loc.t("%d 条线路    %d 列车", "%d routes    %d trains") % supply
	if not city.rivers.is_empty():
		stock += Loc.t("    %d 座桥", "    %d bridges") % (5 if config.manager else city.start_bridges)
	if not city.mountains.is_empty():
		stock += Loc.t("    %d 条隧道", "    %d tunnels") % (4 if config.manager else city.start_tunnels)
	label(stock, r(580, 924, 758, 52), 24, MUTED)
	# 常规模式保留三个独立选项，不再重复显示配置摘要


func _service(config: RunConfig) -> void:
	label(Loc.t("运营方式", "Service plan"), r(1444, 224, 500, 88), 43)
	right(Loc.t("本地最佳  %d", "Local best  %d") % h.menu_best, r(1894, 242, 400, 60), 25, MUTED)
	var options := [
		[Loc.t("资源", "Supply"), Loc.t("经典", "Classic"), Loc.t("发展", "Development"), config.is_development()],
		[Loc.t("目标", "Goal"), Loc.t("生存", "Survival"), Loc.t("无尽", "Endless"), config.endless],
		[Loc.t("布局", "Layout"), Loc.t("逐步扩张", "Growing"), Loc.t("管理 40 站", "40 stations"), config.manager],
	]
	h.draw_line(at(1466, 400), at(1466, 669), FAINT, 6.0, true)
	for i in options.size():
		var opt: Array = options[i]
		var y := 347.0 + i * 133.0
		dot(at(1466, y + 51), 15.0, TEAL if opt[3] else INK)
		label(opt[0], r(1510, y, 140, 102), 27, MUTED)
		for j in 2:
			button("option_%d" % (i * 2 + j), r(1670 + 319 * j, y, 305, 102),
				opt[j + 1], int(opt[3]) == j, 29, INK)
	var resource := Loc.t("用票款购置设备，每周结算维护费。", "Spend fares on equipment and upkeep.") if config.is_development() else (Loc.t("运量达标时选择升级。", "Earn upgrades with throughput.") if config.endless else Loc.t("每周二选一，扩充运力。", "Choose an upgrade each week."))
	var goal := Loc.t("不限时运营，挑战 30 秒峰值。", "Keep running and beat your 30s peak.") if config.endless else Loc.t("车站持续过载将结束运营。", "Avoid extended overcrowding to survive.")
	label(resource, r(1444, 744, 850, 48), 26, MUTED)
	label(goal, r(1444, 794, 850, 48), 26, MUTED)
	button("start", r(1444, 856, 377, 123), "", true, 36, TEAL)
	center(Loc.t("常规发车", "Depart"), r(1458, 856, 257, 123), 37, WHITE)
	h.draw_line(at(1718, 918), at(1782, 918), WHITE, 5.0, true)
	h.draw_polyline(PackedVector2Array([at(1765, 900), at(1783, 918), at(1765, 936)]), WHITE, 5.0, true)
	var city: CityMap = h.menu_cities[h.city_index]
	var id: String = city.id if city.id in CampaignBook.CITIES else ""
	var cleared := int(Save.get_setting("campaigns", {}).get(id, 0))
	button("campaign", r(1841, 856, 453, 123), "", true, 36, INDIGO)
	var caption := CampaignBook.name_for(id) if id != "" else Loc.t("选择战役城市", "Choose a city")
	label(Loc.t("城市战役", "City campaign"), r(1871, 860, 263, 66), 36, WHITE)
	label(caption, r(1872, 922, 282, 48), 24, Color("#F0E9FF"))
	h.draw_line(at(2161, 900), at(2253, 900), Color("#DCCFFD"), 5.0, true)
	for i in 3:
		dot(at(2161 + 46 * i, 900), 13, WHITE, GOLD if cleared > i else INDIGO)
	center("%d / 3" % cleared if id != "" else Loc.t("12 城", "12 cities"), r(2150, 922, 115, 48), 24, WHITE)


func _links(stack := false, extra := 0.0) -> void:
	var daily_used: bool = Save.daily_attempt_used(GameMode.today())
	var links := [
		["community", Loc.t("创意工坊", "Community")],
		["puzzles", Loc.t("调度解谜", "Puzzles")],
		["daily", Loc.t("今日已挑战", "Daily done") if daily_used else Loc.t("每日挑战", "Daily run")],
		["daily_rank", Loc.t("每日榜", "Daily scores")],
		["map_rank", Loc.t("城市榜", "City scores")],
		["hall", Loc.t("地图大厅", "Map hall")],
		["editor", Loc.t("地图编辑器", "Map editor")],
		["guide", Loc.t("乘车指南", "Guide")],
	]
	for i in links.size():
		var rect := r(106 + 275 * i, 1060, 263, 92)
		if stack:
			rect = r(76 + 313 * (i % 4), 2190 + extra * 2.5 + (99 + extra) * (i / 4), 297, 88 + extra)
		button(links[i][0], rect, links[i][1], i < 2, 27, TEAL if i == 0 else Color("#A94A32"), i >= 3)
		if links[i][0] == "guide" and Save.get_setting("seen_release", "") != Profile.RELEASE:
			h.draw_circle(rect.end - Vector2(16, rect.size.y - 14), 8.0, RED, true, -1, true)


func _build_preview(city: CityMap, rect: Rect2) -> void:
	_city = city
	_preview_rect = rect
	_preview_accessible = h.level.accessible_colors
	var settings := LevelData.new()
	city.configure(settings)
	_preview = MetroNetwork.new(settings)
	_preview.set_accessible(_preview_accessible)
	_terrain.build(settings, DrawUtil.rounded_rect(rect, 26, 10), rect.position, rect.size / CityMaps.WORLD_SIZE)
	# 线路示例与正式对局共用地形约束、折点选择和工程库存。
	var sites := {}
	for route in CityMaps.Atlas.example_routes(city.id):
		if _preview.available_lines() == 0:
			break
		var line := _preview.create_line()
		var budget := _preview.available_works(line)
		for point in route:
			if not sites.has(point):
				sites[point] = _preview_station(point)
			var station: Station = sites[point]
			if station == null:
				continue
			var trial := line.stops.duplicate()
			trial.append(station)
			var plan := _preview.plan_route(trial, false, line.bend_flips, budget,
				[trial.size() - 2] if trial.size() > 1 else [], line.detours)
			if plan.allowed(budget):
				line.stops = trial
				line.set_routing(plan)
		if line.stops.size() < 2:
			_preview.remove_line(line)
		else:
			line.rebuild()
	_preview.touch()
	var scale := rect.size / CityMaps.WORLD_SIZE
	_markings.rebuild(_preview, rect.position, scale)
	_water_gaps = RiverDashLayer.water_gaps(_preview, rect.position, scale)


## 内置图直接使用标定站位。自制图若与示例重叠，再沿螺线就近寻找可建地。
func _preview_station(initial: Vector2) -> Station:
	var kinds := [Shape.Kind.CIRCLE, Shape.Kind.TRIANGLE, Shape.Kind.SQUARE,
		Shape.Kind.CIRCLE, Shape.Kind.SQUARE, Shape.Kind.TRIANGLE, Shape.Kind.STAR]
	for i in 200:
		var candidate := initial + Vector2.from_angle(i * 2.39996) * sqrt(float(i)) * 21.0
		if not Rect2(240, 168, 1920, 890).has_point(candidate) or not _preview.station_site_clear(candidate):
			continue
		if _preview.station_at(candidate, 126.5) == null:
			return _preview.add_station(candidate, kinds[_preview.stations.size() % kinds.size()])
	return null


func _draw_preview(city: CityMap, rect: Rect2) -> void:
	if city != _city or _preview_rect != rect or h.level.accessible_colors != _preview_accessible:
		_build_preview(city, rect)
	fill(rect, Color("#EAEAE1"), 26.0)
	for i in 26:
		for j in 12:
			h.draw_circle(rect.position + Vector2(45 + i * 46, 50 + j * 46), 1.9, Color("#CED5CC"), true, -1, true)
	_terrain.draw(h)
	if preview_routes:
		_draw_routes(rect)
	else:
		_terrain.draw_names(h, city.landmarks, 26)
	var marker := r(134, 749, 238, 68)
	button("terrain_toggle", marker, Loc.t("查看地形", "Terrain") if preview_routes else Loc.t("线路示例", "Routes"), true, 24, INK)
	if not preview_routes:
		var legend := "" if city.rivers.is_empty() else Loc.t("水域用桥", "Bridges over water")
		if not city.mountains.is_empty():
			legend += Loc.t("    山地用隧道", "    Tunnel through hills")
		if city.restricted_zones.size() == 1:
			legend += Loc.t("    禁建 · %s", "    No build · %s") % _preview.level.restriction_text(0)
		elif not city.restricted_zones.is_empty():
			legend += Loc.t("    斜纹区禁建", "    Stripes off limits")
		var zone := TerrainSurvey.index_at((mouse - rect.position) * CityMaps.WORLD_SIZE / rect.size, city.restricted_zones)
		if zone >= 0:
			legend = Loc.t("禁建 · %s", "No build · %s") % _preview.level.restriction_text(zone)
		legend = legend.strip_edges()
		var width := minf(900.0, font.get_string_size(legend, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 64.0)
		var tray := r(1318 - width, 749, width, 68)
		fill(tray, Color(WHITE, 0.95), 20.0)
		center(legend, tray.grow(-8), 23, TerrainInk.FORBIDDEN if zone >= 0 else INK)


func _draw_routes(rect: Rect2) -> void:
	var scale := rect.size / CityMaps.WORLD_SIZE
	for line in _preview.lines:
		var points := PackedVector2Array()
		for point in line.geometry.track().points:
			points.append(rect.position + point * scale)
		h.draw_polyline(points, line.color, 14.0, true)
	for gap in _water_gaps:
		h.draw_line(gap[0], gap[1], TerrainInk.WATER, RiverDashLayer.WATER_WIDTH, true)
	_markings.draw(h)
	for line in _preview.lines:
		var fraction := 0.5 - 0.5 * cos(Time.get_ticks_msec() * 0.00045 + line.id * 2.0)
		var train: Transform2D = line.geometry.track().sample(fraction * line.geometry.total_length)
		h.draw_set_transform_matrix(_space * Transform2D(train.get_rotation(), rect.position + train.origin * scale))
		fill(Rect2(-32, -14, 64, 28), line.color, 7.0, WHITE, 3.0)
		h.draw_rect(Rect2(12, -7, 10, 14), WHITE)
		h.draw_set_transform_matrix(_space)
	for st in _preview.stations:
		if st.line_ids.is_empty():
			continue
		var where := rect.position + st.pos * scale
		if st.line_ids.size() > 1:
			h.draw_circle(where, 31, WHITE, true, -1, true)
			h.draw_arc(where, 31, 0.0, TAU, 40, INK, 3.0, true)
		if st.shape == Shape.Kind.CIRCLE:
			dot(where, 16)
		else:
			var poly := DrawUtil.offset(Shape.polygon(st.shape, 21.0), where)
			h.draw_colored_polygon(poly, WHITE)
			h.draw_polyline(DrawUtil.closed(poly), INK, 5.0, true)


func _cities() -> void:
	_board(Loc.t("选择城市", "Choose a city"), Loc.t("选择城市，查看地形和开局资源。", "Select a city to preview its terrain and starting resources."))
	var pages := ceili(h.menu_cities.size() / 12.0)
	if pages > 1:
		var edge := 723 if narrow() else 1910
		chevron("cities_prev", r(edge, 56, 92, 92), false)
		center("%d / %d" % [city_page + 1, pages], r(edge + 100, 56, 180, 92), 28)
		chevron("cities_next", r(edge + 290, 56, 92, 92), true)
	for i in 12:
		var index := city_page * 12 + i
		if index >= h.menu_cities.size():
			break
		var city: CityMap = h.menu_cities[index]
		var x := 45.0 + (i % 2) * 554.0 if narrow() else 106.0 + (i % 4) * 554.0
		var y := 328.0 + (i / 2) * 293.0 if narrow() else 288.0 + (i / 4) * 293.0
		var rect := r(x, y, 526, 259)
		hits["city_%d" % index] = rect
		var active: bool = h.city_index == index or rect.has_point(mouse)
		fill(rect, MINT if active else WHITE, 20.0, city.accent if active else FAINT, 3.0)
		var inset := r(x + 290, y + 19, 210, 104)
		fill(inset, Color("#EAE9DE"), 13.0)
		if not _thumbnails.has(city) or _thumbnails[city][0] != inset:
			var settings := LevelData.new()
			city.configure(settings)
			var thumb := TerrainInk.new()
			thumb.build(settings, DrawUtil.rounded_rect(inset, 13), inset.position, inset.size / settings.world_size)
			_thumbnails[city] = [inset, thumb]
		_thumbnails[city][1].draw(h)
		label(city.display_name(), r(x + 35, y + 16, 233, 96), 40, city.accent)
		var info := city.rule_text().replace("，", "\n").replace(" · ", "\n")
		body(info, r(x + 35, y + 132, 457, 110), 25)


func _honors() -> void:
	var best: Dictionary = Save.get_setting("honors", {})
	var goals: Dictionary = Milestones.CITIES if city_goals else Milestones.GOALS
	var complete := Milestones.total(best, goals)
	var caption := Loc.t("成就手册", "Medal book") + Loc.t("     %d / %d 星", "     %d / %d stars") % [complete, goals.size() * 3]
	var description := Loc.t("常规运营取单局最佳。每项有三档目标，金星表示已获得。解谜取每关新旧版本的最高星。", "Best regular run per goal. Gold stars are earned. Puzzle medals use the best rating per level across editions.")
	if city_goals:
		description = Loc.t("每座城市都有三档目标。点卡片选城，在常规运营中挑战，按 I 看本局进度。", "Choose a city below, start a regular run, then press I to check live progress.")
	_board(caption, description, Vector2(1170, 2230))
	button("awards", r(45, 315, 526, 92) if narrow() else r(1640, 56, 310, 88), Loc.t("运营成就", "Milestones"), not city_goals)
	button("challenges", r(599, 315, 526, 92) if narrow() else r(1968, 56, 326, 88), Loc.t("城市挑战", "City goals"), city_goals)
	var i := 0
	for key in goals:
		var x := 45.0 + (i % 2) * 554.0 if narrow() else 106.0 + (i % 4) * 554.0
		var y := 441.0 + (i / 2) * 295.0 if narrow() else 277.0 + (i / 4) * 295.0
		_medal_card(key, best.get(key, 0), x, y)
		i += 1


func _medal_card(key: String, value: int, x: float, y: float) -> void:
	var goals := Milestones.targets(key)
	var reached := Milestones.rank_for(key, value)
	var target := Milestones.next_target(key, value)
	var title := Milestones.title(key)
	var accent := TEAL
	var card := r(x, y, 526, 263)
	if city_goals:
		var city := CityMaps.get_city(key)
		hits["challenge_" + key] = card
		title = city.display_name() + "   ·   " + title
		accent = city.accent
	var over := city_goals and card.has_point(mouse)
	var complete := reached == 3
	fill(card, MINT if over else WHITE, 20.0, accent if over else GOLD if complete else FAINT)
	dot(at(x + 37, y + 51), 13, accent)
	var progress := Loc.t("已满星", "All stars") if complete else "%d / %d" % [value, target]
	var room := 126 if city_goals else 182
	label(title, r(x + 64, y + 15, 425 - room, 70), 31)
	right(progress, r(x + 499 - room, y + 18, room, 64), 24, TEAL if reached > 0 else MUTED)
	body(Milestones.detail(key, value), r(x + 27, y + 87, 472, 71), 24)
	var left := at(x + 30, y + 164)
	h.draw_line(left, left + Vector2(466, 0), FAINT, 8, true)
	if value > 0:
		h.draw_line(left, left + Vector2(466.0 * minf(value, target) / target, 0), GOLD if complete else TEAL, 8, true)
	for i in 3:
		var sx := x + 25 + i * 163
		var tint := Color("#FFF0CA") if i < reached else MINT if i == reached else Color("#F1F2EE")
		fill(r(sx, y + 190, 149, 52), tint, 15)
		star(at(sx + 30, y + 216), 19, GOLD if i < reached else TEAL if i == reached else Color("#A6B4B6"))
		center(str(goals[i]), r(sx + 51, y + 191, 90, 50), 25, INK if i < reached else TEAL if i == reached else MUTED)


func has_old_records() -> bool:
	return not Save.get_setting("legacy_puzzle_stars", {}).is_empty() or not Save.get_setting("legacy_puzzle_best", {}).is_empty()


func _puzzles() -> void:
	var heading := Loc.t("调度解谜", "Dispatch puzzles")
	var info := Loc.t("暂停时先布线，全网通车后开始计数。所有定向客都要送达，并连续通车 8 秒。局内按 Q 查看任务和时刻表。",
		"Plan while paused. Link every stop for 8s and deliver the listed groups. Press Q in a puzzle to see the timetable.")
	if legacy_records:
		heading = Loc.t("旧版解谜成绩", "Previous records")
		info = Loc.t("星级和最快时间是旧版纪录。下方任务和时限已更新，点关卡即可挑战新版，旧纪录会保留。",
			"Stars and best times are from earlier versions. Cards show new objectives and limits. Play again without losing your old records.")
	var tall := vp.y >= 1.46 * vp.x
	_board(heading, info, Vector2(1170, 2120) if tall else Vector2(1540, 1800))
	var builder := r(47, 319, 495, 94) if narrow() else r(1466, 56, 350, 88)
	var toggle := r(565, 319, 470, 94) if narrow() else r(1040, 56, 388, 88)
	var edge := Vector2(1079, 320) if narrow() else Vector2(1878, 56)
	if tall:
		builder = r(45, 303, 306, 94)
		toggle = r(370, 303, 317, 94)
		edge = Vector2(711, 304)
	button("builder", builder, Loc.t("自制关卡", "Puzzle editor"))
	if has_old_records():
		var caption := Loc.t("查看本版成绩", "Current records") if legacy_records else Loc.t("查看旧版成绩", "Old records")
		button("toggle_records", toggle, caption, legacy_records)
	var prefix := "legacy_" if legacy_records else ""
	var ratings: Dictionary = Save.get_setting(prefix + "puzzle_stars", {})
	var times: Dictionary = Save.get_setting(prefix + "puzzle_best", {})
	var pages := ceili(DispatchPuzzles.IDS.size() / 6.0)
	chevron("puzzles_prev", r(edge.x, edge.y, 92, 92), false)
	center("%d / %d" % [puzzle_page + 1, pages], r(edge.x + 102, edge.y, 204, 92), 30)
	chevron("puzzles_next", r(edge.x + 322, edge.y, 92, 92), true)
	for i in 6:
		var index := puzzle_page * 6 + i
		if index >= DispatchPuzzles.IDS.size():
			break
		var mission := DispatchPuzzles.new(DispatchPuzzles.IDS[index])
		var goal := Loc.t("送达 %d 人", "%d trips") % mission.spec.goal
		if mission.quota > 0:
			goal += Loc.t("  ·  含定向 %d 人", "  ·  %d special") % mission.quota
		var record := ""
		if times.has(mission.id):
			record = Loc.t("最快 %.1f 秒", "Best %.1fs") % times[mission.id]
		var x := 47.0 + i % 2 * 742.0 if narrow() else 106.0 + i % 3 * 742.0
		var y := 458.0 + i / 2 * 440.0 if narrow() else 290.0 + i / 3 * 440.0
		if tall:
			x = 45
			y = 422 + i * 280
		var rect := r(x, y, 1080, 260) if tall else r(x, y, 704, 404)
		hits[mission.id] = rect
		var over := rect.has_point(mouse)
		fill(rect, MINT if over else WHITE, 22.0, TEAL if over else FAINT)
		var rank := int(ratings.get(mission.id, 0))
		if tall:
			label("%02d" % (index + 1), r(x + 24, y + 9, 61, 72), 32, TEAL)
			label(mission.title(), r(x + 94, y + 9, 505, 72), 37)
			right(record, r(x + 604, y + 9, 277, 72), 26, MUTED)
			stars(at(x + 918, y + 45), rank, 22)
			body(mission.brief(), r(x + 24, y + 83, 1032, 84), 29)
			label(goal, r(x + 24, y + 179, 385, 58), 27, TEAL)
			_puzzle_deadlines(mission, x + 419, y + 179)
		else:
			label("%02d" % (index + 1), r(x + 35, y + 30, 70, 80), 34, TEAL)
			label(mission.title(), r(x + 110, y + 28, 410, 84), 39)
			stars(at(x + 562, y + 68), rank, 20)
			rule(x + 35, y + 127, x + 669)
			body(mission.brief(), r(x + 35, y + 144, 636, 113), 26)
			label(goal, r(x + 35, y + 256, 335, 58), 24, TEAL)
			right(record, r(x + 376, y + 256, 298, 58), 23, MUTED)
			_puzzle_deadlines(mission, x + 33, y + 323)


func _puzzle_deadlines(mission: DispatchPuzzles, x: float, y: float) -> void:
	var limits := [mission.spec.time, mission.awards[0], mission.awards[1]]
	for tier in 3:
		var sx := x + 217 * tier
		fill(r(sx, y, 203, 58), Color("#F0F1EA"), 15)
		for n in tier + 1:
			star(at(sx + 54 + (n - tier * 0.5) * 30, y + 29), 15, GOLD)
		right(Loc.t("%d 秒", "%ds") % limits[tier], r(sx + 100, y + 1, 92, 56), 25, INK)


func _resume() -> void:
	_board(Loc.t("继续运营", "Resume service"),
		Loc.t("读档后保持暂停。自动存档和手动存档分别保存。", "Resume paused. Automatic and manual saves use separate slots."), Vector2(1170, 1770))
	for i in 2:
		var slot: String = ["auto", "manual"][i]
		var x := 50.0 if narrow() else 106.0 + i * 1118.0
		var dy := 718.0 * i if narrow() else 0.0
		var card := r(x, dy + 324, 1070, 668)
		fill(card, WHITE, 22.0, FAINT)
		label(Loc.t("自动存档", "Autosave") if i == 0 else Loc.t("手动存档", "Manual save"),
			r(x + 60, dy + 364, 510, 85), 35, TEAL)
		if not slots.has(slot):
			center(Loc.t("还没有存档", "No save yet"), r(x + 60, dy + 584, 950, 115), 39, MUTED)
			continue
		var data: Dictionary = slots[slot]
		var state: Dictionary = data.simulation
		var city := NetworkCheckpoint.saved_city(data)
		var offset: int = Time.get_time_zone_from_system().bias * 60
		right(Time.get_datetime_string_from_unix_time(int(data.saved_at) + offset, true).left(16), r(x + 545, dy + 364, 465, 85), 26, MUTED)
		label(city.display_name(), r(x + 60, dy + 475, 950, 116), 61)
		label(RunConfig.from_key(data.mode).title(), r(x + 60, dy + 615, 950, 70), 30)
		label(Loc.t("第 %d 周    %d 站    %d 人次    %d 金币", "Week %d    %d stops    %d trips    %d coins") % [
			state.week_index, data.stations.size(), state.delivered, state.coins], r(x + 60, dy + 708, 950, 74), 29, MUTED)
		button("load_" + slot, r(x + 60, dy + 842, 950, 94), Loc.t("恢复调度", "Resume"), true, 32)
