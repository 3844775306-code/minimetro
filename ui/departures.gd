extends "res://ui/service_book.gd"
## 大厅、新局、城市索引、手册和续局页。所有操作经统一的命中表返回 Main。
const BRAND := preload("res://art/railweft.svg")
var page := ""
var back_page := ""
var studio
var city_page := 0
var slots := {}
var _save_maps := {}
var _city: CityMap
var _preview: MetroNetwork
const TerrainInk := preload("res://view/terrain_ink.gd")
var _terrain := TerrainInk.new()
var _markings := BridgeLayer.Markings.new()
var _water_gaps: Array[PackedVector2Array] = []
var _thumbnails := {}
var preview_routes := false
var _preview_rect := Rect2()
var _preview_footer := Rect2()
var _preview_accessible := false


const POSTER := preload("res://art/river_city.webp")
const BUTTER := Color("#FAEDD8")
var _ticket_key := ""
var _ticket_info := ""
var _slot_error := false
var _last_focus := {}


func reload_slots() -> void:
	slots.clear()
	_save_maps.clear()
	_ticket_key = ""
	_ticket_info = ""
	_slot_error = false
	var latest := -1.0
	for slot in ["auto", "manual"]:
		var data := NetworkCheckpoint.load_slot(slot)
		if data.is_empty():
			_slot_error = _slot_error or NetworkCheckpoint.slot_exists(slot)
			continue
		slots[slot] = data
		if float(data.saved_at) > latest:
			latest = float(data.saved_at)
			_ticket_key = "load_" + slot
			_ticket_info = Loc.t("%s   ·   第 %d 周   ·   %d 站", "%s   ·   Week %d   ·   %d stops") % [
				NetworkCheckpoint.saved_city(data).display_name(), data.simulation.week_index, data.stations.size()]


func switch_to(next: String) -> void:
	_last_focus[page] = focus_key
	if next != page:
		back_page = ""
		if next == "cities":
			back_page = "setup"
		elif (page == "more" and next == "resume") or (page == "puzzles" and next == "workshop"):
			back_page = page
	page = next
	focus_key = _last_focus.get(next, "")
	hits.clear()


func draw(size: Vector2) -> void:
	begin(size)
	if page == "workshop":
		studio.draw(size)
		return
	match page:
		"puzzles": _puzzles()
		"honors": _honors()
		"cities": _cities()
		"resume": _resume()
		"setup": _setup()
		"more": _more()
		_: _home()
	focus_frame()
	var phase := scene_progress("menu/" + page, 0.16)
	if phase < 1.0:
		h.draw_rect(Rect2(Vector2.ZERO, vp), Color(PAPER, 0.16 * (1.0 - phase)))


