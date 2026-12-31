extends "res://tests/run_layout.gd"
## 遍历内容长度不同的内置页面，复用布局测试的越界检查。
## godot --headless --path . --script res://tests/run_typesetting.gd -- --mobile-ui
const Campaigns := preload("res://data/campaigns.gd")
const TransitPanel := preload("res://ui/transit_panel.gd")
var _views := 0


func _exercise() -> void:
	h.section("layout/content")
	TransitPanel.overflow_check = _check_type
	save.profile.settings.font_step = 2
	save.profile.settings.reduce_motion = true
	save.profile.settings.show_tips = false
	for size in [Vector2i(360, 800), Vector2i(800, 360), Vector2i(1366, 768),
			Vector2i(780, 1688), Vector2i(1688, 780)]:
		root.size = size
		for locale in ["zh", "en"]:
			save.profile.settings.language = locale
			save.apply_settings()
			await _frames()
			await _cities_and_puzzles()
			await _campaigns()
			await _notices()
	TransitPanel.overflow_check = Callable()
	h.eq(_overflows.size(), 0, "城市、关卡、战役和字体许可的文字完整显示")
	print("TYPESET %d views · 2 languages · 124%% · %d overflows" % [_views, _overflows.size()])


func _read(panel, key: String) -> void:
	panel.hits.clear()
	hud.queue_redraw()
	await process_frame
	await process_frame
	h.check(panel.hits.has(key), "实际绘制 " + key)
	_views += 1


func _cities_and_puzzles() -> void:
	await _menu("new")
	var menu = hud.departures
	for index in hud.menu_cities.size():
		hud.city_index = index
		for show_routes in [false, true]:
			menu.preview_routes = show_routes
			await _read(menu, "terrain_toggle")
			var area: Rect2 = menu._preview_rect
			var footer: Rect2 = menu._preview_footer
			h.check(footer.has_area() and footer.position.y > area.end.y and
				footer.position.x >= area.position.x and footer.end.x <= area.end.x,
				"地名和示例站点不受按钮、图例遮挡 " + menu._city.id)
	menu.preview_routes = false
	await _menu("back")
	await _menu("puzzles")
	for index in DispatchPuzzles.IDS.size():
		menu.select_puzzle(index)
		await _read(menu, "level/%d" % index)
	await _menu("back")


func _campaigns() -> void:
	await _menu("campaign")
	for city in Campaigns.CITIES:
		hud.campaign.open(city)
		for era in 3:
			hud.campaign.selected = era
			await _read(hud.campaign, "era/%d" % era)
	await _key(KEY_ESCAPE)


func _notices() -> void:
	await _menu("guide")
	await _target(hud.handbook.hits, "credits")
	var notice = hud.handbook.notices
	await _target(notice.hits, "font")
	h.eq(notice.section, 0, "打开字体许可")
	for page in notice._pages.size():
		notice.page = page
		await _read(notice, "font")
	await _key(KEY_ESCAPE)
	await _key(KEY_ESCAPE)
