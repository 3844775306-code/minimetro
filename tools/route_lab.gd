extends SceneTree
## godot --headless --path . --script res://tools/route_lab.gd -- --seed=37 --samples=300
## 用实际城市 40 站布局复测布线。样本数按城市计算，工程库存轮换，所有时间只供比较。

const BUDGETS := [Vector2i.ZERO, Vector2i.ONE, Vector2i(5,4), Vector2i(5,0), Vector2i(0,4), Vector2i(2,1)]
var _samples := 300
var _seed := 37
var _failures := 0
var _total := 0
var _denied := 0
var _detours := 0
var _flipped := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--samples="):
			_samples = maxi(1, arg.get_slice("=", 1).to_int())
		elif arg.begins_with("--seed="):
			_seed = arg.get_slice("=", 1).to_int()
	for city in CityMaps.all():
		if not city.is_custom:
			_exercise(city)
	print("ROUTES %s  samples=%d  detours=%d  flips=%d  denied=%d  errors=%d" % [
		"PASSED" if _failures == 0 else "FAILED", _total, _detours, _flipped, _denied, _failures])
	quit(0 if _failures == 0 else 1)


func _exercise(city: CityMap) -> void:
	var level := LevelData.new()
	city.configure(level)
	level.development_mode = true
	level.manager_mode = true
	level.no_station_spawn = true
	level.station_margin = 150.0
	var net := MetroNetwork.new(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var sim := Simulation.new(net, level, rng)
	sim.current_camera_zoom = 1.0
	sim.spawner.spawn_rect = sim.spawn_world_rect()
	sim.spawner.spawn_manager_layout(net, 40, level.station_shape_weights)
	if net.stations.size() < 40:
		push_error("Incomplete station layout " + city.id)
		_failures += 1
		return
	var times := PackedInt64Array()
	var detours := _detours
	var denied := _denied
	for k in _samples:
		var a := net.stations[rng.randi_range(0,39)]
		var b := net.stations[(a.id + rng.randi_range(1,39)) % 40]
		var budget: Vector2i = BUDGETS[k % BUDGETS.size()]
		var start := Time.get_ticks_usec()
		var plan := net.plan_route([a,b], false, {}, budget, [0])
		times.append(Time.get_ticks_usec() - start)
		_total += 1
		var error := _check(net, a, b, budget, plan)
		if not error.is_empty():
			_failures += 1
			push_error("%s %d>%d %s %s" % [city.id, a.id, b.id, budget, error])
	times.sort()
	print("%s  detours=%d  denied=%d  p95=%d us" % [city.id, _detours-detours, _denied-denied,
		times[ceili(0.95 * times.size())-1]])


func _check(net: MetroNetwork, a: Station, b: Station, budget: Vector2i, plan: TerrainSurvey) -> String:
	if not plan.allowed(budget):
		_denied += 1
		return "missing explanation" if plan.obstruction(net.level, budget).is_empty() else ""
	var line := MetroLine.new()
	line.stops = [a,b]
	line.set_routing(plan)
	line.rebuild()
	if line.geometry.points != plan.path.points or line.geometry.stop_offsets.size() != 2:
		return "preview mismatch"
	if not plan.detours.is_empty():
		_detours += 1
		if not net.plan_route([b,a], false, {}, budget, [0]).allowed(budget):
			return "reverse unavailable"
	elif plan.rerouted:
		_flipped += 1
	var raw := LineGeometry.octilinear_route(line.stops, line.bend_flips, false, PackedInt32Array(), line.detours)
	if not LineGeometry.is_octilinear(raw):
		return "off-axis"
	# 独立沿线抽样，不使用规划器的格子或裁剪结果判定地形类型。
	var pos := 3.0
	while pos < line.geometry.total_length:
		var point := line.geometry.sample(pos).origin
		var water := net.is_point_in_water(point)
		var mountain := not water and net.is_mountain(point)
		if net.restricted_at(point) >= 0:
			return "restricted area at " + str(point)
		if not _matches(plan.water, pos, water) or not _matches(plan.tunnels, pos, mountain):
			return "crossing mismatch at " + str(point)
		pos += 8.0
	return ""


func _matches(spans: Array[Vector2], pos: float, inside: bool) -> bool:
	for span in spans:
		if absf(pos-span.x) < TerrainSurvey.EPS or absf(pos-span.y) < TerrainSurvey.EPS:
			return true
		if pos > span.x and pos < span.y:
			return inside
	return not inside
