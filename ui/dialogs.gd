extends "res://ui/preferences.gd"
## 署名、商店和周奖励。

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


func _stock(id: String) -> int:
	var sim: Simulation = h.simulation
	if sim == null:
		return 0
	match id:
		"train": return sim.inventory_trains
		"express": return sim.inventory_high_speed
		"carriage": return sim.inventory_carriages
		"interchange": return sim.inventory_interchanges
		"line": return sim.network.available_lines()
		"bridge": return sim.network.available_bridges()
		"tunnel": return sim.network.available_tunnels()
	return 0


func shop(size: Vector2) -> void:
	begin(size)
	mask_screen()
	var tall := narrow()
	var items := ShopCatalog.items(h.level)
	var columns := 2 if tall else (4 if items.size() > 6 else 3)
	var rows := ceili(float(items.size()) / columns)
	var pitch := 415.0 if tall else 466.0
	var y := 222.0 if tall else 194.0
	var end := 937.0 if tall else 2300.0
	var x := 43.0 if tall else 100.0
	var foot := y + pitch * rows
	var height := foot + (132 if tall else 115)
	rail_layout(Vector2(2400, height+56), Vector2(980, height+28))
	fill(r(x-31, 14, end-x+62, height), PAPER, 29)
	glyph("coin", at(x + 41, 92 if tall else 103), 68, TEAL)
	face(Loc.t("资源商店", "Resource shop"), r(x+103, 40, 488 if tall else 695, 101 if tall else 122), 47)
	var available: int = h.simulation.coins - h.simulation.reserved_refund
	var message := Loc.t("可用余额  %d", "Available  %d") % available
	var money := r(x+8, 134, 865, 76) if tall else r(854, 59, 1042, 94)
	if h.simulation.reserved_refund > 0:
		message += Loc.t("    已预留 %d", "    Reserved %d") % h.simulation.reserved_refund
	face(message, money, 34 if tall else 40, TEAL, true, HORIZONTAL_ALIGNMENT_LEFT if tall else HORIZONTAL_ALIGNMENT_RIGHT)
	var close := r(end-269, 39, 269, 110) if tall else r(end-319, 48, 319, 113)
	tab_button("close", close, Loc.t("返回地图", "Back to map"), true, 33)
	h._shop_close_rect = _space * close
	h._shop_item_rects.clear()
	var gap := 14.0 if tall else 24.0
	var span := (end-x+gap) / columns
	for i in rows*columns:
		var box := r(x + (i % columns)*span, y + floori(float(i)/columns)*pitch, span-gap, pitch-gap)
		if i < items.size():
			_shop_card(items[i], box, available, tall)
		else:
			_engineering_note(box)
	var note := Loc.t("同一资源每买一次，下次加收基础价的 25%。", "Each purchase raises that item’s price by 25% of its base price.")
	if h.shop_feedback != "":
		note = h.shop_feedback
	glyph("info" if h.shop_feedback == "" else "check", at(x+31,foot+57),46,TEAL)
	face(note,r(x+77,foot+6,end-x-95,97),29, MUTED if h.shop_feedback == "" else TEAL, false)
	focus_frame()
	finish_region()


func _shop_card(item: Dictionary, box: Rect2, balance: int, tall: bool) -> void:
	var x := box.position.x
	var y := box.position.y
	var w := box.size.x
	var count: int = h.simulation.shop_purchases.get(item.id, 0)
	var price := ShopCatalog.price_for(item.id, count)
	var after := balance-price
	var key := "buy_" + String(item.id)
	var buy := Rect2(x+21, box.end.y-138, w-42, 119)
	# 只有带价格的按钮扣款。阅读说明、比较库存和浏览差额时不会误购。
	h._shop_item_rects.append(_space * buy)
	var over := buy.has_point(mouse) or focus_key == key
	fill(box, WHITE, 20, TEAL if over and after >= 0 else FAINT, 3 if over else 2)
	_item_icon(item.kind, Vector2(x+62,y+65), 1.42)
	face(item.title,Rect2(x+119,y+17,w-146,91),39)
	paragraph(item.desc, Rect2(x+31,y+116,w-60,78),27)
	var held := Loc.t("可用 %d", "Stock %d") % _stock(item.id)
	var left := Loc.t("购后余 %d", "%d left") % after if after >= 0 else Loc.t("还差 %d", "Need %d more") % -after
	var line_y := box.end.y - (209 if tall else 223)
	face(held, Rect2(x+29,line_y,0.43*w-23,65),29,INK,false)
	trailing(left, Rect2(x+0.43*w,line_y,0.57*w-28,65),29,TEAL if after >= 0 else RED,true)
	hits[key] = buy
	fill(buy, (INK if over else TEAL) if after >= 0 else PAPER,16, FAINT if after < 0 else Color.TRANSPARENT)
	var tint := WHITE if after >= 0 else MUTED
	face(Loc.t("购买", "Buy") if after >= 0 else Loc.t("售价", "Price"), buy.grow_individual(-30,0,-buy.size.x*0.54,0),32,tint)
	glyph("coin", Vector2(buy.end.x-buy.size.x*0.42, buy.get_center().y),41,BRIGHT if after >= 0 else MUTED)
	trailing(str(price), buy.grow_individual(-buy.size.x*0.65,0,-27,0),37,tint,true)