func _home() -> void:
	if h.menu_cities.is_empty():
		return
	var tall := narrow()
	var area := rail_layout(Vector2(2400, 1350), Vector2(840, 1530))
	var size := area.size
	var corner := area.position
	var bottom := area.end.y
	var foot := 147.0 if tall else 135.0
	h.draw_rect(area, BUTTER)
	var poster_size := Vector2(POSTER.get_size())
	var k := maxf(size.x / poster_size.x, size.y / poster_size.y)
	var artwork := Rect2(area.get_center() - poster_size * k * 0.5, poster_size * k)
	if tall:
		k = maxf(size.x, 970.0) / poster_size.x
		artwork = Rect2(Vector2(area.end.x - poster_size.x * k, corner.y), poster_size * k)
	h.draw_texture_rect(POSTER, artwork, false)
	var x := 49.0 if tall else maxf(corner.x + 150, -24)
	var logo := Rect2(x - 10, corner.y + 72, 338, 126) if tall else Rect2(x + 7, 98, 574, 215)
	if tall:
		# 海报与票面相接。横竖屏使用同一张原画，车头保持可见。
		var top := minf(artwork.end.y - 166, corner.y + 409)
		for j in 32:
			h.draw_rect(Rect2(corner.x, top + j * 4, size.x, 4.1), Color(BUTTER, (j + 1) / 32.0))
		h.draw_rect(Rect2(corner.x, top + 128, size.x, bottom - top - 128), BUTTER)
	elif size.y > 1410.0:
		# 在 4:3 与方形窗口上为图文交叠处留出纸色。
		var strength := clampf((size.y - 1410.0) / 430.0, 0, 1)
		h.draw_rect(Rect2(corner, Vector2(x + 484 - corner.x, size.y)), Color(BUTTER, strength * 0.92))
		for i in 52:
			h.draw_rect(Rect2(x + 484 + 10 * i, corner.y, 10.2, size.y), Color(BUTTER, strength * 0.92 * (52.0 - i) / 52.0))
	h.draw_texture_rect(BRAND, logo, false)
	var ticket := Rect2(x, corner.y + 438, 742, 177) if tall else Rect2(x, 390, 663, 166)
	_ticket(ticket)
	var items := [
		["new", Loc.t("新开一局", "New service"), "N"],
		["campaign", Loc.t("城市战役", "City campaign"), "C"],
		["puzzles", Loc.t("调度解谜", "Dispatch puzzles"), "P"],
		["workshop", Loc.t("线路工坊", "Workshop"), "F"],
	]
	var top_y := ticket.end.y + (32 if tall else 27)
	var step := (bottom - foot - top_y - 36) / 4 if tall else 124.0
	var rail_x := x + (39 if tall else 50)
	h.draw_line(Vector2(rail_x, top_y + 0.5 * step), Vector2(rail_x, top_y + 3.5 * step), INK, 5, true)
	for i in 4:
		var target := Rect2(x + 8, top_y + step * i + 2, 730 if tall else 520, step - 4)
		var key: String = items[i][0]
		hits[key] = target
		var hot := target.has_point(mouse) or key == focus_key
		var pin := Vector2(rail_x, target.get_center().y)
		if hot:
			h.draw_circle(pin, 27, Color(RED, 0.14), true, -1, true)
		dot(pin, 16 if tall else 15, RED if hot else INK, Color("#FF6032") if hot else BUTTER)
		title_face(items[i][1], target.grow_individual(-99, -3, -78, -3), 43, RED if hot else INK)
		var keybox := Rect2(target.end.x - 62, pin.y - 23, 48, 46)
		if tall or h.touch_active:
			glyph("next", keybox.get_center(), 36, MUTED)
		else:
			fill(keybox, Color(WHITE, 0.17), 7, Color(INK, 0.39), 1.9)
			mid(items[i][2], keybox, 25, INK, false)
	h.draw_rect(Rect2(corner.x, bottom - foot, size.x, foot), INK)
	_footer(area, foot)
	_account_entry(area, tall)
	_board_entry(area, tall)
	finish_region()


func _board_entry(area: Rect2, tall: bool) -> void:
	var box := Rect2(area.end.x - 308, area.position.y + 156, 269, 94) if tall else Rect2(area.end.x - 1006, area.end.y - 117, 310, 99)
	hits["bulletin"] = box
	var hot := box.has_point(mouse) or focus_key == "bulletin"
	var dark := not tall or hot
	fill(box, (TEAL if hot else DEEP) if dark else WHITE, 50, BRIGHT if dark else Color(INK,0.23), 2)
	glyph("flag", box.position + Vector2(56,box.size.y * 0.5), 46, BRIGHT if dark else TEAL)
	mid(Loc.t("调度公告","Dispatch"), box.grow_individual(-85,0,-21,0), 32 if tall else 35, WHITE if dark else INK)


func _account_entry(area: Rect2, tall: bool) -> void:
	var linked := RailAccount.has_ticket()
	var box := Rect2(area.end.x - 308, area.position.y + 48, 269, 94) if tall else Rect2(area.end.x - 673, area.end.y - 117, 310, 99)
	hits["account"] = box
	var hot := box.has_point(mouse) or focus_key == "account"
	var dark := not tall or hot
	fill(box, (TEAL if hot else DEEP) if dark else WHITE, 50, BRIGHT if dark else Color(INK, 0.23), 2)
	var tone := BRIGHT if dark else TEAL
	var c := box.position + Vector2(56, box.size.y * 0.5)
	if linked:
		h.draw_circle(c, 25, tone, true, -1, true)
		glyph("check", c, 36, INK if dark else WHITE)
	else:
		var envelope := Rect2(c - Vector2(23,16), Vector2(46,32))
		fill(envelope, Color.TRANSPARENT, 5, tone, 4)
		h.draw_polyline(PackedVector2Array([c + Vector2(-22,-14), c + Vector2(0,3), c + Vector2(22,-14)]), tone, 4, true)
	var title := Loc.t("我的账号","Account") if linked else Loc.t("绑定邮箱","Link email")
	mid(title, box.grow_individual(-85,0,-21,0), 32 if tall else 35, WHITE if dark else INK)


