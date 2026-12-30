extends "res://ui/transit_panel.gd"
## 选项、署名和复盘互斥，所有按钮使用绘制时的实际位置。
var earned: Array[String] = []

## 原有对话框以 2400 × 1200 为基准居中。竖窗按内容宽度放大，保留同一套操作区域。
func _popup(width: float) -> void:
	if narrow():
		var k := minf(vp.x / width, vp.y / 1250.0)
		region(vp * 0.5 - Vector2(1200, 600) * k, k)


func _done() -> void:
	if narrow():
		finish_region()


func settings(size: Vector2) -> void:
	begin(size)
	mask_screen()
	_popup(1490)
	fill(r(506, 34, 1388, 1132), PAPER, 32.0)
	label(Loc.t("偏好与帮助", "Preferences") if h.preferences else Loc.t("设置", "Settings"), r(596, 72, 535, 85), 44)
	button("page", r(1148, 72, 340, 86), Loc.t("常规设置", "General") if h.preferences else Loc.t("偏好与帮助", "Preferences"), false, 28)
	var data: Dictionary = h.settings_values
	var labels := ["", Loc.t("主音量", "Master volume"), Loc.t("音乐音量", "Music volume"),
		Loc.t("全屏", "Full screen"), Loc.t("语言", "Language"), Loc.t("拖拽移站停留", "Hold to remove a stop"),
		Loc.t("排行榜署名", "Leaderboard name"), Loc.t("高对比配色与线号", "High contrast and route IDs"),
		Loc.t("动态配乐", "Adaptive music"), Loc.t("局内提示", "Play tips"),
		Loc.t("城市事件 · 普通对局", "City events · regular runs")]
	var values := ["", "%d%%" % roundi(data.master_volume * 100.0), "%d%%" % roundi(data.music_volume * 100.0),
		_switch(data.fullscreen), "中文" if data.language == "zh" else "English",
		"%.1f s" % data.station_remove_time, data.player_name if not Save.needs_player_name() else Loc.t("未设置 · 仅本地", "Local only"),
		_switch(data.accessible_colors), _switch(data.adaptive_music), _switch(data.show_tips), _switch(data.city_events)]
	button("row_0", r(1508, 72, 300, 86), Loc.t("返回", "Back") if h.mode_menu else Loc.t("继续", "Resume"), true, 30)
	if h.preferences:
		_preferences(data)
		_done()
		return
	for i in range(1, labels.size()):
		var y := 181.0 + 84.0 * (i - 1)
		var row := r(580, y, 1240, 82)
		var selected: bool = h.settings_index == i or row.has_point(mouse)
		if selected:
			fill(row, MINT, 16.0)
		else:
			rule(610, y + 82, 1790)
		label(labels[i], r(612, y, 642, 86), 30, TEAL if selected else INK)
		if i in [1, 2, 5]:
			button("less_%d" % i, r(1320, y + 6, 108, 76), "−", false, 36)
			button("more_%d" % i, r(1694, y + 6, 108, 76), "+", false, 34)
			center(values[i], r(1436, y, 248, 88), 29)
		else:
			hits["row_%d" % i] = row
			right(values[i], r(1268, y, 500, 86), 29, TEAL)
	if not h.mode_menu:
		button("row_11", r(594, 1050, 578, 82), Loc.t("重新开始", "Restart") if not Game.is_daily() else Loc.t("结束今日挑战", "End daily run"), h.settings_index == 11, 28, RED)
		button("row_12", r(1200, 1050, 606, 82), Loc.t("保存并返回工坊", "Save to workshop") if Game.config.is_sandbox() else Loc.t("返回工坊", "Workshop") if Game.config.is_workshop() else Loc.t("保存并返回首页", "Save and exit") if Game.is_development() else Loc.t("返回首页", "Back to menu"), h.settings_index == 12, 28, INK)
	else:
		var status := Loc.t("离线模式 · 成绩保存在本机", "Offline · results stay on this device")
		if Cloud.is_remote():
			status = Loc.t("署名后可参与排名。可在偏好中关闭成绩上传。", "Set a name to rank. Turn off submissions in Preferences.") if data.submit_scores \
				else Loc.t("成绩保存在本机。可在偏好中开启上传。", "Scores stay local. Enable submissions in Preferences.")
		center(status, r(608, 1050, 1184, 76), 24, MUTED)
	_done()


