extends "res://ui/transit_panel.gd"
## 设计器和试玩共享同一张地形与同一套选址规则。
const Workshop := preload("res://data/workshop.gd")
const ITEMS := [
	["lines", "线路", "Lines"], ["trains", "列车", "Trains"], ["express", "快车", "Express"],
	["carriages", "车厢", "Carriages"], ["hubs", "换乘中心", "Interchanges"],
	["bridges", "桥梁", "Bridges"], ["tunnels", "隧道", "Tunnels"],
]
var draft: Dictionary
var shape := 0
var tab := 0
var amount := 8
var dragging := -1
var start := Vector2.ZERO
var paper := Rect2()
var net: MetroNetwork
var _land := preload("res://view/terrain_ink.gd").new()
var _view := Rect2()
var _pick_radius := 25.0
var _undo := []
var _redo := []
var _salt := 710
var _confirm := ""
var _saved := {}
var _resume := false
var _coverage_key := []
var _coverage := {}
var _site := Vector2.ZERO
var _reason := ""
var _site_until := 0.0


func open(city_id: String, for_puzzle := false) -> void:
	if Game.design.is_empty() or Workshop.validated(Game.design).is_empty():
		Game.design = Workshop.create(city_id, for_puzzle)
	draft = Game.design
	if for_puzzle and not draft.puzzle:
		_keep()
		draft.puzzle = true
		draft.unlimited = false
	_confirm = ""
	dragging = -1
	_saved = Workshop.load_design(Game.design_slot)
	_resume = not NetworkCheckpoint.load_slot("sandbox").is_empty()
	_refresh()


## 从作品库打开副本也属于一次编辑，撤销可还原未保存的设计和地形。
func edit_copy(design: Dictionary) -> bool:
	var next := Workshop.validated(design)
	if next.is_empty() or not next.puzzle:
		return false
	_keep()
	draft = next.duplicate(true)
	tab = 0
	_refresh()
	return true


func _refresh() -> void:
	_site_until = 0
	net = MetroNetwork.new(Workshop.terrain(draft.city, draft.get("terrain", {})))
	_view = Rect2()
	_coverage_key.clear()
	Game.design = draft


func _keep() -> void:
	_undo.append(draft.duplicate(true))
	if _undo.size() > 80:
		_undo.pop_front()
	_redo.clear()


func _swap(source: Array, target: Array) -> void:
	if source.is_empty():
		return
	target.append(draft.duplicate(true))
	draft = source.pop_back()
	_refresh()


func rename(value: String) -> void:
	_keep()
	draft.name = value.left(16)


func _point(pos: Vector2) -> Vector2:
	return ((pos - paper.position) / paper.size * net.level.world_size).round()


func _pos(stop: Array) -> Vector2:
	return paper.position + Vector2(stop[0], stop[1]) * paper.size / net.level.world_size


func _nearest(pos: Vector2) -> int:
	var best := _pick_radius
	var selected := -1
	for i in draft.stops.size():
		var distance := _pos(draft.stops[i]).distance_to(pos)
		if distance < best:
			best = distance
			selected = i
	return selected


func _place(pos: Vector2, index := -1) -> void:
	var pt := _point(pos)
	var reason := Workshop.site_error(net, draft.stops, pt, index)
	if reason != "":
		_reason = reason
		_site = pt
		_site_until = h.ui_time + 2.1
		return
	_site_until = 0
	_keep()
	if index >= 0:
		draft.stops[index] = [int(pt.x), int(pt.y), draft.stops[index][2]]
	else:
		draft.stops.append([int(pt.x), int(pt.y), shape])


