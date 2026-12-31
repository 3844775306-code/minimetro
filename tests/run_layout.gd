extends "res://tests/run_flow.gd"
## 复用真实场景和独立档案。旋转或调整窗口后重新取绘制生成的点击区。
const SIZES := [
	Vector2i(1280, 720), Vector2i(390, 844), Vector2i(844, 390), Vector2i(1366, 768),
	Vector2i(3440, 1440), Vector2i(1024, 768), Vector2i(768, 1024), Vector2i(640, 640),
	Vector2i(393, 873), Vector2i(1280, 1200), Vector2i(1024, 990), Vector2i(1920, 1080),
	Vector2i(360, 800), Vector2i(800, 360)
]
var _targets := 0
var _pages := 0
var _locale := ""
var _type := 2
var _points := {}
var _overflows := {}


func _check_type(kind: String, content: String, px: int, box: Vector2, measured: Vector2) -> void:
	var key := kind + " " + content.left(68).replace("\n", " ")
	if not _overflows.has(key):
		_overflows[key] = true
		print("TYPE OVERFLOW ", root.size, " ", key, " ", px, "px ", box, " -> ", measured)


func _exercise() -> void:
	h.section("layout")
	preload("res://ui/transit_panel.gd").overflow_check = _check_type
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--locale="):
			_locale = arg.trim_prefix("--locale=")
		if arg.begins_with("--type="):
			_type = clampi(arg.trim_prefix("--type=").to_int(),0,2)
	save.profile.settings.font_step = _type
	save.profile.settings.reduce_motion = true
	save.profile.settings.show_tips = false
	save.apply_settings()
	root.size = SIZES[0]
	await _frames()
	await _menu("new")
	await _menu("cities")
	await _menu("city_9")
	game.pending_seed = 37
	hud.menu_config = RunConfig.new("development", true, true)
	await _menu("start")
	game.paused = true
	await _drag([2, 28, 4])
	await _key(KEY_S, true)
	await _leave_shortcut()
	h.check(hud.departures.slots.size() == 2, "图形和读档使用本次实际建设的线路")
	if hud.departures.slots.size() != 2:
		return
	for i in SIZES.size():
		root.size = SIZES[i]
		save.profile.settings.language = _locale if _locale!="" else ("zh" if i % 2 == 0 else "en")
		save.apply_settings()
		hud.departures.reload_slots()
		await _frames()
		await _lobby()
		await _secondary()
	await _menu("load_auto")
	if hud.mode_menu:
		h.check(false, "续局后检查运营界面")
		return
	for size in SIZES:
		root.size = size
		save.profile.settings.reduce_motion = size == Vector2i(393, 873)
		save.apply_settings()
		await _frames()
		await _network()
	await _leave_shortcut()
	await _menu("puzzles")
	await _menu("level/10")
	await _menu("strait")
	for size in SIZES:
		root.size = size
		await _frames()
		_scan("布线", _network_targets())
	for route in preload("res://tests/test_dispatch.gd").ROUTES.strait:
		await _drag(route)
	await _control("dispatch")
	for i in 7500:
		main.simulation.tick(Simulation.STEP)
		if main.simulation.is_over:
			break
	await _frames()
	h.check(hud.game_over, "进入复盘")
	for size in SIZES:
		root.size = size
		await _frames()
		_scan("复盘", hud.dialogs.hits)
	preload("res://ui/transit_panel.gd").overflow_check = Callable()
	h.eq(_overflows.size(), 0, "预置文字应完整排入布局")
	print("LAYOUT %d sizes · %d screens · %d targets · locale=%s type=%d" % [SIZES.size(), _pages, _targets, _locale, _type])
	print("TOUCH ",JSON.stringify(_points))


