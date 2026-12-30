extends RefCounted
const Work := preload("res://data/workshop.gd")
const Pack := preload("res://data/creation.gd")
const Gallery := preload("res://data/gallery.gd")
const Score := preload("res://data/score_audit.gd")


static func demo() -> Dictionary:
	var d := Work.create("paper",true)
	d.name = "山海来信"
	d.city = "custom_exchange_fixture"
	d.stops = [[315,435,0],[600,435,1],[865,580,2],[1170,580,3]]
	d.goal = 10
	d.time = 135
	var city := CityMap.new()
	city.id = d.city
	city.name_zh = "青谷"
	city.name_en = "Green Valley"
	city.is_custom = true
	for i in 3:
		var path := PackedVector2Array([Vector2(408,134),Vector2(480,134),Vector2(480,735),Vector2(408,735)])
		for j in path.size():
			path[j].x += [0,278,1125][i]
		city.get(Pack.T.LAYERS[i]).append(path)
	city.restrictions = [["湿地保护区","Wetland"]]
	var level := LevelData.new()
	city.configure(level)
	d["terrain"] = Pack.T.capture(city,level)
	Work.configure(level,d)
	var rng := RandomNumberGenerator.new()
	rng.seed = Pack.Solution.SEED
	var net := MetroNetwork.new(level)
	var sim := Simulation.new(net,level,rng)
	sim.mission.populate(net)
	sim.journal.capture(net,0)
	var line := net.create_line()
	for st in net.stations:
		line.add_stop(st)
		net.touch()
		sim.journal.capture(net,0.0)
	sim._auto_assign_new_lines()
	for i in 10000:
		sim.tick(Simulation.STEP)
		if sim.is_over:
			break
	return {"design":d,"world":sim,"city":city}


static func run(h: TestHarness) -> void:
	h.section("gallery/share")
	var old := NetworkCheckpoint.slot_prefix
	NetworkCheckpoint.slot_prefix = "user://shares_%d_%d_" % [OS.get_process_id(), Time.get_ticks_usec()]
	var fixture := demo()
	var d: Dictionary = fixture.design
	var sim: Simulation = fixture.world
	h.check(sim.mission.won, "实际完成上传关卡")
	var user := "工程测试"
	var sol := Pack.Solution.winning_plan(sim)
	var check := Pack.Solution.new()
	h.check(check.start(d,sol), "启动独立复算")
	if check.limit == 0:
		NetworkCheckpoint.slot_prefix = old
		return
	while not check.done:
		check.advance(400,100000)
	h.eq(check.score.get("ticks"), roundi(sim.elapsed*60), "参考成绩等于真实步数")
	h.eq(check.sim.network.used_works(), Vector2i(1,1), "自建地形桥隧匹配")
	h.check(Gallery.certificate(d).is_empty(), "未记录的解法无作者通关标记")
	sim.mission.won = false
	h.check(not Gallery.record_win(sim,d), "不能上传失败作品")
	sim.mission.won = true
	h.check(Gallery.record_win(sim,d) and not Gallery.certificate(d).is_empty(), "完成后记录证书")
	var item := Pack.make_puzzle(d,sol,check.score,user)
	var code := Pack.encode(item)
	var copy := Pack.read(code)
	h.check(not copy.is_empty(), "分享码解析")
	if copy.is_empty():
		NetworkCheckpoint.slot_prefix = old
		return
	h.eq(copy.city.id,d.city,"还原自定义地图")
	h.eq(copy.city.restrictions[0][1],"Wetland","还原禁建原因")
	h.check(CityMaps.get_city(d.city).id != d.city,"导入不污染选城表")
	h.eq(Pack.design_key(copy.design),Pack.design_key(d),"JSON 往返不改变通关标记")
	var receiver := Pack.check(copy)
	h.check(receiver != null,"接收端可以重新验证")
	if receiver != null:
		while not receiver.done:
			receiver.advance()
	h.check(Pack.passed(copy,receiver),"接收方复算成功")
	_tampering(h,d,sol,item,code,receiver)
	_local(h,fixture,copy,receiver)
	_rank(h)
	_timeline(h,d)
	for file in DirAccess.get_files_at("user://"):
		var path := "user://" + file
		if path.begins_with(NetworkCheckpoint.slot_prefix):
			DirAccess.remove_absolute(path)
	NetworkCheckpoint.slot_prefix = old


