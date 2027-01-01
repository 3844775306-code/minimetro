extends "res://ui/transit_panel.gd"
## 复盘只读结算快照。展开批次不会重新运行模拟、改变星级或触发重试。
var earned: Array[String] = []
var review_wave := -1
var _review_id := 0
var _diagram := preload("res://ui/service_diagram.gd").new()


func review_action(action: String) -> bool:
	if not action.begins_with("review/"):
		return false
	review_wave = int(action.get_slice("/", 1))
	focus_key = ""
	return true


static func pending_wave(m: DispatchPuzzles) -> int:
	if m == null or m.waves.is_empty():
		return -1
	# 同时出发的客流按原始行号区分，优先指向已经出发、缺口最大的一批。
	var best := -1
	var deficit := 0
	for i in mini(m.wave, m.waves.size()):
		var missing := int(m.waves[i][3]) - m.arrived[i]
		if missing >= deficit and missing > 0:
			deficit = missing
			best = i
	if best >= 0:
		return best
	return mini(m.wave, m.waves.size()-1)


func _headline(sim: Simulation, m: DispatchPuzzles) -> Array:
	if sim.challenge_limit > 0:
		var title := Loc.t("挑战达成","Target reached") if sim.delivered >= sim.challenge_target else Loc.t("目标未达成","Target missed")
		var reason := Loc.t("车站过载","Stop overloaded") if sim.elapsed < sim.challenge_limit else Loc.t("时间到","Time up")
		var detail := Loc.t("送达 %d 人，目标 %d 人。","Delivered %d of %d riders.") % [sim.delivered,sim.challenge_target]
		if h.event_write_failed:
			detail = Loc.t("无法写入本机成绩。","Could not save this score.")
		return [title,reason + " · " + detail]
	if m != null and m.won:
		var note := Loc.t("提前 %.1f 秒达成全部目标。", "All goals reached with %.1f s left.") % maxf(0, float(m.spec.time) - sim.elapsed)
		if m.id in DispatchPuzzles.IDS and m.stars < 3:
			var deadline: int = m.awards[m.stars-1]
			note = Loc.t("再快 %.1f 秒可以获得 %d 星，目标为 %d 秒内完成。", "Finish %.1f s sooner for %d stars. Target time %d s.") % [
				ceilf((sim.elapsed - deadline)*10.0 - 0.00001)/10.0, m.stars+1, deadline]
		return [Loc.t("调度完成", "Mission complete"), note]
	if not h.failure.is_empty():
		var f: Dictionary = h.failure
		var title := Loc.t("第 %02d 站过载", "Stop %02d overloaded") % (int(f.station)+1)
		var reason := Loc.t("候车 %d 人，容量 %d 人。", "%d waiting, capacity %d. ") % [f.queue, f.capacity]
		return [title, reason + ServiceReport.diagnosis(f)]
	if m == null:
		return [Loc.t("运营结束", "Service ended"), Loc.t("打开建设回放，查看路网形成和调整的过程。", "Review how your network grew and changed.")]
	if m.condition != "":
		return [Loc.t("线路条件未满足", "Service requirement missed"), m.status()]
	if m.commuting < m.quota:
		var issue := Loc.t("还有 %d 人未到站", "%d still to arrive") % (m.quota-m.commuting)
		var i := pending_wave(m)
		if i >= 0:
			var row: Array = m.waves[i]
			var note := Loc.t("第 %d 秒从 %02d 站出发的 %d 人中，有 %d 人未抵达 %02d 站。",
				"At %d s, stop %02d sent %d riders. %d did not reach stop %02d.")
			var args := [row[0], row[1]+1, row[3], row[3]-m.arrived[i], row[2]+1]
			return [issue, note % args]
		return [issue, m.issue()]
	if m.progress < int(m.spec.goal):
		return [Loc.t("还差 %d 人送达", "%d trips short") % (int(m.spec.goal) - m.progress),
			Loc.t("满足本关线路条件后，列车送达的人数才计入目标。", "Trips count only when the service requirements are met.")]
	return [Loc.t("连续通车不足 8 秒", "Link all stops for 8 s"), m.issue()]


