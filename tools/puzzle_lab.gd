extends SceneTree
## 独立于游戏的调度解谜试玩。每次建网使用与玩家相同的地形、配额、配车和 60 Hz 模拟。
## 方案选择只看开局，不读取过程中或结算时的成绩。关卡本身的客流种子保持不变。
## godot --headless --path . --script res://tools/puzzle_lab.gd -- --samples=96 --seed=2026 --verify

# 同一张图的几种直觉画法，按站号从 0 起，A/B 表示第 11/12 站。空格分隔线路。
# 接管关保留已有干线。环湖、花园、双环自动闭环，还会改变起点与方向。
const DRAFTS := {
	"crossing": ["012 1345", "012 2354", "021 1453", "012345", "021354", "0123 435", "0124 435", "0213 354"],
	"orbit": ["01234567"],
	"handover": ["5627", "5673", "15673", "5267", "25673", "15627", "51673", "5674"],
	"lean": ["01234 25678", "43210 25876", "40123 25678", "043215 5678", "40125876 23", "0125678 234", "3425678 012", "43215678 014", "01234 15678", "01234 35876", "0125678 043", "012345678"],
	"rush": ["21045 306 708", "21046 308 705", "2170 3045 806", "213 104 57086", "2108 307 5046", "213 10456 708", "207 31046 058", "3107 2504 1086"],
	"junction": ["0123 258 4567 9A8B", "0123 258 4756 A98B", "01234 4568 67 9A8B", "012 3258 4576 9A8B", "0123 254 6758 9A8B", "0123 2589A 4567 8B", "3012 258 4576 9A8B", "0123 24568 75 9A8B"],
	"ridge": ["012 65431", "201 13456", "0213 3456", "2013456", "012 26543", "021 13654", "2016 6543", "012 26345"],
	"reserve": ["01234567"],
	"relay": ["0123 415 627", "12 4015 6327", "4126 015 327", "5127 410 623", "012 415 6237", "123 4015 627", "0123 405 637", "0123 415 637"],
	"tide": ["0123 415 627", "12 4015 6327", "4126 015 327", "5127 410 623", "012 415 6237", "123 4015 627", "0123 405 637", "0123 415 637"],
	"strait": ["1345 012 657 839", "1345 012 657 389", "13456 012 57 839", "01345 12 657 839", "1345 102 567 893", "13457 102 65 389", "21345 01 657 839", "1345 012 567 938"],
	"twins": ["0123 4562"],
}
# 固定抽样规模便于改动后比较。去重和方案合法性检查都在推演前完成，失败会让脚本报错。
const DEFAULT_SAMPLES := 96
const DEFAULT_SEED := 2026


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		printerr("Run with --headless")
		quit(2)
		return
	var take := DEFAULT_SAMPLES
	var seed_value := DEFAULT_SEED
	var start := 1
	var end := DispatchPuzzles.IDS.size()
	var verbose := false
	var verify := false
	for item in OS.get_cmdline_user_args():
		match item.get_slice("=", 0):
			"--samples": take = int(item.get_slice("=", 1))
			"--seed": seed_value = int(item.get_slice("=", 1))
			"--from": start = int(item.get_slice("=", 1))
			"--to": end = int(item.get_slice("=", 1))
			"--detail": verbose = true
			"--verify": verify = true
	if take < 1 or take > 96 or start < 1 or end > DispatchPuzzles.IDS.size() or end < start:
		printerr("Invalid range")
		quit(2)
		return
	var last := take + 1
	var errors := 0
	var begin := Time.get_ticks_msec()
	for i in range(start - 1, end):
		var cleared := evaluate(i, take, seed_value, verbose)
		if cleared < 0:
			quit(1)
			return
		if verify and (cleared >= last or cleared == 0):
			printerr("Unexpected clear count at puzzle ", i + 1)
			errors += 1
		last = cleared
	print("LAB DONE  samples=%d seed=%d elapsed=%.2fs errors=%d" % [take, seed_value, (Time.get_ticks_msec() - begin) / 1000.0, errors])
	quit(int(errors > 0))


