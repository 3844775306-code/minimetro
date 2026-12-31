extends SceneTree
## godot --headless --path . --script res://tests/run_flow.gd
## 用实际场景、HUD 点击区和视口输入验证跨场景流程。模拟存档独立命名，禁止联网。
var h := TestHarness.new()
var main
var hud
var game
var save
var prefix := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() != "headless" or root.get_node("Cloud").is_remote():
		print("Flow checks require an offline headless session.")
		quit(2)
		return
	# 无窗口默认窗口实际只有 64×64。显式指定窗口，才能覆盖不同纵横比的布局和输入。
	var options := OS.get_cmdline_user_args()
	if "--flow-desktop" in options:
		root.size = Vector2i(1280, 720)
	elif "--flow-portrait" in options:
		root.size = Vector2i(390, 844)
	print("FLOW WINDOW ", root.size, "   CANVAS ", root.get_visible_rect().size)
	game = root.get_node("Game")
	save = root.get_node("Save")
	prefix = "user://flow_%d_%d_" % [OS.get_process_id(), Time.get_ticks_usec()]
	NetworkCheckpoint.slot_prefix = prefix
	save.profile_path = prefix + "profile.json"
	_profile_recovery()
	save.profile = Profile.new()
	save.apply_settings()
	game.intro_played = true
	change_scene_to_file("res://main.tscn")
	await _frames()
	await _exercise()
	await _finish()


func _exercise() -> void:
	h.section("flow/menu")
	h.check(hud.mode_menu and not hud.name_edit_open, "新用户可直接进入首页")
	if hud.departures.hits.is_empty():
		h.check(false, "首页存在可点击的区域")
		return
	await _key(KEY_TAB)
	h.eq(hud.departures.focus_key, "tutorial", "空存档时车票先带新玩家学画第一条线")
	await _key(KEY_TAB)
	h.eq(hud.departures.focus_key, "new", "Tab 焦点移到新局")
	await _key(KEY_ENTER)
	h.check(hud.mode_menu and hud.departures.page == "setup", "按回车打开规则页")
	await _menu("back")
	await _pad_navigation()
	await _map_editor_touch()
	await _preferences()
	await _key(KEY_A)
	h.check(hud.departures.page == "honors" and not hud.departures.city_goals, "按 A 打开三星成就手册")
	await _medal_book()
	await _menu("badge/beijing")
	await _menu("challenge_beijing")
	h.eq(hud.menu_cities[hud.city_index].id, "beijing", "挑战卡可以选中城市")
	h.eq(hud.departures.page, "setup", "城市挑战进入规则设置")
	await _menu("back")
	var launch: Rect2 = hud.departures.hits.new
	var story: Rect2 = hud.departures.hits.campaign
	h.check(story.size.y >= launch.size.y and not launch.intersects(story), "首页并列提供独立战役入口")
	await _key(KEY_C)
	h.check(hud.campaign.active and hud.campaign.city.id == "beijing", "C 直接打开当前城市的战役")
	await _key(KEY_C)
	h.check(not hud.campaign.active and hud.mode_menu, "C 关闭战役选城")
	_finger(1, story.get_center(), true)
	_finger(1, story.get_center(), false)
	await _frames()
	h.check(hud.campaign.active and hud.campaign.city.id == "beijing", "轻触主菜单战役入口也可进入")
	await _key(KEY_ESCAPE)
	await _menu("settings")
	h.check(hud.settings_menu, "菜单设置可打开")
	await _dialog("row_7")
	h.check(main.level.accessible_colors, "高对比色立即应用")
	await _dialog("row_4")
	h.eq(save.get_setting("language"), "en", "切换英文")
	await _dialog("row_0")
	h.check(not hud.settings_menu and not main.editor.is_processing_unhandled_input(), "返回首页不会启用背后的编辑器")
	await _key(KEY_ENTER)
	h.check(game.is_tutorial() and hud.tutorial_active, "没有存档或焦点时，回车跟随车票进入教程")
	await _click(hud._tutorial_skip_rect.get_center())
	h.check(hud.mode_menu and not game.is_tutorial(), "跳过后返回首页")
	await _tutorial()
	await _menu("new")
	await _menu("cities")
	await _menu("city_7")
	h.eq(hud.menu_cities[hud.city_index].id, "chongqing", "选重庆")
	await _menu("terrain_toggle")
	h.check(hud.departures.preview_routes, "选城预览切换线路示例")
	_check_city_previews()
	await _menu("terrain_toggle")
	h.check(not hud.departures.preview_routes, "选城预览返回地形图")
	await _menu("option_1")
	await _menu("option_3")
	await _menu("option_5")
	game.pending_seed = 17
	await _menu("start")
	if not game.is_development():
		h.check(false, "启动发展模式")
		return
	await _development()
	await _terrain()
	await _old_city()
	await _puzzles()
	await _workshop()
	await _gallery()
	await _campaign()
	await _daily()
	await _invalid_map()


func _medal_book() -> void:
	const Goals := preload("res://sim/milestones.gd")
	var menu = hud.departures
	var initial: Dictionary = save.get_setting("honors", {}).duplicate(true)
	for page in 2:
		if page == 1:
			await _menu("challenges")
		var keys := Goals.GOALS.keys() if page == 0 else Goals.CITIES.keys()
		for id in keys:
			await _menu("badge/" + id)
			h.eq(menu._selected[page], id, "点选徽章 " + id)
			if page == 1:
				h.check(menu.hits.has("challenge_" + id), "城市挑战直达本城 " + id)
		await _key(KEY_RIGHT)
		h.eq(menu._selected[page], keys.front(), "方向键循环浏览")
	h.eq(save.get_setting("honors", {}), initial, "查看徽章不改动星级和进度")


func _pad(id: JoyButton) -> void:
	for down in [true,false]:
		var joy := InputEventJoypadButton.new()
		joy.button_index = id
		joy.pressed = down
		root.push_input(joy,true)
	await _frames()


func _pad_navigation() -> void:
	h.section("flow/gamepad")
	hud.departures.focus_key = ""
	await _pad(JOY_BUTTON_DPAD_DOWN)
	h.check(hud.navigation.gamepad and hud.departures.focus_key=="tutorial","手柄聚焦第一项")
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	h.eq(hud.departures.focus_key,"new","肩键逐个浏览")
	await _pad(JOY_BUTTON_A)
	h.eq(hud.departures.page,"setup","A 打开当前入口")
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	h.check(hud.departures.hits.has(hud.departures.focus_key),"方向键不会选中消失的控件")
	await _pad(JOY_BUTTON_B)
	h.check(hud.mode_menu and hud.departures.page=="","B 退回大厅")
	await _menu("settings")
	h.check(not hud.navigation.gamepad,"使用指针后隐藏手柄提示")
	await _pad(JOY_BUTTON_DPAD_DOWN)
	h.eq(hud.dialogs.focus_key,"row_0","弹窗接管焦点")
	await _pad(JOY_BUTTON_B)
	h.check(not hud.settings_menu and hud.mode_menu,"手柄只关闭最上层")


func _map_editor_touch() -> void:
	h.section("flow/map-touch")
	main._open_map_editor()
	for i in 5:
		await process_frame
	var page = current_scene
	if page == null or not page.has_method("_finish_stroke"):
		h.check(false, "进入地图编辑器")
		return
	h.check(not Input.emulate_mouse_from_touch, "地图编辑器单独接收触摸，避免重复点击")
	page._run_action("new")
	page._run_action("hill")
	var center: Vector2 = page._map_rect().get_center()
	_finger(0, center, true)
	_slide(0, center + Vector2(35,10))
	_finger(1, center + Vector2(120,0), true)
	_slide(1, center + Vector2(120,90))
	_finger(1, center, false)
	h.check(page.drawing and page.current_center.size() == 2, "其他手指不会抢画笔或结束第一笔")
	_finger(0, center, false, true)
	h.check(not page.drawing and page.current_center.is_empty() and page.mountains.is_empty(), "取消笔画时不落地")
	_finger(0, center, true)
	page._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_finger(0, center, false)
	h.check(not page.drawing and page.mountains.is_empty(), "切出编辑器取消笔画")
	_finger(0,center,true)
	page._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_finger(0,center,false)
	h.check(not page.drawing and page.mountains.is_empty(), "系统返回优先取消当前笔画")
	_finger(0,center,true)
	_finger(0,center,false)
	h.eq(page.mountains.size(), 1, "一次触摸只绘制一座山")
	var undo_key := InputEventKey.new()
	undo_key.pressed = true
	undo_key.keycode = KEY_Z
	root.push_input(undo_key,true)
	h.check(page.mountains.is_empty(),"地图可按 Z 撤销")
	undo_key.keycode = KEY_Y
	root.push_input(undo_key,true)
	h.eq(page.mountains.size(),1,"地图可按 Y 重做")
	var old: Array = page._state()
	page._run_action("import")
	page.field.text = "broken"
	page._run_action("confirm")
	h.check(page._state()==old and page.error!="","损坏地图不改变当前笔画")
	page.field.text = CustomMapStore.share_code(page._map_data())
	page._run_action("confirm")
	h.check(page._state()==old and page.dialog=="preview","地图导入先预览")
	page._run_action("confirm")
	page._run_action("undo")
	h.check(page._state()==old,"撤销导入恢复草稿")
	_test_copy_store(page._map_data())
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	root.push_input(esc, true)
	h.check(current_scene == page and page.dialog=="leave", "地图有未保存修改时先询问")
	if current_scene == page:
		page._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		h.check(current_scene==page and page.dialog=="" and page._state()==old,"系统返回关闭对话框，未放弃画布")
		page._run_action("back")
		page._run_action("confirm")
	for i in 5:
		await process_frame
	if current_scene == page:
		h.check(false, "确认放弃后退出编辑器")
		change_scene_to_file("res://main.tscn")
	await _frames()
	h.check(hud.mode_menu and not Input.emulate_mouse_from_touch, "返回主菜单且手势恢复正常")


func _test_copy_store(data: Dictionary) -> void:
	var path := prefix+"import_test.json"
	h.check(CustomMapStore.save_map(data,path),"写入测试地图")
	h.check(CustomMapStore.import_copy(data,path),"同编号导入另存为副本")
	var items := CustomMapStore.load_maps(path)
	if items.size()!=2:
		h.check(false,"地图副本不挤占原图")
		return
	h.check(items[0].id==data.id and items[0].id!=items[1].id,"同编号地图保留原图")
	for i in range(2,CustomMapStore.MAX_MAPS):
		var entry := data.duplicate(true)
		entry.id = "test_%d" % i
		items.append(entry)
	h.check(CustomMapStore.save_maps(items,path),"达到地图容量上限")
	var raw := FileAccess.get_file_as_string(path)
	h.check(not CustomMapStore.import_copy(data,path) and raw==FileAccess.get_file_as_string(path),"容量不足时不删除旧地图")
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(path+suffix):
			DirAccess.remove_absolute(path+suffix)


func _check_city_previews() -> void:
	var panel = hud.departures
	for city in CityMaps.all():
		if city.is_custom:
			continue
		panel._build_preview(city, panel._preview_rect)
		var preview: MetroNetwork = panel._preview
		var usage := preview.used_works()
		var routes := CityMaps.Atlas.example_routes(city.id)
		h.eq(preview.lines.size(), 3, "三条示例线路 " + city.id)
		h.eq(panel._markings.marks.size(), usage.x * 2, "桥台与跨水区间一致 " + city.id)
		h.eq(panel._markings.portals.size(), usage.y * 2, "洞门与穿山区间一致 " + city.id)
		h.check(usage.x > 0 and not panel._water_gaps.is_empty(), "演示桥梁 " + city.id)
		h.eq(usage.y > 0, not city.mountains.is_empty(), "山区演示穿山 " + city.id)
		h.check(usage.x <= city.start_bridges and usage.y <= city.start_tunnels, "开局可以照图修建 " + city.id)
		var reached := {}
		for line in preview.lines:
			h.eq(preview.line_survey(line).blocked_index, -1, "示例避开禁建区 " + city.id)
			h.eq(line.stops.size(), routes[line.id].size(), "示例未截断 " + city.id)
			var joined := reached.is_empty()
			for st in line.stops:
				joined = joined or reached.has(st.id)
				reached[st.id] = true
			h.check(joined, "后续线路接入已有线路 " + city.id)
		h.eq(reached.size(), preview.stations.size(), "没有孤立示例站 " + city.id)