func _engineering_note(box: Rect2) -> void:
	var x := box.position.x + 36
	var y := box.position.y
	var w := box.size.x - 72
	fill(box, INK, 21)
	for i in 2:
		var id := "bridge" if i == 0 else "tunnel"
		var title := Loc.t("可用桥梁", "Bridges") if i == 0 else Loc.t("可用隧道", "Tunnels")
		var cy := y + 79 + i*91
		glyph("bridge" if i == 0 else "hill", Vector2(x+27,cy),51,BRIGHT)
		face(title,Rect2(x+77,cy-39,w-172,78),32,WHITE)
		trailing(str(_stock(id)),Rect2(x+w-84,cy-39,84,78),38,WHITE,true)
	rule(x,y+234,x+w,DEEP.lightened(0.20))
	paragraph(Loc.t("过水用桥，穿山用隧道。拆掉对应区间即可回收。", "Use bridges for water and tunnels for hills. Remove a crossing to reuse its kit."), Rect2(x,y+266,w,box.size.y-280),28,LIGHT)


func reward(size: Vector2) -> void:
	begin(size)
	mask_screen()
	var count: int = h.week_cards.size()
	var tall := narrow()
	var across := 1 if tall else maxi(1,count)
	var rows := maxi(1,count) if tall else 1
	var w := 850.0 if tall else 824.0*across+92.0
	var foot := 218.0+rows*564.0
	modal_layout(Vector2(w,foot+130),36 if tall else 94)
	fill(r(0,0,w,foot+130),PAPER,30)
	var title: String = h.reward_title if h.reward_title != "" else Loc.t("第 %d 周  ·  选择升级", "Week %d  ·  Choose an upgrade") % h.week
	glyph("award",at(99,107),82,TEAL)
	face(title,r(187,42,w-239,130),46)
	rule(49,187,w-49)
	h._card_rects.clear()
	for i in count:
		var x := 48.0 if tall else 61.0+i*824
		var y := 218.0 + (i*564 if tall else 0)
		var width := w-96 if tall else 794.0
		var card: Dictionary = h.week_cards[i]
		var rect := r(x,y,width,538)
		var key := "select_%d" % i
		h._card_rects.append(_space * rect)
		var over := rect.has_point(mouse) or focus_key == key
		fill(rect, MINT if over else WHITE, 23, TEAL if over else FAINT)
		_item_icon(card.id,at(x+100,y+107),2.25)
		face(card.title,r(x+201,y+38,width-255,86),43)
		var stock := Loc.t("可用  %d  →  %d", "Stock  %d  →  %d") % [_stock(card.id), _stock(card.id)+1]
		face(stock,r(x+201,y+125,width-252,65),31,TEAL)
		paragraph(card.desc,r(x+49,y+224,width-98,134),32,INK)
		action_button(key,r(x+35,y+384,width-70,120),Loc.t("领取  %d","Choose  %d") % (i+1),false,35)
	mid(Loc.t("选择后继续运营", "Service resumes after your choice"),r(27,foot+3,w-54,92),29,MUTED,false)
	focus_frame()
	finish_region()


func lesson(size: Vector2) -> void:
	begin(size)
	if h.tutorial_complete:
		_graduation()
		return
	if h.week_modal or h.settings_menu:
		return
	var canvas: Transform2D = h.get_viewport().get_canvas_transform()
	var k: float = h.controls.toolbar_space(size).get_scale().x
	var pulse := 1.0 if h.reduce_motion else 0.5 + 0.5 * sin(h.ui_time * 4.3)
	if h.tutorial_step in [2, 3, 9]:
		var item := "carriage" if h.tutorial_step == 3 else "train"
		if h._stock_rects.has(item):
			var rect: Rect2 = h._stock_rects[item]
			fill(rect.grow(-4), Color(TEAL, 0.06), 13*k, Color(TEAL, 0.55+pulse*0.45), 6*k)
			var tip := Vector2(rect.get_center().x, rect.position.y-33*k)
			_pointer(tip, Vector2.DOWN, 20*k, TEAL)
	var radius := maxf(36*k, 24*canvas.get_scale().x)
	var guide := BRIGHT if h.is_night else TEAL
	var points: Array[Vector2] = []
	for world_pos in h.tutorial_highlights:
		var screen_pos: Vector2 = canvas * world_pos
		points.append(screen_pos)
		h.draw_arc(screen_pos, radius+7*pulse*k, 0, TAU, 56, Color(guide,0.47+0.34*pulse),5.5*k,true)
	var editor: LineEditor = h.controls.editor
	if editor == null or editor.is_busy():
		return
	if h.tutorial_step == 0 and points.size() == 2:
		_gesture(points[0], points[1], radius, k)
	elif h.tutorial_step == 8 and points.size() == 2:
		_gesture(points[1], points[0], radius, k)
	elif h.tutorial_step in [1,7] and points.size() == 1 and not h.network.lines.is_empty():
		var line: MetroLine = h.network.lines[0]
		if not line.is_loop and line.stops.size() >= 2:
			var handle := canvas * editor._handle_world_position(line, false)
			h.draw_arc(handle, radius*0.61,0,TAU,40,guide,4*k,true)
			_gesture(handle, points[0], radius, k, true)