static func _tampering(h: TestHarness, d: Dictionary, plan: Dictionary, payload: Dictionary,
		code: String, check: Pack.Solution) -> void:
	var wrong := d.duplicate(true)
	wrong.goal = 15
	h.check(Gallery.certificate(wrong).is_empty(),"改目标必须复验")
	wrong = d.duplicate(true)
	wrong.terrain.rivers[0][0] += 100
	h.check(Gallery.certificate(wrong).is_empty(),"改地形必须复验")
	wrong = d.duplicate(true)
	wrong.bridges = 0
	h.check(not Pack.Solution.new().start(wrong,plan),"不能绕过桥梁配额")
	wrong = d.duplicate(true)
	wrong.tunnels = 0
	h.check(not Pack.Solution.new().start(wrong,plan),"不能绕过隧道配额")
	wrong = d.duplicate(true)
	wrong.terrain.restricted_zones[0] = wrong.terrain.rivers[0]
	h.check(not Pack.Solution.new().start(wrong,plan),"不能穿越禁建区")
	var fake := payload.duplicate(true)
	fake.score.ticks -= 1
	h.check(not Pack.passed(Pack.read(Pack.encode(fake)),check),"参考成绩不能少一帧")
	fake = payload.duplicate(true)
	fake.design.stops[1][0] = -2
	h.check(Pack.read(Pack.encode(fake)).is_empty(),"非法站位")
	fake = payload.duplicate(true)
	fake.version = 99
	h.check(Pack.read(Pack.encode(fake)).is_empty(),"未知版本")
	for bad in ["","^^",code.left(-7),code.replace("MT12.","BAD."),code.left(-3)+"XXX"]:
		h.check(Pack.read(bad).is_empty(),"拒绝破损分享码")
	for field in ["fleet","stops","bends","flips","loop"]:
		fake = plan.duplicate(true)
		fake.routes[0][field] = {"fleet":[[false,5,1,1]],"stops":[0,0,1,2,3],
			"bends":[[0,[15,19,20,21]]],"flips":[567],"loop":7}[field]
		h.check(not Pack.Solution.new().start(d,fake),"拒绝非法参考线路 " + field)
	for city in CityMaps.all():
		if city.is_custom:
			continue
		var l := LevelData.new()
		city.configure(l)
		var terrain := Pack.T.capture(city,l)
		h.check(Pack.T.read(terrain) != null, "地形可移植 " + city.id)


