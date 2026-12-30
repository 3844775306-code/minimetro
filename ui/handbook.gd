extends "res://ui/transit_panel.gd"
## 可随时退出的图解。演示只改变这张示意图，不向正在玩的路网写入任何内容。
const Medals := preload("res://sim/milestones.gd")
const NEWS := 5
const LINKS := ["tutorial", "workshop", "puzzles", "campaign", "community", "campaign"]
var active := false
var page := 0
var alternate := false
var demo_tier := 0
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
	hits.clear()
	if page == NEWS and Save.get_setting("seen_release", "") != Profile.RELEASE:
		Save.profile.set_setting("seen_release", Profile.RELEASE)
		Save.save_profile()


func input(event: InputEvent) -> String:
	if notices.active:
		notices.input(event)
		return ""
	var action := ""
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		action = hit(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE, KEY_F1: action = "back"
			KEY_LEFT: action = "prev"
			KEY_RIGHT: action = "next"
			KEY_SPACE: action = "try"
			KEY_ENTER, KEY_KP_ENTER: action = "go"
	match action:
		"back": active = false
		"credits": notices.open()
		"prev": _select(page - 1)
		"next": _select(page + 1)
		"try":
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
				Loc.t("试着接通两站", "Try connecting the stops"), Loc.t("已送达 2 人  ·  再试一次", "2 delivered  ·  Try again"), Loc.t("进入操作教程", "Play the tutorial")]
		1:
			return [Loc.t("有限的桥，该留在哪儿？", "Where do you need a bridge?"),
				Loc.t("先看地形", "Check terrain"), Loc.t("跨水用桥，穿山用隧道。斜纹区禁止施工，点一下就能看到原因。", "Water needs bridges. Mountains need tunnels. Tap a striped area to learn why construction is blocked."),
				Loc.t("比较几条路", "Compare paths"), Loc.t("拖线时按 Tab，触屏用第二指点方案卡。缺少工程资源会尝试绕行，走不通时会说明原因。", "Press Tab while dragging, or tap a route card with a second finger. Tracks try a detour when stock runs out."),
				Loc.t("先画蓝图再施工", "Plan before building"), Loc.t("点蓝图或按 P，设置预留桥隧，连续选站。检查整张网的支出，再确认施工。", "Open Plans with P. Reserve bridges and tunnels, select stops in order and check the total before building."),
				Loc.t("把最后一座桥留给别处", "Reserve the last bridge"), Loc.t("绕到河口北边  ·  恢复直达", "Going around  ·  Restore bridge"), Loc.t("去线路工坊练习", "Open Workshop")]
		2:
			return [Loc.t("哪一段还需要加车？", "Which stretch needs a train?"),
				Loc.t("先看候车和去向", "Inspect the queue"), Loc.t("按 H 查看客流，点乘客看换乘行程。发展模式下从运营进入调度室，查看最忙的出行方向。", "Use H for flow. Tap a rider for transfers. In Development, open Dispatch from Reports to see busy journeys."),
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
				Loc.t("创意工坊负责分享", "Share in Community"), Loc.t("通关后选择分享。系统从开局复跑你的建设过程，核对成绩后生成分享码。朋友可以直接导入地图和关卡。", "Share after winning. The game replays your actions and checks your result. A friend can import the code, terrain included."),
				Loc.t("也可以只分享建设过程", "Share a build replay"), Loc.t("局内点线路图或按 G，把回放存入创意工坊，再复制分享码。回放可拖动时间轴，不会改动存档。", "Open Map with G and save a replay to Community. Copy its code there. Scrubbing the replay leaves your game untouched."),
				Loc.t("查看路网建设的下一步", "Next construction step"), Loc.t("多了一条换乘线  ·  倒回", "Transfer added  ·  Rewind"), Loc.t("打开创意工坊", "Open Community")]
	return [Loc.t("织轨  ·  正式版 ", "Railweft  ·  Release ") + Profile.RELEASE,
		Loc.t("24 项成就，72 颗星", "24 goals, 72 stars"), Loc.t("首页点成就或按 A。每项有三个目标，例如百人同行要在一局中送达 100、500 和 1000 人。", "Press A on the home screen. Each goal has three tiers. For Full house, deliver 100, 500 and 1,000 riders in one run."),
		Loc.t("解谜有了时刻表", "New puzzle timetables"), Loc.t("按 P 选关。第 5 关起需接送定向客，局内点任务或按 Q 查看上下车站。旧纪录单独保留。", "Press P for puzzles. From puzzle 5, take every group to its stop. Tap Objectives or press Q to see the stops. Old records are kept separately."),
		Loc.t("从首页进入城市战役", "Campaigns on the home screen"), Loc.t("选好城市，点常规发车旁的紫色城市战役，或按 C。每座城市有三个年代，下一期会继承线路和列车。", "Choose a city and use the purple City campaign button beside Depart, or press C. Carry your routes and trains through three eras."),
		Loc.t("再送达 400 人", "Deliver 400 more"), Loc.t("再送达 500 人", "Deliver 500 more"), Loc.t("体验城市战役", "Try a campaign")]


