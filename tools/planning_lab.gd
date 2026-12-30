extends SceneTree
## godot --headless --path . --script res://tools/planning_lab.gd -- --samples=24 --seed=71
## 在真实城市中枚举小规模候选组合，对照整线动态规划的三种结果。
const Planner := preload("res://model/route_planner.gd")
const Work := preload("res://data/workshop.gd")
const BUDGETS := [Vector2i(5,4), Vector2i(1,1), Vector2i.ZERO, Vector2i(8,0),
	Vector2i(0,3), Vector2i(3,2)]
var checked := 0
var denied := 0
var examined := 0
var errors := 0
var distinct := 0
var _best := Vector3(INF, INF, INF)


func _initialize() -> void:
	var samples := 24
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--samples="):
			samples = maxi(1, arg.get_slice("=", 1).to_int())
		if arg.begins_with("--seed="):
			rng.seed = arg.get_slice("=", 1).to_int()
	for city in CityMaps.all():
		if city.is_custom:
			continue
		var net := MetroNetwork.new(Work.terrain(city.id))
		for pt in Work.generate(city.id, 40, 710):
			net.add_station(Vector2(pt[0], pt[1]), pt[2])
		var planner := Planner.new(net)
		var times := PackedInt64Array()
		for k in samples:
			var loop := k % 4 == 0
			var stops: Array[Station] = []
			while stops.size() < (3 if loop else 4):
				var s := net.stations[rng.randi_range(0, net.stations.size()-1)]
				if not stops.has(s):
					stops.append(s)
			var budget: Vector2i = BUDGETS[k % BUDGETS.size()]
			var start := Time.get_ticks_usec()
			var plans := planner.compare(stops, loop, {}, {}, budget, range(3))
			times.append(Time.get_ticks_usec() - start)
			_best = Vector3(INF, INF, INF)
			_enumerate(planner, stops, loop, budget, 0, {}, {})
			var issue := _check(net, plans, stops, loop, budget)
			if issue != "":
				errors += 1
				if errors <= 10:
					push_error("%s  case=%d  %s  %s" % [city.id, k, budget, issue])
			checked += 1
		times.sort()
		print("%s  median=%d us  p95=%d us" % [city.id, times[samples / 2], times[ceili(samples*0.95)-1]])
	print("PLANS %s cases=%d legal_combinations=%d denied=%d different=%d errors=%d" % [
		"PASSED" if errors == 0 else "FAILED", checked, examined, denied, distinct, errors])
	quit(0 if errors == 0 else 1)


func _measure(survey: TerrainSurvey, level: LevelData) -> Vector3:
	return Vector3(survey.path.total_length, survey.water.size() + survey.tunnels.size(),
		Routing.journey_seconds(Routing.leg_seconds(survey.path, level, survey)))


func _enumerate(planner: Planner, stations: Array[Station], loop: bool, budget: Vector2i,
		i: int, flips: Dictionary, detours: Dictionary) -> void:
	if i == 3:
		var survey := planner.net.route_survey(stations, loop, flips, detours)
		if survey.allowed(budget):
			examined += 1
			_best = _best.min(_measure(survey, planner.net.level))
		return
	for opt in planner._choices(stations[i], stations[(i+1) % stations.size()], budget):
		_enumerate(planner, stations, loop, budget, i + 1, flips.merged(opt.survey.flips), detours.merged(opt.survey.detours))


func _check(net: MetroNetwork, plans: Array[TerrainSurvey], stops: Array[Station], loop: bool, budget: Vector2i) -> String:
	if plans.is_empty():
		denied += 1
		return "missed valid route" if is_finite(_best.x) else ""
	if plans.size() != 3:
		return "missing option"
	if plans[0].path.points != plans[1].path.points or plans[1].path.points != plans[2].path.points:
		distinct += 1
	for i in 3:
		var plan := plans[i]
		if not plan.allowed(budget):
			return "over budget"
		var route := MetroLine.new()
		route.stops = stops
		route.is_loop = loop
		route.set_routing(plan)
		route.rebuild()
		if plan.path.points != route.geometry.points or route.geometry.stop_offsets.size() != stops.size():
			return "preview mismatch"
		var raw := LineGeometry.octilinear_route(stops, plan.flips, loop, PackedInt32Array(), plan.detours)
		if not LineGeometry.is_octilinear(raw):
			return "off-axis"
		var value := _measure(plan, net.level)
		if value[i] > _best[i] + [0.11, 0.0, 0.003][i]:
			return "policy=%d  best=%s  actual=%s" % [i, _best, value]
	return ""