static func _local(h: TestHarness, fixture: Dictionary, copy: Dictionary, check: Pack.Solution) -> void:
	var sim: Simulation = fixture.world
	var replay := Pack.make_replay(fixture.city,sim.level,sim.journal.entries,"开往大学城","A")
	var loaded := Pack.read(Pack.encode(replay))
	h.check(not loaded.is_empty() and loaded.frames.size() == sim.journal.entries.size(), "回放完整")
	var log := Pack.Replay.Journal.new()
	log.restore(loaded.frames)
	h.eq(log.frame(2).lines[0][3],sim.journal.frame(2).lines[0][3],"回放同样的停站序列")
	var bad := replay.duplicate(true)
	bad.steps[-1][2][0][3].append(100)
	h.check(Pack.read(Pack.encode(bad)).is_empty(),"无效站号")
	bad = replay.duplicate(true)
	bad.steps[-1][2][0][2][0] = 1e14
	h.check(Pack.read(Pack.encode(bad)).is_empty(),"限制坐标")
	bad = replay.duplicate(true)
	bad.steps[-1][2][0][1] = "notrgb"
	h.check(Pack.read(Pack.encode(bad)).is_empty(),"无效颜色")
	var book := Gallery.new()
	book.reload()
	h.check(not book.add(copy,null,true),"未验证关卡不可入库")
	h.check(book.add(copy,check,true) and book.add(loaded,null),"本机入库")
	h.eq(book.search("green").size(),2,"不区分大小写按城市匹配")
	h.eq(book.search("工程","puzzle","mine").size(),1,"关卡搜索")
	var online := book.get_item(copy.id).duplicate(true)
	online["average"] = 4.5
	online["reviews"] = 8
	h.check(book.valid_meta(online),"有效评价统计")
	online.reviews = ["wrong"]
	h.check(not book.valid_meta(online),"拒绝异常评分人数")
	online.reviews = 1
	online.average = 7
	h.check(not book.valid_meta(online),"拒绝失真的平均分")
	h.check(book.change(copy.id,"favorite",true) and book.change(copy.id,"rating",5),"评分收藏")
	h.check(not book.change(copy.id,"rating",6),"拒绝评分越界")
	h.check(not book.change(copy.id,"id","../bad"),"不允许修改编号")
	book.reload()
	h.eq(book.search("","all","favorites").size(),1,"收藏持久化")
	h.eq(book.read(loaded.id).frames.size(),4,"回放持久化")
	h.check(book.change(loaded.id,"reason","abuse"),"举报隐藏")
	h.eq(book.search("","replay").size(),0,"隐藏作品不展示")
	h.eq(book.search("","replay","hidden").size(),1,"查看举报")
	h.check(book.remove(loaded.id) and book.read(loaded.id).is_empty(),"移除作品")
	h.check(book.read("../profile.json").is_empty(),"不信任文件路径")


