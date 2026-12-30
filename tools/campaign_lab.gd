extends SceneTree
## 离线发展模式长局。沿用真实开局、时钟、站点、票款与商店，定期做整局序列化对照。
## godot --headless --path . --script res://tools/campaign_lab.gd -- --city=all --weeks=6 --seed=71

var failures := 0
var adaptive := false
var mixed := false
var timetables := false
var drain_seconds := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		quit(2)
		return
	var city_id := "all"
	var weeks := 6
	var seed_value := 71
	for arg in OS.get_cmdline_user_args():
		match arg.get_slice("=", 0):
			"--dispatch": adaptive = true
			"--schedule":
				adaptive = true
				mixed = true
				timetables = true
			"--mixed":
				adaptive = true
				mixed = true
			"--drain": drain_seconds = clampi(int(arg.get_slice("=", 1)), 0, 3600)
			"--city": city_id = arg.get_slice("=", 1)
			"--weeks": weeks = clampi(int(arg.get_slice("=", 1)), 1, 20)
			"--seed": seed_value = int(arg.get_slice("=", 1))
	var cities := 0
	for city in CityMaps.all():
		if not city.is_custom and city_id in ["all", city.id]:
			_run_city(city, weeks, seed_value)
			cities += 1
	print("CAMPAIGN %d cities · %d failures" % [cities, failures])
	quit(0 if cities > 0 and failures == 0 else 1)


func _world(city: CityMap, seed_value: int) -> Simulation:
	var level := LevelData.new()
	city.configure(level)
	level.endless = true
	level.development_mode = true
	level.start_coins = 30
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return Simulation.new(MetroNetwork.new(level), level, rng)


func _run_city(city: CityMap, weeks: int, seed_value: int) -> void:
	var sim := _world(city, seed_value)
	var net := sim.network
	sim.spawner.spawn_rect = sim.spawn_world_rect()
	sim.spawner.spawn_starting_trio(net)
	var cfg := RunConfig.new("development", true)
	var replay: Simulation
	var checks := 0
	var express_seconds := 0
	var extra_seconds := 0
	var short_seconds := 0
	var peak_seconds := 0
	for second in range(weeks * 168 + 1):
		if second % 6 == 0:
			manage(sim, adaptive)
			if mixed:
				_plan_services(sim, second)
				if timetables and not _assign_schedules(sim):
					_fail(city, second, "invalid timetable")
					return
		var checkpoint := second % 24 in [2, 3, 10, 12, 13, 20] if mixed else second % 168 == 151
		if checkpoint:
			var copy := NetworkCheckpoint.capture(sim, cfg, city, seed_value, 1.0)
			var snapshot: Dictionary = bytes_to_var(var_to_bytes(copy))
			replay = _world(city, seed_value)
			if not NetworkCheckpoint.restore(replay, snapshot):
				_fail(city, second, "restore")
				return
		for i in 60:
			sim.tick(Simulation.STEP)
			if checkpoint:
				replay.tick(Simulation.STEP)
		if checkpoint:
			var expected := NetworkCheckpoint.capture(sim, cfg, city, seed_value, 1.0)
			var actual := NetworkCheckpoint.capture(replay, cfg, city, seed_value, 1.0)
			expected.erase("saved_at")
			actual.erase("saved_at")
			for key in expected:
				if expected[key] != actual[key]:
					_fail(city, second, "resume mismatch " + key)
					return
			checks += 1
		if mixed:
			for line in net.lines:
				for train in line.trains:
					if line.limited(train):
						express_seconds += 1
					if train.peak_extra:
						extra_seconds += 1
					if train.duty:
						peak_seconds += 1
					if train.section != Train.FULL:
						short_seconds += 1
		var issue := _integrity(sim)
		if issue != "":
			_fail(city, second, issue)
			return
	if weeks >= 6 and net.stations.size() < sim.level.max_stations:
		_fail(city, weeks * 168, "growth")
	var disconnected := 0
	for st in net.stations:
		if st.line_ids.is_empty():
			disconnected += 1
	print("CAMPAIGN %s · %d stops · %d unlinked · %d routes · works %s · %d trips · %d waiting · %d coins · %d snapshots" % [
		city.id, net.stations.size(), disconnected, net.lines.size(), str(net.used_works()),
		sim.delivered, net.total_waiting(), sim.coins, checks])
	if mixed:
		print("MIX %s · %d rapid train-seconds · %d extra train-seconds" % [city.id, express_seconds, extra_seconds])
	if timetables:
		print("TIMETABLE %s · %d short · %d directional train-seconds" % [city.id, short_seconds, peak_seconds])
	if drain_seconds > 0:
		sim.auto_spawn = false
		var before := sim.delivered
		for second in drain_seconds:
			if sim.delivered == sim.ops.generated:
				break
			for i in 60:
				sim.tick(Simulation.STEP)
		var left := sim.ops.generated - sim.delivered
		print("DRAIN %s · %d served · %d left" % [city.id, sim.delivered - before, left])
		if left > 0 or _integrity(sim) != "":
			_fail(city, int(sim.elapsed), "residual queue or broken ledger")