func ticket_action() -> String:
	return _ticket_key if not _ticket_key.is_empty() else "tutorial"


func _ticket(box: Rect2) -> void:
	var valid := not _ticket_key.is_empty()
	var key := ticket_action()
	var title := Loc.t("继续运营", "Resume service") if valid else Loc.t("开始旅程", "Start here")
	var subtitle := _ticket_info if valid else Loc.t("纸城   ·   从第一条线学起", "Paper City   ·   Learn the basics")
	hits[key] = box
	var hot := box.has_point(mouse) or focus_key == key
	fill(Rect2(box.position + Vector2(0, 8), box.size), Color(INK, 0.12), 20)
	fill(box, DEEP if hot else INK, 18)
	title_face(title, Rect2(box.position + Vector2(45, 17), Vector2(box.size.x - 211, 72)), 51, WHITE)
	face(subtitle, Rect2(box.position + Vector2(46, 91), Vector2(box.size.x - 214, 55)), 29, LIGHT, false)
	var stub := box.end.x - 132
	h.draw_dashed_line(Vector2(stub, box.position.y + 18), Vector2(stub, box.end.y - 18), Color(LIGHT, 0.68), 2.5, 11.0)
	for y in [box.position.y, box.end.y]:
		h.draw_circle(Vector2(stub, y), 10, BUTTER, true, -1, true)
	glyph("go", Vector2(stub + (74 if hot and not h.reduce_motion else 64), box.get_center().y), 63, BRIGHT)


func _footer(area: Rect2, foot: float) -> void:
	var links := [
		["honors", "award", Loc.t("成就手册", "Medals")],
		["more", "grid", Loc.t("更多玩法", "More")],
		["guide", "book", Loc.t("乘车指南", "Guide")],
	]
	if not slots.is_empty() or _slot_error:
		links.append(["resume", "clock", Loc.t("存档", "Saves")])
	links.append(["settings", "tune", Loc.t("设置", "Settings")])
	var y := area.end.y - foot
	var stride := minf(area.size.x, 1200.0) / links.size()
	for i in links.size():
		var key: String = links[i][0]
		if narrow():
			var rect := Rect2(Vector2(area.get_center().x + (i - links.size() * 0.5) * stride, y + 7), Vector2(stride, foot - 16))
			hits[key] = rect
			var hot := rect.has_point(mouse) or key == focus_key
			glyph(links[i][1], Vector2(rect.get_center().x, y + 49), 45, BRIGHT)
			mid(links[i][2], rect.grow_individual(-9, -65, -9, -3), 29, BRIGHT if hot else WHITE)
		else:
			var x := area.position.x + 142 + i * 310.0
			if key == "settings":
				x = area.end.x - 333
			tool_button(key, Rect2(x, y + 16, 280, foot - 32), links[i][1], links[i][2], true, 32)
		if (key == "resume" and _slot_error) or (key == "guide" and Save.get_setting("seen_release", "") != Profile.RELEASE):
			var target: Rect2 = hits[key]
			h.draw_circle(target.position + Vector2(0.5 * target.size.x + 29, 21) if narrow() else target.position + Vector2(56, 29), 7, GOLD, true, -1, true)


