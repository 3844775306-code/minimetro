extends SceneTree
## 固定负载本地基准。计时与结果都输出，禁止把机器速度写成测试断言。
## godot --headless --path . --script res://tools/performance_lab.gd -- --ticks=1800 --queue=80
var ticks := 1800
var per_station := 80
var trains_per_line := 3
var repeat := 1


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ticks="):
			ticks = clampi(arg.get_slice("=", 1).to_int(), 60, 60000)
		if arg.begins_with("--queue="):
			per_station = clampi(arg.get_slice("=", 1).to_int(), 1, 500)
		if arg.begins_with("--fleet="):
			trains_per_line = clampi(arg.get_slice("=", 1).to_int(), 1, 12)
		if arg.begins_with("--repeat="):
			repeat = clampi(arg.get_slice("=", 1).to_int(), 1, 10)
	call_deferred("_run")


func _setup() -> Simulation:
	var level := LevelData.new()
	level.endless = true
	level.sandbox = true
	level.start_express = 200
	level.no_station_spawn = true
	level.manager_mode = true
	level.rivers.clear()
	level.start_trains = 200
	level.start_lines = 16
	var rng := RandomNumberGenerator.new()
	rng.seed = 8071
	var net := MetroNetwork.new(level)
	var sim := Simulation.new(net, level, rng)
	sim.auto_assign_lines = false
	sim.auto_spawn = false
	sim.city.events.enabled = false
	for i in 60:
		net.add_station(Vector2(248 + i % 10 * 210, 243 + i / 10 * 147), (i * 7 + i / 10) % 12)
	for i in 16:
		var line := net.create_line()
		for j in (10 if i < 6 else 6):
			line.add_stop(net.stations[i * 10 + j if i < 6 else j * 10 + i - 6])
		net.touch()
		for k in trains_per_line:
			var pos := line.geometry.sample(line.geometry.total_length * k / trains_per_line).origin
			sim.place_train(line, pos, k == 1)
			line.trains.back().carriages = k % 3
			line.trains.back().refresh_capacity()
	for st in net.stations:
		for i in per_station:
			var to := net.stations[(st.id + rng.randi_range(1, 59)) % 60]
			var rider := Passenger.new(to.shape, 0, st.pos)
			if i % 3 == 0 or to.shape == st.shape:
				rider.destination_id = to.id
			st.waiting.append(rider)
	return sim


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		quit(2)
		return
	for test in repeat:
		var sim := _setup()
		var times := PackedInt64Array()
		var start := Time.get_ticks_usec()
		for i in ticks:
			var before := Time.get_ticks_usec()
			sim.tick(1.0 / 60.0)
			times.append(Time.get_ticks_usec() - before)
		var us := Time.get_ticks_usec() - start
		var riding := 0
		var positions := PackedInt32Array()
		for line in sim.network.lines:
			for train in line.trains:
				riding += train.riders.size()
				positions.append(roundi(train.dist * 100))
		var waiting := sim.network.total_waiting()
		times.sort()
		print("BENCH stations=60 lines=16 trains=%d riders=%d ticks=%d ms=%.1f median_us=%d p95_us=%d p99_us=%d max_us=%d" % [
			sim.network.train_count(), per_station * 60, ticks, us / 1000.0, times[ticks / 2],
			times[int(ticks * 0.95)], times[int(ticks * 0.99)], times[-1]])
		print("RESULT delivered=%d waiting=%d riding=%d boarded=%d transfers=%d positions=%s" % [
			sim.delivered, waiting, riding, sim.ops.boardings, sim.ops.transfers, str(hash(positions))])
		if sim.is_over or sim.week_pending or sim.network.train_count() != 16 * trains_per_line or sim.delivered + waiting + riding != per_station * 60:
			push_error("Rider accounting mismatch")
			quit(1)
			return
	quit(0)
