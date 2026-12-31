extends "res://ui/transit_panel.gd"
## 日榜、城市榜与地图大厅。当前日、本机记录和服务器数据分别维护。
const PER_PAGE := 5
var mode := ""
var days: Array[Dictionary] = []
var categories: Array[Dictionary] = []
var city: CityMap
var selected := 0
var stamp := ""
var maps: Array[Dictionary] = []
var hall_index := 0
var _ink := {}
var _next_clock := 0.0
var _until := ""
var _error := ""
var _attempted := false
var _remote := false


func open(page: String) -> void:
	mode = page
	selected = 0
	focus_key = ""
	hits.clear()
	_error = ""
	hall_index = 0
	_next_clock = 0.0
	_refresh()
	if mode == "city":
		for i in categories.size():
			if categories[i].id == h.menu_config.key():
				selected = i
				break


func close() -> void:
	mode = ""
	focus_key = ""
	hits.clear()
	_ink.clear()
	_error = ""


func refresh() -> void:
	if mode != "":
		_refresh()


func _refresh() -> void:
	stamp = GameMode.today()
	_remote = Cloud.is_remote()
	if mode == "daily":
		days.clear()
		city = CityMaps.daily_city(stamp)
		_attempted = Save.daily_attempt_used(stamp)
		for date in Cloud.recent_dates(7):
			var score := Save.daily_best(date)
			var played := score > 0 or Save.daily_attempt_used(date)
			days.append({"date": date, "city":CityMaps.daily_city(date).display_name(),
				"played":played, "score":score, "entries":Cloud.daily_leaderboard(date,3) if _remote else []})
	elif mode == "city":
		city = h.menu_cities[h.city_index] if not h.menu_cities.is_empty() else CityMaps.get_city("paper")
		categories.clear()
		for cfg in RunConfig.leaderboard_configs():
			categories.append({"id":cfg.key(), "title":cfg.title(), "metric":cfg.metric_label(),
				"personal":Save.map_best(cfg.key(),city.id), "entries":Cloud.best_leaderboard(cfg.key(),city.id,5) if _remote else []})
		selected = clampi(selected,0,categories.size()-1)
	elif mode == "hall":
		var last: String = maps[hall_index].get("id","") if hall_index < maps.size() else ""
		maps = Cloud.maps(20)
		hall_index = 0
		for i in maps.size():
			if maps[i].get("id","") == last:
				hall_index = i
		_ink.clear()


func _clock() -> void:
	if h.ui_time < _next_clock:
		return
	_next_clock = h.ui_time + 0.5
	if GameMode.today() != stamp:
		_refresh()
	var clock := Time.get_time_dict_from_system()
	var seconds := 86400 - int(clock.hour)*3600 - int(clock.minute)*60 - int(clock.second)
	_until = "%02d:%02d:%02d" % [seconds/3600, (seconds/60)%60, seconds%60]


func input(event: InputEvent) -> String:
	var action := ""
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		action = hit(event.position)
		focus_key = ""
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: action = "back"
			KEY_RIGHT, KEY_DOWN: action = "forward"
			KEY_LEFT, KEY_UP: action = "reverse"
			_: action = nav_key(event)
	if action in ["", "@focus"]:
		return ""
	_error = ""
	match action:
		"back": close()
		"retry":
			if _remote and not Cloud.refreshing():
				Cloud.refresh_remote()
		"start":
			if mode == "daily" and stamp == GameMode.today() and not Save.daily_attempt_used(stamp):
				close()
				return "daily"
			_refresh()
		"import":
			if mode == "hall" and hall_index < maps.size():
				return "import"
		"prev", "next", "forward", "reverse":
			var step := 1 if action in ["next","forward"] else -1
			if mode == "city":
				selected = posmod(selected+step,categories.size())
			elif mode == "hall" and not maps.is_empty():
				if action in ["prev","next"]:
					hall_index = PER_PAGE*posmod(hall_index/PER_PAGE + step, ceili(float(maps.size())/PER_PAGE))
				else:
					hall_index = posmod(hall_index+step,maps.size())
		_:
			if action.begins_with("type/"):
				selected = action.get_slice("/",1).to_int()
			elif action.begins_with("map/"):
				hall_index = action.get_slice("/",1).to_int()
	Audio.play("click")
	return ""


