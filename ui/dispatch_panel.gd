extends "res://ui/account_view.gd"
## 复用票面的排版、键盘返回和触摸转发。公告不需要登录，也不读取玩家身份。
signal join_requested(item: Dictionary)
const Dispatch := preload("res://data/live_dispatch.gd")
var feed := preload("res://cloud/dispatch_feed.gd").new()
var tab := "notice"
var _entering := ""
var _page := 0
var _per_page := 1
var _pages := 1
var _message := ""
var _pulse := 0.0


func _ready() -> void:
	super()
	board.name = "DispatchTicket"
	add_child(feed)
	feed.changed.connect(_received)


func open() -> void:
	if visible:
		return
	visible = true
	set_process(true)
	_font_scale = float(Profile.FONT_SCALES[Save.get_setting("font_step",0)])
	_layout()
	_load()


func close() -> void:
	visible = false
	set_process(false)
	_finger = -1
	_entering = ""
	feed.cancel()
	_wipe()


func _load(id := "") -> void:
	_entering = id
	_message = ""
	_page = 0
	feed.refresh()
	if feed.request != null:
		_show()


func _received() -> void:
	if not visible:
		return
	if not _entering.is_empty():
		var item: Dictionary = feed.data.get("event",{})
		if item.get("id","") == _entering:
			var snapshot := item.duplicate(true)
			close()
			join_requested.emit(snapshot)
			return
		_entering = ""
		_message = Loc.t("活动已更改或结束，请查看最新安排。","The challenge changed or ended. Check the new schedule.")
	if not feed.data.has(tab):
		tab = "notice" if feed.data.has("notice") else "event"
	_show()


func _process(delta: float) -> void:
	_pulse += delta
	if _pulse >= 0.5:
		_pulse = 0
		if feed.expire():
			_message = Loc.t("当前时段已结束。","This time slot has ended.")
			_received()


func _reflow() -> void:
	_page = 0
	_show()


func _choose(id: String) -> void:
	if not visible:
		return
	Audio.play("click")
	match id:
		"close": close()
		"refresh": _load()
		"notice","event":
			tab = id
			_page = 0
			_message = ""
			_show()
		"prev","next":
			_page = clampi(_page + (1 if id == "next" else -1),0,_pages-1)
			_paginate()
		"start":
			if feed.data.has("event"):
				_load(feed.data.event.id)


func _draw_board() -> void:
	var shape := Rect2(Vector2.ZERO,board.size)
	board.draw_style_box(_box(Color("#00162046"),23),Rect2(Vector2(0,10),board.size))
	board.draw_style_box(_box(PAPER,23),shape)
	var cap := _box(INK,23)
	cap.corner_radius_bottom_right = 0
	var city_id: String = feed.data.get("event",{}).get("city","chongqing")
	if _phone:
		cap.corner_radius_bottom_left = 0
		board.draw_style_box(cap,Rect2(0,0,board.size.x,85))
		Palette.glyph(board,"flag",Vector2(47,42),37,BRIGHT)
		_art_text(Loc.t("调度公告","Dispatch board"),Vector2(83,52),27,WHITE)
	else:
		cap.corner_radius_top_right = 0
		board.draw_style_box(cap,Rect2(0,0,342,BOARD.y))
		Palette.glyph(board,"flag",Vector2(55,62),38,BRIGHT)
		_art_text("R A I L W E F T",Vector2(94,69),18,BRIGHT)
		_art_text(Loc.t("调度公告","Dispatch board"),Vector2(33,155),36,WHITE)
		_art_text(Loc.t("城市资讯与限时挑战","News and city challenges"),Vector2(35,208),20,LIGHT,UiFonts.MEDIUM)
		var stops := PackedVector2Array([Vector2(0,347),Vector2(76,347),Vector2(162,261),Vector2(249,261),Vector2(342,354)])
		board.draw_polyline(stops,BRIGHT,8,true)
		for i in [1,2,3]:
			board.draw_circle(stops[i],12,BRIGHT,true,-1,true)
			board.draw_circle(stops[i],6,INK,true,-1,true)
		board.draw_circle(stops[2],15,WHITE,true,-1,true)
		board.draw_circle(stops[2],9,Color("#FF6032"),true,-1,true)
		Palette.city_art(board,city_id,Rect2(0,400,342,114))
		board.draw_dashed_line(Vector2(20,537),Vector2(322,537),Color(LIGHT,0.6),1.5,8)
		_art_text(Loc.t("无需登录    /    北京时间","No sign-in    /    UTC+8"),Vector2(34,576),18,LIGHT,UiFonts.MEDIUM)
	if not feed.data.has(tab):
		if _phone:
			Palette.city_art(board,city_id,Rect2(_body+Vector2(39,86),Vector2(354,118)))
		else:
			Palette.glyph(board,"offline" if not feed.error.is_empty() else "clock" if feed.request != null else "flag",_body+Vector2(_width*0.5,164),76,TEAL)
	elif tab == "event":
		board.draw_style_box(_box(MINT,15),Rect2(_body+Vector2(0,178),Vector2(_width,111)))
		board.draw_line(_body+Vector2(_width*0.5,192),_body+Vector2(_width*0.5,275),LINE,2)


