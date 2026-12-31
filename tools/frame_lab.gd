extends SceneTree
## 真实窗口的帧间隔基准。用同一份脚本分别启动两个检出目录，禁止将结果当作硬件无关的保证。
## --disable-vsync --fixed-fps 60 --resolution 1280x720 --script res://tools/frame_lab.gd -- --frames=600 --reduced
const Workshop := preload("res://data/workshop.gd")
const SEED := 8071
const WARMUP := 120
const RIDERS := 9
const STOPS := 60

var reduced := false
var frames := 600
var out_path := ""
var screenshot := ""


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--reduced":
			reduced = true
		if arg.begins_with("--frames="):
			frames = clampi(arg.trim_prefix("--frames=").to_int(), 60, 5000)
		if arg.begins_with("--raw="):
			out_path = arg.trim_prefix("--raw=")
		if arg.begins_with("--still="):
			screenshot = arg.trim_prefix("--still=")
	call_deferred("_run")


func _populate(sim: Simulation) -> bool:
	var net := sim.network
	if net.stations.size() != STOPS or not sim.level.sandbox:
		return false
	sim.auto_assign_lines = false
	sim.auto_spawn = false
	sim.city.events.enabled = false
	var stops := net.stations.duplicate()
	stops.sort_custom(func(a,b): return a.pos.y < b.pos.y if a.pos.y != b.pos.y else a.id < b.id)
	# 六条横线与四条联络线。站点、车辆、换乘与客流均由实际游戏系统更新与绘制。
	for i in 6:
		var row := stops.slice(i*10,i*10+10)
		row.sort_custom(func(a,b): return a.pos.x < b.pos.x if a.pos.x != b.pos.x else a.id < b.id)
		for j in 10:
			stops[i*10+j] = row[j]
	for i in 10:
		var line := net.create_line()
		if line == null:
			return false
		for j in (10 if i < 6 else 6):
			line.add_stop(stops[i*10+j if i<6 else j*10+(i-6)*3])
		net.touch()
		for k in 3:
			var at := line.geometry.sample(line.geometry.total_length*k/3.0).origin
			sim.place_train(line,at,k==1)
			if line.trains.size()!=k+1:
				return false
			line.trains.back().carriages = k%2
			line.trains.back().refresh_capacity()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for st in net.stations:
		for i in RIDERS:
			var to := net.stations[(st.id+rng.randi_range(1,STOPS-1))%STOPS]
			var rider := Passenger.new(to.shape,0,st.pos)
			if i%3==0 or to.shape==st.shape:
				rider.destination_id = to.id
			st.waiting.append(rider)
	return true


func _run() -> void:
	if root.get_node("Cloud").is_remote():
		print("Please use an offline profile.")
		quit(2)
		return
	var save := root.get_node("Save")
	var game := root.get_node("Game")
	var prefix := "user://frame_lab_%d_" % OS.get_process_id()
	NetworkCheckpoint.slot_prefix = prefix
	save.profile_path = prefix+"profile.json"
	save.profile = Profile.new()
	save.profile.settings.show_tips = false
	# 切到别的窗口不应令基准局停表，不能把静态画面的帧耗混入对比。
	save.profile.settings.pause_on_blur = false
	save.profile.settings.language = "zh"
	save.profile.settings.reduce_motion = reduced
	save.profile.settings.submit_scores = false
	save.apply_settings()
	game.intro_played = true
	game.pending_seed = SEED
	game.pending_config = RunConfig.from_key("sandbox")
	game.design = Workshop.create("wuhan",false)
	game.design.stops = Workshop.generate("wuhan",STOPS,17)
	change_scene_to_file("res://main.tscn")
	await scene_changed
	var sim: Simulation = current_scene.simulation
	if sim == null or not _populate(sim):
		print("Cannot create the reference network.")
		quit(1)
		return
	game.paused = false
	var began := sim.elapsed
	var samples := PackedInt64Array()
	for i in WARMUP:
		await process_frame
	var last := Time.get_ticks_usec()
	for i in frames:
		await process_frame
		var now := Time.get_ticks_usec()
		samples.append(now-last)
		last = now
	var ordered := samples.duplicate()
	ordered.sort()
	var riding := 0
	var positions := PackedInt32Array()
	for line in sim.network.lines:
		for train in line.trains:
			riding += train.riders.size()
			positions.append(roundi(train.dist * 100))
	var steps := roundi((sim.elapsed-began)/Simulation.STEP)
	var live := DisplayServer.get_name()!="headless"
	var result := {
		"display":DisplayServer.get_name(), "size":str(root.size), "reduced":reduced,
		"gpu":RenderingServer.get_video_adapter_name() if live else "headless",
		"driver":RenderingServer.get_current_rendering_method() if live else "headless",
		"warmup":WARMUP, "samples":frames, "steps":steps, "stops":sim.network.stations.size(),
		"lines":sim.network.lines.size(), "trains":sim.network.train_count(), "delivered":sim.delivered,
		"waiting":sim.network.total_waiting(), "riding":riding, "positions":hash(positions),
		"median_ms":ordered[ceili(frames*0.5)-1]/1000.0, "p95_ms":ordered[ceili(frames*0.95)-1]/1000.0,
		"p99_ms":ordered[ceili(frames*0.99)-1]/1000.0, "max_ms":ordered[-1]/1000.0,
		"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects":Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	}
	print("FRAME_LAB ",JSON.stringify(result))
	var ok := sim.delivered+sim.network.total_waiting()+riding == RIDERS*STOPS and not sim.is_over
	# scene_changed 相对第一帧可能相差一步。对比脚本还会逐次核对精确步数和终点。
	if absi(steps-WARMUP-frames) > 1 or game.paused:
		print("FAIL simulation stopped or diverged. Run with --fixed-fps 60.")
		ok = false
	if out_path!="":
		var file := FileAccess.open(out_path,FileAccess.WRITE)
		if file == null:
			ok = false
		else:
			result.frame_us = Array(samples)
			file.store_string(JSON.stringify(result))
			file.close()
	if screenshot!="" and live:
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(screenshot)!=OK:
			ok = false
	var audio := root.get_node("Audio")
	if audio.has_method("finish"):
		await audio.finish()
	else:
		audio.shutdown()
		await create_timer(0.3).timeout
	quit(0 if ok else 1)