func _profile_recovery() -> void:
	h.section("flow/profile-recovery")
	save.profile = Profile.new()
	var id: String = save.ensure_player_id()
	save.profile.record_score("classic", 38)
	save.profile.record_puzzle("orbit", 3, 83.0)
	h.check(save.save_profile(), "写入玩家档案")
	save.profile.record_score("classic", 52)
	h.check(save.save_profile(), "更新玩家档案")
	h.check(save.load_profile() and save.best_score("classic") == 52, "主档案优先")
	var broken := FileAccess.open(save.profile_path, FileAccess.WRITE)
	broken.store_string("{")
	broken.close()
	h.check(save.load_profile() and save.best_score("classic") == 38, "主档截断时回退上一份")
	h.eq(save.profile.get_setting("puzzle_stars").get("orbit"), 3, "备份保留关卡星级")
	h.eq(save.player_id(), id, "恢复同一玩家标识")
	h.check(save.save_profile() and save.load_profile(), "损坏后可正常存读档")
	h.check(not FileAccess.file_exists(save.profile_path + ".tmp"), "成功时不残留暂存文件")
	var old := '{"settings":{"player_id":"user-old","player_name":"地铁"},"best":{"classic_endless":79}}'
	var file := FileAccess.open(save.profile_path, FileAccess.WRITE)
	file.store_string(old)
	file.close()
	h.check(save.load_profile() and save.best_score("endless") == 79, "旧版模式读入")
	h.check(save.save_profile() and save.save_profile(), "升级档案后再次保存")
	h.eq(FileAccess.get_file_as_string(save.profile_path + ".pre12"), old, "首次升级前档案独立保留")
	var prior := '{"version":1,"settings":{"puzzle_stars":{"orbit":3},"puzzle_best":{"orbit":80.9},"honors":{"first":1,"hundred":100}}}'
	file = FileAccess.open(save.profile_path, FileAccess.WRITE)
	file.store_string(prior)
	file.close()
	h.check(save.load_profile() and save.profile.source_version == 1, "旧版手册读入")
	h.eq(save.get_setting("legacy_puzzle_stars"), {"orbit": 3}, "保留旧版关卡成绩")
	h.eq(save.get_setting("honors").first, 50, "继承同一局的客运量")
	h.check(save.save_profile() and save.save_profile(), "新版星级写回后持续保存")
	h.eq(FileAccess.get_file_as_string(save.profile_path + ".pre13"), prior, "首次升级前的 0.12 原档不轮换")
	h.eq(FileAccess.get_file_as_string(save.profile_path + ".pre12"), old, "此前的备份互不覆盖")
	DirAccess.remove_absolute(save.profile_path + ".pre13")
	file = FileAccess.open(save.profile_path + ".bak", FileAccess.WRITE)
	file.store_string(prior)
	file.close()
	DirAccess.remove_absolute(save.profile_path)
	h.check(save.load_profile() and save.recovered and save.save_profile() and save.save_profile(), "主档丢失时可从 0.12 备份升级")
	h.eq(FileAccess.get_file_as_string(save.profile_path + ".pre13"), prior, "从备份恢复升级也保留原档")
	var ahead := '{"version":9000,"settings":{"player_id":"newer"},"best":{"endless":132}}'
	file = FileAccess.open(save.profile_path, FileAccess.WRITE)
	file.store_string(ahead)
	file.close()
	h.check(not save.save_profile(), "并行升级后不得用过去的内存副本覆盖主档案")
	h.check(save.load_profile() and save.read_only and not save.save_profile(), "加载更高版本只读")
	h.eq(FileAccess.get_file_as_string(save.profile_path), ahead, "保留原始新格式档案")
	DirAccess.remove_absolute(save.profile_path)
	h.check(save.load_profile() and save.recovered and not save.read_only, "备份可恢复更早版本")
	save.recovered = false


func _leave_shortcut(restart := false) -> void:
	await _key(KEY_R if restart else KEY_M)
	if hud.leave_prompt:
		h.check(game.paused and hud.dialogs.focus_key == "stay", "离开快捷键默认选中安全项")
		await _dialog("leave")


func _preferences() -> void:
	h.section("flow/guide")
	await _menu("guide")
	var guide = hud.handbook
	h.check(guide.active and guide.page == 0, "首页打开乘车指南")
	_mouse(guide._preview_start, true)
	_move(guide._preview_end)
	_mouse(guide._preview_end, false)
	await _frames()
	h.check(guide.alternate and main.network.lines.is_empty(), "图解可拖线并且不改游戏")
	await _target(guide.hits, "try")
	h.check(not guide.alternate, "示例可重复练习")
	await _target(guide.hits, "credits")
	var notices = guide.notices
	h.check(notices.active and notices._sections[1].contains("Godot Engine"), "设备本地引擎许可")
	await _target(notices.hits, "font")
	h.check(notices._sections[0].contains("SIL OPEN FONT LICENSE"), "随包字体许可")
	await _target(notices.hits, "others")
	await _key(KEY_RIGHT)
	h.check(notices.section == 2 and notices.page == 1, "引擎组件许可可翻页")
	await _key(KEY_ESCAPE)
	h.check(not notices.active and guide.active, "关闭许可后保留原图解页")
	for i in 6:
		await _target(guide.hits, "tab/%d" % i)
		h.eq(guide.page, i, "图解页签")
		await _target(guide.hits, "try")
		h.check(guide.alternate, "示意图切换")
	h.eq(save.get_setting("seen_release"), Profile.RELEASE, "更新已读")
	var saved: Dictionary = save.get_setting("honors").duplicate()
	h.eq(guide.demo_tier, 1, "手册示例从一星升至二星")
	await _key(KEY_SPACE)
	h.eq(guide.demo_tier, 2, "示例升至三星")
	await _key(KEY_SPACE)
	h.eq(guide.demo_tier, 0, "重复演示")
	h.eq(save.get_setting("honors"), saved, "演示不写入玩家成就")
	await _key(KEY_RIGHT)
	h.eq(guide.page, 0, "翻页回环")
	await _key(KEY_ESCAPE)
	h.check(not guide.active and hud.mode_menu, "退出指南")
	await _menu("settings")
	h.eq(hud.settings_section, 0, "默认打开显示页")
	var font_size: int = hud._scaled_size(48)
	await _dialog("more_font")
	h.check(hud._scaled_size(48) > font_size, "字号立即生效")
	await _dialog("less_font")
	await _dialog("motion")
	h.check(hud.reduce_motion and save.get_setting("reduce_motion"), "减少动态效果即时生效")
	await _dialog("motion")
	h.check(not hud.reduce_motion, "可恢复动效")
	await _key(KEY_TAB)
	h.eq(hud.settings_section, 1, "Tab 转到声音")
	var music: float = save.get_setting("music_volume")
	await _dialog("less_sfx")
	h.near(save.get_setting("sfx_volume"), 0.9, 0.001, "音效可单独调节")
	h.near(root.get_node("Audio")._sfx_volume, 0.9, 0.001, "音效音量即时生效")
	h.eq(save.get_setting("music_volume"), music, "调整音效不影响音乐")
	await _dialog("more_sfx")
	await _dialog("section/2")
	await _dialog("pause")
	h.check(not save.get_setting("pause_on_blur"), "可关闭失焦暂停")
	await _dialog("pause")
	await _dialog("section/3")
	await _dialog("less_save")
	h.eq(save.get_setting("autosave_interval"), 30, "修改自动保存周期")
	await _dialog("more_save")
	await _dialog("submit")
	save.profile.set_setting("has_player_name", true)
	h.check(not save.shares_scores(), "有署名时也允许只在本机记录")
	await _dialog("submit")
	h.check(save.shares_scores(), "署名后可恢复上传")
	save.profile.set_setting("has_player_name", false)
	h.check(not save.shares_scores(), "无署名不提交成绩")
	await _dialog("news")
	h.check(guide.page == guide.NEWS and guide.active, "设置可跳转更新说明")
	await _target(guide.hits, "back")
	h.check(hud.settings_menu and hud.settings_section == 3, "退回原有存档页")
	await _key(KEY_TAB)
	h.eq(hud.settings_section, 0, "Tab 返回显示页")
	await _dialog("row_0")
	await _key(KEY_F1)
	h.check(guide.active, "F1 打开指南")
	await _target(guide.hits, "back")


func _tutorial() -> void:
	h.section("flow/tutorial")
	await _menu("tutorial")
	var sim: Simulation = main.simulation
	var net := sim.network
	await _drag([0, 1])
	h.eq(hud.tutorial_step, 1, "新建两站线")
	if net.lines.is_empty():
		await _click(hud._tutorial_skip_rect.get_center())
		return
	var line := net.lines[0]
	await _extend(line, 2)
	h.eq(hud.tutorial_step, 2, "拖动端点接入第三站")
	await _stock("train", line.stops[0].pos)
	h.eq(hud.tutorial_step, 3, "教程手动派车")
	if line.trains.is_empty():
		await _click(hud._tutorial_skip_rect.get_center())
		return
	await _stock("carriage", line.geometry.sample(line.trains[0].dist).origin)
	h.eq(hud.tutorial_step, 4, "教程挂车厢")
	for i in 3600:
		sim.tick(Simulation.STEP)
		if sim.delivered >= 1:
			break
	await _frames()
	h.eq(hud.tutorial_step, 5, "真实列车运送首名乘客")
	if net.stations.size() < 4:
		await _click(hud._tutorial_skip_rect.get_center())
		return
	await _extend(line, 3)
	h.eq(hud.tutorial_step, 6, "接到新站")
	var canvas := root.get_canvas_transform()
	var d := net.stations[3]
	_mouse(canvas * net.stations[2].pos.lerp(d.pos, 0.5), true)
	_move(canvas * d.pos)
	main.editor.advance(main.editor.dwell_remove_time + 0.1)
	_mouse(canvas * d.pos, false)
	await _frames()
	h.eq(hud.tutorial_step, 7, "拖线停留移除车站")
	await _extend(line, 0)
	h.eq(hud.tutorial_step, 8, "端点拖回起点形成环线")
	if net.stations.size() < 5:
		await _click(hud._tutorial_skip_rect.get_center())
		return
	await _drag([4, 1])
	h.eq(hud.tutorial_step, 9, "跨河接入方形站")
	await _stock("train", net.stations[4].pos)
	h.eq(hud.tutorial_step, 10, "给第二条线发车")
	for i in 7200:
		sim.tick(Simulation.STEP)
		if sim.delivered >= 2:
			break
	await _frames()
	h.check(sim.ops.transfers > 0 and sim.delivered == 2, "跨河乘客实际完成换乘")
	h.check(hud.tutorial_step == 11 and hud.week_modal, "第十二步弹出周奖励")
	await _key(KEY_1)
	h.check(hud.tutorial_complete and game.paused, "选卡后显示完成面板")
	await _click(hud._tutorial_menu_rect.get_center() if hud.tutorial_complete else hud._tutorial_skip_rect.get_center())
	h.check(hud.mode_menu and save.get_setting("tutorial_done", false), "回到菜单保留教程完成状态")


func _extend(line: MetroLine, index: int) -> void:
	var canvas := root.get_canvas_transform()
	_mouse(canvas * main.editor._handle_world_position(line, false), true)
	var target: Vector2 = canvas * main.network.stations[index].pos
	_move(target)
	_mouse(target, false)
	await _frames()


func _station_tap(st: Station) -> void:
	var sim: Simulation = main.simulation
	var net := sim.network
	var version := net.version
	var next := net.next_line_id
	var when := sim.elapsed
	var rng := sim.rng.state
	var natural := sim.current_camera_zoom
	var canvas := root.get_canvas_transform()
	var screen := canvas * st.pos
	await _click(screen)
	h.check(hud.controls.inspected() == st and not hud.controls.hits.has("station_line"), "车站详情区分未通车站")
	h.check(hud._stock_rects.is_empty(), "选站时隐藏的库存没有命中区")
	await _control("locate")
	h.check(main.gestures.manual and hud.controls.hits.has("zoom_reset"), "定位进入可平移的局部视野")
	h.check(hud.controls.map_area(root.get_visible_rect().size).has_point(root.get_canvas_transform() * st.pos), "定位后车站仍可见")
	await _control("zoom_reset")
	h.check(not main.gestures.manual and hud.controls.inspected() == st, "恢复全网不丢选站")
	await _key(KEY_ESCAPE)
	h.eq(hud.controls.inspected_id, -1, "Esc 退出车站详情")
	await _control("light")
	h.check(not hud.is_night and hud.controls.lighting == 1, "固定日景")
	await _control("light")
	h.check(hud.is_night and hud.controls.lighting == 2, "固定夜景")
	await _control("light")
	h.eq(hud.is_night, sim.is_night(), "跟随模拟时钟")
	await _control("leave")
	h.check(hud.leave_prompt and hud.leave_saves and hud.dialogs.hits.size() == 2, "离开对话框说明读写范围")
	await _key(KEY_ENTER)
	h.check(game.paused and not hud.settings_menu, "默认确认留在当前局")
	await _control("leave")
	var prior_path := NetworkCheckpoint.slot_prefix
	var prior_slot := NetworkCheckpoint.load_slot("auto")
	NetworkCheckpoint.slot_prefix = prior_path + "missing_directory/"
	await _dialog("leave")
	NetworkCheckpoint.slot_prefix = prior_path
	h.check(hud.settings_menu and hud.leave_prompt and hud.toast_left > 0 and main.simulation == sim, "主动离开写入失败时保留本局并提示重试")
	h.eq(NetworkCheckpoint.load_slot("auto"), prior_slot, "存档写入失败不覆盖旧进度")
	await _key(KEY_ESCAPE)
	h.check(not hud.settings_menu and game.paused, "取消离开恢复先前的暂停状态")
	h.check(sim.elapsed == when and sim.rng.state == rng, "查看站点、光照不影响模拟")
	h.near(sim.current_camera_zoom, natural, 0.001, "局部定位不修改自动扩张倍率")
	h.check(net.version == version and net.next_line_id == next and net.lines.is_empty(), "单击未接入站点不写入草稿或消耗线号")


