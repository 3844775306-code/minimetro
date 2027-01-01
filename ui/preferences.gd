extends "res://ui/debrief.gd"
## 选项、署名和复盘互斥，所有按钮使用绘制时的实际位置。

## 原有对话框以 2400 × 1200 为基准居中。竖窗按内容宽度放大，保留同一套操作区域。
func _popup(width: float) -> void:
	if narrow():
		var k := minf(vp.x / width, vp.y / 1250.0)
		region(vp * 0.5 - Vector2(1200, 600) * k, k)


func _done() -> void:
	if narrow():
		finish_region()


func _leave() -> void:
	_popup(1160)
	var title := Loc.t("离开本局？", "Leave this run?")
	var detail := Loc.t("本局将结束，无法从当前进度继续。", "This ends the run. You cannot resume from this point.")
	var cta := Loc.t("结束本局", "End run")
	if h.restart_prompt:
		title = Loc.t("重新开始？", "Restart this run?")
		detail = Loc.t("本次尝试将结束，无法撤销。手动存档和已获星级保留。", "Unsaved progress will be lost. Manual saves and earned stars are safe.")
		cta = Loc.t("重新开始", "Restart")
	elif h.leave_saves:
		title = Loc.t("保存并离开？", "Save and leave?")
		detail = Loc.t("本局写入自动存档，手动存档保留。", "The autosave will be updated. Your manual save stays intact.")
		if Game.config.is_campaign():
			detail = Loc.t("战役进度将保存在这座城市，下次从当前阶段继续。", "Your campaign will resume from this point in the same city.")
		elif Game.config.is_sandbox():
			detail = Loc.t("本次沙盒进度将保存到工坊。", "Your sandbox progress will be saved in the workshop.")
		cta = Loc.t("保存并离开", "Save and leave")
	elif Game.config.is_challenge():
		detail = Loc.t("提前结束不会记录成绩。活动期间可以再次参加。","Leaving early discards this attempt. Rejoin while the event is live.")
	elif Game.is_daily():
		detail = Loc.t("结束后会记录本局成绩，今天不能再次挑战。", "Your score will be recorded. You cannot play today’s challenge again.")
	elif Game.is_puzzle():
		detail = Loc.t("这次尝试不会保存，已获得的星级会保留。", "This attempt will be lost. Stars already earned are safe.")
	fill(r(662, 321, 1076, 558), PAPER, 28)
	glyph("back", at(755, 442), 60, TEAL)
	face(title, r(826, 381, 828, 122), 57)
	paragraph(detail, r(742, 528, 922, 126), 36, MUTED)
	tab_button("stay", r(740, 688, 385, 115), Loc.t("取消", "Cancel") if h.exit_from_settings else Loc.t("留在本局", "Stay"), false, 36)
	# 放弃进度的最终确认必须点在按钮内。
	if not h.leave_saves:
		direct_only["leave"] = true
	tab_button("leave", r(1160, 688, 494, 115), cta, true, 36, TEAL if h.leave_saves else RED)
	focus_frame()
	_done()


## 按任务分组。数值控件、焦点顺序及键盘操作都使用同一张命中表。
func settings(size: Vector2) -> void:
	begin(size)
	mask_screen()
	if h.leave_prompt:
		_leave()
		return
	rail_layout(Vector2(2160, 1240), Vector2(910, 1710))
	var tall := narrow()
	var end := 853.0 if tall else 2056.0
	var data: Dictionary = h.settings_values
	var section: int = h.settings_section
	var x := 58.0 if tall else 660.0
	var area := end - x
	var left := 58.0 if tall else 104.0
	var y := 314.0 if tall else 233.0
	fill(r(13, 17, 884, 1676) if tall else r(32, 30, 2096, 1180), PAPER, 36)
	glyph("tune", at(left + 29, 107 if tall else 124), 61, TEAL)
	face(Loc.t("设置", "Settings"), r(left + 90, 57, 370, 102 if tall else 135), 56)
	action_button("row_0", r(end - 282, 56 if tall else 74, 282, 102),
		Loc.t("返回", "Back") if h.mode_menu else Loc.t("继续", "Resume"), false, 35)
	rule(left, 177 if tall else 202, end)
	var titles := [Loc.t("显示", "Display"), Loc.t("声音", "Audio"), Loc.t("操作", "Controls"), Loc.t("存档", "Saves")]
	for i in 4:
		var tab := r(left + 201*i, 195, 192, 96) if tall else r(left, 242 + i*128, 476, 114)
		var key := "section/%d" % i
		if tall:
			tab_button(key, tab, titles[i], section == i, 32)
		else:
			hits[key] = tab
			var selected := section == i
			if selected or tab.has_point(mouse) or focus_key == key:
				fill(tab, INK if selected else MINT)
			glyph(["sun", "sound", "switch", "book"][i], tab.position + Vector2(62, 57), 49, BRIGHT if selected else TEAL)
			face(titles[i], tab.grow_individual(-125, 0, -30, 0), 36, WHITE if selected else INK)
	_settings_preview(data, r(x, y, area, 222 if tall else 180))
	var rows := _settings_rows(section, data)
	y += 245 if tall else 202
	var step := (720.0 if tall else 570.0) / rows.size()
	for row in rows:
		_setting_row(row, r(x, y, area, step), tall)
		y += step
	if not tall:
		h.draw_line(at(615, 233), at(615, 988), FAINT, 2)
		rule(104, 784, 573)
	else:
		rule(left, 1298, end)
	tool_button("open_guide", r(left, 1310, 393, 114) if tall else r(left, 800, 475, 98), "book", Loc.t("乘车指南", "Player guide"), false, 32)
	tool_button("news", r(460, 1310, 393, 114) if tall else r(left, 900, 475, 98), "info", Loc.t("本版更新", "What's new"), false, 32)
	rule(left, 1442 if tall else 1020, end)
	_settings_footer(left, end, tall)
	focus_frame()
	finish_region()


