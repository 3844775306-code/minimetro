extends SceneTree
## 有图形窗口的关闭测试。用独立档案和 Dummy 驱动，走窗口请求关闭的完整保存路径。
var started := 0
var sent := false
var written := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless" or root.get_node("Cloud").is_remote() or AudioServer.get_driver_name() != "Dummy":
		print("Desktop exit checks require an offline window and --audio-driver Dummy.")
		quit(2)
		return
	var game := root.get_node("Game")
	var save := root.get_node("Save")
	var audio := root.get_node("Audio")
	var prefix := "user://exit_%d_%d_" % [OS.get_process_id(),Time.get_ticks_usec()]
	NetworkCheckpoint.slot_prefix = prefix
	save.profile_path = prefix + "profile.json"
	save.profile = Profile.new()
	save.profile.settings.submit_scores = false
	save.apply_settings()
	game.intro_played = true
	game.pending_seed = 37
	game.pending_config = RunConfig.from_key("development")
	game.pending_city = "wuhan"
	change_scene_to_file("res://main.tscn")
	await scene_changed
	for _frame in 10:
		await process_frame
	if auto_accept_quit or not current_scene._can_save() or audio._layers.size() != 3 \
			or not NetworkCheckpoint.load_slot("auto").is_empty():
		print("FAIL no active development game, audio or clean save directory")
		quit(1)
		return
	audio.play("stamp")
	audio.play("focus")
	await process_frame
	started = Time.get_ticks_msec()
	sent = true
	root.close_requested.emit()
	var from_signal: int = NetworkCheckpoint.load_slot("auto").get("generation", 0)
	current_scene.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	var generation: int = NetworkCheckpoint.load_slot("auto").get("generation", 0)
	root.close_requested.emit()
	written = from_signal == 1 and generation == 1 and NetworkCheckpoint.load_slot("auto").get("generation", 0) == generation
	print("EXIT_REQUEST written=", written, " closing=", game._closing)
	if not written or not game._closing:
		print("FAIL close must save before audio cleanup")
		quit(1)
		return
	await create_timer(8.0).timeout
	print("FAIL application did not close")
	quit(1)


func _finalize() -> void:
	if sent and written:
		print("DESKTOP EXIT PASSED ",Time.get_ticks_msec()-started," ms")