static func _new_run(index: int) -> Simulation:
	var level := LevelData.new()
	DispatchPuzzles.new(DispatchPuzzles.IDS[index]).configure(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = 48201 + index
	var sim := Simulation.new(MetroNetwork.new(level), level, rng)
	sim.mission.populate(sim.network)
	sim.ops.generated = sim.network.total_waiting()
	return sim


static func _draw(sim: Simulation, draft: String, rng: RandomNumberGenerator) -> bool:
	var net := sim.network
	var loop := sim.mission.rule in ["orbit", "loop", "twins"]
	var paths := draft.split(" ")
	if rng.randi_range(0, 1):
		paths.reverse()
	for path in paths:
		if net.available_lines() <= 0:
			return false
		var line := net.create_line()
		var offset := rng.randi_range(0, path.length() - 1) if loop else 0
		var backwards := rng.randi_range(0, 1) == 1
		for i in path.length():
			var index := posmod(offset + i, path.length())
			if backwards:
				index = path.length() - 1 - index
			var id := "0123456789AB".find(path[index])
			if id < 0 or id >= net.stations.size():
				return false
			line.stops.append(net.stations[id])
		line.is_loop = loop
		if loop:
			line.loop_seam_station_id = line.stops[0].id
		var budget := net.planning_budget(line)
		var plan := net.plan_route(line.stops, loop, {}, budget, range(line.segment_count()))
		if not plan.allowed(budget) or not sim.build_track(line, plan):
			return false
		line.rebuild()
		net.touch()
	sim._auto_assign_new_lines()
	return true


static func _equipment(sim: Simulation, rng: RandomNumberGenerator) -> void:
	var net := sim.network
	var style := rng.randi_range(0, 3)
	var trunk := net.lines[0]
	var shared: Array[Station] = []
	for line in net.lines:
		if line.geometry.total_length > trunk.geometry.total_length:
			trunk = line
	for st in net.stations:
		if st.line_ids.size() >= 2:
			shared.append(st)
	# 认真按关卡规则布设必要的换乘中心，其他关卡也有机会升级繁忙站。
	var required := sim.mission.rule == "hubs"
	while sim.inventory_interchanges > 0 and (required or style > 0):
		var pool := shared if not shared.is_empty() else net.stations.duplicate()
		var chosen: Station = pool[rng.randi_range(0, pool.size() - 1)]
		if style >= 2:
			for stop in pool:
				if stop.line_ids.size() > chosen.line_ids.size():
					chosen = stop
		if not sim.place_interchange(chosen):
			break
		shared.erase(chosen)
	if sim.mission.rule == "lean" and net.lines.size() > 1:
		return
	# 只用自动配车、临近补车、最长线路加车、集中扩容。所有资源均取自本关库存。
	if style != 0:
		while sim.inventory_trains + sim.inventory_high_speed > 0:
			if sim.mission.rule == "lean" and net.train_count() >= 2:
				break
			var line: MetroLine = net.lines[rng.randi_range(0, net.lines.size() - 1)] if style == 1 else trunk
			var at := rng.randf_range(0.12, 0.99)
			if style == 3:
				at = rng.randf_range(0.43, 0.61) if line.is_loop else rng.randf_range(0.78, 1.0)
			var pos := line.geometry.sample(line.geometry.total_length * at).origin
			if not sim.place_train(line, pos, sim.inventory_high_speed > 0):
				break
	if style > 0:
		for i in sim.inventory_carriages:
			var line: MetroLine = trunk if i == 0 and style > 1 else net.lines[rng.randi_range(0, net.lines.size() - 1)]
			var train: Train = line.trains[rng.randi_range(0, line.trains.size() - 1)]
			sim.place_carriage(line.geometry.sample(train.dist).origin)


static func _signature(net: MetroNetwork) -> String:
	var shapes: Array = []
	for line in net.lines:
		var route: Array = []
		for stop in line.stops:
			route.append(stop.id)
		var stock: Array = []
		for train in line.trains:
			stock.append([roundi(train.dist), train.dir, train.carriages, train.high_speed])
		shapes.append([route, stock])
	for stop in net.stations:
		if stop.is_hub():
			shapes.append(stop.id)
	return str(shapes)


static func evaluate(index: int, samples: int, seed_value: int, verbose: bool) -> int:
	var key: String = DispatchPuzzles.IDS[index]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var trials := {}
	var passed := 0
	var perfect := 0
	var overload := 0
	var attempts := 0
	var top := INF
	var total_stars := 0
	while trials.size() < samples and attempts < samples * 100:
		attempts += 1
		var sim := _new_run(index)
		var drafts: Array = DRAFTS[key]
		var draft: String = drafts[rng.randi_range(0, drafts.size() - 1)]
		if not _draw(sim, draft, rng):
			printerr("Invalid layout ", key, " ", draft)
			return -1
		_equipment(sim, rng)
		var m := sim.mission
		m.refresh(sim.network)
		if m.condition != "":
			printerr("Network invalid ", key, " ", draft, " ", m.condition)
			return -1
		var fingerprint := _signature(sim.network)
		if trials.has(fingerprint):
			continue
		trials[fingerprint] = true
		for tick in (int(m.spec.time) + 1) * 60:
			sim.tick(Simulation.STEP)
			if sim.is_over:
				break
		if not sim.is_over:
			printerr("Simulation did not finish ", key)
			return -1
		passed += int(m.won)
		total_stars += m.stars
		perfect += int(m.stars == 3)
		overload += int(not m.won and not m.timed_out)
		if m.won:
			top = minf(top, sim.elapsed)
		if verbose:
			print("CASE ", key, " ", trials.size(), " ", roundi(sim.elapsed * 60), " ", m.progress, " ", m.stars, " ", int(m.timed_out), " ", fingerprint)
	if trials.size() != samples:
		printerr("Not enough different plans for ", key, " ", trials.size())
		return -1
	print("RATE %02d %s  %d/%d (%.1f%%)  3-stars=%d overload=%d fastest=%.2f mean-stars=%.2f" % [
		index + 1, key, passed, samples, 100.0 * passed / samples, perfect, overload, top, float(total_stars) / samples])
	return passed
