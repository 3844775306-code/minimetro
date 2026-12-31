extends SceneTree
## tests/account_flow.py 启动一次性回环服务和隔离档案。不可指向线上服务。
var h := TestHarness.new()
var api
var save
var panel
var main
var folder := ""
const EMAIL := "rail-test@example.invalid"
const SAMPLE := "only-in-fixture-1"
const NEW_PASS := "only-in-fixture-2"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var options := OS.get_cmdline_user_args()
	if options.size() != 2 or DisplayServer.get_name() != "headless" or not OS.is_debug_build() \
			or not options[0].is_valid_int() or not options[1].get_file().begins_with("railweft-account-"):
		print("Use tests/account_flow.py with a debug Godot build.")
		quit(2)
		return
	folder = options[1]
	root.size = Vector2i(390,844)
	save = root.get_node("Save")
	api = root.get_node("RailAccount")
	api._headless_test_port = int(options[0])
	api._path = "user://test-signed.json"
	save.profile_path = "user://fixture-a.json"
	save.profile = Profile.new()
	save.profile.record_score("classic", 837)
	save.profile.record_puzzle("rush", 3, 51.25)
	save.profile.settings.font_step = 2
	save.apply_settings()
	root.get_node("Game").intro_played = true
	change_scene_to_file("res://main.tscn")
	await _frames()
	main = current_scene
	panel = main.account
	await _exercise()
	for failure in h.failures:
		print("FAIL ",failure)
	print("ACCOUNT FLOW %s (%d checks)" % ["PASSED" if h.failures.is_empty() else "FAILED", h.checks])
	await root.get_node("Audio").finish()
	quit(0 if h.failures.is_empty() else 1)