func _preferences(data: Dictionary) -> void:
	var labels := ["", Loc.t("界面字号", "Text size"), Loc.t("切出游戏时自动暂停", "Pause when out of focus"),
		Loc.t("自动保存间隔 · 模拟时间", "Autosave · simulated time"), Loc.t("允许联网时上传署名成绩", "Share named scores when online"),
		Loc.t("乘车指南", "Player guide"), Loc.t("本版更新", "What's new")]
	var values := ["", "%d%%" % roundi(Profile.FONT_SCALES[data.font_step] * 100.0), _switch(data.pause_on_blur),
		"%d s" % data.autosave_interval, _switch(data.submit_scores), Loc.t("查看", "Open"), "v" + Profile.RELEASE]
	for i in range(1, labels.size()):
		var y := 199.0 + 124.0 * (i - 1)
		var row := r(580, y, 1240, 108)
		var selected: bool = h.settings_index == i or row.has_point(mouse)
		if selected:
			fill(row, MINT, 16.0)
		else:
			rule(610, y + 112, 1790)
		label(labels[i], r(612, y, 689, 108), 30, TEAL if selected else INK)
		if i in [1, 3]:
			button("less_%d" % i, r(1320, y + 8, 108, 92), "−", false, 36)
			button("more_%d" % i, r(1694, y + 8, 108, 92), "+", false, 34)
			center(values[i], r(1436, y, 248, 108), 29)
		else:
			hits["row_%d" % i] = row
			right(values[i], r(1310, y, 458, 108), 29, TEAL)
	var state := Loc.t("本机档案  ·  自动保存适用于发展模式、战役和沙盒。", "Local profile  ·  Autosave covers development, campaigns and sandbox.")
	if Save.read_only:
		state = Loc.t("档案版本较新，当前为只读。请升级游戏后再保存设置。", "Newer profile. Update the game to save preferences.")
	elif Save.recovered:
		state = Loc.t("已从上一次备份恢复档案。", "Profile recovered from the last backup.")
	body(state, r(612, 979, 1170, 141), 26, RED if Save.read_only else MUTED)


func _switch(enabled: bool) -> String:
	return Loc.t("开启", "On") if enabled else Loc.t("关闭", "Off")


func name_box(size: Vector2) -> void:
	begin(size)
	mask_screen()
	_popup(1160)
	h.name_edit.position = _space * at(850, 564)
	h.name_edit.scale = _space.get_scale()
	fill(r(680, 300, 1040, 600), PAPER, 28.0)
	label(Loc.t("设计名称", "Design name") if h.naming_design else Loc.t("排行榜署名", "Leaderboard name"), r(740, 338, 900, 90), 40)
	var info := Loc.t("最多 16 个字，成绩上榜时公开显示。", "Up to 16 characters. This name appears with your score.")
	if not Cloud.is_remote():
		info = Loc.t("离线模式 · 署名可留空，成绩保存在本机。", "Optional in offline mode. Scores stay on this device.")
	elif not Save.get_setting("submit_scores", true):
		info = Loc.t("最多 16 个字。偏好中已关闭成绩上传。", "Up to 16 characters. Score submissions are off.")
	if h.naming_design:
		info = Loc.t("最多 16 个字，分享时会显示作品名。", "Up to 16 characters. Visible when you share your work.")
	if h.name_edit_error:
		info = Loc.t("请输入名字，或点取消返回。", "Enter a name or cancel.")
	label(info, r(740, 449, 910, 64), 25, RED if h.name_edit_error else MUTED)
	button("cancel", r(740, 740, 196, 90), Loc.t("取消", "Cancel"))
	if h.name_edit_required:
		button("local", r(956, 740, 328, 90), Loc.t("不署名挑战", "Play unnamed"), false, 26)
	button("accept", r(1304, 740, 354, 90),
		Loc.t("署名并挑战", "Save and play") if h.name_edit_required else Loc.t("保存", "Save"), true, 28)
	_done()


