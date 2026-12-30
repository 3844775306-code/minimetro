extends SceneTree
## godot --headless --path . --script res://tools/city_lab.gd -- --seeds=30
## 逐城验证首发三站有可行路线、拉远后仍有空间扩建，以及管理模式可铺满四十站。
var failures := 0


func _initialize() -> void:
	var seeds := 30
	var selected := "all"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			seeds = clampi(int(arg.trim_prefix("--seeds=")), 1, 1000)
		elif arg.begins_with("--city="):
			selected = arg.trim_prefix("--city=")
	var requested := selected.split(",")
	for city in CityMaps.all():
		if not city.is_custom and (selected == "all" or city.id in requested):
			_check_city(city, seeds)
			requested.erase(city.id)
	if selected != "all":
		for id in requested:
			_issue(id, 0, "unknown city")
	print("CITY LAB: %d failures" % failures)
	quit(1 if failures else 0)


func _check_city(city: CityMap, seeds: int) -> void:
	var valid_trio := 0
	var full := 0
	var managers := 0
	var lowest := 60
	var delayed := 0
	for n in seeds:
		var level := LevelData.new()
		city.configure(level)
		var rng := RandomNumberGenerator.new()
		rng.seed = n + 1
		var net := MetroNetwork.new(level)
		var sim := Simulation.new(net, level, rng)
		sim.spawner.spawn_rect = sim.spawn_world_rect()
		sim.spawner.spawn_starting_trio(net)
		if net.stations.size() == 3 and _connectable(net):
			valid_trio += 1
		else:
			_issue(city.id, n + 1, "opening")
		var attempts := 0
		while net.stations.size() < level.max_stations and attempts < 95:
			sim.spawner.spawn_rect = sim.spawn_world_rect()
			var st := sim.spawner.try_spawn(net)
			if st != null and not sim.spawner.spawn_rect.grow(0.2).has_point(st.pos):
				_issue(city.id, n + 1, "station outside visible area")
			attempts += 1
		if net.stations.size() == level.max_stations:
			full += 1
		else:
			_issue(city.id, n + 1, "expansion to %d" % net.stations.size())
		lowest = mini(lowest, net.stations.size())
		delayed += attempts - (net.stations.size() - 3)
		_validate(net, n + 1)
		level.manager_mode = true
		level.no_station_spawn = true
		level.station_margin = 150.0
		level.start_bridges = 5
		level.start_tunnels = 0 if level.mountain_zones.is_empty() else 4
		rng.seed = n + 1
		var fixed := MetroNetwork.new(level)
		var manager := Simulation.new(fixed, level, rng)
		manager.spawner.spawn_rect = manager.spawn_world_rect()
		manager.spawner.spawn_manager_layout(fixed)
		if fixed.stations.size() == 40:
			managers += 1
		else:
			_issue(city.id, n + 1, "manager")
		_validate(fixed, n + 1)
	print("CITY %s: %d/%d starts, %d full, min=%d, extra spawn attempts=%d, %d managers" % [
		city.id, valid_trio, seeds, full, lowest, delayed, managers])


func _issue(id: String, seed_value: int, reason: String) -> void:
	if failures < 15:
		print("FAIL %s seed=%d %s" % [id, seed_value, reason])
	failures += 1


func _validate(net: MetroNetwork, seed_value: int) -> void:
	var gap := net.level.station_min_distance
	for st in net.stations:
		if not net.station_site_clear(st.pos):
			_issue(net.level.city_id, seed_value, "off land")
			return
		for other in net.stations:
			if st.id < other.id and st.pos.distance_to(other.pos) < gap - 0.01:
				_issue(net.level.city_id, seed_value, "spacing")
				return


func _connectable(net: MetroNetwork) -> bool:
	for i in 3:
		for step in [-1, 1]:
			var route: Array[Station] = [net.stations[i], net.stations[posmod(i + step, 3)],
				net.stations[posmod(i + 2 * step, 3)]]
			if net.route_survey(route, false, {}).allowed(net.available_works()):
				return true
	return false