func _development() -> void:
	h.section("flow/development")
	h.check(game.is_endless() and game.is_manager() and game.city_id == "chongqing", "三项选择都生效")
	h.eq(main.network.stations.size(), 40, "管理开局四十站")
	h.check(main.level.accessible_colors, "跨场景保留配色")
	await _key(KEY_SPACE)
	h.check(game.paused, "空格暂停")
	var net: MetroNetwork = main.network
	var st := net.stations
	var route := [0, 1, 2]
	h.eq(hud.controls.tips.key, "first", "空网提示第一条线")
	hud.show_toast("线路施工")
	hud.controls.queue_honor("城市动脉", 3)
	await _frames()
	h.eq(hud.controls._honor_age, 0.0, "施工提示期间暂缓展示成就")
	hud.toast_left = 0
	await _frames()
	h.check(hud.controls._honor_age > 0.0, "提示消失后展示星级")
	hud.controls._advance_honors(hud.controls.AWARD_TIME)
	h.check(hud.controls._honors.is_empty(), "一次成就只展示一次")
	await _station_tap(st[0])
	await _drag(route)
	h.eq(net.lines.size(), 1, "拖拽新建一条线路")
	h.eq(hud.controls.tips.key, "passengers", "暂停中完成布线后提示同步更新")
	var remaining: float = hud.controls.tips.remaining
	await _frames()
	h.eq(hud.controls.tips.remaining, remaining, "暂停布线不会消耗提示阅读时间")
	if net.lines.is_empty():
		await _leave_shortcut()
		return
	h.eq(net.lines[0].stops.size(), 3, "途经三个站点")
	await _control("reports")
	await _report("goals")
	h.eq(hud.reports.tab, 4, "局内查看挑战")
	await _report("close")
	await _key(KEY_I)
	await _key(KEY_5)
	h.check(hud.reports.active and hud.reports.tab == 4, "按成就手册提示用 I、5 打开本局进度")
	await _key(KEY_ESCAPE)
	h.check(not hud.reports.active and game.paused, "退出本局进度保留暂停")
	await _atlas()
	var sim: Simulation = main.simulation
	sim.advance(0.2)
	h.eq(net.train_count(), 1, "自动配车")
	await _click(hud._speed_rects[2].get_center())
	h.eq(game.speed, 3.0, "三倍速按钮")
	await _control("shop")
	h.check(hud.shop_open, "商店可打开")
	var funds := sim.coins
	var card: Rect2 = hud._shop_item_rects[1]
	await _click(card.position + Vector2(card.size.x*0.5,-card.size.y))
	h.eq(sim.coins, funds, "阅读商品说明不扣款")
	sim.reserved_refund = maxi(0, funds-24)
	await _click(card.get_center())
	h.eq(sim.coins, funds, "不足时不能动用预留款")
	sim.reserved_refund = 0
	await _click(card.get_center())
	h.check(hud.shop_feedback.contains("25") and hud.shop_feedback.contains("31"), "显示扣款和下次价格")
	var saved_coins := sim.level.start_coins - net.lines[0].capital - 25
	h.check(net.lines[0].capital > 0, "按里程和地形支付建设费")
	h.eq(sim.coins, saved_coins, "建线后购买一节车厢")
	await _key(KEY_B)
	h.check(game.paused and not hud.shop_open, "商店关闭保留暂停")
	var before := sim.inventory_carriages
	var train := net.lines[0].trains[0]
	var destination := net.lines[0].geometry.sample(train.dist).origin
	_mouse(hud.stock_icon_center("carriage"), true)
	_move(root.get_canvas_transform() * destination)
	_mouse(root.get_canvas_transform() * destination, false)
	await _frames()
	h.eq(sim.inventory_carriages, before - 1, "从库存拖车厢到列车")
	await _control("heatmap")
	h.check(hud.heatmap and main.heat_layer.visible and game.paused, "客流图可在暂停时开启")
	h.check(main.passenger_layer.show_counts, "客流图以人数替代乘客图标")
	await _key(KEY_H)
	h.check(not hud.heatmap and not main.heat_layer.visible, "H 关闭客流图")
	h.check(not main.passenger_layer.show_counts, "正常地图恢复乘客图标")
	await _control("reports")
	h.check(hud.reports.active and game.paused, "打开运营页")
	await _click(hud.reports.markers.get(st[2], Vector2.ZERO))
	h.eq(hud.reports.selected, st[2], "小地图选站")
	await _report("routes")
	h.eq(hud.reports.tab, 1, "线路报告")
	await _report("manage_line_0")
	h.check(hud.reports.tab == 3 and hud.reports.dispatching, "从线路报告进入调度")
	await _report("pattern_rapid")
	h.eq(net.lines[0].service, "rapid", "设置隔站快车")
	await _report("pattern_custom")
	await _click(hud.reports.markers.get(st[1], Vector2.ZERO))
	await _report("skip")
	h.check(net.lines[0].skip_ids.has(st[1].id), "点选地图站点设置自选跳停")
	await _report("peak")
	h.check(net.lines[0].peak_enabled, "启用加班车")
	await _report("districts")
	await _report("upgrade_capacity")
	h.eq(st[1].capacity, 10, "升级站区候车厅")
	saved_coins -= 12
	h.eq(sim.coins, saved_coins, "扣除设施投入")
	await _report("upgrade_platform")
	h.check(hud.reports.failed and sim.coins == saved_coins, "余额不足拒绝升级并在面板提示")
	await _report("weekly")
	h.eq(hud.reports.tab, 2, "运营周报")
	var old_ops := sim.ops.to_dict()
	await _report("close")
	sim.ops.week.fleet = 32
	sim.ops.close_week(100)
	main._on_accounts_closed(1,0)
	await _frames()
	h.check(hud.receipt_rect.has_area(),"周结算可点击")
	await _click(hud.receipt_rect.get_center())
	h.check(hud.reports.active and hud.reports.history_index==1 and hud.reports.tab==2,"周结算直达对应账单")
	sim.ops.restore(old_ops)
	hud.reports.history_index = 0
	var time := sim.elapsed
	await _report("save")
	var data := NetworkCheckpoint.load_slot("manual")
	h.check(not data.is_empty(), "手动存档写入")
	await _report("close")
	h.check(game.paused and not hud.reports.active, "关闭报告仍保持暂停")
	h.eq(net.lines.size(), 1, "操作面板不穿透")
	await _key(KEY_ESCAPE)
	h.check(hud.settings_menu, "Esc 打开设置")
	await _dialog("row_11")
	h.check(hud.leave_prompt and hud.restart_prompt and game.paused, "重开需要确认")
	await _key(KEY_ESCAPE)
	h.check(hud.settings_menu and not hud.leave_prompt and net.lines.size() == 1, "撤回误触重开保留本局")
	await _dialog("section/3")
	await _dialog("less_save")
	h.near(main._next_auto_save - sim.elapsed, 30.0, 0.01, "局内重设计时器")
	await _dialog("more_save")
	await _dialog("open_guide")
	h.check(game.paused and hud.handbook.active, "局内指南保持暂停")
	await _target(hud.handbook.hits, "try")
	await _target(hud.handbook.hits, "go")
	h.check(hud.settings_menu and game.paused and net.lines.size() == 1 and sim.elapsed == time, "图解不改真实路网和时间")
	await _dialog("section/2")
	h.check(hud.settings_section == 2 and hud.settings_menu, "从存档转到操作页")
	await _dialog("row_10")
	h.check(not sim.city.events.enabled, "设置可关闭城市事件")
	await _dialog("row_10")
	h.check(sim.city.events.enabled, "局内恢复事件")
	await _dialog("section/0")
	await _dialog("row_7")
	await _key(KEY_ESCAPE)
	h.check(not main.level.accessible_colors and game.paused, "颜色切换保持暂停")
	game.paused = false
	main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	h.check(game.paused, "失焦时自动暂停")
	save.profile.set_setting("pause_on_blur", false)
	game.paused = false
	main._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	h.check(not game.paused, "关闭失焦暂停有效")
	save.profile.set_setting("pause_on_blur", true)
	game.paused = true
	await _click(hud._line_chips[0].rect.get_center())
	h.check(hud.line_cancel_id == net.lines[0].id and game.paused, "线路色块打开撤线确认")
	await _key(KEY_ESCAPE)
	h.check(hud.line_cancel_id < 0 and game.paused and net.lines.size() == 1, "取消撤线保持暂停和线路")
	_mouse(root.get_canvas_transform() * st[5].pos, true)
	h.check(main.editor.is_busy(), "确认正处于拖拽过程")
	await _key(KEY_B)
	h.check(not main.editor.is_busy() and hud.shop_open, "拖拽期间打开商店会收起未提交的草稿")
	await _key(KEY_B)
	_mouse(root.get_canvas_transform() * st[6].pos, true)
	await _leave_shortcut()
	h.check(hud.mode_menu and hud.departures.slots.size() == 2, "退出时生成独立自动存档")
	h.check(hud.departures.hits.has(hud.departures._ticket_key) and hud.departures._ticket_key.begins_with("load_"),
		"有存档时首张车票可直接续局")
	var ticket: String = hud.departures._ticket_info
	await _menu("settings")
	await _dialog("row_4")
	h.check(ticket != hud.departures._ticket_info, "续局车票随语言设置更新")
	await _dialog("row_4")
	await _dialog("row_0")
	h.eq(hud.departures._ticket_info, ticket, "再次切换保留原车票和城市")
	await _menu("resume")
	for slot in ["auto", "manual"]:
		var drawing: MetroNetwork = hud.departures._save_maps[slot].network
		var snapshot: Dictionary = hud.departures.slots[slot]
		h.eq(drawing.stations.size(), snapshot.stations.size(), "存档图包含所有站 " + slot)
		h.eq(drawing.lines.size(), snapshot.lines.size(), "存档图包含所有线路 " + slot)
		h.check(drawing.train_count() == 0 and drawing.total_waiting() == 0, "预览不启动模拟 " + slot)
		for i in drawing.lines.size():
			h.eq(drawing.lines[i].detours, snapshot.lines[i].detours, "预览保留绕行")
			h.eq(drawing.lines[i].geometry.stop_offsets.size(), drawing.lines[i].stops.size(), "预览包含实际站序")
	await _menu("load_manual")
	if hud.mode_menu:
		h.check(false, "能从首页恢复")
		return
	h.check(game.paused and game.speed == 3.0, "恢复后暂停并保留倍速")
	h.eq(game.city_id, "chongqing", "保留城市")
	h.eq(main.simulation.coins, saved_coins, "保留余额")
	h.eq(main.network.stations[1].capacity, 10, "保留站区设施")
	h.check(main.network.lines[0].peak_enabled and main.network.lines[0].skip_ids.has(1), "保留班次策略")
	h.near(main.simulation.elapsed, time, 0.0001, "恢复准确时刻")
	h.eq(main.network.lines[0].color, main.level.line_palette[0], "续局使用当前设置的配色")
	h.eq(main.network.lines[0].trains[0].carriages, train.carriages, "保留挂车")
	await _key(KEY_S, true)
	h.eq(NetworkCheckpoint.load_slot("manual").get("generation"), 2, "Ctrl+S 产生第二代存档")
	await _key(KEY_SPACE)
	await _key(KEY_I)
	h.check(game.paused and hud.reports.active, "运营页自动暂停")
	await _key(KEY_I)
	h.check(not game.paused, "关闭运营页自动恢复之前的运行状态")
	await _click(hud._line_chips[0].rect.get_center())
	var paused_at: float = main.simulation.elapsed
	await _frames()
	h.check(game.paused and main.simulation.elapsed == paused_at, "撤线确认不会推进时钟")
	await _dialog("keep")
	h.check(not game.paused and main.network.lines.size() == 1, "保留线路后继续原对局")
	var before_auto: int = NetworkCheckpoint.load_slot("auto").get("generation", 0)
	for i in 60 * 60 + 5:
		main.simulation.tick(Simulation.STEP)
	await _frames()
	var auto := NetworkCheckpoint.load_slot("auto")
	h.eq(auto.get("generation", 0), before_auto + 1, "六十秒后自动存档一次")
	if auto.has("simulation"):
		h.check(auto.simulation.elapsed >= time + 60.0, "自动存档包含最新进度")
	await _click(hud._line_chips[0].rect.get_center())
	await _dialog("remove")
	h.check(not game.paused and main.network.lines.is_empty(), "确认撤线后自动恢复时钟")
	await _key(KEY_SPACE)
	await _key(KEY_Z, true)
	h.check(main.network.lines.size() == 1 and main.network.lines[0].service == "custom", "撤销面板整线删除也恢复运营方式")
	await _key(KEY_Y, true)
	h.check(main.network.lines.is_empty(), "重做整线删除")
	await _key(KEY_SPACE)
	game.pending_seed = 137
	await _leave_shortcut(true)
	h.check(game.city_id == "chongqing" and game.is_manager(), "重开不丢城市或模式")
	await _many_lines()
	var manual := NetworkCheckpoint.load_slot("manual")
	await _control("leave")
	await _dialog("leave")
	h.check(hud.mode_menu and not NetworkCheckpoint.load_slot("auto").is_empty(), "顶栏保存并离开")
	h.eq(NetworkCheckpoint.load_slot("manual"), manual, "离开不覆盖手动存档")
	var current := NetworkCheckpoint.load_slot("auto")
	h.check(hud.departures.ticket_action() == "load_auto", "车票指向较新的自动存档")
	await _key(KEY_ENTER)
	h.check(game.paused and not hud.mode_menu and game.city_id == "chongqing", "大厅回车恢复车票上的运营进度")
	if not hud.mode_menu:
		h.eq(main.network.lines.size(), current.lines.size(), "回车续局没有另开新局")
		h.near(main.simulation.elapsed, current.simulation.elapsed, 0.0001, "回车续局不推进时钟")
		await _leave_shortcut()