func input(event: InputEvent) -> String:
	var action := ""
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: action = "back"
			KEY_ENTER, KEY_KP_ENTER: action = "play"
			KEY_Z: action = "redo" if event.shift_pressed else "undo"
			KEY_Y: action = "redo"
			KEY_S: action = "save" if event.ctrl_pressed else ""
	elif event is InputEventMouseButton:
		if not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and dragging >= 0:
			if paper.has_point(event.position) and start.distance_to(event.position) > 8:
				_place(event.position, dragging)
			elif start.distance_to(event.position) <= 8:
				shape = draft.stops[dragging][2]
			dragging = -1
			return ""
		if not event.pressed or dragging >= 0:
			return ""
		if paper.has_point(event.position) and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			_confirm = ""
			var i: int = _nearest(event.position)
			if shape < 0 or event.button_index == MOUSE_BUTTON_RIGHT:
				if i >= 0:
					_keep()
					draft.stops.remove_at(i)
			elif i < 0:
				_place(event.position)
			else:
				dragging = i
				start = event.position
			return ""
		if event.button_index == MOUSE_BUTTON_LEFT:
			action = hit(event.position)
	if action == "":
		return ""
	if dragging >= 0:
		dragging = -1
		return ""
	if action == "back" and _confirm != "":
		_confirm = ""
		return ""
	if _confirm != action:
		_confirm = ""
	if (action == "save" and not _saved.is_empty() and _saved.design != draft) \
			or (action == "load" and not _saved.is_empty() and _saved.design != draft) \
			or (action == "play" and not draft.puzzle and _resume):
		if _confirm == "":
			_confirm = action
			return ""
	_confirm = ""
	match action:
		"back": return "back"
		"share_puzzle": return "share_puzzle" if _locate() else ""
		"resume": return "load_sandbox"
		"play":
			if not _locate():
				return ""
			return "puzzle_workshop" if draft.puzzle else "sandbox"
		"name": h.show_name_editor(draft.name)
		"save":
			if Workshop.save_design(Game.design_slot, draft):
				_saved = Workshop.load_design(Game.design_slot)
				h.show_toast(Loc.t("已保存到本机的设计槽 %d", "Saved to local design %d") % Game.design_slot)
			else:
				h.show_toast(Loc.t("未能保存设计", "Design could not be saved"))
		"load":
			if not _saved.is_empty():
				_keep()
				draft = _saved.design.duplicate(true)
				_refresh()
		"slot_prev", "slot_next":
			Game.design_slot = 1 + posmod(Game.design_slot - 1 + (-1 if action == "slot_prev" else 1), Workshop.SLOTS)
			_saved = Workshop.load_design(Game.design_slot)
		"undo": _swap(_undo, _redo)
		"redo": _swap(_redo, _undo)
		"clear":
			if draft.stops.is_empty():
				return ""
			_keep()
			draft.stops.clear()
		"less": amount = maxi(3, amount - 1)
		"more": amount = mini(60, amount + 1)
		"random", "prev", "next":
			_keep()
			if action != "random":
				var index := posmod(CityMaps.index_of(draft.city) + (-1 if action == "prev" else 1), CityMaps.all().size())
				draft.erase("terrain")
				draft.city = CityMaps.all()[index].id
				_refresh()
			_salt += 1
			draft.stops = Workshop.generate(draft.city, amount, _salt, draft.get("terrain", {}))
		"sandbox", "puzzle":
			if draft.puzzle != (action == "puzzle"):
				_keep()
				draft.puzzle = action == "puzzle"
				draft.unlimited = not draft.puzzle
			tab = 0
		"settings": tab = 0
		"stock": tab = 1
		"limit":
			_keep()
			draft.unlimited = not draft.unlimited
		_:
			if action.begins_with("shape_"):
				shape = int(action.trim_prefix("shape_"))
			elif action.begins_with("rule_"):
				_keep()
				draft.rule = action.trim_prefix("rule_")
			elif action.left(1) in ["+", "-"]:
				var key := action.substr(1)
				var limits: Array = Workshop.LIMITS[key]
				_keep()
				draft[key] = clampi(draft[key] + (1 if action[0] == "+" else -1) * limits[2], limits[0], limits[1])
	return ""


func _check() -> void:
	var key := [hash(draft), Loc.t("中", "EN")]
	if key != _coverage_key:
		_coverage = Workshop.inspect(draft, net.level)
		_coverage_key = key


func _locate() -> bool:
	_check()
	if _coverage.is_empty():
		return true
	var field: String = _coverage.field
	if field != "stops":
		tab = 0 if field == "flow" else 1
		focus_key = "+" + field
	else:
		focus_key = "shape_%d" % maxi(0, shape)
	Audio.play("click")
	return false