func _more() -> void:
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	var tall := narrow()
	rail_layout()
	nav_back(Loc.t("更多玩法", "More services"), 840 if tall else 2400)
	var used: bool = Save.daily_attempt_used(GameMode.today())
	var entries := [
		["daily", "flag", Loc.t("今日已挑战", "Today's result") if used else Loc.t("每日挑战", "Daily run"), CityMaps.daily_city(GameMode.today()).display_name()+Loc.t("   ·   每日榜与记录", "   ·   Daily scores")],
		["map_rank", "rank", Loc.t("城市榜", "City scores"), h.menu_cities[h.city_index].display_name()],
		["resume", "clock", Loc.t("我的存档", "Saved games"), Loc.t("查看自动和手动存档", "View automatic and manual saves")],
		["tutorial", "book", Loc.t("操作教程", "Tutorial"), Loc.t("在纸城练习第一条线路", "Build your first line in Paper City")],
		["community", "grid", Loc.t("创意工坊", "Community"), Loc.t("导入、分享作品和回放", "Import, share and replay creations")],
		["hall", "map", Loc.t("地图大厅", "Map hall"), Loc.t("浏览玩家制作的地图", "Explore player maps")],
		["editor", "edit", Loc.t("地图编辑器", "Map editor"), Loc.t("画河流、山脉和禁建区", "Draw rivers, hills and no-build zones")],
		["news", "star", Loc.t("本版更新", "What’s new"), Loc.t("查看新版玩法和操作", "Explore new features and controls")],
	]
	for i in entries.size():
		var rect := r(34, 147 + i * 173, 772, 163) if tall else r(116 + i / 4 * 1130, 219 + (i % 4) * 244, 1030, 209)
		var key: String = entries[i][0]
		hits[key] = rect
		var over := rect.has_point(mouse) or key == focus_key
		if over:
			fill(rect, MINT, 14)
		var pin := rect.position + Vector2(68, rect.size.y * 0.5)
		h.draw_circle(pin, 47, INK, true, -1, true)
		glyph(entries[i][1], pin, 53, BRIGHT)
		title_face(entries[i][2], Rect2(pin + Vector2(86, -64), Vector2(rect.size.x - 244, 70)), 41)
		face(entries[i][3], Rect2(pin + Vector2(86, 9), Vector2(rect.size.x - 242, 55)), 29, MUTED, false)
		glyph("next", Vector2(rect.end.x - 49, pin.y), 40, TEAL)
		rule(rect.position.x, rect.end.y, rect.end.x)
	finish_region()