func _many_lines() -> void:
	h.section("flow/route-pages")
	await _key(KEY_SPACE)
	var sim: Simulation = main.simulation
	var net := sim.network
	sim.coins = 180
	h.check(sim.purchase("line") and sim.purchase("line") and sim.coins == 0, "购买第八、第九条线路")
	for i in 9:
		var start := net.stations[i]
		var budget := net.available_works()
		var candidate: Station
		var best: TerrainSurvey
		for end in net.stations:
			if end.pos.distance_to(start.pos) < 200:
				continue
			var plan := net.plan_route([start, end], false, {}, budget, [0])
			if plan.allowed(budget):
				candidate = end
				best = plan
				if plan.cost() == Vector2i.ZERO:
					break
		if candidate != null:
			var route := net.create_line()
			route.set_routing(best)
			route.add_stop(start)
			route.add_stop(candidate)
	net.touch()
	sim._auto_assign_new_lines()
	await _frames()
	h.eq(net.lines.size(), 9, "长局九线")
	h.check(net.available_works().x >= 0 and net.available_works().y >= 0, "长局九线不超工程预算")
	h.eq(hud.controls.line_page, 1, "自动定位到新增线路页")
	h.eq(hud._line_chips.size(), 2, "第二页只显示剩余两条线")
	h.check(hud.controls._repeated_colors and not hud.controls._labels.is_empty(), "颜色重复时自动标号")
	if hud._line_chips.size() != 2:
		return
	await _click(hud._line_chips[1].rect.get_center())
	h.eq(hud.line_cancel_id, 8, "第二页准确命中九号线")
	await _dialog("keep")
	await _control("reports")
	await _report("routes")
	await _report("next")
	h.eq(hud.reports.line_page, 1, "线路报表可以翻页")
	await _report("close")
	await _control("line_page")
	h.eq(hud.controls.line_page, 0, "返回第一页")
	await _click(hud._line_chips[1].rect.get_center())
	await _dialog("remove")
	h.check(net.lines.size() == 8 and hud.controls._repeated_colors, "撤掉其他颜色仍须保留重色线号")
	await _click(hud._line_chips[0].rect.get_center())
	await _dialog("remove")
	h.check(net.lines.size() == 7 and not hud.controls._repeated_colors, "重色消失后恢复正常显示")


func _old_city() -> void:
	h.section("flow/old-city")
	await _menu("new")
	await _menu("cities")
	await _menu("city_1")
	game.pending_seed = 31
	hud.menu_config = RunConfig.new("classic", true)
	await _menu("start")
	await _key(KEY_SPACE)
	h.check(game.city_id == "london" and game.paused, "伦敦老城保护检查")
	await _key(KEY_D)
	h.check(not hud.room.active, "经典模式不弹出调度室")
	var sim: Simulation = main.simulation
	var center := Simulation.CityDynamics.OLD_CITY.get_center()
	var p := center
	for dx in [0, -90, 90, 175, -175]:
		p = center + Vector2(dx, 0)
		if sim.network.station_at(p, 50.0) == null:
			break
	_move(root.get_canvas_transform() * p)
	for row in [[1.0, 1, "10:00"], [6.0, 0, ""], [11.0, -1, "20:00"]]:
		sim.elapsed = row[0]
		await _frames()
		h.eq(main.map_view.old_city_peak, row[1], "根据时段显示或隐藏保护范围")
		if row[1] == 0:
			h.check(hud.hover_landmark.is_empty(), "平峰不提示保护")
		else:
			h.check(hud.hover_landmark.contains(row[2]), "保护范围提示解禁时间")
	await _leave_shortcut()


func _terrain() -> void:
	h.section("flow/terrain")
	await _menu("new")
	await _menu("cities")
	await _menu("city_9")
	game.pending_seed = 37
	hud.menu_config = RunConfig.new("development", true, true)
	await _menu("start")
	await _key(KEY_SPACE)
	var sim: Simulation = main.simulation
	var net := sim.network
	h.check(game.city_id == "wuhan" and game.paused, "武汉暂停布线")
	h.eq(net.available_works(), Vector2i(5, 4), "山地管理模式分别发放工程")
	h.check(hud.controls.hits.has("tunnels") and hud.controls.hits.has("bridges"), "工程图标有独立命中区")
	var reserve: Vector2 = main.map_view.terrain.signs[0]
	await _click(root.get_canvas_transform() * reserve)
	h.check(hud.toast_text.contains(sim.level.restriction_text(0)), "点禁建区显示当地原因")
	h.eq(net.lines.size(), 0, "查看保护区不会生成线路")
	var canvas := root.get_canvas_transform()
	var snapped: Array[int] = []
	main.editor.station_snapped.connect(func(station: Station): snapped.append(station.id))
	_mouse(canvas * net.stations[2].pos, true)
	_move(canvas * net.stations[28].pos)
	_move(canvas * net.stations[28].pos+Vector2.ONE)
	await _frames()
	h.eq(snapped,[28],"接入同站后轻微移动不重复播放吸附")
	h.eq(main.editor.works_quote.get("cost"), Vector2i.ONE, "预览全线一桥一隧道")
	h.eq(main.editor.works_quote.get("delta"), Vector2i.ONE, "新线工程增量")
	h.check(main.editor.works_quote.get("attached", false), "抵达车站时保留最终报价")
	_mouse(canvas * net.stations[28].pos, false)
	await _frames()
	h.check(main.editor.works_quote.is_empty(), "松手收起施工提示")
	h.eq(net.used_works(), Vector2i.ONE, "跨长江穿蛇山同时占一桥一隧道")
	var survey := net.line_survey(net.lines[0])
	for kind in 2:
		var budget := Vector2i.DOWN if kind==0 else Vector2i.RIGHT
		var gap: float = main.editor._gap_offset(survey,[0],budget,net.stations[28].pos)
		var span: Vector2 = survey.water[0] if kind==0 else survey.tunnels[0]
		h.check(gap>=span.x and gap<=span.y, "断口对应缺少的工程 %d" % kind)
	h.check(hud.controls.bridges == 1 and hud.controls.tunnels == 1, "库存显示两种工程")
	h.eq(main.bridge_layer.markings.marks.size(), 2, "长江两岸显示桥台")
	h.eq(main.bridge_layer.markings.portals.size(), 2, "蛇山两侧显示洞门")
	await _key(KEY_Z, true)
	h.eq(net.available_works(), Vector2i(5, 4), "撤销武汉跨江线退还桥隧")
	await _key(KEY_Y, true)
	h.eq(net.used_works(), Vector2i.ONE, "重做恢复原有桥隧")
	await _key(KEY_Z, true)
	# 用同一批真实站位耗尽桥隧，再验证普通视口拖拽与失败回退。
	sim.level.start_bridges = 1
	sim.level.start_tunnels = 0
	# 无窗口的方形视口和宽屏视口生成的站位不同。
	var reserve_pair := [5,30] if net.segment_survey(net.stations[5].pos, net.stations[30].pos).blocked_index >= 0 else [12,14]
	var direct := net.segment_survey(net.stations[reserve_pair[0]].pos, net.stations[reserve_pair[1]].pos)
	if direct.blocked_index>=0:
		var gap: float = main.editor._gap_offset(direct,[0],Vector2i.ONE,net.stations[reserve_pair[1]].pos)
		var p := direct.path.sample(gap).origin
		var area := net.level.restricted_zones[direct.blocked_index]
		var distance := INF
		for i in area.size():
			distance = minf(distance,p.distance_to(Geometry2D.get_closest_point_to_segment(p,area[i-1],area[i])))
		h.check(distance<1.5,"禁建区断口位于边界")
	for pair in [reserve_pair, [24,25], [20,28]]:
		var previous := net.lines.size()
		await _drag(pair)
		h.eq(net.lines.size(), previous + 1, "绕行后成功落线 " + str(pair))
		if net.lines.size() <= previous:
			continue
		var route: MetroLine = net.lines.back()
		h.check(not route.detours.is_empty(), "自动生成中间折点 " + str(pair))
		h.eq(net.line_survey(route).blocked_index, -1, "轨道避开东湖保护区")
		h.eq(net.used_works(), Vector2i(1,0), "最后一座桥留给跨湖段，其他线路绕开山水")
	h.eq(hud.controls.bridges, 1, "HUD 全程只扣一座桥")
	h.eq(main.bridge_layer.markings.marks.size(), 2, "绕行段不误画桥台")
	h.eq(main.bridge_layer.markings.portals.size(), 0, "绕行段没有虚假隧道")
	snapped.clear()
	canvas = root.get_canvas_transform()
	_mouse(canvas * net.stations[2].pos, true)
	_move(canvas * net.stations[28].pos)
	await _frames()
	h.check(main.editor.works_blocked and not main.editor.works_hint.is_empty(), "拖线时显示阻断原因")
	h.check(main.editor.works_quote.is_empty(), "无解时不残留旧报价")
	_mouse(canvas * net.stations[28].pos, false)
	await _frames()
	h.check(hud.toast_text.contains(Loc.t("无法建造", "Cannot build")), "长江两岸无桥可用时显示无法建造")
	h.eq(net.lines.size(), 3, "失败的草稿已撤回")
	h.check(snapped.is_empty(),"无解的草稿不触发吸附反馈")
	for i in 3:
		await _key(KEY_Z, true)
	h.eq(net.lines.size(), 0, "每次撤销对应一条成功线路")
	sim.level.start_bridges = 5
	sim.level.start_tunnels = 4
	sim.coins = 70
	await _control("shop")
	h.eq(hud._shop_item_rects.size(), 7, "有山时商店包含隧道")
	await _dialog("buy_tunnel")
	await _dialog("buy_bridge")
	h.eq(sim.coins, 0, "各购买一次扣除 70")
	h.eq(net.available_works(), Vector2i(6, 5), "购买桥隧增加各自库存")
	await _key(KEY_B)
	await _dispatch_room()
	await _leave_shortcut()


func _room(key: String) -> void:
	await _target(hud.room.hits, key)


func _check_room_badges() -> void:
	var area := Rect2(0, 0, 1160, 580)
	var stops := [Vector2(560, 270), Vector2(605, 254), Vector2(534, 312), Vector2(589, 313), Vector2(1102, 35)]
	var blocked: Array[Rect2] = [Rect2(534, 211, 50, 24)]
	for point: Vector2 in stops:
		blocked.append(Rect2(point, Vector2.ZERO).grow(14))
	for i in stops.size():
		var badge: Rect2 = hud.room._place_number(stops[i], 30 + i, 14, area, blocked)
		h.check(badge.has_area() and area.encloses(badge), "密集路网内的调度站号完整显示")
		for footprint in blocked:
			h.check(not footprint.intersects(badge), "调度站号避开其他站号、车站和列车")
		blocked.append(badge.grow(4))


