extends SceneTree
## tests/dispatch_flow.py 创建一次性服务和临时玩家档案。只允许无窗口调试版。
var h := TestHarness.new()
var main
var panel
var game
var save
const Dispatch := preload("res://data/live_dispatch.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or DisplayServer.get_name() != "headless" or not OS.is_debug_build() \
			or not args[0].is_valid_int() or not args[1].get_file().begins_with("railweft-board-") \
			or not OS.get_user_data_dir().replace("\\","/").begins_with(args[1].replace("\\","/") + "/"):
		print("Use tests/dispatch_flow.py with an isolated debug Godot build.")
		quit(2)
		return
	root.size = Vector2i(390,844)
	game = root.get_node("Game")
	game.intro_played = true
	save = root.get_node("Save")
	save.profile = Profile.new()
	save.profile.record_score("classic",98)
	save.profile.settings.font_step = 2
	save.apply_settings()
	change_scene_to_file("res://main.tscn")
	await _frames()
	main = current_scene
	panel = main.bulletin
	panel.feed._headless_test_port = int(args[0])
	await _exercise()
	for failure in h.failures:
		print("FAIL ",failure)
	print("DISPATCH FLOW %s (%d checks)" % ["PASSED" if h.failures.is_empty() else "FAILED",h.checks])
	await root.get_node("Audio").finish()
	quit(0 if h.failures.is_empty() else 1)


func _exercise() -> void:
	h.section("公告/大厅触摸")
	var entry: Rect2 = main.hud.departures.hits.bulletin
	h.check(not main.hud.departures.hits.account.intersects(entry),"入口不与账号重叠")
	await _click(entry.get_center(),true)
	await _idle()
	h.check(panel.visible and panel.notes.has("headline") and panel.feed.error.is_empty(),"空白版本显示空状态")
	_key(KEY_N)
	await _frames()
	h.check(main.hud.departures.page == "","浮层阻止底层快捷键")
	await _button("refresh")
	await _idle()
	h.check(panel.feed.data.has("notice") and panel.feed.data.has("event"),"读取双项排期")
	if not panel.feed.data.has("event"):
		print("feed ",panel.feed.error)
		return
	await _button("notice")
	h.check(panel._pages > 1,"长公告分页")
	h.check(panel.notes.title.get_line_count() <= panel.notes.title.get_visible_line_count(),"长标题完整显示")
	var body: Label = panel.notes.body
	var total := body.get_line_count()
	var lines := 0
	for n in panel._pages:
		panel._page = n
		panel._paginate()
		await _frames()
		h.eq(body.lines_skipped,lines,"续页起点与上页衔接")
		lines += mini(body.get_visible_line_count(),total-body.lines_skipped)
	h.eq(lines,total,"从首页到末页不遗漏文字")
	panel._page = 0
	panel._paginate()
	if panel.buttons.has("next"):
		await _button("next")
		h.eq(panel._page,1,"翻到第二页")
		await _button("prev")
		h.eq(panel._page,0,"返回首页")
	root.size = Vector2i(1366,768)
	await _frames()
	h.check(not panel._phone and panel.visible,"旋转屏幕后仍可阅读")
	await _button("event")
	h.check(panel.buttons.has("start"),"活动有开始按钮")
	await _button("start")
	await _idle()
	h.check(current_scene == main and panel.visible and not panel.buttons.has("start"),"报名时撤回不会开局")
	await _button("refresh")
	await _idle()
	await _button("event")
	if not panel.buttons.has("start"):
		h.check(false,"恢复可报名的活动")
		return
	var id: String = panel.feed.data.event.id
	await _click(panel.buttons.start.get_global_rect().get_center(),false)
	for i in 800:
		if current_scene != null and current_scene != main:
			break
		await process_frame
	await _frames()
	h.check(game.config.is_challenge(),"鼠标开始挑战")
	if not game.config.is_challenge():
		return
	main = current_scene
	var sim: Simulation = main.simulation
	h.eq(game.city_id,"wuhan","固定城市")
	h.eq(game.run_seed,789,"固定种子")
	h.eq(sim.challenge_target,30,"独立送达目标")
	h.check(not main._can_save() and not sim.milestones.enabled,"不覆盖存档或解锁成就")
	h.check(not game.is_daily(),"不占用每日机会")
	var profile := String(save.profile.to_json())
	game.paused = true
	sim.elapsed = 179.99
	sim.delivered = 33
	sim.tick(1.0/30.0)
	await _frames()
	h.check(sim.is_over and main.hud.game_over and sim.elapsed == 180.0,"到时立即结算")
	h.eq(Dispatch.best(id),33,"独立活动成绩")
	h.eq(String(save.profile.to_json()),profile,"结算不改常规纪录和成就")
	h.check(main.hud.dialogs.hits.has("retry"),"结算可回到活动")
	_key(KEY_M)
	await _frames()
	h.check(current_scene.hud.mode_menu and not game.config.is_challenge(),"返回普通大厅")
	_key(KEY_B)
	await _frames()
	h.check(current_scene.bulletin.visible,"快捷键打开")
	_key(KEY_ESCAPE)
	await _frames()
	h.check(not current_scene.bulletin.visible,"返回关闭")


func _idle() -> void:
	var deadline := Time.get_ticks_msec()+20000
	while panel.feed.request != null and Time.get_ticks_msec()<deadline:
		await process_frame
	await _frames()
	h.check(panel.feed.request == null,"收到回环响应")


func _button(id: String) -> void:
	if not panel.buttons.has(id):
		h.check(false,"缺少按钮 "+id)
		return
	await _click(panel.buttons[id].get_global_rect().get_center(),true)


func _frames() -> void:
	for _i in 6:
		await process_frame


func _click(point: Vector2, finger := false) -> void:
	for pressed in [true, false]:
		if finger:
			var touch := InputEventScreenTouch.new()
			touch.position = point
			touch.pressed = pressed
			touch.index = 0
			root.push_input(touch, true)
		else:
			var mouse := InputEventMouseButton.new()
			mouse.position = point
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.pressed = pressed
			root.push_input(mouse,true)
	await _frames()


func _key(code: Key) -> void:
	for down in [true,false]:
		var input := InputEventKey.new()
		input.keycode = code
		input.pressed = down
		root.push_input(input, true)