func _setup() -> void:
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	var tall := narrow()
	var area := rail_layout()
	nav_back(Loc.t("新开一局", "New service"), 840 if tall else 2400)
	var city: CityMap = h.menu_cities[h.city_index]
	var config: RunConfig = h.menu_config
	tool_button("cities", r(568, 14, 249, 84) if tall else r(2015, 24, 307, 89), "grid",
		Loc.t("切换城市", "Change city"), false, 30)
	var rect := r(34, 226, 772, 386) if tall else r(80, 317, 1240, 620)
	var y := 121.0 if tall else 178.0
	var city_title := Rect2(rect.position.x, y, rect.size.x - 233, 96 if tall else 120)
	hits["city_title"] = city_title
	title_face(city.display_name(), city_title, 61 if tall else 77)
	chevron("prev", r(rect.end.x - 195, y + 8, 89, 89), false)
	chevron("next", r(rect.end.x - 89, y + 8, 89, 89), true)
	_draw_preview(city, rect)
	var lines := 7 if config.manager else city.start_lines
	var trains := 7 if config.manager else city.start_trains
	var stock := Loc.t("%d 条线", "%d line" if lines == 1 else "%d lines") % lines
	stock += Loc.t("    %d 列车", "    %d train" if trains == 1 else "    %d trains") % trains
	if not city.rivers.is_empty():
		var bridges := 5 if config.manager else city.start_bridges
		stock += Loc.t("    %d 座桥", "    %d bridge" if bridges == 1 else "    %d bridges") % bridges
	if not city.mountains.is_empty():
		var tunnels := 4 if config.manager else city.start_tunnels
		stock += Loc.t("    %d 条隧道", "    %d tunnel" if tunnels == 1 else "    %d tunnels") % tunnels
	var stock_top := _preview_footer.end.y + (6 if tall else 13)
	face(stock, Rect2(rect.position.x, stock_top, rect.size.x, 54 if tall else 61), 32 if tall else 35, TEAL)
	var note_top := stock_top + (54 if tall else 61)
	face(city.rule_text(), Rect2(rect.position.x, note_top, rect.size.x, 48 if tall else 67), 28 if tall else 32, MUTED, false)
	var x := 34.0 if tall else 1450.0
	var w := 772.0 if tall else 868.0
	if tall:
		rule(34, 808, 806)
	else:
		h.draw_line(at(1385, 200), at(1385, 1200), FAINT, 2.0)
	y = 815 if tall else 203
	title_face(Loc.t("运营方式", "Service plan"), r(x, y, w * 0.58, 93), 37 if tall else 51)
	trailing(Loc.t("本地最佳  %d", "Local best  %d") % h.menu_best, r(x + w * 0.59, y, w * 0.41, 93), 28, MUTED)
	var options := [
		[Loc.t("资源", "Supply"), Loc.t("经典", "Classic"), Loc.t("发展", "Development"), config.is_development()],
		[Loc.t("目标", "Goal"), Loc.t("生存", "Survival"), Loc.t("无尽", "Endless"), config.endless],
		[Loc.t("布局", "Layout"), Loc.t("逐步扩张", "Growing"), Loc.t("管理 40 站", "40 stations"), config.manager],
	]
	for i in 3:
		var yy := 918 + i * 105 if tall else 365 + i * 151
		var height := 91 if tall else 110
		face(options[i][0], r(x, yy, 140, height), 31, MUTED)
		var span := (w - 162) / 2.0
		for j in 2:
			var key := "option_%d" % (i * 2 + j)
			var item := r(x + 160 + span * j, yy, span - 8, height)
			var checked := int(options[i][3]) == j
			hits[key] = item
			fill(item, INK if checked else MINT if item.has_point(mouse) else WHITE, 16, INK if checked else FAINT)
			mid(options[i][j + 1], item.grow(-12), 32, WHITE if checked else INK)
	var resource := Loc.t("用票款购置设备，每周结算维护费。", "Spend fares on equipment and upkeep.") if config.is_development() else (Loc.t("运量达标时选择升级。", "Earn upgrades with throughput.") if config.endless else Loc.t("每周二选一，扩充运力。", "Choose an upgrade each week."))
	var goal := Loc.t("不限时运营，挑战 30 秒峰值。", "Keep running and beat your 30s peak.") if config.endless else Loc.t("车站持续过载将结束运营。", "Avoid extended overcrowding to survive.")
	y = 1255 if tall else 864
	face(resource, r(x, y, w, 58), 29, MUTED, false)
	face(goal, r(x, y + 58, w, 58), 29, MUTED, false)
	action_button("start", r(x, minf(1478, area.end.y - 155) if tall else 1056, w, 116), Loc.t("常规发车", "Depart"), false, 38)
	finish_region()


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
	for i in floori((rect.size.x - 40) / 46):
		for j in floori((rect.size.y - 46) / 46):
			h.draw_circle(rect.position + Vector2(45 + i * 46, 50 + j * 46), 1.9, Color("#CED5CC"), true, -1, true)
	_terrain.draw(h)
	if preview_routes:
		_draw_routes(rect)
	else:
		_terrain.draw_names(h, city.landmarks, 26, 0.0, null, _raster_scale())
	# 地名和示例站点按真实位置绘制，按钮与图例共用图外的一行。
	_preview_footer = Rect2(rect.position.x, rect.end.y + 12, rect.size.x, 68)
	var marker := Rect2(_preview_footer.position, Vector2(204, _preview_footer.size.y))
	button("terrain_toggle", marker, Loc.t("查看地形", "Terrain") if preview_routes else Loc.t("线路示例", "Routes"), true, 24, INK)
	_terrain_key(city, rect, _preview_footer.grow_individual(-marker.size.x - 22, 0, 0, 0))


