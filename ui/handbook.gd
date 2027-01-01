extends "res://ui/transit_panel.gd"
## 可随时退出的图解。演示只改变这张示意图，不向正在玩的路网写入任何内容。
const Medals := preload("res://sim/milestones.gd")
const NEWS := 5
const LINKS := ["tutorial", "workshop", "puzzles", "campaign", "community", "bulletin"]
var active := false
var page := 0
var alternate := false
var demo_tier := 0
var _preview_start := Vector2.ZERO
var _preview_end := Vector2.ZERO
var _preview_radius := 0.0
var _dragging := false
var _tip := Vector2.ZERO
var notices


func _init(owner) -> void:
	super(owner)
	notices = preload("res://ui/notice_book.gd").new(owner)


func open(index := 0) -> void:
	active = true
	notices.active = false
	_select(index)


func _select(index: int) -> void:
	page = posmod(index, NEWS + 1)
	alternate = false
	demo_tier = 0
	_dragging = false
	_preview_radius = 0
	focus_key = ""
	hits.clear()
	if page == NEWS and Save.get_setting("seen_release", "") != Profile.RELEASE:
		Save.profile.set_setting("seen_release", Profile.RELEASE)
		Save.save_profile()


func input(event: InputEvent) -> String:
	if notices.active:
		notices.input(event)
		return ""
	var action := ""
	if page == 0 and not alternate and _preview_radius > 0:
		if event is InputEventMouseMotion and _dragging:
			_tip = event.position
			return ""
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and event.position.distance_to(_preview_start) < _preview_radius:
				_dragging = true
				_tip = event.position
				return ""
			if not event.pressed and _dragging:
				_dragging = false
				if event.position.distance_to(_preview_end) < _preview_radius:
					alternate = true
					Audio.play("snap")
				return ""
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		action = hit(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE, KEY_F1: action = "back"
			KEY_LEFT: action = "prev"
			KEY_RIGHT: action = "next"
			KEY_SPACE: action = "try"
			KEY_TAB: action = nav_key(event)
			KEY_ENTER, KEY_KP_ENTER: action = focus_key if hits.has(focus_key) else "go"
	match action:
		"back": active = false
		"credits": notices.open()
		"prev": _select(page - 1)
		"next": _select(page + 1)
		"try":
			_dragging = false
			Audio.play("snap")
			if page == NEWS:
				demo_tier = (demo_tier + 1) % 3
				alternate = demo_tier > 0
			else:
				alternate = not alternate
		"go":
			active = false
			if h.mode_menu:
				return LINKS[page]
		_:
			if action.begins_with("tab/"):
				_select(int(action.get_slice("/", 1)))
	return ""


func _tabs() -> Array:
	return [Loc.t("第一条线", "First line"), Loc.t("桥与隧道", "Terrain"), Loc.t("客流调度", "Service"),
		Loc.t("城市战役", "Campaign"), Loc.t("分享作品", "Sharing"), Loc.t("本版更新", "What's new")]


func _lesson() -> Array:
	match page:
		0:
			return [Loc.t("让乘客找到相同形状的车站", "Match riders to stops"),
				Loc.t("拖线发车", "Connect two stops"), Loc.t("按住圆站拖向三角站，再松手。库存有列车时，新线会自动发车。", "Drag from the circle to the triangle, then release. A spare train starts on your new route."),
				Loc.t("看乘客的形状", "Read the symbols"), Loc.t("三角乘客可在任意三角站下车。带蓝点的乘客要到指定站，点一下查看目的地。", "A triangle can get off at any triangle. A blue dot means one specific stop. Tap the rider to inspect it."),
				Loc.t("把新站接进来", "Extend your line"), Loc.t("从线路端点向外拖，或把两站之间的轨道拖到新站。两条线共用车站就能换乘。", "Drag the end of a route to extend it, or pull a segment onto a stop. Share a stop for transfers."),
				Loc.t("拖动圆站连线，或点此演示", "Drag from the circle or tap to try"), Loc.t("已送达 2 人  ·  再试一次", "2 delivered  ·  Try again"), Loc.t("进入操作教程", "Play the tutorial")]
		1:
			return [Loc.t("有限的桥，该留在哪儿？", "Where do you need a bridge?"),
				Loc.t("先看地形", "Check terrain"), Loc.t("跨水用桥，穿山用隧道。斜纹区禁止施工，点一下就能看到原因。", "Water needs bridges. Mountains need tunnels. Tap a striped area to learn why construction is blocked."),
				Loc.t("比较几条路", "Compare paths"), Loc.t("拖线时按 Tab，触屏用第二指点方案卡。缺少工程资源会尝试绕行，走不通时会说明原因。", "Press Tab while dragging, or tap a route card with a second finger. Tracks try a detour when stock runs out."),
				Loc.t("先画蓝图再施工", "Plan before building"), Loc.t("点蓝图或按 P，设置预留桥隧，连续选站。检查整张网的支出，再确认施工。", "Open Plans with P. Reserve bridges and tunnels, select stops in order and check the total before building."),
				Loc.t("把最后一座桥留给别处", "Reserve the last bridge"), Loc.t("绕到河口北边  ·  恢复直达", "Going around  ·  Restore bridge"), Loc.t("去线路工坊练习", "Open Workshop")]
		2:
			return [Loc.t("哪一段还需要加车？", "Which stretch needs a train?"),
				Loc.t("先看候车和去向", "Inspect the queue"), Loc.t("按 H 查看客流，点站展开队列，点乘客看行程。发展模式下可从车站进入调度室。", "Press H for flow. Tap a stop to see its queue, then a rider for their trip. In Development, open Dispatch from the stop."),
				Loc.t("让区间车跑在繁忙路段", "Add a short turn"), Loc.t("按 D 进入调度室。把加开的车安排在客流密集的两站之间，保留一班跑完全线的车。", "Press D. Assign an extra train to just the busy section. Keep a through train for the outer stops."),
				Loc.t("试运营再决定", "Test before applying"), Loc.t("调整发车间隔或潮汐方向，从同一时刻分别试跑两套方案，比较送达、候车和票款。", "Change headways or peak direction. Trial two services from the same moment and compare deliveries, wait and fares."),
				Loc.t("为中间两站加开区间车", "Add a short turn"), Loc.t("保留全程车  ·  撤下区间车", "Through train kept  ·  Undo"), Loc.t("挑战调度解谜", "Try a puzzle")]
		3:
			return [Loc.t("一张路网，三个年代", "One network, three eras"),
				Loc.t("让新城区接上老城", "Connect every district"), Loc.t("每一期都要让有车的线路双向连通全部车站，同时达到本期送达和地标到访目标。点顶部任务查看进度。", "Each era needs two-way service, deliveries and arrivals at its landmark. Tap the objective for progress."),
				Loc.t("预留应急资金", "Keep a reserve"), Loc.t("遇到临时封站、限速或桥梁检修，可以花 10 枚金币缩短影响时间，也可以保留现金、临时改线。", "For closures, restrictions or bridge repairs, spend 10 coins to shorten disruption or keep the cash and reroute."),
				Loc.t("武汉的第二条过江路", "Wuhan's ferry"), Loc.t("武汉只有一座桥可用。接入 2 和 5 号站间的汉江轮渡，把桥留给长江。失败后可以重试已保存的年代。", "Use the Han ferry between stops 2 and 5. Save Wuhan’s only bridge for the Yangtze. Retry from an era checkpoint."),
				Loc.t("看看下一期的新站", "Reveal the next era"), Loc.t("新站已接入  ·  回看上期", "Connected  ·  Previous era"), Loc.t("选择战役城市", "Choose a campaign")]
		4:
			return [Loc.t("把你的难题交给朋友", "Challenge a friend"),
				Loc.t("线路工坊负责创作", "Build in Workshop"), Loc.t("从首页进入线路工坊，选好地形，布置站点，设置库存、时限和目标，再亲自完成挑战。", "Choose terrain and place stops in Workshop. Set stock, the goal and a time limit. Beat your own puzzle first."),
				Loc.t("创意工坊负责分享", "Share in Community"), Loc.t("通关后选择分享。系统从开局复跑你的建设过程，核对成绩后生成分享码。朋友预览后可将作品存入本机。", "Share after winning. The game replays your actions and checks your result. Preview the code before saving a local copy."),
				Loc.t("也可以只分享建设过程", "Share a build replay"), Loc.t("局内点线路图或按 G，把回放存入创意工坊，再复制分享码。回放可拖动时间轴，不会改动存档。", "Open Map with G and save a replay to Community. Copy its code there. Scrubbing the replay leaves your game untouched."),
				Loc.t("查看路网建设的下一步", "Next construction step"), Loc.t("多了一条换乘线  ·  倒回", "Transfer added  ·  Rewind"), Loc.t("打开创意工坊", "Open Community")]
	return [Loc.t("织轨  ·  版本 ", "Railweft  ·  Version ") + Profile.RELEASE,
		Loc.t("24 项成就，72 颗星", "24 goals, 72 stars"), Loc.t("在大厅点成就手册或按 A。每项有三个目标，例如百人同行要在一局中送达 100、500 和 1000 人。", "Press A on the home screen. Each goal has three tiers. For Full house, deliver 100, 500 and 1,000 riders in one run."),
		Loc.t("绑定邮箱，带走纪录", "Keep your records"), Loc.t("在大厅绑定邮箱，点合并进度。换设备登录后再合并一次，保留高分和更快的解谜用时。对局与作品留在本机。", "Link an email in the lobby and merge records. Sign in on your next device and merge again. Keep higher scores and faster times. Runs and creations stay local."),
		Loc.t("调度公告和限时挑战", "News and city challenges"), Loc.t("点大厅的调度公告或按 B 联网查看。有活动时，在指定城市内限时送达乘客。成绩只保存在本机。", "Open Dispatch in the lobby or press B to check for news. When a challenge is live, meet the city’s target before time runs out. Scores stay local."),
		Loc.t("再送达 400 人", "Deliver 400 more"), Loc.t("再送达 500 人", "Deliver 500 more"), Loc.t("查看调度公告", "Open Dispatch")]


func draw(size: Vector2) -> void:
	if notices.active:
		notices.draw(size)
		return
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	var tall := narrow()
	var tabs := _tabs()
	var content := _lesson()
	rail_layout(Vector2(2400,1320),Vector2(1160,2280))
	var end := 1114 if tall else 2320
	var left := 46 if tall else 80
	nav_back(Loc.t("乘车指南","Player guide"), end+left, "back",Loc.t("返回","Back"))
	tool_button("credits",r(end-275,8,275,94) if tall else r(end-285,12,285,108),"book",Loc.t("许可","Licenses"),false,32)
	var step := 360.0 if tall else 375.0
	for i in tabs.size():
		var col := i % 3 if tall else i
		var row := floori(i / 3.0) if tall else 0
		var tab := r(left + col*step, (141 if tall else 176) + row*119, step-13, 107 if tall else 99)
		tab_button("tab/%d" % i, tab,tabs[i], page == i, 33)
		if i == NEWS and Save.get_setting("seen_release", "") != Profile.RELEASE:
			h.draw_circle(tab.position+Vector2(tab.size.x-23,20),8,RED,true,-1,true)
	var y := 407 if tall else 332
	fill(r(left, y, 1068, 705 if tall else 744), WHITE, 27, FAINT)
	face(content[0], r(left+51, y+22, 959, 110),41)
	_diagram(at(left+51, y+155))
	var demo_label: String = content[8 if alternate else 7]
	if page == NEWS and demo_tier == 2:
		demo_label = Loc.t("三星达成  ·  重新演示", "All stars  ·  Replay demo")
	tab_button("try",r(left+46,y+(555 if tall else 583),976,119),demo_label,true,34,TEAL if not alternate else INK)
	var x := 48 if tall else 1255
	var top := 1165 if tall else 335
	var gap := 301 if tall else 257
	for i in 3:
		var start := top + i*gap
		var point := at(x+39,start+40)
		if i < 2:
			h.draw_line(point,point+Vector2(0,gap),FAINT,5,true)
		h.draw_circle(point,33,INK,true,-1,true)
		mid(str(i+1),r(x,start,78,80),33,WHITE)
		face(content[1+i*2],r(x+104,start-4,948,87),38,TEAL)
		paragraph(content[2+i*2],r(x+104,start+93,945,gap-115),33 if tall else 30,INK)
	var foot := 2097 if tall else 1151
	rule(left,foot-31,end)
	tool_button("prev",r(left,foot,230,122),"prev",Loc.t("上一页","Previous"),false,30)
	tool_button("next",r(left+258,foot,230,122),"next",Loc.t("下一页","Next"),false,30)
	var caption: String = content[9] if h.mode_menu else Loc.t("返回设置","Back to settings") if h.settings_menu else Loc.t("回到地图","Back to map")
	action_button("go",r(end-543,foot,543,123),caption,false,35)
	if not tall:
		mid(Loc.t("左右键翻页     空格试一试     Esc 返回", "Arrows to browse     Space to try     Esc to return"),r(644,foot,1046,121),27,MUTED,false)
	focus_frame()
	finish_region()


func _star_demo(base: Vector2) -> void:
	var targets := Medals.targets("hundred")
	var title := Loc.t("演示  ·  百人同行", "Demo  ·  Full house")
	var mark := Loc.t("已送达 %d 人", "%d riders delivered") % targets[demo_tier]
	label(title, Rect2(base, Vector2(490, 74)), 33)
	right(mark, Rect2(base + Vector2(490, 0), Vector2(458, 74)), 31, TEAL)
	var start := base + Vector2(49, 244)
	var reached := start + Vector2(208 + demo_tier * 302, 0)
	h.draw_line(start, start + Vector2(812, 0), FAINT, 17, true)
	h.draw_line(start, reached, TEAL, 17, true)
	_train(reached - Vector2(99, 0), TEAL)
	for i in 3:
		var pos := start + Vector2(208 + 302 * i, 0)
		var done := i <= demo_tier
		star(pos - Vector2(0, 98), 49, GOLD if done else FAINT)
		station_icon(pos, Shape.Kind.CIRCLE, 30, TEAL if done else FAINT, WHITE)
		center(str(targets[i]), Rect2(pos + Vector2(-78, 53), Vector2(156, 77)), 35, TEAL if done else MUTED)


func _diagram(base: Vector2) -> void:
	if page == NEWS:
		_star_demo(base)
		return
	var stops := [Vector2(88, 245), Vector2(347, 245), Vector2(493, 99), Vector2(856, 99)]
	var kinds := [Shape.Kind.CIRCLE, Shape.Kind.SQUARE, Shape.Kind.TRIANGLE, Shape.Kind.STAR]
	var path := PackedVector2Array()
	if page == 0:
		stops = [Vector2(169, 196), Vector2(773, 196)]
		kinds = [Shape.Kind.CIRCLE, Shape.Kind.TRIANGLE]
		var first: Vector2 = base + stops[0]
		var last: Vector2 = base + stops[1]
		_preview_start = _space * first
		_preview_end = _space * last
		_preview_radius = 88.0 * _space.get_scale().x
		if not alternate:
			h.draw_dashed_line(first,last,FAINT,11,23,true,true)
			if _dragging:
				var cursor := (_space.affine_inverse() * _tip).clamp(base+Vector2(5,5), base+Vector2(950,368))
				h.draw_line(first,last if _tip.distance_to(_preview_end) < _preview_radius else cursor,TEAL,19,true)
			else:
				glyph("go",first.lerp(last,0.5),86,TEAL)
		for i in 2:
			var person: Vector2 = base + stops[int(alternate)] + Vector2(63 + 42*i, -51)
			station_icon(person, Shape.Kind.TRIANGLE, 15, TEAL, TEAL)

	if page == 1:
		stops = [Vector2(93, 244), Vector2(843, 244)]
		h.draw_polyline(PackedVector2Array([base+Vector2(553,364),base+Vector2(460,271),base+Vector2(460,141)]), SKY, 116, true)
		h.draw_circle(base+Vector2(460,141),58,SKY,true,-1,true)
		if alternate:
			path = PackedVector2Array([base+stops[0], base+Vector2(215,244), base+Vector2(408,51),
				base+Vector2(525,51), base+Vector2(718,244), base+stops[1]])
		else:
			for pos in [382, 546]:
				h.draw_line(base + Vector2(pos,209), base + Vector2(pos,279), INK, 13, true)
	if page >= 3:
		if page != 4:
			var river := PackedVector2Array([base+Vector2(270,368),base+Vector2(270,285),base+Vector2(514,41),base+Vector2(514,9)])
			h.draw_polyline(river, SKY, 82, true)
		if alternate:
			for i in 2:
				var hub: Vector2 = base + stops[1+i]
				var end := hub + Vector2(222 if i == 0 else -222,0)
				h.draw_line(hub,end,RED,21,true)
				station_icon(end, Shape.Kind.RING if i == 0 else Shape.Kind.DIAMOND, 33)
	if path.is_empty():
		for stop in stops:
			path.append(base + stop)
	if page != 0 or alternate:
		h.draw_polyline(path, TEAL, 21, true)
	if page == 0 and alternate:
		_train(base+Vector2(519,196), TEAL)
	if page == 2:
		_train(base+Vector2(189,245), TEAL)
		for i in (2 if alternate else 6):
			station_icon(base+Vector2(330 + 35*(i % 3),303 + 35*(i / 3)), Shape.Kind.CIRCLE, 11, RED, RED)
		if alternate:
			h.draw_line(path[1]+Vector2(0,33), path[2]+Vector2(33,0), RED, 17, true)
			_train(base + Vector2(438,189), RED, -PI / 4)
	for i in stops.size():
		station_icon(base + stops[i], kinds[i], 38)


func _train(pos: Vector2, color: Color, angle := 0.0) -> void:
	var pts := DrawUtil.rounded_rect(Rect2(-51, -26, 102, 52), 13, 5)
	for i in pts.size():
		pts[i] = pos + pts[i].rotated(angle)
	h.draw_colored_polygon(pts, color)
	for i in 3:
		var p := pos + Vector2(27 * (i-1), 0).rotated(angle)
		h.draw_circle(p, 7, WHITE, true, -1, true)