## 混合运营对照。沿用同一采购和建线基线，预留临客，在高峰边界检查续局。
static func _plan_services(sim: Simulation, second: int) -> void:
	for line in sim.network.lines:
		if line.stops.size() < 4:
			continue
		sim.set_peak_service(line, true)
		if line.id % 2 == 0:
			sim.set_service(line, "rapid")
		else:
			sim.set_service(line, "custom")
			for i in range(1, line.stops.size(), 3):
				if not line.skip_ids.has(line.stops[i].id):
					sim.toggle_skip(line, line.stops[i])
	if second > 80 and sim.inventory_trains < 1 and sim.coins > sim.shop_price("train") + 28:
		sim.purchase("train")
	if second % 60 == 0 and sim.coins > 75:
		sim.upgrade_station(ServiceReport.busiest(sim.network), "capacity")


## 测试不同首末站的车辆共线运营。仍使用客流收入购买库存，未修改城市资源。
static func _assign_schedules(sim: Simulation) -> bool:
	for line in sim.network.lines:
		if line.stops.size() < 4:
			continue
		var plan := Simulation.Schedule.read(line)
		plan.headway = 1 + line.id % 3
		if not line.is_loop:
			plan.tide = 1 if line.id % 2 == 0 else -1
			if plan.sections.size() >= 2:
				plan.sections[plan.sections.keys()[0]] = Train.FULL
				plan.sections[plan.sections.keys()[-1]] = Vector2i(line.stops[1].id, line.stops[-2].id)
		if not Simulation.Schedule.apply(sim, plan):
			return false
	return true


func _fail(city: CityMap, second: int, reason: String) -> void:
	failures += 1
	print("FAIL %s at %ds · %s" % [city.id, second, reason])


func _integrity(sim: Simulation) -> String:
	var net := sim.network
	var accounted := net.total_waiting() + sim.delivered
	if sim.is_over or sim.week_pending or sim.ops.trips != sim.delivered:
		return "endless service interrupted or inconsistent score"
	var available := net.available_works()
	if available.x < 0 or available.y < 0 or net.lines.size() > sim.level.start_lines:
		return "route budget"
	var expected := sim.level.start_coins + sim.coins_earned + sim.ops.grants - sim.ops.spent - sim.ops.maintenance_paid
	if sim.coins != expected or sim.coins < 0 or sim.ops.history.size() > Operations.HISTORY:
		return "ledger"
	var owned := sim.level.start_trains + sim.level.start_express
	owned += int(sim.shop_purchases.get("train", 0)) + int(sim.shop_purchases.get("express", 0))
	if owned != sim.total_trains_owned():
		return "fleet"
	for line in net.lines:
		if net.line_survey(line).blocked_index >= 0:
			return "protected area"
		for train in line.trains:
			if not is_finite(train.dist) or train.riders.size() > train.capacity:
				return "vehicle state"
			if train.section != Train.FULL:
				var span := line.bounds(train.section)
				if line.is_loop or span.x < 0 or span.y <= span.x:
					return "invalid turnback"
			accounted += train.riders.size()
	return "" if sim.ops.generated == accounted else "rider count"