func _settings_rows(section: int, data: Dictionary) -> Array:
	match section:
		1:
			return [
				["1", Loc.t("主音量", "Master volume"), "%d%%" % roundi(data.master_volume * 100)],
				["2", Loc.t("音乐", "Music"), "%d%%" % roundi(data.music_volume * 100)],
				["sfx", Loc.t("音效", "Effects"), "%d%%" % roundi(data.sfx_volume * 100)],
				["row_8", Loc.t("动态配乐", "Adaptive music"), data.adaptive_music],
			]
		2:
			return [
				["5", Loc.t("移站停留时间", "Hold to remove"), "%.1f s" % data.station_remove_time],
				["pause", Loc.t("切出时暂停", "Pause on blur"), data.pause_on_blur],
				["row_9", Loc.t("局内提示", "Play tips"), data.show_tips],
				["row_10", Loc.t("常规局城市事件", "City events"), data.city_events],
			]
		3:
			return [
				["account", Loc.t("邮箱账号", "Email account"), Loc.t("我的账号", "Account") if RailAccount.has_ticket() else Loc.t("绑定邮箱", "Link email")],
				["save", Loc.t("自动保存间隔", "Autosave"), "%d s" % data.autosave_interval],
				["row_6", Loc.t("排行榜署名", "Public name"), data.player_name if not Save.needs_player_name() else Loc.t("未设置", "Not set")],
				["submit", Loc.t("向联网榜单提交成绩", "Share scores on online boards"), data.submit_scores],
			]
	return [
		["font", Loc.t("界面字号", "Text size"), "%d%%" % roundi(Profile.FONT_SCALES[data.font_step] * 100.0)],
		["row_4", Loc.t("语言", "Language"), "中文" if data.language == "zh" else "English"],
		["row_7", Loc.t("高对比配色与线号", "High contrast & line IDs"), data.accessible_colors],
		["motion", Loc.t("减少动态效果", "Reduce motion"), data.reduce_motion],
		["row_3", Loc.t("全屏显示", "Full screen"), data.fullscreen],
	]


func _setting_row(row: Array, box: Rect2, tall: bool) -> void:
	var key: String = row[0]
	var step := key in ["font", "save", "1", "2", "sfx", "5"]
	var span := 363.0 if tall else 489.0
	var edge := box.end.x
	var cy := box.get_center().y
	if not step:
		hits[key] = box.grow(-3)
		if box.has_point(mouse) or key == focus_key:
			fill(box.grow(-3), MINT)
	face(row[1], box.grow_individual(-16, 0, -span if step or key in ["row_6", "account"] else -245, 0), 34, INK, false)
	if step:
		flat_step("less_" + key, "more_" + key, row[2], r(edge - span, cy - 53, span, 106), 36)
	elif row[2] is bool:
		var on: bool = row[2]
		var tone := TEAL if on else MUTED
		trailing(Loc.t("开", "On") if on else Loc.t("关", "Off"), r(edge - 232, cy - 38, 87, 76), 30, tone)
		fill(r(edge - 122, cy - 29, 104, 58), tone, 29)
		h.draw_circle(at(edge - (47 if on else 93), cy), 21, WHITE, true, -1, true)
	else:
		trailing(row[2], r(edge - span, cy - 38, span - 70, 76), 33, TEAL, true)
		glyph("next" if key == "account" else ("edit" if key == "row_6" else "switch"), at(edge - 34, cy), 41, TEAL)
	rule(box.position.x, box.end.y, edge)


