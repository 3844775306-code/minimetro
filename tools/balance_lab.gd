extends SceneTree
## 离线、确定性对照。车辆自动配发，选第一张周奖励，不修改存档或提交成绩。
## --script res://tools/balance_lab.gd -- --runs=30 --city=paper --weeks=3 --policy=all
## policy: idle 不画线，trio 只连开局，expand 在预算内延伸最短的线。非真人胜率。

var runs := 10
var city_id := "paper"
var weeks := 3
var policy := "all"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		print("Use --headless for the offline balance lab.")
		quit(2)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--runs="):
			runs = maxi(1, int(arg.get_slice("=", 1)))
		elif arg.begins_with("--city="):
			city_id = arg.get_slice("=", 1)
		elif arg.begins_with("--weeks="):
			weeks = maxi(1, int(arg.get_slice("=", 1)))
		elif arg.begins_with("--policy="):
			policy = arg.get_slice("=", 1)
	if not policy in ["all", "idle", "trio", "expand"] or CityMaps.get_city(city_id).id != city_id:
		push_error("Unknown city or policy")
		quit(1)
		return
	for name in ["idle", "trio", "expand"]:
		if policy == "all" or name == policy:
			_compare(name)
	quit(0)


func _compare(name: String) -> void:
	var survived := PackedInt32Array()
	survived.resize(weeks)
	var durations := []
	var scores := []
	var busiest := []
	var first_week := []
	for k in range(1, runs + 1):
		var game = root.get_node("Game")
		game.pending_city = city_id
		game.start_run(k, GameMode.Kind.CLASSIC)
		var net: MetroNetwork = game.network
		var sim := Simulation.new(net, game.level, game.rng)
		sim.spawner.spawn_rect = sim.spawn_world_rect()
		sim.spawner.spawn_starting_trio(net)
		if name != "idle":
			for station in net.stations:
				_extend(sim, station, false)
		var seen := net.stations.size()
		var peak := 0
		var time_limit := weeks * sim.level.week_seconds
		while not sim.is_over and sim.elapsed + 0.0001 < time_limit:
			sim.tick(Simulation.STEP)
			if sim.week_pending:
				sim.choose_upgrade(0)
			if name == "expand" and net.stations.size() > seen:
				_extend(sim, net.stations.back(), true)
				seen = net.stations.size()
			if int(sim.elapsed * 60) % 60 == 0:
				for station in net.stations:
					peak = maxi(peak, station.waiting.size())
			if absf(sim.elapsed - sim.level.week_seconds) < 0.001:
				first_week.append(sim.delivered)
		for i in weeks:
			if sim.elapsed + 0.0001 >= sim.level.week_seconds * (i + 1):
				survived[i] += 1
		durations.append(roundi(sim.elapsed))
		scores.append(sim.delivered)
		busiest.append(peak)
	print("LAB ", JSON.stringify({"city": city_id, "policy": name, "runs": runs,
		"weeks_survived": Array(survived), "duration_s": _median(durations),
		"deliveries": _median(scores), "deliveries_at_week_one": _median(first_week),
		"peak_queue": _median(busiest)}))


func _median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	values.sort()
	return (values[(values.size() - 1) >> 1] + values[values.size() >> 1]) * 0.5


func _extend(sim: Simulation, station: Station, expand: bool) -> void:
	var net := sim.network
	if net.lines.is_empty():
		net.create_line().add_stop(station)
		net.touch()
		return
	var choice: MetroLine
	var start := false
	var best := INF
	var flips := {}
	for line in net.lines:
		for prepend in [false, true]:
			if prepend and not expand:
				continue
			var a: Station = station if prepend else line.stops.back()
			var b: Station = line.stops.front() if prepend else station
			var cost := a.pos.distance_to(b.pos) + line.geometry.total_length * 0.6
			if cost >= best:
				continue
			var trial := line.stops.duplicate()
			trial.insert(0 if prepend else trial.size(), station)
			var budget := net.available_works(line)
			var plan := net.plan_direct(trial, false, line.bend_flips, budget, [0 if prepend else trial.size() - 2])
			if plan.allowed(budget):
				choice = line
				best = cost
				start = prepend
				flips = plan.flips
	var hub: Station
	if expand and net.available_lines() > 0 and sim.inventory_trains > 0:
		for other in net.stations:
			if other.line_ids.is_empty():
				continue
			var cost := other.pos.distance_to(station.pos) + 300.0
			if cost >= best:
				continue
			var budget := net.available_works()
			var plan := net.plan_direct([other, station], false, {}, budget, [0])
			if plan.allowed(budget):
				hub = other
				best = cost
				flips = plan.flips
	if hub != null:
		choice = net.create_line()
		choice.add_stop(hub)
		start = false
	if choice != null:
		choice.bend_flips = flips
		if start:
			choice.prepend_stop(station)
		else:
			choice.add_stop(station)
		net.touch()
		sim.on_line_edited(choice)