## 静态短句先保留用户字号。仅当换行溢出时逐像素收紧。
func _fit(note: Label) -> void:
	var px := note.get_theme_font_size("font_size")
	var font := note.get_theme_font("font")
	while px > 15:
		var overflow := note.get_line_count() > note.get_visible_line_count()
		if note.autowrap_mode == TextServer.AUTOWRAP_OFF:
			overflow = overflow or font.get_string_size(note.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > note.size.x
		if not overflow:
			break
		px -= 1
		note.add_theme_font_size_override("font_size",px)


func _show() -> void:
	_content()
	for key in notes:
		if key != "body":
			_fit(notes[key])


func _content() -> void:
	_wipe()
	board.queue_redraw()
	var dismiss := Rect2(_width-55,-89,55,55) if _phone else Rect2(_width-55,0,55,55)
	_button("close","×",dismiss,"exit",32).tooltip_text = Loc.t("关闭","Close")
	var half := (_width - (10 if _phone else 78)) * 0.5
	for key in ["notice","event"]:
		var label := Loc.t("公告","News") if key == "notice" else Loc.t("限时挑战","Challenges")
		var button := _button(key,label,Rect2(0 if key == "notice" else half+10,0,half,55),"selected" if key == tab and feed.data.has(key) else "tab",19)
		button.disabled = not feed.data.has(key)
	if not feed.data.has(tab):
		_empty()
		return
	var item: Dictionary = feed.data[tab]
	var expiry := Time.get_datetime_string_from_unix_time(item.ends + 28800,true).substr(5,11)
	_note("until",Loc.t("结束于 %s  北京时间","Ends %s  UTC+8") % expiry,Rect2(0,64,_width,35),17,TEAL,true)
	_note("title",Dispatch.text(item,"title"),Rect2(0,100,_width,76),23,INK,true,true)
	if tab == "event":
		_event(item)
	else:
		_notice(item)
	_button("refresh",Loc.t("刷新","Refresh"),Rect2(0,486,133,59),"soft",19)
	if _message != "":
		_note("message",_message,Rect2(0,432,_width,49),16,RED,false,true)


func _empty() -> void:
	var title := Loc.t("暂无公告或挑战","No news or challenges")
	var subtitle := Loc.t("有新安排时，来这里查看。","New challenges and news will appear here.")
	if feed.request != null:
		title = Loc.t("正在更新时刻表…","Checking the schedule…") if _entering.is_empty() else Loc.t("正在确认活动…","Checking the challenge…")
		subtitle = Loc.t("可随时关闭并继续离线游玩。","Close at any time to keep playing offline.")
	elif not feed.error.is_empty():
		title = Loc.t("暂时无法获取公告","Dispatch unavailable")
		subtitle = Loc.t("请检查网络后重试，离线游玩不受影响。","Check your connection and retry. Offline play is still available.")
		match feed.error:
			"slow": subtitle = Loc.t("刷新较频繁，请稍后再试。","Please wait a moment before refreshing.")
			"storage": subtitle = Loc.t("无法保存本机分组，请检查存储空间。","Could not save the local group. Check storage.")
			"format": subtitle = Loc.t("公告格式不兼容，请稍后再试。","This schedule is not supported. Try later.")
	elif _message != "":
		subtitle = _message
	_note("headline",title,Rect2(0,219,_width,79),25,INK,true,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note("hint",subtitle,Rect2(12,303,_width-24,93),19,MUTED,false,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if feed.request == null:
		_button("refresh",Loc.t("重新获取","Refresh"),Rect2(_width*0.5-136,409,272,62),"key")
	_note("local",Loc.t("无需登录，挑战成绩仅保存在本机","No sign-in. Challenge scores stay local."),Rect2(0,485,_width,65),16,TEAL,false,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _notice(item: Dictionary) -> void:
	var kind: String = {"news":Loc.t("调度通知","News"),"service":Loc.t("服务通知","Service"),"update":Loc.t("版本更新","Update")}[item.tone]
	_note("category",kind,Rect2(0,176,_width,30),17,TEAL,true)
	var text := _note("body",Dispatch.text(item,"body"),Rect2(0,211,_width,214 if _message != "" else 254),20,INK,false,true)
	text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	# 混排时实际行高由回退字库和上下留白共同决定。
	_per_page = maxi(1,text.get_visible_line_count())
	_pages = maxi(1,ceili(float(text.get_line_count())/_per_page))
	if _pages > 1:
		_button("prev","‹",Rect2(_width-248,486,65,59),"tab",28)
		_note("count","",Rect2(_width-182,486,116,59),17,INK).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_button("next","›",Rect2(_width-65,486,65,59),"tab",28)
	_paginate()


func _paginate() -> void:
	if not notes.has("body"):
		return
	var body: Label = notes.body
	body.lines_skipped = _page * _per_page
	body.max_lines_visible = _per_page
	if buttons.has("prev"):
		notes.count.text = "%d / %d" % [_page+1,_pages]
		buttons.prev.disabled = _page <= 0
		buttons.next.disabled = _page >= _pages-1


func _event(item: Dictionary) -> void:
	var half := _width * 0.5
	var destination := CityMaps.get_city(item.city).display_name()
	var goal := Loc.t("送达 %d 人","%d riders") % item.target
	for i in 2:
		var caption: String = destination if i == 0 else Loc.t("目标","Target")
		var metric: String = Loc.t("%d 分钟","%d min") % (item.seconds/60) if i == 0 else goal
		_note("key"+str(i),caption,Rect2(i*half,188,half,34),18,TEAL,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_note("n"+str(i),metric,Rect2(i*half,222,half,52),25,INK,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note("bonus",Dispatch.bonus_name(item.bonus),Rect2(0,298,_width,57),18,INK,true,true)
	_note("detail",Loc.t("种子 %d    /    本机最佳 %d 人","Seed %d    /    Local best %d") % [item.seed,Dispatch.best(item.id)],Rect2(0,355,_width,38),17,MUTED)
	_note("rules",Loc.t("到时或过载结算，独立计分。","Timed run. Overload ends it early."),Rect2(0,393,_width,70 if _message == "" else 36),17,MUTED,false,true)
	_button("start",Loc.t("开始挑战","Start challenge"),Rect2(150,486,_width-150,59),"key")
