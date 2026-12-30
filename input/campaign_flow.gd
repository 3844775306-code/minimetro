extends RefCounted
## 主菜单和运营共用一个战役面板。每城一个续局、三个开局节点，各有双副本。
const Book := preload("res://data/campaigns.gd")
var m
var _warning := ""


func _init(main: Node) -> void:
	m = main


func select_city() -> void:
	m.hud.campaign.open(m.hud.menu_cities[m.hud.city_index].id)


func start(restored: bool) -> void:
	var sim: Simulation = m.simulation
	Game.paused = true
	m.hud.paused = true
	m.camera.zoom = Vector2.ONE
	sim.current_camera_zoom = 1.0
	if not restored:
		sim.story.open(sim, 0)
		_store(true)
	else:
		_store(false)
	show()


func _store(node: bool) -> void:
	var sim: Simulation = m.simulation
	m._record_build()
	var data := NetworkCheckpoint.capture(sim, Game.config, Game.city, Game.run_seed, Game.speed)
	var saved := NetworkCheckpoint.write_slot(Book.slot(Game.city_id), data)
	if node:
		saved = NetworkCheckpoint.write_slot(Book.slot(Game.city_id, sim.story.phase), data) and saved
	if not saved:
		_warning = Loc.t("无法保存。请检查存储空间和存档版本。", "Save failed. Check storage and save version.")


func _show_warning() -> void:
	if _warning != "":
		m.hud.campaign.feedback = _warning
		_warning = ""


func show() -> void:
	var sim: Simulation = m.simulation
	if sim == null or sim.story == null or m.hud.campaign.active:
		return
	m._cancel_unfinished_edit()
	sim.story.refresh(sim)
	var state := sim.story.status
	if state in ["won", "clear"]:
		var history: Dictionary = Save.get_setting("campaigns", {}).duplicate()
		history[Game.city_id] = maxi(int(history.get(Game.city_id, 0)), sim.story.phase + 1)
		Save.set_setting("campaigns", history)
		_store(false)
		Audio.play("deliver")
	elif state == "lost":
		Audio.play("gameover")
	elif state == "choice":
		_store(false)
	m.hud.campaign.open(Game.city_id, sim, not Game.paused)
	_show_warning()
	Game.paused = true
	m.hud.paused = true
	m.editor.set_process_unhandled_input(false)


func _launch(id: String, data := {}) -> void:
	m.hud.city_index = CityMaps.index_of(id)
	Game.resume_data = data
	if m.hud.mode_menu:
		m._choose_config(RunConfig.campaign())
	else:
		Game.pending_config = RunConfig.campaign()
		Game.pending_city = id
		m.get_tree().reload_current_scene()


func input(event: InputEvent) -> void:
	var panel = m.hud.campaign
	var action: String = panel.input(event)
	if action.is_empty():
		return
	Audio.play("click")
	var id: String = panel.city.id
	var sim: Simulation = m.simulation
	match action:
		"continue":
			_launch(id, panel.live)
		"start":
			_launch(id)
		"restore", "retry":
			var phase: int = panel.confirm if action == "restore" else sim.story.phase
			if panel.archive.has(phase) or phase == 0:
				_launch(id, panel.archive.get(phase, {}))
			else:
				panel.feedback = Loc.t("此节点不可用，请选择更早的一期。", "Checkpoint unavailable. Select an earlier period.")
		"menu":
			m._back_to_menu()
		"advance":
			sim.story.open(sim, sim.story.phase + 1)
			_store(true)
			panel.open(id, sim, false)
			_show_warning()
		"close", "normal", "quick":
			if action != "close" and not sim.story.respond(sim, action == "quick"):
				panel.feedback = Loc.t("金币不足", "Not enough coins")
				return
			panel.active = false
			if sim != null:
				Game.paused = not panel.resume
				m.hud.paused = Game.paused
				m.editor.set_process_unhandled_input(true)