## 固定策略用于覆盖自然扩张和采购路径，结果不代表玩家能力。
static func manage(sim: Simulation, use_dispatch := false) -> void:
	var net := sim.network
	for st in net.stations:
		if not st.line_ids.is_empty():
			continue
		var neighbor: Station
		var connection: TerrainSurvey
		var distance := INF
		var free := net.available_works()
		for candidate in net.stations:
			if candidate == st or (candidate.line_ids.is_empty() and not net.lines.is_empty()):
				continue
			var base := candidate.pos.distance_to(st.pos)
			if base >= distance:
				continue
			var plan := net.plan_direct([candidate, st], false, {}, free, [0])
			if plan.blocked_index >= 0:
				continue
			var score := base + 125.0 * plan.cost().x + 165.0 * plan.cost().y
			if score < distance:
				connection = plan
				neighbor = candidate
				distance = score
		if neighbor == null:
			continue
		var line: MetroLine
		for id in neighbor.line_ids:
			var current := net.line_by_id(id)
			if line == null or current.length() < line.length():
				line = current
		var branch := line == null or (line.length() >= 5 and net.lines.size() < 9)
		if branch and net.available_lines() == 0:
			branch = sim.purchase("line")
		if branch and sim.inventory_trains == 0:
			branch = sim.purchase("train")
		var index := 1
		var delta := connection.cost()
		if not branch:
			if line == null:
				continue
			var previous := net.line_survey(line).cost()
			var best := INF
			for i in range(line.length() + 1):
				var trial := line.stops.duplicate()
				trial.insert(i, st)
				var changed := []
				var length := 0.0
				if i > 0:
					changed.append(i - 1)
					length += st.pos.distance_to(trial[i - 1].pos)
				if i + 1 < trial.size():
					changed.append(i)
					length += st.pos.distance_to(trial[i + 1].pos)
				if i > 0 and i + 1 < trial.size():
					length -= trial[i - 1].pos.distance_to(trial[i + 1].pos)
				var plan := net.plan_direct(trial, false, line.bend_flips, free + previous, changed)
				if plan.blocked_index >= 0:
					continue
				var extra := plan.cost() - previous
				var cost := length + float(extra.x) * 160.0 + float(extra.y) * 200.0
				if cost < best:
					best = cost
					index = i
					connection = plan
					delta = extra
			if best == INF:
				continue
		while net.available_bridges() < delta.x and sim.purchase("bridge"):
			pass
		while net.available_tunnels() < delta.y and sim.purchase("tunnel"):
			pass
		if net.available_bridges() < delta.x or net.available_tunnels() < delta.y:
			continue
		if sim.construction_delta(null if branch else line, connection) > sim.coins:
			continue
		if not branch and sim.city.alteration_limit(line, connection, sim.peak_direction()) != "":
			continue
		if branch:
			line = net.create_line()
			line.add_stop(neighbor)
		else:
			line.edit_legacy_geometry = line.geometry.clone()
			line.edit_legacy_stops = line.stops.duplicate()
			line.edit_legacy_flips = line.bend_flips.duplicate()
			line.edit_legacy_valid = true
		if not sim.build_track(line, connection):
			if branch:
				net.remove_line(line)
			continue
		line.insert_stop(index, st)
		net.touch()
		sim.on_line_edited(line)
		sim._auto_assign_new_lines()
	if use_dispatch:
		_dispatch(sim)
		return
	var busy := ServiceReport.busiest(net)
	if busy == null or busy.waiting.size() < 4 or busy.line_ids.is_empty():
		return
	if busy.capacity == 6 and (sim.inventory_interchanges > 0 or sim.purchase("interchange")):
		sim.place_interchange(busy)
	var line := net.line_by_id(busy.line_ids[0])
	if line.trains.size() < 3:
		if sim.inventory_high_speed > 0:
			sim.place_train(line, busy.pos, true)
		elif sim.inventory_trains > 0 or sim.purchase("train"):
			sim.place_train(line, busy.pos)
	elif sim.inventory_carriages > 0 or sim.purchase("carriage"):
		sim.place_carriage(busy.pos)


## 可选对照组。保持相同的建线策略，用实际乘客的候选线路而非首条线调度。
## 普通策略继续保留，以比较乘客积压与收支，不能依赖额外发放测试资源。
static func _dispatch(sim: Simulation) -> void:
	var net := sim.network
	if net.total_waiting() < 4 or net.lines.is_empty():
		return
	var waiting := {}
	var needs := {}
	for st in net.stations:
		var routes := {}
		for person in st.waiting:
			var key := person.route_key()
			if not routes.has(key):
				routes[key] = sim.routing.next_for(st.id, key).get("line", -1)
			var id: int = routes[key]
			if id < 0:
				continue
			waiting[id] = int(waiting.get(id, 0)) + 1
			if not needs.has(id) or needs[id].waiting.size() < st.waiting.size():
				needs[id] = st
	var best := 0.0
	var selected: MetroLine
	for line in net.lines:
		var seats := 0
		for train in line.trains:
			seats += train.capacity
		var circuit := line.geometry.total_length / Train.MAX_SPEED + line.length() * Routing.STOP_SECONDS
		var pressure := float(waiting.get(line.id, 0)) * circuit / maxi(1, seats)
		if pressure > best:
			best = pressure
			selected = line
	if selected == null or best < 3.0:
		return
	var hot: Station = needs[selected.id]
	if hot.waiting.size() >= hot.capacity and sim.coins > 40:
		if hot.platforms < 2:
			sim.upgrade_station(hot, "platform")
		elif hot.transfer_level < 1:
			sim.upgrade_station(hot, "transfer")
		elif not hot.is_hub() and (sim.inventory_interchanges > 0 or sim.purchase("interchange")):
			sim.place_interchange(hot)
	var count := selected.trains.size()
	if count < clampi(ceili(selected.geometry.total_length / 780.0), 2, 7):
		var pos := sim._peak_origin(selected).pos
		if sim.inventory_high_speed > 0 and sim.place_train(selected, pos, true):
			return
		if sim.inventory_trains > 0 or (sim.coins >= sim.shop_price("train") + 8 and sim.purchase("train")):
			sim.place_train(selected, pos)
			return
	var coach: Train
	for train in selected.trains:
		if train.carriages < sim.level.max_carriages and (coach == null or coach.capacity > train.capacity):
			coach = train
	if coach != null and (sim.inventory_carriages > 0 or (sim.coins >= sim.shop_price("carriage") + 8 and sim.purchase("carriage"))):
		sim.place_carriage(coach.visible_track(selected).sample(coach.dist).origin)