func _terrain_key(city: CityMap, rect: Rect2, tray: Rect2) -> void:
	var works := PackedStringArray()
	if not city.rivers.is_empty():
		works.append(Loc.t("水域用桥", "Bridge rivers"))
	if not city.mountains.is_empty():
		works.append(Loc.t("山地用隧道", "Tunnel through hills"))
	var crossing := "    ".join(works)
	var zone := TerrainSurvey.index_at((mouse - rect.position) * CityMaps.WORLD_SIZE / rect.size, city.restricted_zones)
	var restriction := ""
	if zone >= 0 or city.restricted_zones.size() == 1:
		restriction = Loc.t("禁建 · %s", "No build · %s") % _preview.level.restriction_text(maxi(0, zone))
	elif not city.restricted_zones.is_empty():
		restriction = Loc.t("斜纹区禁建", "Striped areas off limits")
	var legend := (crossing + "    " + restriction).strip_edges()
	if legend.is_empty():
		return
	var style := UiFonts.get_font(UiFonts.MEDIUM, true)
	var wanted := style.get_string_size(legend, HORIZONTAL_ALIGNMENT_LEFT, -1, _print_size(23)).x
	var tint := TerrainInk.FORBIDDEN if zone >= 0 else MUTED
	if wanted > tray.size.x and not crossing.is_empty() and not restriction.is_empty():
		var row := Rect2(tray.position, Vector2(tray.size.x, tray.size.y * 0.5))
		face(crossing, row, 23, MUTED, false)
		row.position.y += row.size.y
		face(restriction, row, 23, tint, false)
	else:
		face(legend, tray, 23, tint, false)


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
		var fraction := 0.41 if h.reduce_motion else 0.5 - 0.5 * cos(Time.get_ticks_msec() * 0.00045 + line.id * 2.0)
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
	var tall := narrow()
	var bg := rail_layout(Vector2(2400, 1320), Vector2(900, 1790))
	h.draw_rect(bg, PAPER)
	nav_back(Loc.t("选择城市", "Choose a city"), 900 if tall else 2400, "back", Loc.t("返回新局", "New service"))
	var pages := ceili(h.menu_cities.size() / 12.0)
	if pages > 1:
		var edge := 489 if tall else 1920
		var y := 8 if tall else 24
		chevron("cities_prev", r(edge, y, 86, 86), false)
		mid("%d / %d" % [city_page + 1, pages], r(edge + 98, y, 180, 86), 29)
		chevron("cities_next", r(edge + 287, y, 86, 86), true)
	else:
		trailing(Loc.t("线路   /   桥梁   /   隧道", "Lines  /  Bridges  /  Tunnels"),
			r(458, 12, 407, 86) if tall else r(1230, 19, 1080, 107), 30, MUTED)
	var cols := 2 if tall else 4
	var grid := r(24, 132, 852, 1632) if tall else r(69, 172, 2262, 1100)
	var span := grid.size / Vector2(cols, 6 if tall else 3)
	for i in 12:
		var index := city_page * 12 + i
		if index >= h.menu_cities.size():
			break
		var city: CityMap = h.menu_cities[index]
		var rect := Rect2(grid.position + span * Vector2(i%cols, i/cols), span).grow(-8 if tall else -13)
		var key := "city_%d" % index
		hits[key] = rect
		var active: bool = h.city_index == index
		fill(rect, MINT if active or rect.has_point(mouse) else WHITE, 18, TEAL if active else FAINT, 4 if active else 2)
		var gap := 20 if tall else 27
		var x := rect.position.x + gap
		var y := rect.position.y + 6
		var w := rect.size.x - gap * 2
		title_face(city.display_name(), Rect2(x, y, w - 68, 65), 36 if tall else 43, TEAL if active else INK)
		glyph("check" if active else "next", Vector2(rect.end.x - 44, y + 34), 38, TEAL if active else MUTED)
		var height := 117.0 if tall else 166.0
		var inset := Rect2(x, y + 68, height * 2.0, height)
		fill(inset, Color("#ECEBDD"), 10)
		if not _thumbnails.has(city) or _thumbnails[city][0] != inset:
			var settings := LevelData.new()
			city.configure(settings)
			var thumb := TerrainInk.new()
			thumb.build(settings, DrawUtil.rounded_rect(inset, 10), inset.position, inset.size / settings.world_size)
			_thumbnails[city] = [inset, thumb]
		_thumbnails[city][1].draw(h)
		var items := [["route", 7 if h.menu_config.manager else city.start_lines]]
		if not city.rivers.is_empty():
			items.append(["bridge", 5 if h.menu_config.manager else city.start_bridges])
		if not city.mountains.is_empty():
			items.append(["hill", 4 if h.menu_config.manager else city.start_tunnels])
		var cx := inset.end.x + (40 if tall else 48)
		for j in items.size():
			var cy := inset.get_center().y + (j - (items.size()-1)*0.5) * (41 if tall else 54)
			glyph(items[j][0], Vector2(cx, cy), 33 if tall else 40, TEAL)
			mid(str(items[j][1]), Rect2(cx + 28, cy - 22, 52, 44), 29 if tall else 31)
		var info := Rect2(x, inset.end.y + 6, w, rect.end.y - inset.end.y - 13)
		face(city.rule_text(), info, 26, MUTED, false)
	finish_region()