func draw(size: Vector2) -> void:
	begin(size)
	_check()
	var tall := narrow()
	var outer := rail_layout(Vector2(2400, 1350), Vector2(1200, 2350))
	h.draw_rect(outer, PAPER)
	nav_back(Loc.t("线路工坊", "Workshop"), 1200 if tall else 2400, "back", Loc.t("返回选关", "Puzzles") if h.departures.back_page=="puzzles" else "")
	var title: String = draft.name
	if title.is_empty():
		title = Loc.t("给设计命名", "Name design")
	tool_button("name", r(659,9,499,92) if tall else r(781,21,547,96), "edit", title, false, 32)
	var ty := 139 if tall else 22
	var tx := 43 if tall else 1650
	var tw := 545 if tall else 330
	tab_button("sandbox", r(tx,ty,tw,94), Loc.t("自由沙盒", "Sandbox"), not draft.puzzle, 34)
	tab_button("puzzle", r(tx+tw+21,ty,tw,94), Loc.t("关卡编辑", "Puzzle editor"), draft.puzzle, 34)
	if not tall:
		h.draw_line(at(1593,195),at(1593,1276),FAINT,2,true)
	_toolbar(tall)
	paper = r(42, 382, 1116, 558) if tall else r(84, 309, 1448, 724)
	_pick_radius = 26 if tall else 23
	_map()
	_palette(tall)
	_panel(tall)
	paper = _space * paper
	_pick_radius *= _space.get_scale().x
	if h.touch_active:
		_pick_radius = maxf(_pick_radius, minf(_text_floor, 70.0 * paper.size.x / net.level.world_size.x))
	finish_region()
	focus_frame()


func _toolbar(tall: bool) -> void:
	var x := 42 if tall else 83
	var y := 259 if tall else 183
	var w := 1116 if tall else 1449
	var a := 90
	tool_button("prev", r(x, y, a, 100), "back")
	mid(net.level.title, r(x+a,y, 200 if tall else 274,100), 44)
	tool_button("next", r(x+(290 if tall else 364), y, a, 100), "go")
	var g := x + (401 if tall else 518)
	flat_step("less", "more", str(amount), r(g,y,260,100), 35)
	var shuffle_width := 134 if tall else 220
	tool_button("random", r(g+265,y,shuffle_width,100), "switch", Loc.t("布站","Mix") if tall else Loc.t("随机布站","Shuffle"), false, 30)
	var left := x + w - (305 if tall else 423)
	var span := 100 if tall else 141
	for i in 3:
		var key: String = ["undo", "redo", "clear"][i]
		var captions := [Loc.t("撤销", "Undo"),Loc.t("重做", "Redo"),Loc.t("清空", "Clear")]
		tool_button(key, r(left+i*span,y,span,100), "close" if i == 2 else key, "" if tall else captions[i], false, 28)


func _map() -> void:
	var scale: Vector2 = paper.size / net.level.world_size
	if _view != paper:
		_land.build(net.level, DrawUtil.rounded_rect(paper, 22), paper.position, scale)
		_view = paper
	fill(paper, Color("#EFF1E6"), 22, FAINT)
	_land.draw(h)
	var area := Rect2(paper.position + Workshop.AREA.position * scale, Workshop.AREA.size * scale)
	var frame := DrawUtil.closed(DrawUtil.rounded_rect(area, 12))
	for i in frame.size() - 1:
		h.draw_dashed_line(frame[i], frame[i+1], Color(INK, 0.32), 2, 12)
	var hover := _nearest(mouse)
	for i in draft.stops.size():
		var stop: Array = draft.stops[i]
		var pos := _pos(stop)
		if i == dragging or i == hover:
			h.draw_circle(pos, 30, Color(TEAL if shape >= 0 else RED, 0.3), true, -1, true)
		if _coverage.has("groups"):
			var group: int = _coverage.groups[i]
			var ink: Color = [TEAL, RED, Color("#6B5794"), Color("#AC6205")][group % 4]
			h.draw_arc(pos, 24, 0, TAU, 40, ink, 4, true)
			mid(str(group + 1), Rect2(pos + Vector2(15, -47), Vector2(40, 34)), 25, ink)
		station_icon(pos, stop[2], 16)
	if paper.has_point(mouse) and shape >= 0 and (hover == -1 or dragging >= 0):
		var valid := Workshop.site_error(net, draft.stops, _point(mouse), dragging).is_empty()
		station_icon(mouse, draft.stops[dragging][2] if dragging >= 0 else shape, 17, TEAL if valid else RED)
	var chip := Rect2(paper.position+Vector2(18,14), Vector2(208,61))
	fill(chip, WHITE, 13)
	mid(Loc.t("%d 座车站","%d stops") % draft.stops.size(), chip, 30, TEAL)
	if _site_until > h.ui_time:
		var pt := paper.position + _site * scale
		var w := minf(paper.size.x - 32, 682)
		var x := clampf(pt.x-w*0.5, paper.position.x+16, paper.end.x-w-16)
		var y := pt.y + 36 if pt.y < paper.get_center().y else pt.y - 111
		var pill := Rect2(x,y,w,75)
		h.draw_circle(pt, 24, RED, true, -1, true)
		glyph("close", pt, 31, WHITE)
		fill(pill, INK, 14)
		mid(_reason, pill.grow(-10), 30, WHITE)