func _settings_preview(data: Dictionary, rect: Rect2) -> void:
	fill(rect, INK, 20)
	var x := rect.position.x + 35
	var y := rect.position.y
	var cy := rect.get_center().y
	var section: int = h.settings_section
	if section == 0:
		var stop_x := rect.end.x - (292 if narrow() else 510)
		var color := Color("#F6C051") if data.accessible_colors else BRIGHT
		face(Loc.t("预览", "Preview"), Rect2(x,cy-67,307,58),30,LIGHT,false)
		face(Loc.t("下一站  江岸", "Next stop  Riverside"), Rect2(x,cy-12,stop_x-x-55,88),43,WHITE)
		var a := Vector2(stop_x,cy)
		var b := Vector2(rect.end.x-60,cy)
		h.draw_line(a, b, color, 16, true)
		for i in 3:
			station_icon(a.lerp(b, i*0.5), i, 24, INK, WHITE)
		if data.accessible_colors:
			h.draw_circle(a, 34, color, true, -1, true)
			mid("1",Rect2(a-Vector2(32,32),Vector2(64,64)),36,INK)
		return
	var title := Loc.t("本机存档", "Local profile")
	var hint := Loc.t("按模拟时间保存发展、战役及沙盒进度。", "Autosave uses game time in development, campaigns and sandbox.")
	var symbol := "book"
	match section:
		1:
			title = Loc.t("车站广播", "Sound check")
			hint = Loc.t("音效包括吸附、到站和拥挤提醒。", "Effects include track snaps, arrivals and alerts.")
			symbol = "off" if data.sfx_volume * data.master_volume < 0.001 else "sound"
		2:
			title = Loc.t("调整线路", "Editing lines")
			hint = Loc.t("将线路拖离车站并停留，即可移除该站。", "Drag a line away from a stop and hold to remove the stop.")
			symbol = "route"
		3:
			if Save.read_only:
				title = Loc.t("只读档案", "Read-only profile")
				hint = Loc.t("档案版本较新。请升级游戏后再保存设置。", "This profile is newer. Update the game to save changes.")
				symbol = "alert"
			elif Save.recovered:
				title = Loc.t("已恢复备份", "Backup restored")
			elif not Cloud.is_remote():
				title = Loc.t("本机存档  ·  手动合并", "Local saves  ·  Manual merge")
				hint = Loc.t("登录后可手动合并纪录，对局和作品留在本机。", "Sign in to merge records. Runs and creations stay local.")
	glyph(symbol, Vector2(x+35,cy), 68, BRIGHT)
	face(title, Rect2(x+113,y+18,rect.size.x-174,65),37,WHITE)
	paragraph(hint, Rect2(x+113,y+89,rect.size.x-174,rect.size.y-100),28,LIGHT)


func _settings_footer(left: float, end: float, tall: bool) -> void:
	var y := 1490 if tall else 1053
	if h.mode_menu:
		var state := Loc.t("设置自动保存在本机", "Preferences saved on this device")
		if Save.read_only:
			state = Loc.t("档案只读，设置仅本次生效", "Read-only profile. Changes last this session.")
		elif Save.write_failed:
			state = Loc.t("写入失败，已保留旧档", "Save failed. The old profile is safe.")
		face(state, r(left, y, end-left-244, 104),30,RED if Save.read_only or Save.write_failed else MUTED,false)
		trailing("v"+Profile.RELEASE,r(end-223,y,223,104),29,MUTED)
		return
	if not tall:
		face(Loc.t("调度已暂停", "Run paused"), r(left, y, 478, 103), 32, MUTED)
	var restart := Loc.t("重新开始", "Restart")
	if Game.config.is_campaign():
		restart = Loc.t("重试阶段", "Retry stage")
	var leave := Loc.t("保存并离开", "Save & leave") if h.leave_saves else Loc.t("结束本局", "End run")
	var start := left if tall else 660.0
	var split := (start+end)*0.5
	if Game.config.is_challenge():
		leave = Loc.t("退出城市挑战","Leave challenge")
	elif not Game.is_daily():
		tab_button("row_11", r(start, y, split-start-12, 112), restart, false, 33)
		start = split+12
	else:
		leave = Loc.t("结束今日挑战", "End daily run")
	tab_button("row_12", r(start, y, end-start, 112), leave, true, 33, TEAL if h.leave_saves else RED)