func _advice(sim: Simulation) -> Array:
	var m := sim.mission
	if not h.failure.is_empty():
		return [Loc.t("下一局试试", "For the next run"), ServiceReport.advice(h.failure)]
	if m != null and m.won:
		if m.id == "workshop":
			var message := Loc.t("已记录通关方案，分享前会复算建设过程与成绩。", "Clear recorded. Sharing rechecks your actions and score.") if Game.author_recorded else \
				Loc.t("已完成挑战，可以返回工坊。", "Cleared. Return to the workshop.") if Game.community_id != "" else \
				Loc.t("已通关，操作记录过长或写入失败。请检查存储空间。", "Cleared. Replay too long or unable to save. Check your storage.")
			return [m.title(), message]
		if not earned.is_empty():
			return [Loc.t("成就达成", "Medals earned"), "   /   ".join(earned)]
		var record: Dictionary = Save.get_setting("puzzle_best", {})
		var medals: Dictionary = Save.get_setting("puzzle_stars", {})
		if record.has(m.id):
			return [Loc.t("本关最佳", "Personal best"), Loc.t("%d 星    /    %.1f 秒", "%d stars    /    %.1f s") % [medals.get(m.id, m.stars), record[m.id]]]
		return [Loc.t("本次用时", "Your time"), Loc.t("%.1f 秒", "%.1f s") % sim.elapsed]
	if m != null:
		return [Loc.t("下一局试试", "Try this next"), m.help()]
	return [Loc.t("下一局试试", "For the next run"), Loc.t("及时连接新站，给最忙的线路增派列车。", "Connect new stops and add trains on busy routes.")]


func result(size: Vector2) -> void:
	begin(size)
	var tall := narrow()
	var bg := rail_layout(Vector2(2400, 1320), Vector2(900, 1810))
	h.draw_rect(bg, PAPER)
	var sim: Simulation = h.simulation
	var m := sim.mission
	if _review_id != sim.get_instance_id():
		_review_id = sim.get_instance_id()
		review_wave = pending_wave(m)
		focus_key = ""
	var win := (m != null and m.won) or (sim.challenge_limit > 0 and sim.delivered >= sim.challenge_target)
	var label_a := Loc.t("返回工坊", "Workshop") if Game.config.is_workshop() else Loc.t("返回选关", "Puzzles") if m != null else Loc.t("返回大厅", "Lobby")
	nav_back(Loc.t("调度复盘", "Review") if m != null else Loc.t("运营复盘", "Report"), 900 if tall else 2400, "menu", label_a)
	var caption: String = h.map_name
	if m != null:
		caption = m.title()
		if m.id in DispatchPuzzles.IDS:
			caption = Loc.t("第 %02d 关   /   ", "Puzzle %02d   /   ") % (DispatchPuzzles.IDS.find(m.id)+1) + caption
	elif sim.challenge_limit > 0:
		caption += Loc.t("    /    城市挑战","    /    Challenge")
	elif not Game.is_daily():
		caption += Loc.t("    /    种子 %d", "    /    Seed %d") % Game.run_seed
	trailing(caption, r(446, 7, 420, 91) if tall else r(1270, 18, 1055, 103), 29 if tall else 34, MUTED)
	var headline := _headline(sim, m)
	var accent := TEAL if win else RED
	var left := 50 if tall else 95
	var span := 800 if tall else 915
	var top := 128 if tall else 215
	var stamp := Loc.t("用时 %.1f 秒", "Time %.1f s") % sim.elapsed if m != null else time_string(floorf(sim.elapsed))
	if m != null and m.timed_out:
		stamp = Loc.t("%d 秒到时", "%d s limit reached") % int(m.spec.time)
	glyph("check" if win else "clock" if m != null and m.timed_out else "alert", at(left+25,top+37), 48, accent)
	face(stamp, r(left+66,top,span-334,74), 33, accent)
	if m != null:
		var t := scene_progress("finish/%d" % _review_id, 0.47)
		for j in 3:
			var radius := 32.0
			if j < m.stars:
				radius *= 0.58 + 0.42*smoothstep(0.24*j,0.24*j+0.38,t)
			star(at(left+span-187+j*76, top+36), radius, GOLD if j < m.stars else FAINT)
	face(headline[0], r(left-3,top+83,span,108 if tall else 216), 67 if tall else 88)
	paragraph(headline[1], r(left,top+(196 if tall else 324),span,102 if tall else 174), 32 if tall else 37, MUTED)
	_checklist(sim, r(left, 445 if tall else 733, span, 236 if tall else 312))
	_final_map(sim, tall)
	_final_actions(sim, tall, bg)
	finish_region()
	focus_frame()