func result(size: Vector2) -> void:
	begin(size)
	mask_screen()
	var sim: Simulation = h.simulation
	var mission := sim.mission
	var win := mission != null and mission.won
	var timeout := mission != null and mission.timed_out
	var accent := TEAL if win else RED
	var title := Loc.t("调度完成", "Mission complete") if win else (Loc.t("时间已到", "Time is up") if timeout else Loc.t("车站过载", "Station overcrowded"))
	_popup(1660)
	fill(r(428, 140, 1544, 920), PAPER, 32.0)
	button("atlas", r(1432, 155, 449, 66), Loc.t("建设回放与导出", "Replay & export"), false, 24)
	label(h.map_name, r(518, 212, 840, 68), 32, MUTED)
	label(title, r(514, 288, 1180, 134), 68, accent)
	if mission != null:
		stars(at(1600, 353), mission.stars, 43)
	elif not Game.is_daily():
		right(Loc.t("种子 %d", "Seed %d") % Game.run_seed, r(1310, 218, 572, 59), 26, MUTED)
	rule(518, 454, 1882)
	var entries := []
	if mission != null:
		entries = [[Loc.t("有效送达", "Valid trips"), "%d / %d" % [mission.progress, mission.spec.goal]],
			[Loc.t("用时", "Time taken"), "%.1f s" % sim.elapsed],
			[Loc.t("全网通车", "Connected"), "%d / 8 s" % mini(8, int(mission.stable))]]
	else:
		entries = [[Game.config.metric_label(), str(h.final_score)],
			[Loc.t("最佳成绩", "Best"), str(maxi(h.best_score, h.final_score))],
			[Loc.t("运营时长", "Time in service"), time_string(floorf(sim.elapsed))]]
	for i in entries.size():
		var x := 520 + i * 462
		label(entries[i][0], r(x, 482, 424, 54), 25, MUTED)
		label(entries[i][1], r(x, 539, 424, 88), 44)
	fill(r(518, 652, 1364, 192), MINT if win else Color("#F4E8DC"), 18.0)
	var issue := ""
	var advice := ""
	if win:
		issue = Loc.t("全网通车，目标达成", "All stops linked and target reached")
		advice = Loc.t("提前 %.1f 秒完成。最佳星级和用时已记录。", "Finished %.1fs early. Best stars and time saved.") % maxf(0, float(mission.spec.time) - sim.elapsed)
		if mission.id in DispatchPuzzles.IDS and mission.stars < 3:
			var deadline: int = mission.awards[mission.stars - 1]
			advice = Loc.t("还差 %.1f 秒可得 %d 星。目标为 %d 秒内完成。", "Finish %.1fs sooner for %d stars. Target time %ds.") % [
				ceilf((sim.elapsed - deadline) * 10.0 - 0.00001) / 10.0, mission.stars + 1, deadline]
		if not earned.is_empty():
			issue = Loc.t("成就达成  ·  ", "Earned  ·  ") + "   /   ".join(earned)
		if mission.id == "workshop":
			advice = Loc.t("已记录作者通关方案。分享前将复算建设过程与成绩。", "Author clear saved. Sharing rechecks your actions and score.") if Game.author_recorded else Loc.t("已完成挑战，可返回工坊。", "Cleared. Return to the workshop.") if Game.community_id != "" else Loc.t("已通关，操作记录过长或无法写入，请检查存储空间。", "Cleared. History is too large or could not be saved.")
	elif timeout:
		issue = mission.issue()
		advice = mission.help()
	elif not h.failure.is_empty():
		var f: Dictionary = h.failure
		var station := sim.network.station_by_id(f.station)
		issue = "%s #%02d    %d / %d    ·    %s" % [Shape.landmark_name(station.shape), station.id + 1, f.queue, f.capacity, ServiceReport.diagnosis(f)]
		advice = ServiceReport.advice(f)
	else:
		issue = Loc.t("本次运营已结束", "Service has ended")
		advice = Loc.t("及时连接新站，给最忙的线路加车。", "Connect new stops and add capacity to busy routes.")
	label(issue, r(555, 667, 1280, 65), 31, accent)
	body(advice, r(555, 740, 1280, 96), 25, INK)
	button("menu", r(518, 900, 428, 96), Loc.t("返回工坊", "Workshop") if Game.config.is_workshop() else Loc.t("返回选关", "Puzzles") if mission != null else Loc.t("返回首页", "Menu"))
	if win and mission.id == "workshop" and Game.author_recorded:
		button("share_puzzle", r(985,900,432,96), Loc.t("校验并分享", "Verify & share"), true, 28, TEAL)
	if h.game_over_can_restart:
		var has_next: bool = win and mission.id in DispatchPuzzles.IDS and mission.id != DispatchPuzzles.IDS.back()
		if mission != null and mission.id in DispatchPuzzles.IDS and not sim.network.lines.is_empty():
			var reuse := r(965, 155, 442, 66) if has_next else r(985, 900, 432, 96)
			button("reuse", reuse, Loc.t("沿用线路再试", "Retry with routes"), false, 26)
		if mission == null or has_next:
			button("retry", r(985, 900, 432, 96), Loc.t("再试本关", "Replay") if has_next else Loc.t("同局重试", "Retry seed"))
		if has_next:
			button("next", r(1454, 900, 428, 96), Loc.t("下一关", "Next puzzle"), true)
		elif mission != null:
			button("retry", r(1454, 900, 428, 96), Loc.t("再试本关", "Replay"), true)
		else:
			button("new", r(1454, 900, 428, 96), Loc.t("新开一局", "New run"), true)
	else:
		right(Loc.t("每日挑战每天一次", "One daily run per day"), r(1020, 900, 860, 96), 26, MUTED)
	_done()