func _lobby() -> void:
	var menu = hud.departures
	_scan("大厅", menu.hits)
	await _menu("new")
	_scan("新局", menu.hits)
	await _menu("cities")
	_scan("选城", menu.hits)
	await _menu("back")
	await _menu("back")
	for page in ["resume", "more", "puzzles", "honors"]:
		await _menu(page)
		if page == "puzzles":
			await _menu("level/10")
		_scan(page, menu.hits)
		if page == "puzzles":
			await _menu("builder")
			_scan("自制关卡入口", menu.studio.hits)
			await _design("back")
			h.check(menu.page == "puzzles" and menu.puzzle_index == 10, "从自制关卡退回原选关页")
		if page == "more":
			await _menu("resume")
			_scan("更多玩法/我的存档", menu.hits)
			await _key(KEY_ESCAPE)
			h.eq(menu.page, "more", "从存档返回更多玩法")
			await _menu("news")
			h.check(hud.handbook.active and hud.handbook.page == hud.handbook.NEWS, "更多玩法直达本版更新")
			await _key(KEY_ESCAPE)
		if page == "honors":
			await _menu("challenges")
			_scan("城市挑战", menu.hits)
		await _menu("back")
	await _menu("campaign")
	var panel = hud.campaign
	_scan("战役", panel.hits)
	await _target(panel.hits, "cities")
	_scan("切换战役", panel.hits)
	await _target(panel.hits, "city/wuhan")
	await _key(KEY_ESCAPE)


func _secondary() -> void:
	await _menu("guide")
	for index in 6:
		if index>0:
			await _target(hud.handbook.hits,"next")
		_scan("指南/%d" % index,hud.handbook.hits)
	await _key(KEY_ESCAPE)
	await _menu("settings")
	for index in 4:
		await _dialog("section/%d" % index)
		_scan("设置/%d" % index,hud.dialogs.hits)
	await _dialog("row_0")
	await _menu("workshop")
	await _design("sandbox")
	_scan("工坊",hud.departures.studio.hits)
	await _design("puzzle")
	_scan("自制关卡",hud.departures.studio.hits)
	await _design("sandbox")
	await _design("back")
	await _menu("more")
	for key in ["daily","map_rank","hall"]:
		await _menu(key)
		_scan(key,hud.records.hits)
		await _key(KEY_ESCAPE)
	await _menu("community")
	_scan("社区",hud.community.hits)
	if hud.community.hits.has("examples"):
		await _target(hud.community.hits,"examples")
		_scan("示例",hud.community.hits)
		await _target(hud.community.hits,"open")
		_scan("导入预览",hud.community.hits)
		await _target(hud.community.hits,"back")
	await _key(KEY_ESCAPE)
	await _menu("back")


func _network_targets() -> Dictionary:
	var bounds: Dictionary = hud.controls.hits.duplicate()
	for item in hud._line_chips:
		bounds["line/%d" % item.id] = item.rect
	bounds.merge(hud._stock_rects)
	return bounds