func _resume() -> void:
	var tall := narrow()
	var bg := rail_layout(Vector2(2400, 1320), Vector2(900, 1830))
	h.draw_rect(bg, PAPER)
	nav_back(Loc.t("我的存档", "Saved games"), 900 if tall else 2400, "back", Loc.t("更多玩法","More") if back_page=="more" else "")
	trailing(Loc.t("读档后保持暂停", "Resumes paused"), r(466, 10, 398, 90) if tall else r(1320, 20, 993, 103), 30, MUTED)
	for i in 2:
		var slot: String = ["auto", "manual"][i]
		var card := r(35, 143 + 832 * i, 830, 805) if tall else r(84 + 1135 * i, 205, 1098, 1024)
		fill(card, WHITE, 25, TEAL if _ticket_key == "load_" + slot else FAINT, 3.0)
		var pad := 32 if tall else 54
		var content := card.grow(-pad)
		var x := content.position.x
		var y := content.position.y
		var w := content.size.x
		glyph("clock" if i == 0 else "book", Vector2(x + 22, y + 30), 43, TEAL)
		face(Loc.t("自动存档", "Autosave") if i == 0 else Loc.t("手动存档", "Manual save"),
			Rect2(x + 62, y, w*0.5-62, 60), 32, TEAL)
		if not slots.has(slot):
			var damaged := NetworkCheckpoint.slot_exists(slot)
			var message := Loc.t("无法读取，已保留原文件", "Unreadable save. Files kept intact.") if damaged else Loc.t("还没有存档", "No save yet")
			var tip := Loc.t("从发展模式返回大厅时会自动保存。", "Leave a development run to autosave.")
			if i == 1:
				tip = Loc.t("发展模式中按 Ctrl+S 保存。", "Press Ctrl+S in development mode.")
				if h.touch_active or tall:
					tip = Loc.t("发展模式中点「运营 → 手动存档」。", "In development, tap Reports → Save game.")
			var center_y := card.get_center().y
			glyph("alert" if damaged else "train", Vector2(card.get_center().x, center_y-93), 103, RED if damaged else FAINT)
			mid(message, Rect2(x, center_y-12, w, 77), 44, RED if damaged else INK)
			if not damaged:
				mid(tip, Rect2(x, center_y+85, w, 76), 29, MUTED, false)
			continue
		var data: Dictionary = slots[slot]
		var state: Dictionary = data.simulation
		var offset: int = Time.get_time_zone_from_system().bias * 60
		var saved := Time.get_datetime_string_from_unix_time(int(data.saved_at) + offset, true).left(16)
		trailing(saved, Rect2(x + w * 0.5, y, w * 0.5, 60), 29, MUTED)
		if not _save_maps.has(slot):
			_save_maps[slot] = {"ink": Diagram.new(), "network": Diagram.preview_network(data),
				"city": NetworkCheckpoint.saved_city(data), "config": RunConfig.from_key(data.mode)}
		var view: Dictionary = _save_maps[slot]
		var map := Rect2(x, y + 80, w, w * 0.5)
		view.ink.draw(self, map, null, -1, view.network)
		var row := map.end.y + (9 if tall else 22)
		title_face(view.city.display_name(), Rect2(x, row, w * 0.48, 84), 49 if tall else 57)
		trailing(view.config.title(), Rect2(x + w * 0.5, row, w * 0.5, 84), 29, MUTED)
		var stats := Loc.t("第 %d 周    %d 站    %d 人次    %d 金币", "Week %d     %d stops     %d trips     %d coins") % [
			state.week_index, data.stations.size(), state.delivered, state.coins]
		face(stats, Rect2(x, row + 85, w, 61), 30 if tall else 33, INK, false)
		var height := 104 if tall else 113
		action_button("load_" + slot, Rect2(x, content.end.y - height, w, height), Loc.t("恢复调度", "Resume"), false, 36)
	finish_region()