func _checklist(sim: Simulation, box: Rect2) -> void:
	var m := sim.mission
	var rows := []
	if sim.challenge_limit > 0:
		rows = [[Loc.t("送达目标","Delivered"), "%d / %d" % [sim.delivered,sim.challenge_target],sim.delivered >= sim.challenge_target],
			[Loc.t("活动最佳","Event best"), str(h.best_score),not h.event_write_failed],
			[Loc.t("运营时长","Service time"),time_string(sim.elapsed),true]]
	elif m == null:
		rows = [[Game.config.metric_label(), str(h.final_score), true],
			[Loc.t("最佳成绩", "Best"), str(maxi(h.best_score, h.final_score)), true],
			[Loc.t("运营时长", "Service time"), time_string(floorf(sim.elapsed)), true]]
	else:
		rows = [[Loc.t("有效送达", "Valid trips"), "%d / %d" % [m.progress, m.spec.goal], m.progress >= int(m.spec.goal)],
			[Loc.t("连续通车", "Connected"), Loc.t("%d / %d 秒", "%d / %d s") % [
				mini(int(DispatchPuzzles.HOLD), floori(m.stable+0.00001)), int(DispatchPuzzles.HOLD)], m.stable+0.00001 >= DispatchPuzzles.HOLD]]
		if m.quota:
			rows.append([Loc.t("定向送达", "Directed trips"), "%d / %d" % [m.commuting, m.quota], m.commuting >= m.quota])
		elif m.rule == "lean":
			rows.append([Loc.t("运营预算", "Budget"), "%d / 12" % m.cost, m.cost <= 12])
		else:
			rows.append([Loc.t("本关时限", "Time limit"), Loc.t("%.1f / %d 秒", "%.1f / %d s") % [sim.elapsed, m.spec.time], not m.timed_out])
	var step := box.size.y/rows.size()
	for i in rows.size():
		var row := Rect2(box.position + Vector2(0,i*step), Vector2(box.size.x,step))
		var tint := INK if rows[i][2] else RED
		rule(row.position.x, row.position.y, row.end.x)
		var symbol := "check" if rows[i][2] else "alert"
		if m == null:
			symbol = ["chart","award","clock"][i]
		glyph(symbol, row.position+Vector2(28,step*0.5), 44, TEAL if rows[i][2] else RED)
		face(rows[i][0], row.grow_individual(-80, 0, -304, 0), 33, tint, false)
		trailing(rows[i][1], row.grow_individual(-349,0,-9,0), 38, tint, true)
	rule(box.position.x, box.end.y, box.end.x)