func _pointer(tip: Vector2, dir: Vector2, length: float, tint: Color) -> void:
	var back := tip - dir*length
	var side := dir.orthogonal() * length * 0.68
	h.draw_colored_polygon(PackedVector2Array([back+side, tip, back-side]),tint)


func _gesture(a: Vector2, b: Vector2, radius: float, k: float, handle := false) -> void:
	var dir := a.direction_to(b)
	var p := a + dir*(radius*(0.76 if handle else 1.22)+9*k)
	var q := b - dir*(radius*1.24+10*k)
	if (q-p).dot(dir) < 85*k:
		return
	var guide := BRIGHT if h.is_night else TEAL
	h.draw_dashed_line(p, q-dir*16*k, Color(guide,0.93 if h.is_night else 0.79),5.8*k,19*k,true,true)
	_pointer(q, dir, 28*k, guide)
	if not h.reduce_motion:
		var phase := fmod(float(h.ui_time)*0.58,1.0)
		var pos := p.lerp(q-dir*28*k,smoothstep(0.12,0.91,phase))
		h.draw_circle(pos,15*k,WHITE,true,-1,true)
		h.draw_circle(pos,10*k,guide,true,-1,true)
	if h.tutorial_step == 0:
		var size := Vector2(192 if narrow() else 183,73)*k
		for i in 2:
			var label_pos := (a if i == 0 else b)-Vector2(size.x*0.5,radius+size.y+34*k)
			var rect := Rect2(label_pos,size)
			fill(rect,INK if i == 0 else TEAL,16*k,Color(WHITE,0.7) if h.is_night else Color.TRANSPARENT,2.0*k)
			_pointer(rect.get_center()+Vector2(0,size.y/2+13*k),Vector2.DOWN,16*k,INK if i == 0 else TEAL)
			mid(Loc.t("按住","Hold") if i == 0 else Loc.t("松开","Release"),rect.grow(-6*k),roundi(33*k),WHITE)


func _graduation() -> void:
	mask_screen()
	var tall := narrow()
	var w := 896 if tall else 1390
	modal_layout(Vector2(w,1240 if tall else 878),33 if tall else 121)
	fill(r(0,0,w,1240 if tall else 878),PAPER,36)
	var cx := w*0.5
	var y := 151 if tall else 133
	h.draw_line(Vector2(104,y),Vector2(w-104,y),FAINT,7,true)
	for i in 2:
		station_icon(Vector2(104+i*(w-208),y),i,22,TEAL)
	h.draw_circle(Vector2(cx,y),82,INK,true,-1,true)
	glyph("award",Vector2(cx,y),91,BRIGHT)
	mid(Loc.t("第一班车已抵达", "First service complete"),r(49,y+112,w-98,114),57)
	mid(Loc.t("完成全部 %d 步教学", "All %d lessons completed") % h.tutorial_total,r(54,y+235,w-108,73),35,TEAL)
	paragraph(Loc.t("你已经画出环线、接通两岸并完成换乘。接下来，试着在一座不断生长的城市里维持运营。随时可以从大厅重温教程。", "You built a loop and carried a rider across the river with a transfer. Try running a growing city. You can replay the tutorial from the lobby."),
		r(86,y+365,w-172,262 if tall else 161),34,INK)
	tab_button("menu",r(58,1050,w-116,128) if tall else r(84,687,531,120),Loc.t("返回大厅","Lobby"),false,35)
	action_button("start",r(58,892,w-116,128) if tall else r(649,687,654,120),Loc.t("开始经典模式","Start Classic"),false,35)
	focus_frame()
	finish_region()
	h._tutorial_menu_rect = hits.menu
	h._tutorial_start_rect = hits.start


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