static func _timeline(h: TestHarness, d: Dictionary) -> void:
	h.section("gallery/timed-construction")
	var level := LevelData.new()
	Work.source(d).configure(level)
	Work.configure(level, d)
	var rng := RandomNumberGenerator.new()
	rng.seed = Pack.Solution.SEED
	var net := MetroNetwork.new(level)
	var sim := Simulation.new(net,level,rng)
	sim.mission.populate(net)
	sim.solution_history = Pack.Solution.History.new()
	for tick in 120:
		sim.tick(Simulation.STEP)
	var route := net.create_line()
	route.add_stop(net.stations[0])
	route.add_stop(net.stations[1])
	net.touch()
	for tick in 390:
		sim.tick(Simulation.STEP)
	# 列车已有乘客时延长线路，保留原路段收尾的状态。
	route.edit_legacy_valid = true
	route.edit_legacy_geometry = route.geometry.clone()
	route.edit_legacy_stops = route.stops.duplicate()
	route.add_stop(net.stations[2])
	route.add_stop(net.stations[3])
	net.touch()
	sim.on_line_edited(route)
	for tick in 144:
		sim.tick(Simulation.STEP)
	h.check(sim.place_train(route, net.stations[3].pos, true), "运营后加开快车")
	h.check(sim.place_interchange(net.stations[1]), "运营后建设换乘中心")
	h.check(sim.place_carriage(net.stations[3].pos), "运营后加挂车厢")
	for tick in 120:
		sim.tick(Simulation.STEP)
	var extra := net.create_line()
	extra.add_stop(net.stations[2])
	extra.add_stop(net.stations[3])
	net.touch()
	for tick in 130:
		sim.tick(Simulation.STEP)
	h.check(sim.request_train_relocation(extra.trains[0], extra, route, net.stations[2].pos), "记录调车")
	for tick in 360:
		sim.tick(Simulation.STEP)
	sim.cancel_line(extra)
	for tick in 7200:
		sim.tick(Simulation.STEP)
		if sim.is_over:
			break
	h.check(sim.mission.won, "有中途改线的关卡可获胜")
	var layout := Pack.Solution.winning_plan(sim)
	if not layout.has("timeline"):
		h.check(false, "作者通关应保存多次变更")
		return
	h.check(layout.timeline.size() >= 6, "记录暂停、延伸、增援、增线、调车和拆线")
	h.eq(layout.timeline[0][0],120,"第 120 步才投入运营")
	var score := {"ticks":roundi(sim.elapsed*60),"stars":sim.mission.stars,"delivered":sim.mission.progress}
	var code := Pack.encode(Pack.make_puzzle(d, layout, score, "建设者"))
	var item := Pack.read(code)
	var verifier := Pack.check(item)
	h.check(verifier != null, "按操作轨迹重新开局")
	if verifier == null:
		return
	while not verifier.done:
		verifier.advance(600,20000)
	h.check(Pack.passed(item,verifier),"复算真实通关成绩 " + str(score) + " / " + str(verifier.score))
	h.eq(verifier.sim.rng.state,sim.rng.state,"作者方案随机序列一致")
	h.eq(verifier.sim.network.total_waiting(),net.total_waiting(),"动态方案候车队列")
	var bad := layout.duplicate(true)
	bad.timeline[1][0] = 90
	h.check(not Pack.Solution.new().start(d,bad),"拒绝倒序施工")
	bad = layout.duplicate(true)
	bad.timeline[1][2].routes[0].fleet[0][1] = 25
	var modified := Pack.Solution.new()
	var started := modified.start(d,bad)
	if started:
		while not modified.done:
			modified.advance(600,20000)
	h.check(modified.score.is_empty(),"拒绝超出资源的中途挂车")
	bad = layout.duplicate(true)
	bad.timeline[1][3] = [[999,0,0,0]]
	modified = Pack.Solution.new()
	started = modified.start(d,bad)
	if started:
		while not modified.done:
			modified.advance(600,20000)
	h.check(modified.score.is_empty(),"拒绝调动不存在的车")
	bad = layout.duplicate(true)
	bad.timeline.append([score.ticks+10,[],{"routes":[],"hubs":[]},[]])
	modified = Pack.Solution.new()
	started = modified.start(d,bad)
	if started:
		while not modified.done:
			modified.advance(600,20000)
	h.check(modified.score.is_empty(),"拒绝通关之后附加的无效操作")


static func _rank(h: TestHarness) -> void:
	h.section("gallery/results")
	for cfg in RunConfig.leaderboard_configs():
		var city := CityMaps.get_city("paper")
		var l := LevelData.new()
		city.configure(l)
		l.development_mode = cfg.is_development()
		l.manager_mode = cfg.manager
		l.endless = cfg.endless
		var sim := Simulation.new(MetroNetwork.new(l),l,RandomNumberGenerator.new())
		for i in 3:
			sim.network.add_station(Vector2(300+i*200,400),i)
		sim.elapsed = 100.0
		sim.ops.generated = 17
		sim.ops.trips = 17
		sim.score = 17
		sim.delivered = 17
		sim.coins_earned = 40 if l.development_mode else 0
		var score := 0 if l.endless else 40 if l.development_mode else 17
		h.check(not Score.result(sim,cfg,city,42,"",score).is_empty(),"正常成绩 " + cfg.key())
		h.check(Score.result(sim,cfg,city,42,"",score+1).is_empty(),"拒绝虚高 " + cfg.key())
		sim.ops.generated += 1
		h.check(Score.result(sim,cfg,city,42,"",score).is_empty(),"人数不守恒 " + cfg.key())
	h.eq(GameMode.daily_seed("2026-12-29"),182645880,"与服务端日期种子相同")
	h.eq(GameMode.daily_city_index("2026-12-29",12),2,"与服务端日期城市相同")