func _locate_dispatch(stop: Station, line: MetroLine) -> void:
	var sim: Simulation = main.simulation
	var before := sim.elapsed
	var version := sim.network.version
	var next := sim.network.next_line_id
	h.eq(hud.controls.alert_id, stop.id, "候车人数来自实时站台")
	if "--flow-portrait" in OS.get_cmdline_user_args():
		await _control("locate/%d" % stop.id)
		h.check(main.gestures.manual and hud.controls.inspected_id == stop.id, "竖屏候车快捷入口")
		h.check(not hud.controls.hits.has("locate/%d" % stop.id), "放大后收起竖屏快捷入口")
		await _control("zoom_reset")
		await _control("close_station")
	await _control("inspect/%d" % stop.id)
	h.eq(hud.controls.inspected(), stop, "候车提醒直达对应车站")
	await _control("locate")
	var where: Vector2 = main.camera.position
	var zoom: Vector2 = main.camera.zoom
	var initial := root.size
	for rotated in [Vector2i(844,390),Vector2i(390,844),initial]:
		root.size = rotated
		await _frames()
		h.check(game.paused and main.gestures.manual and hud.controls.inspected()==stop,
			"旋转后保留车站选择和局部视野")
		var safe: Rect2 = hud.controls.map_area(root.get_visible_rect().size)
		h.check(safe.has_point(root.get_canvas_transform()*stop.pos),"转屏后目标车站仍在取景区 %s" % rotated)
	h.check(main.camera.position==where and main.camera.zoom==zoom,"转回原尺寸时相机中心和倍率保持不变")
	await _control("room")
	h.check(hud.room.active and hud.room.source_id == stop.id and hud.room.line == line, "调度室沿用选中站的线路")
	await _room("close")
	h.check(game.paused and sim.elapsed == before and hud.controls.inspected() == stop, "退出调度保持原站和时间")
	h.check(main.camera.position == where and main.camera.zoom == zoom, "关闭调度仍停留在局部")
	await _control("station_line")
	h.eq(main.editor.focus_id, line.id, "从车站聚焦线路")
	h.check(hud.controls.hits.has("zoom_reset") and hud.controls.hits.has("unfocus"), "定位和聚焦可单独取消")
	await _control("unfocus")
	await _control("zoom_reset")
	h.check(not main.gestures.manual and main.editor.focus_id < 0, "按钮优先于视野边缘的站点")
	var pixel := root.get_canvas_transform() * stop.pos
	_finger(1, pixel, true)
	_finger(1, pixel, false)
	await _frames()
	h.eq(hud.controls.inspected(), stop, "手指轻点已连接站")
	await _control("close_station")
	h.check(sim.network.version == version and sim.network.next_line_id == next, "选站不重排线路或创建新草稿")


func _dispatch_room() -> void:
	_check_room_badges()
	h.section("flow/dispatch-room")
	var sim: Simulation = main.simulation
	var net := sim.network
	var stops := net.stations
	sim.coins = 140
	await _control("bridges")
	var panel = hud.blueprints
	h.check(panel.active, "库存进入预留")
	if not panel.active:
		return
	await _target(panel.hits, "bridge+")
	await _target(panel.hits, "tunnel+")
	for idx in [2, 28, 4]:
		await _click(panel.paper.position + stops[idx].pos * panel.paper.size / sim.level.world_size)
	await _target(panel.hits, "pick1")
	await _target(panel.hits, "build")
	h.check(not panel.active and net.lines.size() == 1 and net.reserve == Vector2i.ONE, "确认蓝图与预留")
	if panel.active or net.lines.is_empty():
		await _key(KEY_ESCAPE)
		return
	var line := net.lines[0]
	sim._auto_assign_new_lines()
	sim.place_train(line, stops[4].pos)
	var p := Passenger.new(stops[4].shape, sim.elapsed, stops[28].pos)
	p.destination_id = stops[4].id
	stops[28].waiting.append(p)
	sim.ops.generated += 1
	await _frames()
	await _locate_dispatch(stops[28], line)
	var passenger_pos := root.get_canvas_transform() * (stops[28].pos + PassengerLayer._slot_offset(0))
	var version := net.version
	await _click(passenger_pos)
	var room = hud.room
	h.check(room.active and room.tab == room.JOURNEY and room.person.get("passenger") == p, "点击真实乘客打开行程")
	h.check(net.version == version and not main.editor.is_busy(), "点击乘客不会产生草稿线")
	if room.active:
		h.eq(room.trip.get("destination"), p.destination_id, "查看指定终点")
		await _room("watch")
		h.check(hud.controls.watch.rider == p and not room.active, "开始行程追踪")
		h.check(hud.controls.watch.point(false).is_finite(), "乘客追踪标记")
		await _control("watch")
		h.check(room.active and room.person.get("passenger") == p, "点击追踪栏返回同一位乘客")
		await _room("tab2")
		await _room("station")
		h.eq(room.flow_rows.size(), 1, "起讫需求")
		await _room("pair0")
		await _room("delivered")
		h.eq(room.flow_rows.size(), 0, "无送达时呈现空态")
		await _room("close")
	await _key(KEY_I)
	await _report("room")
	h.check(room.active and not hud.reports.active and game.paused, "从运营页打开调度室")
	if not room.active:
		await _key(KEY_ESCAPE)
		return
	await _room("car+")
	await _room("stop0+")
	await _room("gap+")
	await _room("out")
	var planned: Dictionary = room.changes().duplicate(true)
	await _room("reset")
	h.check(room.changes().is_empty(), "重置清空排班草稿")
	await _room("undo")
	h.eq(room.changes(), planned, "重置可撤销，恢复所有线路与交路")
	await _key(KEY_Y, true)
	h.check(room.changes().is_empty(), "重做调度草稿")
	await _key(KEY_Z, true)
	h.check(room.changes() == planned and room.train_id == line.trains[1].id, "撤销后能继续编辑同一列车")
	h.eq(line.trains[1].section, Train.FULL, "编辑 B 不写原车")
	await _room("tab3")
	var rows: Array = room._comparisons(room.changes())
	h.check(rows.size() == 1 and rows[0][3] == line.trains[1].id and rows[0][2].sections[rows[0][3]] == Vector2i(28,4),
		"试运营对照列出改过首末站的对应车辆")
	var rng := sim.rng.state
	var now := sim.elapsed
	var cash := sim.coins
	await _room("duration2")
	await _room("start")
	h.check(room.trial != null, "试运营副本创建成功")
	if room.trial != null:
		await _room("cancel")
		h.check(room.active and room.trial == null, "中止试运营返回草稿")
	await _room("duration0")
	await _room("start")
	if room.trial != null:
		room.trial.advance(1600, 0)
		await _frames()
		h.check(room.trial.ended and room.trial.results.size() == 2, "显示两份运营对照")
		var trial = room.trial
		await _room("duration1")
		h.check(room.trial != null and room.trial != trial and room.trial.target_ticks == 72 * 60, "更改时长后自动重新试运营")
		if room.trial != null:
			room.trial.advance(4600, 0)
			await _frames()
			h.check(room.trial.ended and room.trial.results.size() == 2, "72 秒运营对照")
	h.check(sim.rng.state == rng and sim.elapsed == now and sim.coins == cash, "隔离原局时间、随机数和金币")
	await _room("apply")
	h.check(room.confirming and room.hits.size() == 2 and line.headway == 0, "确认排班前不提交，遮住的控件不可点击")
	await _key(KEY_ESCAPE)
	h.check(not room.confirming and room.active and room.trial != null, "取消确认保留调度草稿和试跑结果")
	await _key(KEY_ESCAPE)
	h.check(room.discarding and room.hits.size()==2, "退出只显示放弃或保留排班")
	await _key(KEY_ENTER)
	h.check(room.active and not room.discarding and room.trial != null and room.changes() == planned, "默认继续编辑，试跑结果仍在")
	await _room("why")
	h.check(room.explaining, "试运营口径说明")
	await _room("dismiss")
	await _room("apply")
	await _room("confirm")
	h.check(not room.active and game.paused, "确认返回原暂停路网")
	h.check(sim.rng.state == rng and sim.elapsed == now and sim.coins == cash, "仅排班写回")
	h.eq(line.trains[1].section, Vector2i(28,4), "排班明确确认后生效")
	h.check(line.headway == 1 and line.tide == 1 and line.peak_enabled, "间隔与潮汐生效")
	await _key(KEY_D)
	h.check(room.active, "调度室快捷键")
	await _room("gap+")
	await _key(KEY_ESCAPE)
	h.check(room.discarding and line.headway == 1, "未确认时不能丢弃编辑")
	await _key(KEY_ESCAPE)
	h.check(room.active and room.spec.headway == 2, "再次返回保留改动")
	await _room("undo")
	h.check(room.changes().is_empty(), "撤销排班不影响原局")
	await _room("redo")
	await _room("close")
	await _room("discard")
	h.check(not room.active and game.paused and line.headway == 1 and main.editor.is_processing_unhandled_input(), "明确放弃草稿并恢复原暂停状态")
	sim.auto_spawn = false
	for i in 7200:
		if hud.controls.watch.rider == null:
			break
		sim.tick(Simulation.STEP)
	h.check(hud.controls.watch.rider == null and sim.delivered == 1, "送达后自动结束追踪")


func _browse_puzzles() -> void:
	for i in DispatchPuzzles.IDS.size():
		await _menu("level/%d" % i)
		var id: String = DispatchPuzzles.IDS[i]
		var card: DispatchPuzzles = hud.departures._missions[id]
		h.check(hud.departures.hits.has(id) and hud.departures.wave_index == 0, "切关重置预览并切换开局按钮 " + id)
		for j in card.waves.size():
			await _menu("wave/%d" % j)
			h.eq(hud.departures.wave_index, j, "选择发车批次 " + id)
		for j in 3:
			await _menu("star/%d" % j)
			h.eq(hud.departures.tier, j, "切换个人星级目标 " + id)
		h.check(card.wave == 0 and card.progress == 0 and hud.mode_menu, "关卡预览不发客或开局 " + id)


func _missed_wave() -> void:
	var sim: Simulation = main.simulation
	if "--flow-portrait" in OS.get_cmdline_user_args():
		hud.toast_left = 0
		await _frames()
		await _control("group/2")
		h.check(hud.reports.active and hud.reports.group_index == 2, "竖屏直接打开第三批任务")
		await _key(KEY_Q)
		h.check(game.paused and not hud.reports.active and sim.elapsed == 0, "退出时刻表继续规划")
	var paths: Array = preload("res://tests/test_dispatch.gd").ROUTES.strait
	for i in paths.size():
		var route: Array = paths[i].duplicate()
		if i < 2:
			route.reverse()
		await _drag(route)
	await _control("dispatch")
	for tick in 7500:
		sim.tick(Simulation.STEP)
		if sim.is_over:
			break
	await _frames()
	var m := sim.mission
	h.check(hud.game_over and m.timed_out and not m.won, "第 11 关超时复盘")
	h.check(m.progress == 57 and m.spec.goal == 50 and m.commuting == 14 and m.quota == 15, "总量达标、定向客差一人")
	h.eq(m.arrived, PackedInt32Array([5, 5, 4]), "第三批最后一人未到")
	h.eq(hud.dialogs.review_wave, 2, "优先打开仍有缺口的批次")
	await _dialog("review/0")
	h.eq(hud.dialogs.review_wave, 0, "点击已完成批次查看起讫")
	await _dialog("review/2")
	h.eq(hud.dialogs.review_wave, 2, "可回到第三批")
	await _dialog("retry")
	h.check(game.paused and main.network.lines.is_empty() and main.simulation.elapsed == 0, "从头再试不带入上局线路")