func _palette(tall: bool) -> void:
	var bar := Rect2(paper.position.x, paper.end.y+24, paper.size.x, 111)
	fill(bar, WHITE, 18, FAINT)
	var step := (bar.size.x-18) / float(Shape.Kind.size()+1)
	for i in Shape.Kind.size()+1:
		var key := i if i < Shape.Kind.size() else -1
		var box := Rect2(bar.position+Vector2(9+i*step, 6), Vector2(step,99))
		hits["shape_%d" % key] = box
		var active := shape == key
		var bg := TEAL if key >= 0 else RED
		if active or box.has_point(mouse):
			fill(box.grow(-4), bg if active else MINT, 12)
		if key >= 0:
			station_icon(box.get_center(), key, 21, WHITE if active else INK, bg if active else WHITE)
		else:
			glyph("erase", box.get_center(), 47, WHITE if active else INK)
	var tip := Loc.t("点空地放站，拖动移站。点已有车站吸取形状。", "Tap land to place, drag to move, tap a stop to sample its shape.")
	if shape == -1:
		tip = Loc.t("点选车站擦除。选择站形可继续布站。", "Tap a stop to erase. Pick a shape to place again.")
	if not _coverage.is_empty():
		tip = _coverage.message
	var band := Rect2(bar.position.x, bar.end.y+7, bar.size.x, 82)
	var issue := not _coverage.is_empty()
	var accent := RED if issue else MUTED
	glyph("alert" if issue else "info", band.position + Vector2(22,41), 40, accent)
	face(tip, band.grow_individual(-60,0,0,0), 32 if tall else 29, accent, issue)


func _panel(tall: bool) -> void:
	var x := 42 if tall else 1655
	var w := 1116 if tall else 660
	var y := 1180 if tall else 186
	var half := (w-16)*0.5
	tab_button("settings", r(x,y,half,91), Loc.t("客流与目标", "Flow & goals"), tab==0, 32)
	tab_button("stock", r(x+half+16,y,half,91), Loc.t("建设资源", "Resources"), tab==1, 32)
	y += 114
	if tab == 0:
		_rules(x,y,w,tall)
	else:
		_stock(x,y,w,tall)
	_files(x, 1965 if tall else 991, w, tall)


func _step(key: String, title: String, box: Rect2) -> void:
	var warn: bool = _coverage.get("field","") == key
	var amount_width := minf(box.size.x*0.46, 349)
	var left := box.size.x-amount_width
	if warn:
		fill(box.grow(2), Color("#F8E2D3"), 12)
	face(title, Rect2(box.position+Vector2(6,0),Vector2(left-16,box.size.y)), 30, RED if warn else INK)
	var value := str(draft[key])
	flat_step("-"+key, "+"+key, value, box.grow_individual(-left,0,0,0), 33)


func _rules(x: int, y: int, w: int, _tall: bool) -> void:
	_step("flow", Loc.t("每分钟乘客", "Riders per min"), r(x,y,w,87))
	if draft.puzzle:
		_step("time", Loc.t("时限（秒）", "Time limit (s)"), r(x,y+96,w,87))
		_step("goal", Loc.t("送达目标", "Rider target"), r(x,y+192,w,87))
		var awards := DispatchPuzzles.workshop_awards(draft.time)
		for i in 2:
			var chunk := r(x+i*w*0.5, y+289, w*0.5, 80)
			stars(chunk.position+Vector2(25,39),i+2,19)
			face(Loc.t("%d 秒", "%d s") % awards[i], chunk.grow_individual(-158,0,0,0),33)
		var col := (w-24)/3.0
		for i in Workshop.RULES.size():
			var name_pair: Array = Workshop.LABELS[i]
			var key: String = Workshop.RULES[i]
			var ww := (w-12)*0.5 if i>=3 else col
			tab_button("rule_"+key, r(x+(i%3)*(ww+12), y+390+i/3*88, ww,78),
				Loc.t(name_pair[0],name_pair[1]), draft.rule==key, 29, TEAL)
		var brief: Array = Workshop.BRIEFS[Workshop.RULES.find(draft.rule)]
		paragraph(Loc.t(brief[0],brief[1]),r(x+3,y+572,w-6,90), 27)
	else:
		tab_button("limit", r(x,y+119,w,96), Loc.t("建设资源无限", "Unlimited supply") if draft.unlimited else Loc.t("使用自定资源", "Fixed supply"), draft.unlimited, 31, TEAL)
		var hints := [
			Loc.t("沙盒开局后也可以加站。", "You can add stops during play."),
			Loc.t("客流设为零，就能专心铺线。沙盒没有周奖励，过载也不会结束本局。", "Set flow to zero to draw. No weekly offers or overload losses."),
			Loc.t("切换城市会重新布站，撤销可恢复原图。", "Switching cities resets the map. Undo restores it.")]
		for i in hints.size():
			var p := at(x+30,y+304+i*127)
			if i < 2:
				h.draw_line(p,p+Vector2(0,127),FAINT,4,true)
			dot(p,12,TEAL,PAPER)
			paragraph(hints[i],r(x+74,y+277+i*127,w-78,113),31,INK)