func _network() -> void:
	var view := root.get_visible_rect().size
	var xf := root.get_canvas_transform()
	var safe: Rect2 = hud.controls.map_area(view)
	var net: MetroNetwork = main.network
	_scan("运营", _network_targets())
	for station in net.stations:
		h.check(safe.has_point(xf * station.pos), "%s 自动视野保留站点 %d" % [root.size, station.id])
	var a: Vector2 = xf * net.stations[24].pos
	var b: Vector2 = xf * net.stations[25].pos
	_finger(0, a, true)
	_slide(0, b)
	await _frames()
	var box: Rect2 = hud.controls.toolbar_space(view) * hud.controls._works_box()
	h.check(hud.controls._quoting() and not box.intersects(safe), "%s 报价不压住自动取景" % root.size)
	var board := xf * Rect2(Vector2.ZERO, net.level.world_size)
	if root.size == Vector2i(390, 844):
		h.check(hud.track_detail.visible and not hud.track_detail.get_rect().intersects(board), "长竖屏在图外显示落点")
		h.check(hud.track_detail.mouse_filter == Control.MOUSE_FILTER_IGNORE, "放大图不抢触摸")
	if hud.reduce_motion or view.x > view.y:
		h.check(not hud.track_detail.visible, "减少动态效果或横屏时不额外放大")
	_scan("拖轨", _network_targets())
	var choice: Rect2 = hud.controls.hits.get("compare_0", Rect2())
	if choice.has_area():
		_finger(1, choice.get_center(), true)
		_finger(1, choice.get_center(), false)
		await _frames()
	h.check(hud.controls.hits.has("compare_2"), "第二指展开走向")
	_scan("比选", _network_targets())
	if root.size == Vector2i(390, 844):
		for key in ["compare_0", "compare_1", "compare_2"]:
			var hit: Rect2 = hud.controls.hits.get(key, Rect2())
			h.check(hit.size.x > 0.8 * view.x and not hit.intersects(board), "竖屏比选按钮不遮挡站点 " + key)
	_finger(0, b, false, true)
	await _frames()
	h.check(not hud.track_detail.visible and main.editor.preview_segments.is_empty(), "撤销手势关闭放大图和草稿")
	await _click(root.get_canvas_transform() * net.stations[28].pos)
	_scan("车站", hud.controls.hits)
	await _control("room")
	for j in 4:
		if j > 0:
			await _room("tab%d" % j)
		_scan("调度%d" % j, hud.room.hits)
	await _room("tab0")
	await _room("gap+")
	_scan("调度编辑",hud.room.hits)
	await _room("close")
	_scan("调度退出",hud.room.hits)
	await _room("discard")
	await _control("close_station")
	await _tap_button(hud.controls.hits, "reports")
	_scan("运营报告", hud.reports.hits)
	for key in ["routes","weekly","manage"]:
		await _report(key)
		_scan(key,hud.reports.hits)
	h.check(hud.reports.hits.has("save"), "发展模式从运营报告进入手动存档")
	await _tap_button(hud.reports.hits, "goals")
	h.check(hud.reports.active and hud.reports.tab == 4, "触屏按手册提示从运营查看城市挑战")
	_scan("本局进度", hud.reports.hits)
	await _tap_button(hud.reports.hits, "close")
	h.check(not hud.reports.active and game.paused, "退出本局进度保留暂停")
	await _control("shop")
	_scan("商店",hud.dialogs.hits)
	await _key(KEY_B)
	await _control("blueprint")
	_scan("蓝图",hud.blueprints.hits)
	await _target(hud.blueprints.hits,"pick1")
	await _key(KEY_ESCAPE)
	if hud.blueprints.active:
		_scan("蓝图取消",hud.blueprints.hits)
		await _target(hud.blueprints.hits,"discard")
	await _control("leave")
	_scan("离开", hud.dialogs.hits)
	await _dialog("stay")


func _tap_button(hits: Dictionary, key: String) -> void:
	var box: Rect2 = hits.get(key, Rect2())
	h.check(box.has_area(), "可轻触 " + key)
	if not box.has_area():
		return
	_finger(0, box.get_center(), true)
	_finger(0, box.get_center(), false)
	await _frames()


func _scan(scene: String, hits: Dictionary) -> void:
	_pages += 1
	var keys := hits.keys()
	var screen := root.get_visible_rect().grow(0.1)
	var id := "%s %s" % [root.size, scene]
	h.check(not keys.is_empty(), id + " 有可交互内容")
	for i in keys.size():
		var key: String = keys[i]
		var rect: Rect2 = hits[key]
		_targets += 1
		if root.size in [Vector2i(360,800),Vector2i(800,360)] and key in [
				"start","new","build","confirm","buy_train","row_0","go","load_auto","play","save","leave","accept"]:
			var px := rect.size * Vector2(root.size)/root.get_visible_rect().size
			var label := ("P " if root.size.y>root.size.x else "L ") + scene + "/" + key
			var dp := root.get_visible_rect().size.x/root.size.x
			var target := preload("res://ui/transit_panel.gd").touch_bounds(rect,root.get_visible_rect(),dp)
			h.check(minf(target.size.x,target.size.y)>=47.99*dp,id+" 主要触控候选区至少 48 dp "+key)
			h.check(screen.encloses(target),id+" 扩大的触控区不越界 "+key)
			var panel = hud.active_panel()
			if panel!=null and panel.hits.has(key):
				h.eq(panel.touch_hit(rect.get_center(),dp),key,id+" 触控区扩展不会抢相邻按钮 "+key)
			_points[label] = snappedf(minf(px.x,px.y),0.1)
		h.check(rect.has_area() and screen.encloses(rect), id + " 范围 " + key)
		# 抵消屏幕坐标来回变换时的浮点舍入，不允许有可见的交叠。
		for j in i:
			var other: Rect2 = hits[keys[j]]
			if rect.grow(-0.1).intersects(other.grow(-0.1)):
				h.check(false, id + " 重叠 " + key + " / " + str(keys[j]))