func _puzzles() -> void:
	h.section("flow/puzzles")
	await _menu("puzzles")
	h.check(not hud.departures.hits.has("toggle_records"), "新玩家无须切换旧成绩")
	save.profile.settings.legacy_puzzle_stars = {"orbit": 2}
	save.profile.settings.legacy_puzzle_best = {"orbit": 39.5}
	await _frames()
	await _menu("toggle_records")
	h.check(hud.departures.legacy_records, "查看旧版记录")
	await _key(KEY_L)
	h.check(not hud.departures.legacy_records, "L 切回本版")
	await _browse_puzzles()
	await _menu("level/11")
	h.check(hud.departures.hits.has("twins") and not hud.departures.hits.has("orbit"), "选中末关后进入按钮指向末关")
	await _key(KEY_RIGHT)
	h.eq(hud.departures.puzzle_index, 0, "末关可以回到首关")
	await _menu("star/0")
	await _menu("crossing")
	h.eq(game.puzzle_target, 1, "星级仅作为个人目标，仍可获三星")
	h.check(game.is_puzzle() and game.paused, "关卡进入规划态")
	if not game.is_puzzle():
		return
	await _retry_tracks()
	for i in DispatchPuzzles.IDS.size():
		var id: String = DispatchPuzzles.IDS[i]
		h.section("flow/" + id)
		h.eq(game.config.puzzle_id(), id, "关卡顺序")
		if id == "strait":
			await _missed_wave()
		if id == "orbit":
			await _drag([0, 1, 2, 3, 4, 5, 6, 7, 0])
			await _stock("train", main.network.stations[4].pos.lerp(main.network.stations[5].pos, 0.12))
			h.eq(main.network.lines[0].trains.back().dir, -1, "反向配车")
			await _leave_shortcut(true)
			h.check(game.is_puzzle() and game.paused and main.simulation.elapsed == 0, "解谜复位")
		var sim: Simulation = main.simulation
		var net: MetroNetwork = main.network
		for path in preload("res://tests/test_dispatch.gd").ROUTES[id]:
			var steps: Array = path.duplicate()
			if id in ["orbit", "reserve", "twins"]:
				steps.append(steps[0])
			await _drag(steps)
		h.eq(sim.elapsed, 0.0, "规划阶段计时冻结")
		h.eq(net.train_count(), 2 if id == "lean" else mini(sim.level.start_lines, sim.level.start_trains), "规划阶段自动配车")
		h.check(net.used_bridges() <= sim.level.start_bridges, "不超桥梁配额")
		if id == "crossing":
			h.eq(net.used_bridges(), 1, "一桥过河")
		if id in ["orbit", "reserve", "twins"]:
			h.check(net.lines[0].is_loop, "首尾闭合")
		for item in preload("res://tests/test_dispatch.gd").EQUIPMENT[id]:
			await _stock(item[0], preload("res://tests/test_dispatch.gd").placement(net, item))
		if id == "junction":
			h.check(net.lines[3].trains.back().high_speed, "快车落在指定支线")
		if id == "handover":
			h.eq(net.lines[0].trains[1].carriages, 1, "给第二辆车加挂车厢")
		if not sim.mission.waves.is_empty():
			var tags: Dictionary = hud.controls._station_tags
			h.eq(tags.size(), net.stations.size(), "暂停时提供全部站号")
			var cells: Dictionary = hud.controls._track_cells(net, root.get_canvas_transform())
			for number in tags:
				h.check(not hud.controls._covers_track(tags[number], cells), "站号不盖住参考方案的轨道 %d" % (number + 1))
		if id in ["crossing", "rush", "tide"]:
			await _control("timetable")
			h.check(hud.reports.active and hud.reports.tab == 5 and game.paused, "规划时打开任务")
			h.eq(hud.reports.hits.has("group/0"), id != "crossing", "只对定向关卡显示时刻表")
			if id != "crossing":
				await _report("group/1")
				h.eq(hud.reports.group_index, 1, "点击选中第二批")
				await _key(KEY_LEFT)
				h.eq(hud.reports.group_index, 0, "按方向键返回第一批")
			await _key(KEY_Q)
			h.check(not hud.reports.active and game.paused and sim.elapsed == 0, "返回规划不启动时钟")
		await _control("dispatch")
		h.check(not game.paused, "开始调度")
		if id == "tide":
			await _key(KEY_Q)
			var paused_at := sim.elapsed
			await _frames()
			h.check(game.paused and sim.elapsed == paused_at, "运营中查看定向任务自动暂停")
			await _key(KEY_ESCAPE)
			h.check(not hud.reports.active and not game.paused, "退出任务恢复运营")
		for tick in 10000:
			sim.tick(Simulation.STEP)
			if sim.is_over:
				break
		await _frames()
		print("PLAY %s  %.1f s  %d/%d  stars=%d" % [id, sim.elapsed, sim.mission.progress, sim.mission.spec.goal, sim.mission.stars])
		h.check(hud.game_over and sim.mission.won, "实际拖拽方案过关")
		h.eq(sim.mission.stars, 3, "实际拖拽达到三星")
		h.eq(sim.mission.commuting, sim.mission.quota, "定向客全部送达")
		h.eq(int(save.get_setting("puzzle_stars", {}).get(id, 0)), 3, "三星落档")
		h.eq(save.map_best("puzzle_" + id, "paper"), 0, "解谜不计入排行榜")
		if id in ["handover", "reserve", "twins"]:
			var previous: Dictionary = main.editor.puzzle_routes()
			await _key(KEY_B)
			var new_sim: Simulation = main.simulation
			h.check(game.paused and new_sim.elapsed == 0 and new_sim.mission.wave == 0, "胜利后只保留轨道")
			h.eq(main.editor.puzzle_routes(), previous, "保留顺序、环线和绕行几何")
			h.eq(new_sim.network.total_waiting(), 10 if id == "handover" else 0, "恢复原始积压，清空上一局乘客")
			h.eq(new_sim.inventory_carriages, new_sim.level.start_carriages, "车厢回库")
			h.eq(new_sim.inventory_interchanges, new_sim.level.start_interchanges, "换乘中心回库")
			h.eq(new_sim.network.train_count(), new_sim.network.lines.size(), "按新开局自动配车")
			for item in preload("res://tests/test_dispatch.gd").EQUIPMENT[id]:
				await _stock(item[0], preload("res://tests/test_dispatch.gd").placement(new_sim.network, item))
			await _control("dispatch")
			for tick in 10000:
				new_sim.tick(Simulation.STEP)
				if new_sim.is_over:
					break
			await _frames()
			h.eq(new_sim.mission.stars, 3, "沿用线路后仍可三星")
			h.near(new_sim.elapsed, sim.elapsed, 0.0001, "同样配车，时间和客流可复现")
		if not sim.mission.won or i == DispatchPuzzles.IDS.size() - 1:
			main._back_to_menu()
			await _frames()
			break
		await _dialog("next")
	h.check(hud.mode_menu and hud.departures.page == "puzzles", "回到选关页")
	h.eq(hud.departures.puzzle_index, 11, "复盘返回后仍选中末关")
	h.eq(save.get_setting("legacy_puzzle_best").orbit, 39.5, "新规则通关不覆盖旧时间")
	h.check(save.get_setting("puzzle_best").orbit > 80, "新规则重新记录最快时间")
	h.eq(save.get_setting("honors").get("puzzles"), 12, "内置全通三星")
	h.eq(save.get_setting("honors").get("stars"), 36, "36 星同时计入手册")
	await _menu("back")


func _retry_tracks() -> void:
	h.section("flow/revise")
	await _drag([0, 1, 2, 3, 4, 5])
	await _control("dispatch")
	var sim: Simulation = main.simulation
	for tick in 7000:
		sim.tick(Simulation.STEP)
		if sim.is_over:
			break
	await _frames()
	h.check(hud.game_over and sim.mission.timed_out and not sim.mission.won, "只靠一列慢车未达标")
	h.check(not save.get_setting("puzzle_stars").has("crossing"), "超时没有星级")
	await _dialog("reuse")
	h.check(game.paused and main.simulation.elapsed == 0.0 and main.simulation.mission.progress == 0, "重试线路刷新计时和得分")
	h.eq(main.network.used_bridges(), 1, "沿用线路仍占用桥梁")
	h.eq(main.network.lines.size(), 1, "重试保留通车轨道")
	h.check(main.network.next_line_id > main.network.lines[0].id, "后续建线不与旧 ID 冲突")
	await _control("undo")
	h.eq(main.network.lines.size(), 0, "可一次撤销沿用方案")
	await _control("redo")
	h.eq(main.network.lines.size(), 1, "可以重做")
	await _leave_shortcut(true)
	h.check(main.network.lines.is_empty() and game.pending_puzzle_routes.is_empty(), "R 仍从头再试")


func _stock(kind: String, destination: Vector2) -> void:
	var count: int = hud.stock_counts[kind]
	var pos := root.get_canvas_transform() * destination
	_mouse(hud.stock_icon_center(kind), true)
	_move(pos)
	_mouse(pos, false)
	await _frames()
	h.eq(hud.stock_counts[kind], count - 1, "拖动库存 " + kind)


func _finger(index: int, pos: Vector2, down: bool, canceled := false) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = down
	e.canceled = canceled
	root.push_input(e, true)