func _stock(x: int, y: int, w: int, _tall: bool) -> void:
	if not draft.puzzle:
		tab_button("limit", r(x,y,w,76), Loc.t("不限量　·　点按改为限量","Unlimited · Tap to set limits") if draft.unlimited else Loc.t("限量　·　点按改为不限量","Fixed · Tap for unlimited"),draft.unlimited,30,TEAL)
		if draft.unlimited:
			Style.city_art(h, draft.city, r(x,y+125,w,w/3.0))
			paragraph(Loc.t("无限供应时可以任意铺线、架桥、穿山和加车。每列车仍最多加挂 3 节车厢。","Draw lines, place trains and cross terrain without limits. Each train can carry up to three extra cars."), r(x,y+145+w/3.0,w,145),31)
			return
		y += 80
	var step := 92 if draft.puzzle else 81
	for i in ITEMS.size():
		var item: Array = ITEMS[i]
		_step(item[0], Loc.t(item[1],item[2]),r(x,y+step*i,w,step-4))


func _files(x: int, y: int, w: int, tall: bool) -> void:
	rule(x,y,x+w)
	var note := Loc.t("仅存本机，试玩和设计分开保存。", "Local only. Designs and runs save separately.")
	var saved_name := Loc.t("空", "Empty")
	if not _saved.is_empty():
		var d: Dictionary = _saved.design
		saved_name = d.name if not d.name.is_empty() else Workshop.source(d).display_name()
		saved_name += "  ·  %d" % d.stops.size()
	tool_button("slot_prev", r(x,y+6,79,85),"back")
	tool_button("slot_next", r(x+w-79,y+6,79,85),"go")
	mid(Loc.t("设计 %d   /   %s","Slot %d   /   %s") % [Game.design_slot, saved_name], r(x+87,y+5,w-174,85),30)
	var sub := floori(w * 0.235)
	var pos := y+94
	tab_button("save",r(x,pos,sub,83),Loc.t("保存","Save"),_confirm=="save",31,RED)
	if _saved.is_empty():
		fill(r(x+sub+10,pos,sub,83),Color(FAINT,0.33),15)
		mid(Loc.t("读取","Load"),r(x+sub+10,pos,sub,83),29,MUTED,false)
	else:
		tab_button("load",r(x+sub+10,pos,sub,83),Loc.t("读取","Load"),_confirm=="load",31,RED)
	var extra := r(x+sub*2+20,pos,w-sub*2-20,83)
	if draft.puzzle:
		tool_button("share_puzzle",extra,"flag",Loc.t("校验并分享","Verify & share"),false,28)
	elif _resume:
		tool_button("resume",extra,"clock",Loc.t("继续上次沙盒","Resume sandbox"),false,28)
	else:
		mid(Loc.t("无沙盒续局","No saved run"),extra,25,MUTED,false)
	if _confirm in ["play","save","load"]:
		direct_only[_confirm] = true
	match _confirm:
		"save": note = Loc.t("再次保存会覆盖该槽位。", "Save again to replace this slot.")
		"load": note = Loc.t("再次读取会替换草稿。可撤销。", "Load again to replace. Undo restores your draft.")
		"play": note = Loc.t("再次进入会覆盖旧沙盒续局。", "Continue again to replace the sandbox save.")
		_:
			if draft.puzzle:
				note = Loc.t("通关此版本后可以分享。","Clear this version to share it.")
	mid(note, r(x,y+180,w,60),26,MUTED if _confirm=="" else RED,_confirm!="")
	var caption := Loc.t("试玩关卡","Test puzzle") if draft.puzzle else Loc.t("进入沙盒","Play sandbox")
	if _confirm == "play":
		caption = Loc.t("确认替换沙盒","Replace saved run")
	elif not _coverage.is_empty():
		caption = Loc.t("定位问题", "Review issue")
	action_button("play", r(x,y+242,w,131 if tall else 100), caption, false, 35)