func _item_icon(id: String, pos: Vector2, scale: float) -> void:
	h.draw_set_transform_matrix(_space * Transform2D(0.0, Vector2.ONE * scale, 0.0, pos))
	if id == "line":
		h.draw_line(Vector2(-23, 9), Vector2(-8, 9), RED, 5.0, true)
		h.draw_line(Vector2(-8, 9), Vector2(10, -9), RED, 5.0, true)
		h.draw_line(Vector2(10, -9), Vector2(25, -9), RED, 5.0, true)
		dot(Vector2(-22, 9), 6.5)
		dot(Vector2(23, -9), 6.5)
	else:
		h._draw_stock_icon(id, Vector2.ZERO, true)
	h.draw_set_transform_matrix(_space)


func shop(size: Vector2) -> void:
	begin(size)
	mask_screen()
	var items := ShopCatalog.items(h.level)
	var columns := 4 if items.size() > 6 else 3
	var pitch := 1857.0 / columns
	var compact := narrow()
	var title := Loc.t("资源商店", "Resource shop")
	var balance := Loc.t("可用  %d 金币", "Available  %d coins") % h.coins
	var foot := 1003.0
	if compact:
		columns = 2
		pitch = 578.0
		foot = 285.0 + 354 * ceili(items.size() / 2.0)
		fit_region(Vector2(1260, foot + 222))
		fill(r(21, 20, 1218, foot + 181), PAPER, 30)
		label(title, r(68, 58, 758, 94), 47)
		right(balance, r(404, 165, 786, 82), 32, TEAL)
		h._shop_close_rect = r(895, 60, 296, 94)
	else:
		fill(r(204, 78, 1992, 1044), PAPER, 30.0)
		label(title, r(283, 132, 780, 100), 47)
		right(balance, r(1200, 145, 560, 76), 32, TEAL)
		h._shop_close_rect = r(1820, 137, 290, 90)
	button("close", h._shop_close_rect, Loc.t("返回地图", "Back"), true, 28, INK)
	h._shop_close_rect = _space * (h._shop_close_rect as Rect2)
	var width := pitch - 25.0
	h._shop_item_rects.clear()
	for i in items.size():
		var item: Dictionary = items[i]
		var count := int(h.shop_purchase_counts.get(item.id, 0))
		var price := ShopCatalog.price_for(item.id, count)
		var next_price := ShopCatalog.price_hint(item.id, count)
		var available: bool = h.coins >= price
		var x := (64.0 if compact else 282.0) + pitch * (i % columns)
		var y := 285.0 + 354 * (i / columns)
		var card := r(x, y, width, 328)
		h._shop_item_rects.append(_space * card)
		fill(card, MINT if available and card.has_point(mouse) else WHITE, 20.0, TEAL if available else FAINT)
		_item_icon(item.kind, at(x + 72, y + 72), 1.48)
		label(item.title, r(x + 136, y + 28, width - 163, 84), 35)
		body(item.desc, r(x + 38, y + 128, width - 76, 92), 23)
		var action := Loc.t("购买  %d", "Buy  %d") if available else Loc.t("还差  %d", "Need  %d")
		var caption := Loc.t("下次  %d", "Next  %d") % next_price if available else Loc.t("售价  %d", "Price  %d") % price
		label(caption, r(x + 39, y + 231, width * 0.46 - 42, 72), 24, MUTED)
		button("buy_" + item.id, r(x + width * 0.48, y + 222, width * 0.52 - 32, 78), action % (price if available else price - int(h.coins)), available, 26)
	if items.size() == 7:
		var x := 64.0 + pitch if compact else 282.0 + pitch * 3
		var y := foot - 354 if compact else 639.0
		var net: MetroNetwork = h.simulation.network
		fill(r(x, y + 0, width, 328), MINT, 20.0)
		label(Loc.t("可用工程", "Available"), r(x + 38, y + 27, width - 76, 67), 29, TEAL)
		label(Loc.t("桥梁  %d    隧道  %d", "Bridges  %d    Tunnels  %d") % [net.available_bridges(), net.available_tunnels()],
			r(x + 38, y + 105, width - 76, 69), 28)
		body(Loc.t("过水用桥，穿山用隧道。拆除对应区间即可回收。", "Bridge water and tunnel through hills. Remove a crossing to reuse it."),
			r(x + 38, y + 184, width - 76, 117), 23, MUTED)
	body(Loc.t("点击卡片购买并入库。同一商品每次加价为初始价格的 25%。", "Select an item to buy it. Each repeat purchase adds 25% of the base price."),
		r(70, foot + 12, 1118, 154) if compact else r(286, 1018, 1816, 92), 24, MUTED)
	_done()