func fail_import() -> void:
	_error = Loc.t("未能导入。请检查空间和地图数量，原图已保留。","Import failed. Check storage and map limit. Originals kept.")


func draw(size: Vector2) -> void:
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO,size),PAPER)
	var tall := narrow()
	rail_layout(Vector2(2400,1320), Vector2(1040,2090))
	var title := {"daily":Loc.t("每日挑战","Daily run"),"city":Loc.t("城市榜","City scores"),"hall":Loc.t("地图大厅","Map hall")}
	nav_back(title[mode],1040 if tall else 2400,"back",Loc.t("返回","Back"))
	_status(tall)
	match mode:
		"daily":
			_clock()
			_daily(tall)
		"city": _city_scores(tall)
		"hall": _hall(tall)
	focus_frame()
	finish_region()


func _status(tall: bool) -> void:
	var end := 1003 if tall else 2320
	var region_w := 442 if tall else 1145
	var icon := "globe" if Cloud.ranks_are_live() else "offline"
	var status := Cloud.remote_status()
	if not _remote:
		status = Loc.t("本机地图","Local maps") if mode=="hall" else Loc.t("本机记录","On device")
	var px := roundi(30 * float(h.type_scale))
	var needed := font.get_string_size(status,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+90
	region_w = mini(region_w, ceili(needed) + (107 if _remote and not Cloud.refreshing() else 0))
	var row := r(end-region_w,9 if tall else 20,region_w,94)
	if _remote and not Cloud.refreshing():
		tool_button("retry",Rect2(row.end-Vector2(96,94),Vector2(96,94)),"retry")
		row.size.x -= 107
	glyph(icon,row.position+Vector2(24,47),43,TEAL)
	trailing(status,row.grow_individual(-62,0,-5,0),30,TEAL,true)


func _city_ticket(box: Rect2, heading: String) -> void:
	fill(box, INK, 25)
	var x := box.position.x+49
	var w := box.size.x-98
	face(heading,Rect2(x,box.position.y+30,w,68),32,BRIGHT)
	face(city.display_name(),Rect2(x,box.position.y+106,w,135),81,WHITE)
	var art := Rect2(box.position.x+26,box.end.y-box.size.x*0.32,box.size.x-52,(box.size.x-52)/3.0)
	if city.id in Style.SKYLINES:
		Style.city_art(h,city.id,art)
	else:
		glyph("map",art.get_center(),149,BRIGHT)


func _daily(tall: bool) -> void:
	var x := 40.0 if tall else 80.0
	var w := 960.0 if tall else 916.0
	var y := 141.0 if tall else 205.0
	var status := Loc.t("今日已挑战","Attempt used") if _attempted else Loc.t("今日城市","Today's city")
	_city_ticket(r(x,y,w,529),status+"    /    "+stamp)
	y += 556
	for i in 2:
		var a := x+i*0.5*w
		var label_text := Loc.t("我的最佳","Personal best") if i==0 else Loc.t("距下次刷新","Next run in")
		var best := str(days[0].score) if days[0].played else "—"
		face(label_text,r(a+28,y,w*0.5-46,65),30,MUTED,false)
		face(best if i==0 else _until,r(a+25,y+62,w*0.5-56,106),55)
	h.draw_line(at(x+w/2,y+21),at(x+w/2,y+146),FAINT,2)
	y += 202
	if _attempted:
		fill(r(x,y,w,125),MINT)
		glyph("check",at(x+62,y+63),55,TEAL)
		face(Loc.t("今天的成绩已记录，明天再见。","Result recorded. A new run opens tomorrow."),r(x+124,y,w-151,125),33,TEAL)
	else:
		action_button("start",r(x,y,w,142 if tall else 125),Loc.t("开始今日挑战","Start today's run"),false,39)
	mid(Loc.t("每天一次，开始后即消耗机会。按本机日期刷新。","One attempt per local day. Starting uses your attempt."),r(x,y+151,w,81),28,MUTED,false)
	if tall:
		x = 40
		y = 1160
	else:
		x = 1120
		y = 204
		w = 1200
	face(Loc.t("最近七天","Last seven days"),r(x,y,w*0.64,97),41)
	trailing(Loc.t("本机送达","Riders served"),r(x+w*0.6,y,w*0.4,97),29,MUTED)
	y += 110
	var step := 113 if tall else 136
	for i in days.size():
		var data: Dictionary = days[i]
		if i == 0:
			fill(r(x-6,y,w+12,step-5),MINT)
		else:
			rule(x,y+step-2,x+w)
		var cy := y + step*0.5
		var top := cy-25 if _remote else cy
		face(data.date.substr(5).replace("-"," / "),r(x+23,top-34,w*0.24,68),30,MUTED,false)
		face(data.city,r(x+w*0.30,top-34,w*0.45,68),33)
		var value := str(data.score) if data.played else Loc.t("未挑战","Not played")
		trailing(value,r(x+w*0.74,top-34,w*0.26-21,68),35 if data.played else 28,TEAL if data.played else MUTED,data.played)
		if _remote:
			var results: Array[String] = []
			for entry in data.entries:
				results.append("%s  %d" % [str(entry.get("name","?")).left(16),int(entry.get("score",0))])
			var names := "     /     ".join(results) if results.size() else Loc.t("暂无上传记录","No scores posted")
			face(Loc.t("排行    ","Top    ")+names,r(x+23,cy+4,w-47,step*0.5-10),24,TEAL,false)
		y += step


func _city_scores(tall: bool) -> void:
	if categories.is_empty():
		return
	var group: Dictionary = categories[selected]
	var x := 40.0 if tall else 80.0
	var w := 960.0 if tall else 928.0
	var y := 146.0 if tall else 203.0
	_city_ticket(r(x,y,w,534),Loc.t("个人纪录","Personal record"))
	y += 564
	face(group.title,r(x+5,y,w,84),39)
	face(group.metric,r(x+5,y+89,w*0.60,94),31,MUTED,false)
	trailing(str(group.personal) if group.personal > 0 else "—",r(x+w*0.59,y+74,w*0.41,110),60,TEAL,true)
	if tall:
		y += 219
	else:
		paragraph(Loc.t("按资源、无尽与管理规则分别记录。只比较同一城市、相同配置的成绩。","Scores are grouped by resource, endless and manager rules. Only matching city and mode results count."),r(x+6,y+261,w-32,154),31)
		x = 1116
		w = 1204
		y = 204
	var unit := (w+16)*0.5
	for i in categories.size():
		var box := r(x+(i%2)*unit,y+floori(i/2.0)*115,unit-16,102)
		tab_button("type/%d" % i,box,categories[i].title,selected==i,31)
	y += 497
	rule(x,y,w+x)
	face(Loc.t("同城排名","City ranking"),r(x,y+27,w,94),39)
	if not _remote or group.entries.is_empty():
		glyph("offline" if not _remote else "rank",at(x+55,y+229),74,TEAL)
		var title := Loc.t("离线记录","Offline scores") if not _remote else Loc.t("暂时没有榜单数据","No results available yet")
		var help := Loc.t("个人纪录保存在本机。联网服务未启用，当前没有在线排名。","Your best stays on this device. Online rankings are disabled.") if not _remote else Loc.t("个人纪录仍保留在本机。可点右上角刷新。","Your personal best is safe. Use refresh to check again.")
		face(title,r(x+147,y+162,w-157,86),38,TEAL)
		paragraph(help,r(x+147,y+259,w-172,178),31)
		return
	for i in group.entries.size():
		var top := y+138+int(i)*91
		var entry: Dictionary = group.entries[i]
		face("%02d" % (i+1),r(x+12,top,92,83),33,TEAL)
		face(str(entry.get("name","?")).left(24),r(x+128,top,w-445,83),31,INK,false)
		trailing(str(int(entry.get("score",0))),r(x+w-298,top,282,83),38,INK,true)
		rule(x,top+85,x+w)


func _title(entry: Dictionary) -> String:
	return Loc.t(str(entry.get("name_zh","未命名")), str(entry.get("name_en",entry.get("name_zh","Untitled"))))


func _source(entry: Dictionary) -> String:
	if _remote:
		return Loc.t("作者 %s   ·   下载 %d", "By %s   ·   %d downloads") % [str(entry.get("author","?")),int(entry.get("downloads",0))]
	return Loc.t("内置示例","Built-in example") if entry.get("id") in ["hall_1","hall_2","hall_3"] else Loc.t("本机地图","Local map")


func _hall(tall: bool) -> void:
	if maps.is_empty():
		var y := 835 if tall else 497
		var w := 1040 if tall else 2400
		glyph("map",at(w*0.5,y-90),132,TEAL)
		mid(Loc.t("暂无地图","No maps yet"),r(70,y+73,w-140,129),55)
		mid(Loc.t("用地图编辑器绘制地形，提交后可在此查看。","Create terrain in the map editor and submit it to this hall."),r(81,y+225,w-162,108),32,MUTED,false)
		return
	var first := (hall_index/PER_PAGE)*PER_PAGE
	var x := 40.0 if tall else 84.0
	var w := 960.0 if tall else 921.0
	var y := 154.0 if tall else 223.0
	var step := 142 if tall else 173
	for i in range(first,mini(first+PER_PAGE,maps.size())):
		var box := r(x,y+(i-first)*step,w,step-14)
		var key := "map/%d" % i
		hits[key] = box
		fill(box,MINT if i==hall_index else WHITE,19,TEAL if i==hall_index or box.has_point(mouse) else FAINT)
		var pos := box.position
		_preview(maps[i],Rect2(pos+Vector2(16,(step-120)*0.5),Vector2(210,105)))
		face(_title(maps[i]),Rect2(pos+Vector2(257,9),Vector2(w-337,(step-30)*0.52)),34)
		face(_source(maps[i]),Rect2(pos+Vector2(257,(step-12)*0.5),Vector2(w-326,(step-23)*0.43)),26,MUTED,false)
		glyph("next",box.end-Vector2(39,box.size.y*0.5),39,TEAL)
	if maps.size() > PER_PAGE:
		var row := y+step*PER_PAGE+14
		tool_button("prev",r(x,row,176,104),"prev")
		tool_button("next",r(x+w-176,row,176,104),"next")
		mid("%d  /  %d" % [first/PER_PAGE+1,ceili(float(maps.size())/PER_PAGE)],r(x+199,row,w-398,104),32,MUTED)
	if tall:
		y = minf(994,maxf(716,y+maps.size()*step+58))
	else:
		x = 1114
		w = 1200
	var entry: Dictionary = maps[hall_index]
	face(_title(entry),r(x,y,w,97),49)
	_preview(entry,r(x,y+124,w,w/2))
	y += w/2+167
	var hint := Loc.t("导入为独立副本，保存在本机城市列表。不会覆盖已有地图。", "Adds a separate copy to the city list on this device. Existing maps stay intact.")
	paragraph(_error if _error!="" else hint,r(x,y,w,136),32,RED if _error!="" else MUTED)
	action_button("import",r(x,y+156,w,144 if tall else 128),Loc.t("导入地图副本","Import a copy"),false,37)


func _preview(entry: Dictionary, box: Rect2) -> void:
	var key := str(entry.get("id","")) + ("_large" if box.size.x>500 else "_small")
	if not _ink.has(key) or _ink[key][0] != box:
		var source := CustomMapStore.to_city_map(entry)
		var level := LevelData.new()
		source.configure(level)
		var land := preload("res://view/terrain_ink.gd").new()
		var k := minf(box.size.x / level.world_size.x, box.size.y / level.world_size.y)
		land.build(level,DrawUtil.rounded_rect(box,16,7),box.get_center()-level.world_size*k*0.5,Vector2.ONE*k)
		_ink[key] = [box,land]
	fill(box,Color("#E3EBDE"),16)
	_ink[key][1].draw(h)