func draw(size: Vector2) -> void:
	if notices.active:
		notices.draw(size)
		return
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	var tall := narrow()
	var tabs := _tabs()
	var content := _lesson()
	if tall:
		fit_region(Vector2(1260, 2150))
	label(Loc.t("乘车指南", "Player guide"), r(95, 35, 563, 107), 52)
	var end := 1165 if tall else 2305
	button("credits", r(end - 481, 44, 231, 88), Loc.t("许可", "Licenses"))
	button("back", r(end - 231, 44, 231, 88), Loc.t("返回", "Back"))
	for i in tabs.size():
		var col := i % 3 if tall else i
		var row := i / 3 if tall else 0
		button("tab/%d" % i, r(95 + col*(363 if tall else 371), 169 + row*102, 347 if tall else 355, 88),
			tabs[i], page == i, 28, TEAL)
		if i == NEWS and Save.get_setting("seen_release", "") != Profile.RELEASE:
			h.draw_circle(hits["tab/5"].position + Vector2(325, 15), 8.0, RED, true, -1, true)
	var y := 396 if tall else 312
	fill(r(95, y, 1070, 672), WHITE, 31, FAINT)
	label(content[0], r(153, y + 29, 952, 90), 41)
	_diagram(at(150, y + 129))
	var demo_label: String = content[8 if alternate else 7]
	if page == NEWS and demo_tier == 2:
		demo_label = Loc.t("三星达成  ·  重新演示", "All stars  ·  Replay demo")
	button("try", r(157, y + 530, 944, 95), demo_label, true, 30, TEAL if alternate else INK)
	var x := 101 if tall else 1253
	var top := 1110 if tall else 303
	var gap := 264 if tall else 234
	for i in 3:
		var start := top + i * gap
		var accent: Color = [TEAL, RED, INK][i]
		h.draw_circle(at(x + 39, start + 41), 32.0, accent, true, -1, true)
		center(str(i+1), r(x, start + 5, 78, 70), 30, WHITE)
		label(content[1+i*2], r(x+95, start, 918, 78), 34, accent)
		body(content[2+i*2], r(x+95, start+82, 943, gap-92), 27)
	var foot := 1927 if tall else 1040
	button("prev", r(95, foot, 249, 98), Loc.t("上一页", "Previous"))
	button("next", r(365, foot, 249, 98), Loc.t("下一页", "Next"))
	button("go", r(end - 513, foot, 513, 98), content[9] if h.mode_menu else Loc.t("返回设置", "Back to Settings"), true, 30)
	if tall:
		finish_region()
	else:
		center(Loc.t("左右键翻页     空格试一试     Esc 返回", "Arrows to browse     Space to try     Esc to return"), r(669, foot, 1057, 98), 24, MUTED)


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