func _final_map(sim: Simulation, tall: bool) -> void:
	var m := sim.mission
	var alert: int = h.failure.get("station", -1)
	var rect := r(43, 818, 814, 407) if tall else r(1108, 316, 1208, 604)
	var area := Rect2(rect.position-Vector2(0,109), Vector2(rect.size.x,92))
	var unmet := false
	if m != null and review_wave >= 0:
		var spacing := (area.size.x+14.0)/m.waves.size()
		for i in m.waves.size():
			var row: Array = m.waves[i]
			var group := Rect2(area.position + Vector2(spacing*i,0), Vector2(spacing-14, area.size.y))
			hits["review/%d" % i] = group
			var active := i == review_wave
			var empty := m.arrived[i] < int(row[3])
			var tint := RED if empty and i < m.wave else TEAL
			if active:
				unmet = empty
			fill(group, INK if active else MINT if group.has_point(mouse) else WHITE, 13, INK if active else FAINT)
			var caption := Loc.t("未出发", "Pending") if i >= m.wave else "%d / %d" % [m.arrived[i],row[3]]
			mid("%02d → %02d" % [row[1]+1, row[2]+1], group.grow_individual(-5,-2,-5,-42), 29, WHITE if active else INK)
			var light := Style.RED_LIGHT if empty else BRIGHT
			mid("%s   %s" % [time_string(row[0]),caption], group.grow_individual(-11,-46,-11,-3), 23 if tall else 25, light if active else tint, false)
	else:
		face(Loc.t("本局路网", "Your network"), area.grow_individual(0,0,-430,0), 38)
		trailing(Loc.t("%d 站   /   %d 条线   /   %d 列车", "%d stops  /  %d lines  /  %d trains") % [sim.network.stations.size(), sim.network.lines.size(), sim.network.train_count()],
			area.grow_individual(-263, 0, 0, 0), 29, MUTED)
	_diagram.draw(self, rect, m, review_wave, sim.network, alert, unmet)
	var insight := _advice(sim)
	var below := Rect2(rect.position.x, rect.end.y+19, rect.size.x, 185 if tall else 175)
	glyph("award" if m != null and m.won else "route", below.position+Vector2(35,43), 50, TEAL)
	face(insight[0], below.grow_individual(-89,0,-8,-below.size.y+76), 32)
	paragraph(insight[1], below.grow_individual(-89,-78,-10,0), 29 if tall else 31, MUTED)


func _final_actions(sim: Simulation, tall: bool, bg: Rect2) -> void:
	var m := sim.mission
	var builtin := m != null and m.id in DispatchPuzzles.IDS
	var next: bool = builtin and m.won and m.id != DispatchPuzzles.IDS.back()
	var reuse := builtin and not sim.network.lines.is_empty()
	var y := 1501 if tall else 1142
	if reuse:
		var explain := Loc.t("沿用线路会保留轨道。列车重新分配，客流和计时重置。",
			"Reuse keeps the tracks, reassigns trains and resets riders and time.")
		if tall:
			mid(explain, r(41, 1436, 818, 52), 24, MUTED, false)
		else:
			face(explain, r(95, 1061, 919, 61), 25, MUTED, false)
	h.draw_rect(Rect2(bg.position.x, y, bg.size.x, bg.end.y-y), INK)
	var replay := r(40, 1518, 380, 110) if tall else r(77, 1172, 470, 113)
	tool_button("atlas", replay, "map", Loc.t("建设回放与导出", "Replay & export"), true, 31)
	if sim.challenge_limit > 0:
		var board := r(48,1650,804,115) if tall else r(1700,1169,618,118)
		action_button("retry",board,Loc.t("查看活动","View challenge"),true,35)
		return
	if not h.game_over_can_restart:
		mid(Loc.t("每日挑战每天一次", "One run per day"), r(103, 1648, 690, 108) if tall else r(1449, 1171, 850, 112), 34, LIGHT, false)
		return
	var action := "new" if m == null else "next" if next else "reuse" if reuse and not m.won else "retry"
	var captions := {
		"new": Loc.t("新开一局", "New run"), "next": Loc.t("下一关", "Next puzzle"),
		"reuse": Loc.t("沿用线路再试", "Retry with routes"),
		"retry": Loc.t("从头再来", "Restart") if m != null else Loc.t("同局重试", "Retry seed"),
		"share_puzzle": Loc.t("校验并分享", "Verify & share")
	}
	if m != null and m.won and m.id == "workshop" and Game.author_recorded:
		action = "share_puzzle"
	var primary := r(48, 1650, 804, 115) if tall else r(1700, 1169, 618, 118)
	if action != "retry":
		var restart := r(469, 1518, 381, 110) if tall else r(1184, 1172, 446, 113)
		tool_button("retry", restart, "undo", captions.retry, true, 32)
	if action != "reuse" and reuse:
		var rect := r(48, 1650, 432, 115) if tall else r(611, 1172, 510, 113)
		tool_button("reuse", rect, "route", captions.reuse, true, 32)
		if tall:
			primary = r(510, 1650, 342, 115)
	action_button(action, primary, captions[action], true, 35)