func reward(size: Vector2) -> void:
	begin(size)
	mask_screen()
	var count: int = h.week_cards.size()
	var extra := 462 * maxi(0, count - 1) if narrow() else 0
	if narrow():
		fit_region(Vector2(886, 861 + extra))
		origin = Vector2(-757, -170)
	fill(r(804, 220, 792, 760 + extra) if narrow() else r(426, 220, 1548, 760), PAPER, 32.0)
	var title: String = h.reward_title if h.reward_title != "" else Loc.t("第 %d 周 · 选择升级", "Week %d · Choose an upgrade") % h.week
	center(title, r(846, 270, 708, 98) if narrow() else r(496, 270, 1408, 98), 45)
	h._card_rects.clear()
	for i in count:
		var x := 858.0 if narrow() else (1200.0 - count * 720 / 2) + 720.0 * i + 18.0
		var y := 423 + (462 * i if narrow() else 0)
		var card: Dictionary = h.week_cards[i]
		var rect := r(x, y, 684, 436)
		h._card_rects.append(_space * rect)
		var over := rect.has_point(mouse)
		fill(rect, MINT if over else WHITE, 22.0, TEAL if over else FAINT, 3)
		_item_icon(card.id, at(x + 95, y + 99), 2.0)
		label(card.title, r(x + 188, y + 48, 440, 96), 38)
		body(card.desc, r(x + 52, y + 172, 580, 132), 26, INK)
		button("select_%d" % i, r(x + 52, y + 314, 580, 80), Loc.t("选择  %d", "Choose  %d") % (i + 1), true, 27, TEAL)
	center(Loc.t("选择后继续运营", "Service resumes after your choice"), r(853, 882 + extra, 694, 64) if narrow() else r(510, 882, 1380, 64), 24, MUTED)
	_done()