func _exercise() -> void:
	h.section("账号/入口与输入")
	var from_home: Rect2 = main.hud.departures.hits.account
	await _click(from_home.get_center(), true)
	h.check(panel.visible and panel.page == "bind","竖屏点击大厅账号")
	if not panel.visible:
		return
	await _click(panel.fields.email.get_global_rect().get_center(),true)
	h.check(panel.fields.email.has_focus(), "触摸激活邮箱输入框")
	_key(KEY_N)
	await _frames()
	h.check(main.hud.departures.page == "", "输入时不触发游戏快捷键")
	panel.fields.email.text = EMAIL
	h.check(panel.fields.email.virtual_keyboard_type == LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS, "邮箱键盘")
	await _click(panel.fields.code.get_global_rect().get_center(), true)
	h.check(panel.fields.code.has_focus() and panel.fields.code.virtual_keyboard_type == LineEdit.KEYBOARD_TYPE_NUMBER, "触摸切换数字键盘")
	panel.fields.code.text = "1234567"
	h.check(panel.fields.code.text == "123456", "验证码限六位")
	_key(KEY_ENTER)
	await _frames()
	h.check(panel.fields.password.has_focus() and panel.fields.password.virtual_keyboard_type == LineEdit.KEYBOARD_TYPE_PASSWORD, "回车转入密码框")
	for field in ["email", "code", "password"]:
		await _click(panel.fields[field].get_global_rect().get_center(), true)
		h.check(panel.fields[field].has_focus() and panel.fields[field].virtual_keyboard_enabled, "连续切换保留键盘 "+field)
	h.check(panel.fields.email.text == EMAIL and panel.fields.code.text == "123456", "来回切换保留输入")
	panel.fields.password.text = SAMPLE
	panel.fields.password.secret = false
	for window_size in [Vector2i(844,390), Vector2i(390,844)]:
		root.size = window_size
		await _frames()
		h.check(panel.fields.email.text == EMAIL and panel.fields.password.text == SAMPLE, "旋转保留正在编辑的表单")
		h.check(panel.fields.password.has_focus() and panel.fields.password.secret, "旋转恢复焦点并重新隐藏密码")
	_key(KEY_ESCAPE)
	await _frames()
	h.check(not panel.visible and main.hud.mode_menu,"Esc 只关闭账号")
	await _click(main.hud.departures.hits.settings.get_center())
	await _click(main.hud.dialogs.hits["section/3"].get_center())
	await _click(main.hud.dialogs.hits.account.get_center())
	h.check(panel.visible and panel.page=="bind","设置存档入口")
	h.check(panel.fields.email.text.is_empty() and panel.fields.password.text.is_empty(), "重新打开不保留上次表单")
	await _button("submit")
	h.check(panel._bad and api.busy.is_empty(),"错误表单不发出请求")
	panel.fields.email.text = EMAIL
	await _button("send")
	h.check(panel.buttons.send.disabled and api.wait_seconds(EMAIL)>0, "发送后重发倒计时")
	var code := _mail("bind")
	if code.is_empty():
		return
	panel.fields.code.text = code
	root.size = Vector2i(844,390)
	await _frames()
	h.check(panel.fields.email.text == EMAIL and panel.fields.code.text == code, "横竖屏保留表单")
	panel.fields.password.text = SAMPLE
	h.check(panel.fields.password.secret, "密码默认为不可见")
	await _button("reveal")
	h.check(not panel.fields.password.secret, "允许临时查看")
	await _button("reveal")
	await _button("remember")
	await _button("submit")
	h.check(api.verified and panel.page == "profile" and panel.fields.is_empty(), "注册确认后清空输入")
	if not api.verified:
		print("FORM ",panel._status)
		return
	h.check(FileAccess.file_exists(api._path), "主动选择记住登录")
	h.check(api.synced==0 and save.profile.best_score("classic")==837, "绑定不会自动传进度")
	await _button("sync")
	h.check(api.synced>0,"手动合并")
	_key(KEY_ESCAPE)
	await _frames()
	h.check(main.hud.settings_menu and main.hud.settings_section==3, "关闭后回到存档选项")
	api._session = ""
	api.verified = false
	api.restore()
	await _click(main.hud.dialogs.hits.account.get_center())
	await _idle()
	h.check(api.verified and panel.page=="profile","重新打开验证记住的会话")
	await _button("logout")
	h.check(not api.has_ticket() and not FileAccess.file_exists(api._path) and save.profile.best_score("classic")==837,"退出仅清理登录")
	h.section("账号/重置与跨设备")
	save.profile_path = "user://fixture-b.json"
	save.profile = Profile.new()
	save.profile.settings.player_id = "device-b"
	save.profile.settings.language = "en"
	save.profile.record_score("classic", 300)
	save.profile.record_puzzle("rush", 2, 40.0)
	save.apply_settings()
	panel.fields.email.text = EMAIL
	await _button("forgot")
	api._cooldown.clear() # 本机测试时钟由配套 Python 服务推进。
	await _frames()
	await _button("send")
	var reset := _mail("reset")
	if reset.is_empty():
		return
	panel.fields.code.text = reset
	panel.fields.password.text = NEW_PASS
	await _button("submit")
	h.check(panel.page=="login" and not api.verified,"重置后重新登录")
	panel.fields.email.text = EMAIL
	panel.fields.password.text = SAMPLE
	await _button("submit")
	h.check(panel._bad and not api.verified, "旧密码不再有效")
	panel.fields.password.text = NEW_PASS
	await _button("submit")
	h.check(api.verified and not FileAccess.file_exists(api._path), "默认不持久化新会话")
	if not api.verified:
		return
	h.check(save.profile.best_score("classic")==300,"换账号或设备不会静默合并")
	await _button("sync")
	h.check(save.profile.best_score("classic")==837 and save.profile.settings.puzzle_stars.rush==3, "跨设备取更高成绩")
	h.check(save.profile.settings.puzzle_best.rush==40.0 and save.profile.settings.player_id=="device-b", "保留更快时间和设备信息")
	h.check(save.load_profile() and save.profile.best_score("classic")==837, "本机写入后可重读")
	await _button("remove")
	_key(KEY_ESCAPE)
	await _frames()
	h.check(panel.page=="profile" and api.verified,"取消注销")
	await _button("remove")
	panel.fields.password.text = NEW_PASS
	await _button("delete")
	h.check(not api.has_ticket() and save.profile.best_score("classic")==837, "注销不影响本机")
	h.section("账号/回执丢失")
	var recovery := "rail-recover@example.invalid"
	await _button("bind")
	panel.fields.email.text = recovery
	await _button("send")
	var lost := _mail("lost")
	if lost.is_empty():
		return
	panel.fields.code.text = lost
	panel.fields.password.text = SAMPLE
	await _button("remember")
	await _button("submit")
	h.check(panel.page == "bind" and panel._bad, "绑定回执丢失时不显示成功")
	h.check(not api.has_ticket() and not FileAccess.file_exists(api._path), "未确认会话不可落盘")
	h.check(save.profile.best_score("classic") == 837, "回执丢失时保留原档案")
	await _button("login")
	h.check(panel.fields.email.text == recovery and panel.fields.password.text.is_empty(), "换页时仅保留邮箱")
	panel.fields.password.text = SAMPLE
	await _button("submit")
	h.check(api.verified and api.synced == 0 and panel.page == "profile", "可用刚设置的密码直接登录，账号间纪录独立")
	if api.verified:
		await _button("remove")
		panel.fields.password.text = SAMPLE
		await _button("delete")
		h.check(not api.has_ticket() and not FileAccess.file_exists(api._path), "注销后移除恢复的票据")
	panel.close()


func _frames() -> void:
	for _i in 5:
		await process_frame


func _idle() -> void:
	var deadline := Time.get_ticks_msec() + 25000
	while not api.busy.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	h.check(api.busy.is_empty(), "请求可结束")
	await _frames()


func _mail(purpose: String) -> String:
	var path := folder.path_join(purpose + ".pin")
	h.check(FileAccess.file_exists(path),"隔离邮箱收到 "+purpose)
	if not FileAccess.file_exists(path):
		print("FORM ",panel._status)
		return ""
	return FileAccess.get_file_as_string(path)


func _button(id: String) -> void:
	if not panel.buttons.has(id):
		h.check(false,"按钮 "+id+" 不存在于 "+panel.page)
		return
	await _click(panel.buttons[id].get_global_rect().get_center(),true)
	await _idle()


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