func _slide(index: int, pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	root.push_input(e, true)


func _blueprint() -> void:
	h.section("flow/blueprints")
	var net: MetroNetwork = main.network
	var points: Array[Station] = net.stations
	var version := net.version
	await _control("blueprint")
	var panel = hud.blueprints
	h.check(panel.active and game.paused, "蓝图打开")
	if not panel.active:
		return
	var paper: Rect2 = panel.paper
	var scale: Vector2 = paper.size / main.level.world_size
	var a := paper.position + points[0].pos * scale
	var b := paper.position + points[1].pos * scale
	var c := paper.position + points[2].pos * scale
	_finger(0, a, true)
	_slide(0, b)
	_slide(0, c)
	_finger(0, c, false)
	await _frames()
	h.eq(panel.plan.current().stops.size(), 3, "触屏连续规划站序")
	await _target(panel.hits, "pick1")
	await _key(KEY_TAB)
	h.eq(panel.plan.current().policy, 2, "选择走向")
	await _target(panel.hits, "loop")
	h.check(panel.plan.current().loop, "蓝图闭环")
	await _target(panel.hits, "undo")
	h.check(not panel.plan.current().loop,"蓝图撤销闭环")
	await _key(KEY_Y,true)
	h.check(panel.plan.current().loop,"蓝图重做闭环")
	await _key(KEY_ESCAPE)
	h.check(panel.active and panel._discard,"放弃有修改的蓝图需确认")
	await _key(KEY_ENTER)
	h.check(panel.active and not panel._discard and panel.plan.current().loop,"默认保留蓝图")
	await _key(KEY_ESCAPE)
	await _target(panel.hits, "discard")
	h.check(net.version == version and net.strategy == -1 and game.paused, "退出不改变真实路网与偏好")
	await _key(KEY_P)
	await _click(a)
	await _click(b)
	await _target(panel.hits, "new")
	await _click(b)
	await _click(c)
	h.check(net.lines.is_empty() and panel.plan.rows.size() == 2, "整网草稿与真实网隔离")
	await _target(panel.hits, "build")
	h.check(not panel.active and net.lines.size() == 2 and net.train_count() == 2, "确认统一施工并配车")
	await _key(KEY_Z, true)
	h.eq(net.lines.size(), 0, "统一撤销")
	var canvas := root.get_canvas_transform()
	_mouse(canvas * points[0].pos, true)
	_move(canvas * points[1].pos)
	await _key(KEY_TAB)
	h.check(main.editor.comparison.size() == 3 and net.strategy == 0, "普通拖动时实时比选")
	await _key(KEY_ESCAPE)
	_mouse(canvas * points[1].pos, false)
	await _frames()
	h.check(net.lines.is_empty() and net.strategy == -1, "退出未完成的拖动")
	_finger(0, canvas * points[0].pos, true)
	_slide(0, canvas * points[1].pos)
	await _frames()
	for strategy in [0, 2, 1]:
		var key := "compare_%d" % strategy
		h.check(hud.controls.hits.has(key), "触屏比选按钮 " + key)
		if not hud.controls.hits.has(key):
			break
		var choice: Vector2 = hud.controls.hits[key].get_center()
		_finger(1, choice, true)
		_finger(1, choice, false)
		await _frames()
		h.check(net.strategy == strategy and main.editor.is_busy() and not net.lines.is_empty(), "第二指换方案并保留首指拖动")
	_finger(0, canvas * points[1].pos, false, true)
	await _frames()
	h.check(net.strategy == -1 and net.lines.is_empty(), "取消触屏比选恢复偏好")
	h.section("flow/workshop")


func _touch_checks() -> void:
	var canvas := root.get_canvas_transform()
	var a: Vector2 = canvas * main.network.stations[0].pos
	var b: Vector2 = canvas * main.network.stations[1].pos
	var c: Vector2 = canvas * main.network.stations[2].pos
	var area: Rect2 = main.simulation.spawn_world_rect()
	var initial_accumulation := Input.use_accumulated_input
	_finger(0, a, true)
	h.check(not Input.use_accumulated_input, "双指触摸前保留每次滑动")
	_slide(0, a + Vector2(4, 3))
	h.check(not main.editor.is_busy() and main.network.lines.is_empty(), "抑制捏合前的手指抖动")
	_finger(1, b, true)
	_slide(1, b + Vector2(300, 0))
	_slide(0, a + Vector2(-60, 10))
	_finger(1, b, false)
	_finger(0, a, false)
	await _frames()
	h.check(main.gestures.manual and main.camera.zoom.x > 1.2, "双指缩放")
	h.eq(Input.use_accumulated_input, initial_accumulation, "捏合后恢复事件设置")
	h.eq(main.network.lines.size(), 0, "捏合不会误建线路")
	h.check(main.editor.hover_station == null, "结束捏合不会悬停在某座车站")
	h.eq(main.simulation.spawn_world_rect(), area, "查看局部不会改变布站")
	if hud.controls.hits.has("zoom_reset"):
		var center: Vector2 = hud.controls.hits.zoom_reset.get_center()
		_finger(1, center, true)
		_finger(1, center, false)
		await _frames()
	h.check(not main.gestures.manual, "单指恢复自动视野")
	if main.gestures.manual:
		await _key(KEY_HOME)
	_finger(0, a, true)
	_slide(0, b)
	_finger(0, b, false, true)
	await _frames()
	h.check(main.network.lines.is_empty() and not main.editor.is_busy(), "系统取消触摸可还原未完成线路")
	for resize in [true, false]:
		_finger(0, a, true)
		_slide(0, b)
		if resize:
			main._viewport_changed()
		else:
			main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		_finger(0, c, false)
		await _frames()
		h.check(not main.gestures.touching() and main.network.lines.is_empty() and not main.editor.is_busy() and not hud.settings_menu,
			"旋转或系统返回可放弃本次拖线，不触发误建和菜单")
	main.editor.touch_mode = true
	main.editor.touch_unit = 4.0
	h.eq(main.editor.station_radius(), 60.0, "缩小地图时手指吸附半径有上限")
	main.editor.touch_unit = 0.25
	h.eq(main.editor.station_radius(), 36.0, "放大后精准选站")
	_finger(0, a, true)
	_slide(0, b)
	main.editor.advance(main.editor.dwell_remove_time + 0.1)
	h.check(main.network.lines.size() == 1 and main.network.lines[0].stops.size() == 2, "手指短暂停留不会移除刚连上的车站")
	_finger(0, c, false)
	await _frames()
	h.eq(Input.use_accumulated_input, initial_accumulation, "拖线后恢复事件设置")
	h.eq(main.network.lines.size(), 1, "单指连续布线只生成一条轨道")
	h.check(main.editor.hover_station == null and hud.hover_landmark.is_empty(), "抬起手指后收起站点悬浮说明")
	if main.network.lines.size() == 1:
		h.eq(main.network.lines[0].stops.size(), 3, "合并移动事件后仍可连接松手位置的末站")
	if main.network.lines.is_empty():
		await _drag([0, 1, 2])
	await _control("undo")
	h.eq(main.network.lines.size(), 0, "触屏工具栏撤销")
	await _control("redo")
	h.eq(main.network.lines.size(), 1, "触屏工具栏重做")
	await _control("bends")
	h.check(main.editor.touch_bends, "触屏可替代 Shift")
	await _control("bends")
	if not hud._line_chips.is_empty():
		await _click(hud._line_chips[0].rect.get_center())
		await _dialog("focus")
		h.check(main.editor.focus_id >= 0, "按线号聚焦")
		await _control("unfocus")
		h.eq(main.editor.focus_id, -1, "取消聚焦")


func _design(key: String) -> void:
	await _target(hud.departures.studio.hits, key)


func _atlas() -> void:
	var sim: Simulation = main.simulation
	var previous := sim.elapsed
	var state := sim.rng.state
	var version := sim.network.version
	var was_paused: bool = game.paused
	await _key(KEY_G)
	var atlas = hud.atlas
	h.check(atlas.active and game.paused, "线路图暂停本局")
	if not atlas.active:
		return
	h.check(atlas.total >= 2, "开局布局和建设步骤")
	await _target(atlas.hits, "first")
	h.eq(atlas.index, 0, "回到首帧")
	await _target(atlas.hits, "next")
	h.eq(atlas.index, 1, "前进一帧")
	await _target(atlas.hits, "timeline")
	await _target(atlas.hits, "last")
	h.eq(atlas._frame.lines.size(), sim.network.lines.size(), "最后一帧显示在用路网")
	await _target(atlas.hits, "close")
	h.eq(game.paused, was_paused, "退出回放保留暂停状态")
	h.eq(sim.elapsed, previous, "查看回放不推进时间")
	h.eq(sim.rng.state, state, "查看路网不影响随机序列")
	h.eq(sim.network.version, version, "回放不改写实际路网")


func _workshop() -> void:
	h.section("flow/workshop")
	var auto := NetworkCheckpoint.load_slot("auto")
	var total: int = save.get_setting("puzzle_stars", {}).size()
	await _menu("workshop")
	var panel = hud.departures.studio
	h.check(panel != null and game.design.unlimited, "从首页打开无限沙盒")
	if panel == null:
		return
	var alias: String = save.player_name()
	await _design("name")
	h.check(hud.naming_design and hud.name_edit_open, "设计名使用专属入口")
	hud.name_edit.text = "  纸城夜班  "
	await _dialog("accept")
	h.eq(game.design.name, "纸城夜班", "设计名去除首尾空格")
	h.eq(save.player_name(), alias, "命名设计不改变排行榜署名")
	game.design.city = "paper"
	panel._refresh()
	await _design("clear")
	h.eq(game.design.stops.size(), 0, "空白起步")
	var pts := [Vector2(480, 480), Vector2(840, 480), Vector2(690, 720), Vector2(930, 750)]
	for i in 3:
		await _design("shape_%d" % i)
		await _click(panel.paper.position + pts[i] * panel.paper.size / Vector2(2400, 1200))
	h.eq(game.design.stops.size(), 3, "点击地图放置不同站点")
	var prior: Array = game.design.stops.duplicate(true)
	var first: Vector2 = panel._pos(prior[0])
	_finger(0, first, true)
	_slide(0, first + Vector2(62, 54))
	h.eq(panel.dragging, 0, "手势拖动命中草稿站点")
	_finger(0, first + Vector2(62, 54), false, true)
	h.check(panel.dragging == -1 and game.design.stops == prior, "系统取消手势不移动工坊站点")
	panel.dragging = 1
	main._viewport_changed()
	h.check(panel.dragging==-1 and game.design.stops==prior,"转屏撤销未完成的拖动，保留全部草稿站点")
	await _design("undo")
	h.eq(game.design.stops.size(), 2, "撤销布站")
	await _design("redo")
	await _design("save")
	await _design("clear")
	await _design("load")
	await _design("load")
	h.eq(game.design.stops.size(), 3, "设计槽恢复草稿")
	await _design("play")
	h.check(main.level.sandbox and game.paused and main.level.unlimited, "暂停开局")
	if not main.level.sandbox or main.network.stations.size() < 3:
		return
	await _blueprint()
	await _touch_checks()
	h.eq(main.network.train_count(), 1, "沙盒暂停时能布线开车")
	await _control("build")
	await _control("build_4")
	await _click(root.get_canvas_transform() * pts[3])
	h.eq(main.network.stations.size(), 3, "运营中不能在水面设站")
	await _click(root.get_canvas_transform() * Vector2(470, 900))
	h.eq(main.network.stations.size(), 4, "运营中新增车站")
	await _control("build")
	await _key(KEY_S, true)
	await _leave_shortcut()
	h.check(hud.mode_menu and hud.departures.page == "workshop", "保存并返回工坊")
	if hud.departures.studio == null:
		return
	await _design("-flow")
	h.eq(game.design.flow, 25, "进入续局前的草稿有未保存修改")
	await _design("resume")
	h.eq(main.level.sandbox_flow, 30, "沙盒从保存时的客流恢复")
	h.check(main.level.sandbox and main.network.stations.size() == 4 and main.network.train_count() == 1, "沙盒续局包含动态布站和列车")
	h.eq(game.design.stops.size(), 3, "设计槽与续局独立")
	h.check(main.simulation.journal.entries.size() >= 3, "恢复沙盒的建设历史")
	await _atlas()
	await _leave_shortcut()
	h.eq(game.design.flow, 25, "恢复旧沙盒后仍可继续未保存草稿")
	await _design("+flow")
	await _design("puzzle")
	await _design("stock")
	await _design("-lines")
	await _design("settings")
	for i in 6:
		await _design("-goal")
	await _design("play")
	h.check(game.config.special == "puzzle_workshop" and main.level.start_lines == 3, "关卡资源生效")
	main._toggle_language()
	h.eq(hud.map_name, "纸城夜班", "切换语言保留关卡名称")
	main._toggle_language()
	await _drag([0, 1, 2])
	for tick in 7200:
		main.simulation.tick(1.0 / 60.0)
		if main.simulation.is_over:
			break
	await _frames()
	h.check(hud.game_over and main.simulation.mission.won, "自制关卡可以通关")
	h.check(game.author_recorded, "实际通关生成本机关卡方案")
	await _dialog("share_puzzle")
	for i in 120:
		if hud.community.verifier == null:
			break
		hud.community.advance()
	await _frames()
	h.check(hud.community.current.get("kind") == "puzzle", "复算成功 " + hud.community.note)
	await _key(KEY_ESCAPE)
	var certificate := preload("res://data/gallery.gd")._certificate(game.design)
	if FileAccess.file_exists(certificate):
		DirAccess.remove_absolute(certificate)
	await _dialog("atlas")
	h.check(hud.atlas.active and hud.atlas.playing, "从结算页自动播放")
	await _target(hud.atlas.hits, "share")
	h.check(hud.atlas.export_code.begins_with("MT12."), "保存可携带建设回放")
	await _key(KEY_ESCAPE)
	h.check(hud.game_over and game.paused, "关闭后仍停在结算页")
	h.check(not hud.dialogs.hits.has("next"), "自制关卡不跳到内置下一关")
	h.eq(save.get_setting("puzzle_stars", {}).size(), total, "试玩不增加正式星级")
	h.eq(NetworkCheckpoint.load_slot("auto").get("generation"), auto.get("generation"), "不影响发展模式存档")
	await _dialog("menu")
	await _design("sandbox")
	await _design("limit")
	await _design("sandbox")
	h.check(not game.design.unlimited, "重复点击沙盒保留限量设置")
	await _design("clear")
	for i in 6:
		await _design("-flow")
	await _design("play")
	h.check(hud.mode_menu and hud.departures.studio._confirm == "play", "替换沙盒需要确认")
	await _design("play")
	h.check(main.level.sandbox and main.network.stations.is_empty() and main.level.sandbox_flow == 0, "无客流空白沙盒开局")
	await _key(KEY_I)
	h.check(hud.reports.selected == null and not hud.reports.hits.has("busy"), "空白沙盒无最拥挤站")
	await _report("routes")
	await _report("close")
	await _leave_shortcut()
	await _design("back")


func _daily() -> void:
	h.section("flow/daily")
	await _menu("more")
	await _menu("daily")
	var records = hud.records
	h.check(hud.leaderboard_open and records.hits.has("start") and records.days.size()==7, "每日挑战展示主题、次数和七日成绩")
	var daily_city: String = records.city.id
	await _target(records.hits, "start")
	h.check(hud.name_edit_open, "首次每日挑战提供本地选项")
	await _dialog("cancel")
	h.check(not hud.name_edit_open and not save.daily_attempt_used(GameMode.today()), "取消不消耗机会")
	await _menu("daily")
	await _target(records.hits,"start")
	await _dialog("local")
	h.eq(game.city_id,daily_city,"每日预览和实战城市相同")
	h.check(game.is_daily() and save.needs_player_name(), "无需署名参加本地挑战")
	await _leave_shortcut()
	await _menu("more")
	await _menu("daily")
	h.check(hud.leaderboard_open and not game.is_daily(), "当天第二次进入只显示榜单")
	h.eq(hud.records.days.size(), 7, "离线每日榜显示 7 天本机记录")
	h.check(hud.records.days[0].score == save.daily_best(GameMode.today()) and not hud.records.hits.has("start"), "不署名也显示本机当日成绩")
	await _key(KEY_ESCAPE)
	h.check(hud.mode_menu and not hud.leaderboard_open, "关闭榜单")
	await _menu("map_rank")
	await _target(hud.records.hits,"type/7")
	h.eq(hud.records.selected,7,"查看第八种城市场景")
	main._on_cloud_updated()
	h.eq(hud.records.selected,7,"刷新不重置筛选项")
	await _key(KEY_ESCAPE)
	await _menu("hall")
	h.check(hud.map_hall_open, "地图大厅打开")
	if hud.records.maps.size() > 1:
		await _target(hud.records.hits,"map/1")
		h.check(hud.records.hall_index==1 and hud.records.hits.has("import"),"切换预览无需导入")
	await _key(KEY_ESCAPE)
	await _menu("back")
	await _menu("new")
	await _menu("option_0")
	await _menu("option_2")
	await _menu("option_4")
	await _menu("start")
	h.check(not game.is_daily() and not game.is_manager(), "返回常规模式")
	var sim: Simulation = main.simulation
	sim.week_pending = true
	sim.pending_cards.assign([UpgradeCards.get_card("train")])
	sim.week_completed.emit(sim.pending_cards, sim.week_index)
	await _frames()
	await _key(KEY_2)
	h.check(hud.week_modal and sim.week_pending, "仅一项可选时按 2 不会卡死")
	var count := sim.inventory_trains
	await _key(KEY_1)
	h.check(not hud.week_modal and not sim.week_pending and sim.inventory_trains == count + 1,
		"按 1 正确发放唯一一项奖励")
	var seed_before: int = game.run_seed
	var city_before: String = game.city_id
	var station: Station = main.network.stations[0]
	for i in 10:
		station.waiting.append(Passenger.new(Shape.Kind.TRIANGLE, 0, station.pos))
	station.overload_timer = main.level.overload_grace
	main.simulation.tick(Simulation.STEP)
	main._process(1.0)
	await _frames()
	h.check(hud.game_over and hud.failure.cause == "unlinked", "过载后显示未接站诊断")
	await _dialog("retry")
	h.check(not hud.game_over and game.run_seed == seed_before and game.city_id == city_before, "相同城市种子重试")
	h.eq(main.network.stations[0].pos, station.pos, "重试后开局位置一致")


func _invalid_map() -> void:
	h.section("flow/invalid-map")
	await _leave_shortcut()
	var previous := NetworkCheckpoint.load_slot("auto")
	var flooded := CityMap.new()
	flooded.id = "test_all_water"
	flooded.is_custom = true
	flooded.name_zh = "水域测试"
	flooded.name_en = "No land"
	flooded.rivers.append(PackedVector2Array([
		Vector2(-10, -10), Vector2(2410, -10), Vector2(2410, 1210), Vector2(-10, 1210)
	]))
	CityMaps.all().append(flooded)
	game.pending_city = flooded.id
	game.pending_config = RunConfig.new("development", true)
	game.pending_seed = 49
	reload_current_scene()
	for i in 8:
		await process_frame
	await _frames()
	h.check(hud.mode_menu and hud.departures.page == "cities", "无有效陆地时安全返回选城")
	h.check(hud.toast_left > 0.0 and not hud.toast_text.is_empty(), "提示调整自制水系")
	h.check(main.simulation == null and not main.editor.is_processing_unhandled_input(), "不保留空局和编辑器输入")
	h.eq(NetworkCheckpoint.load_slot("auto"), previous, "开局失败保留已有自动存档")
	CityMaps.all().erase(flooded)


func _frames() -> void:
	for i in 4:
		await process_frame
	main = current_scene
	hud = main.hud


func _gallery() -> void:
	h.section("flow/gallery")
	var draft: Dictionary = game.design.duplicate(true)
	await _menu("more")
	await _menu("community")
	var panel = hud.community
	h.check(panel.active and panel.rows.size() >= 2, "回放与关卡两种作品")
	if panel.rows.size() < 2:
		await _key(KEY_ESCAPE)
		return
	await _target(panel.hits,"search")
	panel.field.text = "夜班"
	await _target(panel.hits, "submit")
	h.check(not panel.pick.is_empty() and panel.pick.title.contains("夜班"), "按名称搜索包含同名回放")
	await _target(panel.hits,"category")
	h.check(not panel.pick.is_empty() and panel.pick.kind == "puzzle", "同名作品按关卡过滤")
	await _target(panel.hits,"favorite")
	await _target(panel.hits,"rate/4")
	await _target(panel.hits,"scope/favorites")
	h.check(panel.pick.favorite and panel.pick.rating == 4, "收藏与个人评价")
	var id: String = panel.pick.id
	await _target(panel.hits,"copy")
	var code: String = panel.field.text
	h.check(code.begins_with("MT12."), "分享码可选中")
	await _target(panel.hits,"submit")
	await _target(panel.hits,"report")
	await _target(panel.hits,"flag/broken")
	h.check(panel.rows.is_empty(), "举报立即隐藏")
	await _target(panel.hits,"scope/hidden")
	h.check(panel.pick.id == id and not panel.pick.reported, "离线举报不假装已提交")
	await _target(panel.hits,"restore")
	await _target(panel.hits,"scope/local")
	await _target(panel.hits,"clear")
	await _target(panel.hits,"paste")
	panel.field.text = code
	await _target(panel.hits,"submit")
	h.check(panel.dialog == "preview" and panel.incoming.id == id and panel.verifier == null, "导入前预览内容，无后台写入")
	await _target(panel.hits, "confirm")
	for i in 80:
		if panel.verifier == null:
			break
		panel.advance()
	await _frames()
	h.check(panel.pick.id == id and panel.pick.favorite and panel.pick.rating == 4, "重新导入复跑，保留收藏和评分")
	await _target(panel.hits, "open")
	h.check(game.config.is_workshop() and game.is_puzzle() and game.community_id == id, "开始挑战导入作品")
	await _leave_shortcut()
	panel = hud.community
	h.check(panel.active and game.design == draft, "退出挑战保留未保存草稿")
	await _target(panel.hits,"category")
	await _target(panel.hits,"category")
	h.check(panel.pick.kind == "replay", "按回放分类")
	await _target(panel.hits, "open")
	h.check(hud.atlas.active and hud.atlas.shared and hud.atlas.total >= 2, "离开原局打开建设记录")
	await _key(KEY_END)
	h.eq(hud.atlas.index,hud.atlas.total - 1,"回放时间轴")
	await _key(KEY_ESCAPE)
	h.check(panel.active and not main.editor.is_processing_unhandled_input(), "关闭回放返回作品库")
	await _target(panel.hits,"back")
	h.check(not panel.active and hud.mode_menu, "作品库返回主菜单")
	for row in panel.library.items.duplicate():
		panel.library.remove(row.id)
	await _menu("more")
	await _menu("community")
	await _target(panel.hits,"examples")
	h.check(panel.rows.size() == 2 and panel.library.items.is_empty(),"预览两份示例且不改本机作品库")
	panel.receive("bad-code")
	await _frames()
	h.check(panel.dialog=="invalid" and panel.library.items.is_empty() and game.design==draft, "坏码不覆盖草稿与作品")
	await _key(KEY_ESCAPE)
	await _target(panel.hits,"open")
	h.check(panel.dialog=="preview" and panel.library.items.is_empty(), "本机关卡也要预览确认")
	await _key(KEY_ESCAPE)
	h.check(panel.incoming.is_empty() and panel.verifier==null and panel.library.items.is_empty(), "取消导入不写数据")
	await _target(panel.hits,"open")
	await _target(panel.hits,"confirm")
	for k in 160:
		if panel.verifier == null:
			break
		panel.advance()
	await _frames()
	h.check(panel.scope == "local" and panel.pick.get("kind") == "puzzle" and panel.pick.get("ticks") == 2654, "复算并导入动态解法示例")
	await _target(panel.hits,"scope/samples")
	await _target(panel.hits,"pick/1")
	await _target(panel.hits,"open")
	h.check(panel.dialog=="preview" and panel.library.items.size()==1, "确认前不写只读回放")
	await _target(panel.hits, "confirm")
	h.check(panel.scope == "local" and panel.current.get("kind") == "replay" and panel.current.get("count") == 6, "导入重庆三阶段回放示例")
	h.eq(game.design,draft,"示例不覆盖原有设计")
	await _target(panel.hits,"scope/online")
	h.check(panel.active and panel.scope=="online" and panel.hits.has("library"), "离线可返回本机")
	await _target(panel.hits,"library")
	await _target(panel.hits,"category")
	await _target(panel.hits,"edit")
	await _target(panel.hits,"confirm")
	h.check(not panel.active and game.design != draft, "单独载入示例副本")
	await _design("undo")
	h.eq(game.design,draft,"撤销载入还原未保存草稿")
	await _design("back")
	for row in panel.library.items.duplicate():
		panel.library.remove(row.id)
	for path in [prefix + "gallery.json", prefix + "gallery.json.bak"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _campaign() -> void:
	h.section("flow/campaign")
	h.check(hud.mode_menu and hud.departures.page == "", "撤销编辑后返回大厅，可直接打开城市战役")
	await _menu("campaign")
	var panel = hud.campaign
	for id in panel.Book.CITIES:
		await _target(panel.hits, "cities")
		await _target(panel.hits, "city/" + id)
		h.check(not panel.choosing and panel.city.id == id, "从城市图鉴打开 " + id)
		for phase in 3:
			await _target(panel.hits, "era/%d" % phase)
			h.check(panel.selected == phase and panel._primary() == "start" and hud.mode_menu, "预览不解锁阶段 " + id)
	await _target(panel.hits, "cities")
	await _target(panel.hits, "city/wuhan")
	await _key(KEY_3)
	h.eq(panel.selected, 2, "键盘预览 2035 年")
	await _target(panel.hits, "start")
	if not game.config.is_campaign():
		h.check(false, "进入战役")
		return
	var sim: Simulation = main.simulation
	h.check(hud.campaign.active and game.paused and sim.network.stations.size() == 4, "战役开局任务")
	var fx: FxLayer = main.fx_layer
	var stop := sim.network.stations[0].pos
	fx.spawn_delivery(stop, 1)
	fx.spawn_delivery(sim.network.stations[1].pos, 3)
	fx.spawn_delivery(stop, 2)
	h.eq(fx._texts.size(), 2, "战役连续送达提示按车站合并")
	h.eq(fx._texts[0].count, 3, "合并同站人数，不混入邻站人数")
	fx._process(0.51)
	fx.spawn_delivery(stop, 1)
	h.eq(fx._texts.size(), 3, "前一批飘离后独立计数")
	fx._process(0.5)
	h.eq(fx._texts.size(), 1, "同站合并不延长第一批寿命")
	fx._process(0.51)
	h.check(fx._texts.is_empty() and sim.delivered == 0, "提示消退且不会修改送达数")
	await _target(hud.campaign.hits, "close")
	await _drag([1,0,2,3])
	h.eq(sim.network.lines.size(), 1, "战役可暂停布线")
	await _control("campaign")
	h.check(hud.campaign.active and not main.editor.is_processing_unhandled_input(), "任务面板阻止底图误触")
	await _key(KEY_C)
	sim.advance(0.01)
	for i in 18 * 60:
		sim.tick(Simulation.STEP)
	game.paused = false
	await _frames()
	h.check(hud.campaign.active and sim.story.status == "choice" and game.paused, "事件自动暂停")
	var coins := sim.coins
	await _target(hud.campaign.hits, "quick")
	h.check(not hud.campaign.active and sim.network.stations[1].closed and sim.coins <= coins - 8, "加急封站")
	await _key(KEY_SPACE)
	await _leave_shortcut()
	h.check(hud.mode_menu and hud.campaign.active, "退回战役而非普通运营")
	await _target(hud.campaign.hits, "continue")
	sim = main.simulation
	h.check(sim.network.stations[1].closed and sim.network.lines.size() == 1, "续局保留封站和原线")
	await _target(hud.campaign.hits, "close")
	for i in 90 * 60:
		sim.tick(Simulation.STEP)
	game.paused = false
	await _frames()
	h.eq(sim.story.status, "clear", "第一期完成")
	await _target(hud.campaign.hits, "advance")
	h.check(sim.story.phase == 1 and sim.network.stations.size() == 7 and sim.network.lines.size() == 1, "分期开放且老线继续运行")
	await _target(hud.campaign.hits, "close")
	for i in 18 * 60 + 1:
		sim.tick(Simulation.STEP)
	game.paused = false
	await _frames()
	await _target(hud.campaign.hits, "normal")
	if not hud.campaign.active:
		for i in 130 * 60:
			sim.tick(Simulation.STEP)
			if sim.is_over:
				break
		game.paused = false
		await _frames()
	h.eq(sim.story.status, "lost", "未扩展服务会失败")
	await _target(hud.campaign.hits, "retry")
	sim = main.simulation
	h.check(sim.story.phase == 1 and not sim.is_over and sim.network.lines.size() == 1, "本期节点可重试")
	await _target(hud.campaign.hits, "history/0")
	await _target(hud.campaign.hits, "cancel")
	h.eq(sim.story.phase, 1, "取消回退未改动模拟")
	await _target(hud.campaign.hits, "history/0")
	await _target(hud.campaign.hits, "restore")
	h.check(main.simulation.story.phase == 0 and main.network.lines.is_empty(), "更早的节点可重建")
	await _target(hud.campaign.hits, "close")
	await _leave_shortcut()
	await _target(hud.campaign.hits, "close")
	h.check(hud.mode_menu and not hud.campaign.active, "战役可返回首页")
	h.check(save.profile.best.get("campaign", -1) == -1, "战役不写普通榜")
	for i in [-1, 0, 1, 2]:
		for suffix in ["_a.bin", "_b.bin"]:
			var path: String = prefix + Simulation.Campaign.Book.slot("wuhan", i) + suffix
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)


func _menu(key: String) -> void:
	await _target(hud.departures.hits, key)


func _dialog(key: String) -> void:
	await _target(hud.dialogs.hits, key)


func _control(key: String) -> void:
	await _target(hud.controls.hits, key)


func _report(key: String) -> void:
	await _target(hud.reports.hits, key)


func _target(map: Dictionary, key: String) -> void:
	h.check(map.has(key), "点击区 " + key)
	if map.has(key):
		await _click(map[key].get_center())


func _click(pos: Vector2) -> void:
	_mouse(pos, true)
	_mouse(pos, false)
	await _frames()


func _drag(stops: Array) -> void:
	var canvas := root.get_canvas_transform()
	var pos: Vector2 = canvas * main.network.stations[stops[0]].pos
	_mouse(pos, true)
	for i in range(1, stops.size()):
		pos = canvas * main.network.stations[stops[i]].pos
		_move(pos)
	_mouse(pos, false)
	await _frames()


func _mouse(pos: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = pos
	root.push_input(event, true)


func _move(pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = pos
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(event, true)


func _key(code: Key, ctrl := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.ctrl_pressed = ctrl
	root.push_input(event, true)
	await _frames()


func _finish() -> void:
	for file in ["profile.json", "profile.json.bak", "profile.json.tmp", "profile.json.pre12", "profile.json.pre13",
			"manual_a.bin", "manual_b.bin", "auto_a.bin", "auto_b.bin",
			"sandbox_a.bin", "sandbox_b.bin", "design_1_1.json", "design_1_0.json"]:
		if FileAccess.file_exists(prefix + file):
			DirAccess.remove_absolute(prefix + file)
	for failure in h.failures:
		print("FAIL ", failure)
	print("FLOW %s (%d checks)" % ["PASSED" if h.failures.is_empty() else "FAILED", h.checks])
	await root.get_node("Audio").finish()
	quit(0 if h.failures.is_empty() else 1)