func lesson(size: Vector2) -> void:
	begin(size)
	var canvas: Transform2D = h.get_viewport().get_canvas_transform()
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 260.0)
	if h.tutorial_step in [2, 3, 9]:
		var item := "carriage" if h.tutorial_step == 3 else "train"
		if h._stock_rects.has(item):
			var rect: Rect2 = h._stock_rects[item]
			fill(rect.grow(-4), Color(TEAL, 0.06), 12.0, Color(TEAL, 0.55 + pulse * 0.45), 4.0)
	for world_pos in h.tutorial_highlights:
		var screen_pos: Vector2 = canvas * world_pos
		h.draw_arc(screen_pos, 42.0 + pulse * 7.0, 0.0, TAU, 48, Color(RED, 0.31 + pulse * 0.25), 7.0, true)
		h.draw_arc(screen_pos, 42.0 + pulse * 7.0, 0.0, TAU, 48, RED, 2.0, true)
	if h.tutorial_complete:
		mask_screen()
		_popup(1396)
		fill(r(552, 262, 1296, 676), PAPER, 24.0)
		label(Loc.t("教程完成", "Tutorial complete"), r(628, 346, 1134, 106), 49, TEAL)
		body(Loc.t("你已掌握画线、调车、拆站、环线、过河与换乘。现在可以去城市里试试自己的调度方案了。", "You have learned to build routes, dispatch trains, edit stops, close loops and plan transfers. Try your own network in a city."), r(628, 503, 1134, 205), 30)
		h._tutorial_menu_rect = r(628, 751, 526, 96)
		h._tutorial_start_rect = r(1200, 751, 564, 96)
		button("menu", h._tutorial_menu_rect, Loc.t("返回首页", "Menu"))
		button("start", h._tutorial_start_rect, Loc.t("开始经典模式", "Start Classic"), true)
		h._tutorial_menu_rect = _space * (h._tutorial_menu_rect as Rect2)
		h._tutorial_start_rect = _space * (h._tutorial_start_rect as Rect2)
		_done()
		return
	var x := vp.x * 0.5 - 462
	if narrow():
		var k := minf(vp.x / 1120, (vp.y - 1080) / 790)
		region(Vector2(vp.x * 0.5 - 462 * k, 218 * k), k)
		x = 0
	var box := Rect2(x, 24, 924, 256)
	fill(box, Color(WHITE, 0.98), 21.0, FAINT)
	label("%02d / %02d" % [h.tutorial_step + 1, h.tutorial_total], Rect2(x + 26, 42, 152, 66), 22, TEAL)
	center(h.tutorial_title, Rect2(x + 188, 39, 540, 72), 29)
	h._tutorial_skip_rect = Rect2(x + 754, 40, 144, 70)
	button("skip", h._tutorial_skip_rect, Loc.t("跳过", "Skip"), false, 24)
	center(h.tutorial_body, Rect2(x + 32, 120, 860, 65), 26)
	center(h.tutorial_hint, Rect2(x + 32, 192, 860, 54), 22, MUTED)
	var progress := float(h.tutorial_step + 1) / float(maxi(h.tutorial_total, 1))
	fill(Rect2(x + 32, 261, 860, 6), FAINT, 3.0)
	fill(Rect2(x + 32, 261, 860 * progress, 6), TEAL, 3.0)
	h._tutorial_skip_rect = _space * (h._tutorial_skip_rect as Rect2)
	_done()


func cancel_line(size: Vector2) -> void:
	begin(size)
	var line: MetroLine = h.network.line_by_id(h.line_cancel_id)
	if line == null:
		return
	mask_screen()
	_popup(1288)
	fill(r(612, 328, 1176, 544), PAPER, 28.0)
	fill(r(690, 410, 116, 84), line.color)
	center(str(line.id + 1), r(690, 410, 116, 84), 34, on_route(line.color))
	label(Loc.t("线路操作", "Route options"), r(846, 396, 836, 114), 40)
	body(Loc.t("聚焦后可单独选中这条线路。撤线将回收 %d 列车、%d 节车厢，乘客返回附近车站。", "Focus to select this track. Removal returns %d trains and %d carriages. Riders wait nearby.") % [line.trains.size(), line.carriages()], r(695, 543, 998, 126), 27)
	button("keep", r(695, 704, 278, 92), Loc.t("返回", "Back"))
	button("focus", r(996, 704, 343, 92), Loc.t("聚焦线路", "Focus line"), true, 28)
	h._line_cancel_rect = r(1361, 704, 343, 92)
	button("remove", h._line_cancel_rect, Loc.t("确认撤线", "Remove route"), true, 29, RED)
	h._line_cancel_rect = _space * (h._line_cancel_rect as Rect2)
	_done()
