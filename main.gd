extends Node2D
## 入口：装配世界与 UI、驱动模拟、处理模式/设置/存档事件、截图与冒烟 CLI。
##
## 命令行参数（放在 `--` 之后）：
##   --demo            确定性布局 + 3 条线路 + 预置乘客（截图/演示用）
##   --pose=draft|insert|riders|interchange|pick|overload|gameover|week|settings|menu|intro
##   --mode=classic|endless|daily   直接以指定模式开局（跳过模式菜单）
##   --seed=12345      指定随机种子
##   --smoke=600       无渲染跑 N 个 tick 后打印状态并退出
##   --shot=<path>     渲染若干帧后把截图写到指定路径并退出
## 不带任何参数启动时显示模式选择菜单。

const PAPER_GRAIN := preload("res://art/shaders/paper_grain.gdshader")

var campaign := preload("res://input/campaign_flow.gd").new(self)
var network: MetroNetwork = null
var level: LevelData = null
var simulation: Simulation = null

var map_view: MapView = null
var line_layer: LineLayer = null
var legacy_line_layer: LegacyLineLayer = null
var bridge_layer: BridgeLayer = null
var river_dash_layer: RiverDashLayer = null
var relocation_ghost_layer: RelocationGhostLayer = null
var near_line_layer: NearLineMarkerLayer = null
var train_layer: TrainLayer = null
var station_layer: StationLayer = null
var passenger_layer: PassengerLayer = null
var fx_layer: FxLayer = null
var editor: LineEditor = null
var heat_layer := preload("res://view/flow_heat.gd").new()
var hud: Hud = null
var account := preload("res://ui/account_panel.gd").new()
var bulletin := preload("res://ui/dispatch_panel.gd").new()
var _event_best := 0
const Dispatch := preload("res://data/live_dispatch.gd")
var camera: Camera2D = null
var _shot_path := ""
var _shot_delay := 0.45
const Milestones := preload("res://sim/milestones.gd")
var _demo := false
var _pose := ""
var _seed := 0
var _smoke_ticks := -1
var _mode_arg := -1
var _menu_mode := false
var _lang_arg := ""
var _city_arg := ""
var _open_arg := ""
var _name_edit_arg := false
var _cloud_post_test := false
## 结束演出：先把镜头拉近到爆仓车站，再显示结算面板
var _ending_focus := false
var _ending_timer := 0.0
var _ending_overlay_shown := false
var _ending_station: Station = null
var _ending_score := 0
var _ending_best := 0
var _ending_can_restart := true
var _tutorial: TutorialController = null
var _tutorial_station_a: Station = null
var _tutorial_station_b: Station = null
var _tutorial_station_c: Station = null
var _tutorial_upgrade_offered := false
var _daily_name_pending := false
var _result_recorded := false
var _settings_resume := false
var _line_resume := false
var _reports_resume := false
var _next_auto_save := 60.0
var _restoring := false
var _auto_error := false
var _mix_timer := 0.0
var _skip_onboarding := false
var _force_onboarding := false
## 打开商店前是否处于暂停；关闭商店后恢复
var _shop_resume_after_close := false


const Gestures := preload("res://input/map_gestures.gd")
var gestures := Gestures.new()
var _emulation := true
var _closing := false


func _exit_tree() -> void:
	gestures.cancel()
	Input.emulate_mouse_from_touch = _emulation


func _ready() -> void:
	_emulation = Input.emulate_mouse_from_touch
	Input.emulate_mouse_from_touch = false
	if not Game.launch_parsed:
		_parse_args()
		Game.launch_parsed = true
	if _lang_arg in ["en", "zh"]:
		if OS.has_feature("web") and Save.get_setting("language", "zh") != _lang_arg:
			Save.set_setting("language", _lang_arg)
		Loc.set_language(_lang_arg)
	_resolve_run()
	_build_world()
	_build_ui()
	get_viewport().size_changed.connect(_viewport_changed)
	get_window().close_requested.connect(_prepare_close)
	if _menu_mode:
		if not Game.draft_before_resume.is_empty():
			Game.design = Game.draft_before_resume
			Game.draft_before_resume = {}
		hud.menu_cities = CityMaps.all()
		hud.city_index = CityMaps.index_of(Game.city_id)
		hud.menu_config = Game.menu_choice.duplicate_config()
		hud.departures.page = Game.menu_page
		if Game.menu_page == "community":
			hud.departures.page = ""
			Game.design = Game.saved_draft
			Game.saved_draft = {}
			hud.community.open(Game.community_id)
			Game.community_id = ""
		if Game.menu_page == "bulletin":
			hud.departures.page = ""
			_open_bulletin.call_deferred()
		if Game.menu_page == "campaign":
			hud.departures.page = ""
			campaign.select_city()
		if Game.menu_page == "workshop":
			_open_workshop()
		hud.departures.select_puzzle(Game.puzzle_index)
		Game.menu_page = ""
		hud.departures.reload_slots()
		_unlock_puzzles()
		editor.set_process_unhandled_input(false)
		_refresh_mode_bests()
		hud.show_mode_menu()
		if Save.read_only:
			hud.show_toast(Loc.t("档案版本较新，个人设置和成绩只读，请升级游戏。", "Profile from a newer version. Settings and scores are read-only."))
			hud.toast_left = 7.0
		elif Save.recovered:
			hud.show_toast(Loc.t("主档案损坏，已从备份恢复。", "Recovered your profile from its backup."))
			hud.toast_left = 5.0
			Save.recovered = false
		if not Game.menu_notice.is_empty():
			hud.show_toast(Game.menu_notice)
			hud.toast_left = 5.0
			Game.menu_notice = ""
		if _pose == "intro" or (not Game.intro_played and _shot_path == "" and _smoke_ticks < 0 and _open_arg.is_empty() and not _skip_onboarding):
			Game.intro_played = true
			hud.start_startup_intro()
		match _open_arg:
			"bulletin": _open_bulletin()
			"campaign": campaign.select_city()
			"daily": _open_daily_leaderboard()
			"hall": _open_map_hall()
			"rank": _open_map_leaderboard()
			"settings": _open_settings()
			"guide": hud.handbook.open()
			"news": hud.handbook.open(hud.handbook.NEWS)
			"puzzles", "cities", "resume", "honors", "setup", "more": hud.departures.page = _open_arg
	else:
		_start_session()
		if is_inside_tree() and not Game.is_tutorial():
			editor.construction_committed.connect(_record_build)
			_record_build()
	if _smoke_ticks > 0:
		_run_smoke()
	if _shot_path != "":
		_capture_and_quit()
	elif _cloud_post_test:
		_run_cloud_post_test()


func _process(delta: float) -> void:
	gestures.advance(get_viewport(), delta)
	if not is_inside_tree():
		return
	_mix_timer -= delta
	if _mix_timer <= 0.0:
		Audio.follow(simulation, Game.paused or (hud != null and hud.week_modal))
		_mix_timer = 0.20
	if hud != null:
		hud.paused = Game.paused
		hud.speed = Game.speed
		hud.score = 0 if simulation == null else simulation.score
		hud.throughput = 0.0 if simulation == null else simulation.recent_endless_metric()
		hud.endless_mode = Game.is_endless()
		hud.development_mode = Game.is_development()
		hud.coins = 0 if simulation == null else simulation.coins
		hud.week = 1 if simulation == null else simulation.week_index
		if not hud.game_over:
			hud.best_score = _best_for_mode()
		hud.clock_hours = 7.0 if simulation == null else simulation.hour_of_day()
		hud.is_night = hud.controls.lighting == 2 or hud.controls.lighting == 0 and simulation != null and simulation.is_night()
		hud.weekday = "" if simulation == null else simulation.weekday_name()
		hud.stock_counts = {
			"train": 0 if simulation == null else simulation.inventory_trains,
			"express": 0 if simulation == null else simulation.inventory_high_speed,
			"carriage": 0 if simulation == null else simulation.inventory_carriages,
			"interchange": 0 if simulation == null else simulation.inventory_interchanges,
		}
		if simulation != null and not hud.mode_menu:
			hud.stage_label = "%s · %s" % [
				simulation.stage_name(),
				Loc.t("车站 %d", "Stations %d") % network.stations.size(),
			]
		else:
			hud.stage_label = ""
		heat_layer.visible = hud.heatmap and not hud.game_over and not hud.mode_menu and not _ending_focus
		passenger_layer.show_counts = heat_layer.visible
		editor.show_counts = heat_layer.visible
		hud.hover_error = false
		if editor != null and simulation != null and not hud.mode_menu \
				and not hud.week_modal and not hud.settings_menu and not hud.game_over:
			if editor.state in [LineEditor.State.DRAFT, LineEditor.State.SEGMENT] and not editor.works_hint.is_empty():
				# 松开前若底部已在提示同一原因，不再用浮签遮住目标站。
				hud.hover_landmark = "" if hud.toast_left > 0.0 and hud.toast_text == editor.works_hint else editor.works_hint
				if not editor.comparison.is_empty() and not editor.works_blocked:
					hud.hover_landmark = ""
				hud.hover_error = editor.works_blocked
				hud.hover_screen = get_viewport().get_canvas_transform() * editor.cursor
			elif editor.hover_station != null:
				hud.hover_landmark = Shape.landmark_name(editor.hover_station.shape)
				if hud.heatmap:
					hud.hover_landmark = heat_layer.station_label(editor.hover_station)
				else:
					var area := simulation.city.area_name(editor.hover_station)
					if simulation.is_development() and editor.hover_station.district >= 0:
						if not area.is_empty():
							area += " · "
						area += Simulation.Districts.name_for(editor.hover_station.district)
					if not area.is_empty():
						hud.hover_landmark += "   ·   " + area
				var kind := Simulation.Districts.site(level, editor.hover_station.id)
				if kind > 0:
					hud.hover_landmark = Simulation.Districts.site_name(kind) + "  ·  " + Simulation.Districts.site_info(kind)
				if level.campaign:
					hud.hover_landmark = "#%02d   " % (editor.hover_station.id + 1) + hud.hover_landmark
				hud.hover_landmark += editor.directed_label(editor.hover_station)
				hud.hover_screen = get_viewport().get_canvas_transform() * editor.hover_station.pos
			elif editor.state == LineEditor.State.IDLE:
				hud.hover_landmark = heat_layer.section_label(editor._line_hit(editor.cursor)) if hud.heatmap else ""
				if hud.hover_landmark.is_empty():
					var blocked := network.restricted_at(editor.cursor)
					if blocked >= 0:
						hud.hover_landmark = Loc.t("禁建 · %s", "No build · %s") % level.restriction_text(blocked)
						hud.hover_error = true
					elif map_view.old_city_peak != 0 and Simulation.CityDynamics.OLD_CITY.has_point(editor.cursor):
						hud.hover_landmark = Simulation.CityDynamics.protection_notice(map_view.old_city_peak)
				hud.hover_screen = get_viewport().get_canvas_transform() * editor.cursor
			else:
				hud.hover_landmark = ""
		else:
			hud.hover_landmark = ""
		if map_view != null:
			map_view.old_city_peak = simulation.peak_direction() \
				if simulation != null and level.city_id == "london" and not hud.mode_menu else 0
			var strength := 0.0 if simulation == null else Simulation.night_strength(simulation.hour_of_day())
			if hud.controls.lighting != 0:
				strength = 1.0 if hud.controls.lighting == 2 else 0.0
			map_view.set_night_strength(strength)
			river_dash_layer.set_night_strength(strength)
			line_layer.set_night_strength(strength)
			station_layer.reduce_motion = hud.reduce_motion
			fx_layer.reduce_motion = hud.reduce_motion
			line_layer.reduce_motion = hud.reduce_motion
			passenger_layer.set_night_strength(strength)
		if hud.settings_menu:
			_sync_settings_values()
	if simulation != null and not Game.paused:
		simulation.edit_in_progress = editor != null and editor.is_busy()
		simulation.advance(delta, Game.speed)
		if simulation.story != null and simulation.story.status != "":
			campaign.show()
		if simulation.elapsed >= _next_auto_save and _can_save():
			_save_game("auto")
	elif simulation != null and not simulation.is_over and not editor.is_busy() and not hud.blueprints.active and (Game.is_puzzle() or level.sandbox):
		# 规划期间只配车并预览预算，不推进关卡时钟、客流和达标计时。
		simulation.edit_in_progress = false
		simulation._auto_assign_new_lines()
		if simulation.mission != null:
			simulation.mission.refresh(network)
	if simulation != null and not editor.is_busy() and not simulation.is_over:
		_record_build()
	if simulation != null and simulation.milestones.enabled and not editor.is_busy() \
			and simulation.elapsed - simulation.milestones.last_sample >= 1.0:
		_check_achievements()
	if _tutorial != null and _tutorial.active:
		_tutorial.update()
	if camera != null and simulation != null:
		var screen := get_viewport_rect().size
		map_view.label_area = hud.controls.map_area(screen)
		if _ending_focus:
			_ending_timer += delta
			var focus_pos := _ending_station.pos if _ending_station != null and not hud.reduce_motion else camera.position
			camera.position = camera.position.lerp(focus_pos, clampf(delta * 5.0, 0.0, 1.0))
			var cinematic_zoom := lerpf(camera.zoom.x, camera.zoom.x if hud.reduce_motion else 3.1, clampf(delta * 3.2, 0.0, 1.0))
			camera.zoom = Vector2(cinematic_zoom, cinematic_zoom)
			simulation.current_camera_zoom = cinematic_zoom
			simulation.screen_size = get_viewport_rect().size
			if not _ending_overlay_shown and (_ending_timer >= 0.9 or hud.reduce_motion):
				_ending_overlay_shown = true
				if hud != null:
					hud.show_game_over(_ending_score, _ending_best, _ending_can_restart)
		else:
			# 手动查看局部不改变扩张进度、随机布站范围或存档里的自动镜头倍率。
			var natural := simulation.current_camera_zoom if simulation.current_camera_zoom > 0.0 else camera.zoom.x
			var target_zoom := natural if editor != null and editor.is_busy() else simulation.framed_zoom_target()
			var rate := 3.2 if target_zoom < simulation.camera_zoom_target() else 0.9
			var next_zoom := lerpf(natural, target_zoom, clampf(delta * rate, 0.0, 1.0))
			if not Game.is_tutorial() or screen.y > screen.x * 0.94:
				gestures.follow(camera, network, screen, next_zoom, editor.is_busy() or hud.room.active,
					delta, map_view.label_area, hud.reduce_motion)
			else:
				camera.position = level.world_size * 0.5
				camera.zoom = Vector2.ONE * next_zoom
			hud.controls.manual = gestures.manual
			hud.controls.bend_mode = editor.touch_bends
			simulation.current_camera_zoom = next_zoom
			simulation.screen_size = get_viewport_rect().size
		if editor.focus_id >= 0 and network.line_by_id(editor.focus_id) == null:
			editor.focus_id = -1
		hud.controls.focus_id = editor.focus_id
		var selected := editor.selected_line()
		line_layer.focus_id = selected.id if selected != null else editor.focus_id
		if line_layer.focus_id < 0 and not editor.is_busy() and not hud.atlas.active and not hud.game_over:
			line_layer.focus_id = hud.line_chip_at(hud.get_local_mouse_position())
		train_layer.focus_id = line_layer.focus_id
		bridge_layer.focus_id = line_layer.focus_id
		hud.controls.highlight_id = line_layer.focus_id
		var pixel_scale := get_viewport().get_screen_transform().get_scale().x * camera.zoom.x
		var compact := (network.stations.size() >= 22 and camera.zoom.x < 1.46) or (pixel_scale < 0.36 and network.stations.size() >= 7)
		station_layer.radius_factor = snappedf(1.0 + 0.25 * (1.0 - smoothstep(0.19,0.65,pixel_scale)), 0.04)
		editor.compact_riders = compact
		editor.inspected_id = hud.controls.inspected_id
		passenger_layer.set_detail(compact, hud.controls.inspected_id)
		line_layer.stroke_width = LineLayer.width_for_zoom(camera.zoom.x)
		legacy_line_layer.stroke_width = line_layer.stroke_width


# ---------------------------------------------------------------------------
# 启动 / 模式
# ---------------------------------------------------------------------------

func _resolve_run() -> void:
	var direct := _demo or _shot_path != "" or _smoke_ticks > 0 \
		or (_pose != "" and _pose != "menu" and _pose != "intro") or _mode_arg >= 0 \
		or Game.pending_config != null
	if _pose in ["menu", "intro"]:
		direct = false
	if _force_onboarding:
		Game.pending_config = RunConfig.tutorial()
		direct = true
	if _city_arg != "":
		Game.pending_city = _city_arg
	elif Game.pending_city == "" and not direct and Save != null:
		Game.pending_city = String(Save.get_setting("city", CityMaps.default_city_id()))
	if Game.pending_config != null or Game.pending_mode >= 0:
		Game.start_run(_seed)
	elif direct:
		Game.start_run(_seed, _mode_arg)
	else:
		# 菜单没有活动对局，不能沿用上一局配置消耗每日机会。
		Game.pending_config = RunConfig.classic()
		Game.start_run(_seed)
		_menu_mode = true
	network = Game.network
	level = Game.level


func _best_for_mode() -> int:
	if Game.config.is_challenge():
		return _event_best
	if Save == null or Game.config.is_campaign() or Game.is_tutorial() or Game.is_puzzle() or Game.config.is_sandbox():
		return 0
	if Game.is_daily():
		return Save.daily_best(Game.daily_date)
	return Save.map_best(Game.mode_key, Game.city_id)


func _refresh_mode_bests() -> void:
	if hud == null or Save == null:
		return
	var city_id := "paper"
	if not hud.menu_cities.is_empty():
		city_id = hud.menu_cities[clampi(hud.city_index, 0, hud.menu_cities.size() - 1)].id
	hud.menu_best = Save.map_best(hud.menu_config.key(), city_id)


func _open_map_editor() -> void:
	get_tree().change_scene_to_file("res://map_editor/map_editor.tscn")


func _open_daily_leaderboard() -> void:
	hud.records.open("daily")


func _open_map_leaderboard() -> void:
	hud.records.open("city")


func _open_map_hall() -> void:
	hud.records.open("hall")


func _on_cloud_updated() -> void:
	if hud != null:
		hud.records.refresh()


func _daily_entry() -> void:
	if Save.get_setting("submit_scores",true) and Save.needs_player_name() and not Save.daily_attempt_used(GameMode.today()):
		_daily_name_pending = true
		hud.show_name_editor("",true)
	else:
		_choose_config(RunConfig.daily())


func _close_line_dialog() -> void:
	hud.hide_line_cancel()
	Game.paused = not _line_resume
	editor.set_process_unhandled_input(true)


func _cancel_line_by_id(line_id: int) -> void:
	if hud == null or network == null:
		return
	var line := network.line_by_id(line_id)
	if line == null:
		_close_line_dialog()
		return
	if editor != null and editor.is_busy():
		editor.cancel_gesture()
	var returned := line.trains.size()
	if not editor.delete_line(line):
		_close_line_dialog()
		return
	_close_line_dialog()
	hud.show_toast(Loc.t("已取消线路 · 返还 %d 列车", "Line cancelled · %d trains returned")
		% returned)
	Audio.play("click")


func _download_hall_map() -> void:
	var hall = hud.records
	if hall.mode != "hall" or hall.hall_index >= hall.maps.size():
		return
	var entry: Dictionary = hall.maps[hall.hall_index]
	if not CustomMapStore.import_copy(entry):
		hall.fail_import()
		return
	# 只有本机写入成功，才更新大厅的下载计数。
	Cloud.download_map(String(entry.get("id", "")))
	CityMaps.reload()
	hud.menu_cities = CityMaps.all()
	hall.close()
	hud.show_toast(Loc.t("已导入地图  %s", "Imported  %s") % hall._title(entry))


func _choose_mode(kind: int) -> void:
	_choose_config(RunConfig.from_legacy_mode(kind))


func _choose_config(config: RunConfig) -> void:
	if config == null:
		return
	if config.is_daily() and Save != null \
			and Save.daily_attempt_used(GameMode.today()):
		_open_daily_leaderboard()
		return
	if hud != null and not hud.menu_cities.is_empty():
		Game.pending_city = hud.menu_cities[hud.city_index].id
		Game.menu_choice = hud.menu_config.duplicate_config()
		if Save != null:
			Save.set_setting("city", Game.pending_city)
	Game.pending_config = config.duplicate_config()
	Game.pending_mode = -1
	get_tree().reload_current_scene()


func _start_menu_config() -> void:
	if hud == null:
		return
	_choose_config(hud.menu_config.duplicate_config())


func _cycle_city(direction: int) -> void:
	if hud == null or hud.menu_cities.is_empty():
		return
	hud.city_index = (hud.city_index + direction + hud.menu_cities.size()) % hud.menu_cities.size()
	_refresh_mode_bests()
	Audio.play("click")


func _unlock_puzzles() -> Array[String]:
	var best: Dictionary = Save.get_setting("honors", {})
	var previous := best.duplicate()
	var earned := Milestones.merge(best, Milestones.puzzle_totals(Save.profile.medal_ratings()))
	if best != previous:
		Save.save_profile()
	return _medal_names(earned, best)


func _medal_names(earned: Array[String], best: Dictionary) -> Array[String]:
	var names: Array[String] = []
	for id in earned:
		var rank := Milestones.rank_for(id, best[id])
		names.append(Milestones.title(id) + " " + Milestones.star_name(rank))
	return names


func _check_achievements(flush := false) -> void:
	if simulation == null or not simulation.milestones.enabled or _restoring:
		return
	var stats := simulation.milestones
	var values := stats.measure(simulation)
	var best: Dictionary = Save.get_setting("honors", {})
	for key in values:
		if values[key] > best.get(key, 0) and best.get(key, 0) < Milestones.targets(key)[2]:
			stats.dirty = true
			break
	var earned := Milestones.merge(best, values)
	if not earned.is_empty() and not flush:
		for key in earned:
			hud.controls.queue_honor(Milestones.title(key), Milestones.rank_for(key,best[key]))
	if stats.dirty and (flush or not earned.is_empty()):
		stats.dirty = not Save.save_profile()


func _record_run_result() -> void:
	if _result_recorded or simulation == null or Save == null or Game.config.is_campaign() or Game.is_tutorial() or Game.is_puzzle() or Game.config.is_sandbox():
		return
	_result_recorded = true
	if Game.config.is_challenge():
		if simulation.is_over:
			var score := simulation.delivered
			_event_best = maxi(score,_event_best)
			hud.event_write_failed = not Dispatch.record(Game.config.event.id,score)
		return
	_check_achievements(true)
	var score := Game.score_value(simulation)
	var evidence := preload("res://data/score_audit.gd").result(simulation, Game.config, Game.city, Game.run_seed, Game.daily_date, score)
	if Game.is_daily():
		Save.record_run("daily", score, Game.daily_date)
		if Cloud != null and Save.shares_scores():
			Cloud.submit_daily(Game.daily_date, score, evidence)
		return
	Save.record_run(Game.mode_key, score, "")
	Save.record_map_run(Game.mode_key, Game.city_id, score)
	if Cloud != null and Save.shares_scores():
		Cloud.submit_best(Game.mode_key, Game.city_id, score, evidence)


func _restart(same_seed := false) -> void:
	if Game.config.is_challenge():
		_back_to_menu(false, true)
		return
	if Game.config.is_campaign():
		campaign.show()
		hud.campaign.confirm = simulation.story.phase
		return
	if Game.is_daily():
		_back_to_menu()
		return
	_record_run_result()
	Game.pending_config = Game.config.duplicate_config()
	Game.pending_mode = -1
	Game.pending_city = Game.city_id
	if same_seed:
		Game.pending_seed = Game.run_seed
	get_tree().reload_current_scene()


func _cancel_unfinished_edit() -> void:
	if is_instance_valid(hud):
		if hud.departures.studio != null:
			hud.departures.studio.dragging = -1
		hud.blueprints._drag = false
		hud.handbook._dragging = false
	if is_instance_valid(editor) and editor.is_busy():
		editor.cancel_gesture()
		if simulation != null:
			simulation.edit_in_progress = false


func _back_to_menu(already_saved := false, reopen_bulletin := false) -> void:
	_cancel_unfinished_edit()
	if not already_saved and _can_save() and not _save_game("auto"):
		Game.menu_notice = Loc.t("自动保存失败，已保留上次存档。", "Autosave failed. The previous save is intact.")
	_record_run_result()
	Game.menu_page = "campaign" if Game.config.is_campaign() else "workshop" if Game.config.is_workshop() else "puzzles" if Game.is_puzzle() else ""
	if reopen_bulletin:
		Game.menu_page = "bulletin"
	if Game.community_id != "":
		Game.menu_page = "community"
	if Game.is_puzzle():
		Game.puzzle_index = maxi(0, DispatchPuzzles.IDS.find(Game.config.puzzle_id()))
	Game.pending_config = null
	Game.pending_mode = -1
	get_tree().reload_current_scene()


func _can_save() -> bool:
	return simulation != null and not simulation.is_over \
		and (level.sandbox or level.campaign or (Game.is_development() and not Game.config.is_special())) and not _demo and _smoke_ticks < 0 and _shot_path.is_empty() \
		and not _restoring and is_instance_valid(editor) and not editor.is_busy() and not simulation.week_pending


func _schedule_save() -> void:
	if simulation != null:
		_next_auto_save = simulation.elapsed + float(Save.get_setting("autosave_interval", 60))


func _save_game(slot: String) -> bool:
	if not _can_save():
		if slot == "manual":
			hud.show_toast(Loc.t("请先完成线路编辑", "Finish editing before saving"))
		return false
	_check_achievements(true)
	_record_build()
	var data := NetworkCheckpoint.capture(simulation, Game.config, Game.city, Game.run_seed, Game.speed)
	var target := Simulation.Campaign.Book.slot(Game.city_id) if level.campaign else "sandbox" if level.sandbox else slot
	var success := NetworkCheckpoint.write_slot(target, data)
	if slot == "auto":
		_schedule_save()
		if not success and not _auto_error:
			hud.show_toast(Loc.t("自动存档失败，请检查磁盘空间", "Autosave failed. Check disk space."))
		_auto_error = not success
	else:
		hud.show_toast(Loc.t("已保存当前运营进度", "Service saved") if success else Loc.t("写入失败，已保留旧存档", "Save failed. Previous save kept."))
	return success


func _load_game(slot: String) -> void:
	var data := NetworkCheckpoint.load_slot(slot)
	if data.is_empty():
		hud.show_toast(Loc.t("存档不可用", "Save unavailable"))
		hud.departures.reload_slots()
		return
	Game.resume_data = data
	Game.pending_config = RunConfig.from_key(data.mode)
	if Game.pending_config.is_sandbox():
		Game.draft_before_resume = Game.design
		Game.design = Game.Workshop.validated(data.design, false)
	else:
		Game.menu_choice = Game.pending_config.duplicate_config()
	Game.pending_seed = data.seed
	Game.pending_city = data.city
	get_tree().reload_current_scene()


func _viewport_changed() -> void:
	# 旋转设备后，旧的触点坐标已经失效。不要把松手当作新布局中的一次点击。
	gestures.cancel()
	_cancel_unfinished_edit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and hud != null:
		# Android 返回键可直接撤销正在进行的多指手势。
		if gestures.touching():
			gestures.cancel()
			_cancel_unfinished_edit()
			return
		# Android 的系统返回键与 Esc 共用导航栈。
		var key := InputEventKey.new()
		key.keycode = KEY_ESCAPE
		key.pressed = true
		Input.parse_input_event(key)
		var up := key.duplicate() as InputEventKey
		up.pressed = false
		Input.parse_input_event(up)
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		if hud != null and simulation != null and not Game.paused and not _demo and not hud.mode_menu \
				and not simulation.is_over and not hud.tutorial_active and Save.get_setting("pause_on_blur", true):
			Game.paused = true
			hud.paused = true
			hud.show_toast(Loc.t("已暂停，按播放继续。", "Paused. Press Play to resume."))
		gestures.cancel()
		_cancel_unfinished_edit()
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_prepare_close()
	elif what == NOTIFICATION_APPLICATION_PAUSED and not _closing:
		_save_on_suspend()


func _prepare_close() -> void:
	# 系统通知和主窗口信号可能同时抵达，同一次关闭只推进一代自动存档。
	if _closing:
		return
	_closing = true
	_save_on_suspend()


func _save_on_suspend() -> void:
	_cancel_unfinished_edit()
	_check_achievements(true)
	if _can_save():
		_save_game("auto")


# ---------------------------------------------------------------------------
# 输入
# ---------------------------------------------------------------------------

## 倍速按钮走 _input（早于 _unhandled_input），这样线编辑不会把点击吞掉。
func _open_atlas() -> void:
	if simulation == null or editor.is_busy() or hud.tutorial_active:
		return
	_record_build()
	hud.atlas.resume = not Game.paused
	Game.paused = true
	editor.set_process_unhandled_input(false)
	hud.atlas.open(hud.game_over)


func _open_bulletin() -> void:
	gestures.cancel()
	_cancel_unfinished_edit()
	hud.account_surface = bulletin.board
	bulletin.open()


func _enter_event(item: Dictionary) -> void:
	if not hud.mode_menu:
		return
	Game.pending_config = RunConfig.challenge(item)
	Game.pending_mode = -1
	Game.pending_seed = 0
	Game.resume_data = {}
	get_tree().reload_current_scene()


func _open_account() -> void:
	hud.account_surface = account.board
	gestures.cancel()
	_cancel_unfinished_edit()
	account.open()


func _input(event: InputEvent) -> void:
	if hud == null:
		return
	if bulletin.visible:
		bulletin.handle(event)
		return
	if account.visible:
		account.handle(event)
		return
	if hud.startup_intro_active and event is InputEventJoypadButton and event.pressed:
		hud.skip_startup_intro()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed and event.device == Gestures.TOUCH and not _ending_focus:
		event.position = hud.touch_button(event.position,Gestures.units_per_dp(get_viewport()))
		event.global_position = event.position
	if not _ending_focus and hud.navigation.handle(event,hud.active_panel()):
		get_viewport().set_input_as_handled()
		return
	var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
	if touch:
		hud._mobile_ui = true
		hud.touch_active = true
		editor.touch_mode = true
		get_viewport().set_input_as_handled()
		if event is InputEventScreenTouch and event.canceled:
			_cancel_unfinished_edit()
			gestures.cancel()
			return
	var can_navigate := simulation != null and not _ending_focus and not hud.mode_menu and not hud.game_over \
		and not hud.settings_menu and not hud.week_modal and not hud.tutorial_active and not hud.shop_open \
		and not hud.reports.active and not hud.atlas.active and not hud.blueprints.active and not hud.room.active and not hud.campaign.active and not hud.community.active and hud.line_cancel_id < 0
	# 第二指只在方案卡内换走向。触及地图其他位置仍可取消拖线并捏合。
	if can_navigate and event is InputEventScreenTouch and gestures.second_tap(event) \
			and editor.state in [LineEditor.State.DRAFT, LineEditor.State.SEGMENT]:
		var choice := hud.controls.hit(event.position)
		if choice.begins_with("compare_"):
			var policy := choice.trim_prefix("compare_").to_int()
			editor.cycle_strategy(policy - network.strategy)
			return
	if gestures.handle(event, get_viewport(), camera, editor, can_navigate, level.world_size):
		if not touch and is_inside_tree():
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton or (event is InputEventMouseMotion and not editor.is_busy()):
		editor.touch_mode = event.device == Gestures.TOUCH
	if hud.handbook.active:
		get_viewport().set_input_as_handled()
		var choice: String = hud.handbook.input(event)
		if choice != "" and hud.mode_menu:
			if hud.settings_menu:
				_close_settings()
			_menu_action(choice)
		return
	if hud.community.active:
		_community_input(event)
		return
	if hud.campaign.active:
		get_viewport().set_input_as_handled()
		campaign.input(event)
		return
	if hud.room.active:
		get_viewport().set_input_as_handled()
		if hud.room.input(event):
			Game.paused = not hud.room.resume
			hud.paused = Game.paused
			editor.set_process_unhandled_input(true)
		return
	if hud.blueprints.active:
		get_viewport().set_input_as_handled()
		var result := hud.blueprints.input(event)
		if not result.is_empty():
			Game.paused = not hud.blueprints.resume
			hud.paused = Game.paused
			editor.set_process_unhandled_input(true)
			if result == "build":
				hud.show_toast(Loc.t("已应用路网蓝图", "Network plan applied"))
		return
	if hud.atlas.active:
		get_viewport().set_input_as_handled()
		if hud.atlas.input(event):
			if hud.atlas.shared:
				hud.community.active = true
				return
			Game.paused = not hud.atlas.resume or hud.game_over
			editor.set_process_unhandled_input(not hud.game_over)
		return
	if hud.reports.active:
		get_viewport().set_input_as_handled()
		_handle_report_input(event)
		return
	if hud.name_edit_open:
		var action := ""
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			action = "cancel"
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			action = hud.dialogs.hit(event.position)
		if not action.is_empty():
			get_viewport().set_input_as_handled()
			if action == "accept":
				hud._on_name_edit_submitted(hud.name_edit.text)
			else:
				hud.hide_name_editor()
				_daily_name_pending = false
				if action == "local":
					_choose_config(RunConfig.daily())
		return
	if hud.tutorial_active and not hud.settings_menu and not hud.week_modal:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				_finish_tutorial_to_menu()
				return
			if hud.tutorial_complete:
				var action := hud.dialogs.nav_key(event)
				get_viewport().set_input_as_handled()
				if action == "menu":
					_finish_tutorial_to_menu()
				elif action == "start" or (action == "" and event.keycode in [KEY_ENTER, KEY_KP_ENTER]):
					_start_after_tutorial()
				return
		if event is InputEventMouseButton and event.pressed \
				and event.button_index == MOUSE_BUTTON_LEFT:
			var tutorial_pos: Vector2 = (event as InputEventMouseButton).position
			if hud.tutorial_complete:
				if hud.tutorial_start_at(tutorial_pos):
					# reload 会销毁当前 viewport，先消费输入再 reload
					get_viewport().set_input_as_handled()
					_start_after_tutorial()
				elif hud.tutorial_menu_at(tutorial_pos):
					get_viewport().set_input_as_handled()
					_finish_tutorial_to_menu()
				return
			if hud.tutorial_skip_at(tutorial_pos):
				get_viewport().set_input_as_handled()
				_finish_tutorial_to_menu()
				return
		if hud.tutorial_complete:
			return
	if hud.line_cancel_id >= 0:
		if event is InputEventMouseButton and event.pressed \
				and event.button_index == MOUSE_BUTTON_LEFT:
			var pos: Vector2 = (event as InputEventMouseButton).position
			if hud.dialogs.hit(pos) == "focus":
				editor.focus_id = hud.line_cancel_id
				_close_line_dialog()
			elif hud.line_cancel_at(pos):
				_cancel_line_by_id(hud.line_cancel_id)
			else:
				_close_line_dialog()
			get_viewport().set_input_as_handled()
		return
	if hud.mode_menu or hud.settings_menu or hud.week_modal or hud.game_over or hud.shop_open or _ending_focus:
		return
	if not hud.tutorial_active and editor.state in [LineEditor.State.DRAFT, LineEditor.State.SEGMENT]:
		var tab: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB
		var wheel: bool = event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]
		if tab or wheel:
			editor.cycle_strategy(-1 if (wheel and event.button_index == MOUSE_BUTTON_WHEEL_UP) or (tab and event.shift_pressed) else 1)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE \
			and hud.controls.inspected_id >= 0 and not editor.is_busy():
		hud.controls.select_station(-1)
		get_viewport().set_input_as_handled()
		return
	if level.sandbox and not editor.is_busy() and _sandbox_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# HUD 在 CanvasLayer 里，必须用屏幕坐标命中；世界拖拽才用世界坐标
		var pos: Vector2 = (event as InputEventMouseButton).position
		if hud.receipt_week > 0 and hud.toast_left > 0.0 and hud.receipt_rect.has_point(pos) and not editor.is_busy():
			_open_reports()
			if hud.reports.active:
				hud.reports.tab = 2
				for i in simulation.ops.history.size():
					if simulation.ops.history[i].number == hud.receipt_week:
						hud.reports.history_index = i+1
						break
				hud.toast_left = 0.0
				hud.receipt_rect = Rect2()
			get_viewport().set_input_as_handled()
			return
		var action := hud.controls.hit(pos)
		if action.begins_with("group/"):
			_open_reports(true)
			hud.reports.group_index = int(action.get_slice("/", 1))
			Audio.play("click")
			get_viewport().set_input_as_handled()
			return
		if action.begins_with("locate/"):
			hud.controls.select_station(int(action.get_slice("/", 1)))
			action = "locate"
		if action.begins_with("inspect/"):
			hud.controls.select_station(int(action.get_slice("/", 1)))
			Audio.play("click")
			get_viewport().set_input_as_handled()
			return
		if action in ["leave", "light", "room", "locate", "station_line", "close_station", "zoom_reset", "undo", "redo", "bends", "unfocus", "atlas", "reports", "heatmap", "dismiss", "dispatch", "line_page", "bridges", "tunnels", "blueprint", "watch", "unpin", "campaign", "timetable"]:
			get_viewport().set_input_as_handled()
			match action:
				"leave": _request_exit()
				"light":
					hud.controls.lighting = (hud.controls.lighting + 1) % 3
					hud.show_toast([Loc.t("光照跟随时钟", "Lighting follows the clock"),
						Loc.t("固定日景", "Day view"), Loc.t("固定夜景", "Night view")][hud.controls.lighting])
				"locate":
					var selected: Station = hud.controls.inspected()
					if selected != null:
						var size := get_viewport_rect().size
						gestures.locate(camera, size, level.world_size, selected.pos, hud.controls.map_area(size))
				"room": _open_room()
				"close_station": hud.controls.select_station(-1)
				"station_line":
					var station: Station = hud.controls.inspected()
					if station != null and not station.line_ids.is_empty():
						editor.focus_id = station.line_ids[0]
					hud.controls.select_station(-1)
				"campaign": campaign.show()
				"timetable": _open_reports(true)
				"zoom_reset": gestures.reset(camera, level.world_size, simulation.current_camera_zoom)
				"undo": editor.undo()
				"redo": editor.redo()
				"bends": editor.touch_bends = not editor.touch_bends
				"unfocus": editor.focus_id = -1
				"atlas": _open_atlas()
				"reports": _open_reports()
				"heatmap": hud.heatmap = not hud.heatmap
				"dismiss": hud.controls.tips.hidden = true
				"dispatch": Game.paused = false
				"line_page": hud.controls.line_page = (hud.controls.line_page + 1) % maxi(1, ceili(hud.controls.display_lines(simulation) / float(hud.controls.PAGE)))
				"blueprint", "bridges", "tunnels": _open_blueprints()
				"watch": _open_room(hud.controls.watch.rider)
				"unpin": hud.controls.watch.set_rider(null)
			Audio.play("click")
			return
		# 发展模式商店入口
		if hud.development_mode and hud.shop_button_at(pos):
			_open_shop()
			Audio.play("click")
			get_viewport().set_input_as_handled()
			return
		# 左上角线路颜色条：点开"取消整条线路"的叉按钮
		var chip_line_id := hud.line_chip_at(pos)
		if chip_line_id >= 0:
			_line_resume = not Game.paused
			Game.paused = true
			editor.set_process_unhandled_input(false)
			hud.show_line_cancel(chip_line_id)
			Audio.play("click")
			get_viewport().set_input_as_handled()
			return
		# 底栏库存可以拖放到地图
		var stock := hud.stock_icon_at(pos)
		if stock != "" and simulation != null:
			var count := 0
			match stock:
				"train": count = simulation.inventory_trains
				"express": count = simulation.inventory_high_speed
				"carriage": count = simulation.inventory_carriages
				"interchange": count = simulation.inventory_interchanges
			if count > 0 and editor.begin_stock_drag(stock, get_canvas_transform().affine_inverse() * pos):
				Audio.play("click")
			elif count == 0:
				hud.show_toast(Loc.t("库存不足，可在商店补充", "Out of stock. Visit the shop.") if Game.is_development() else Loc.t("这项资源已用完", "Out of stock"))
			get_viewport().set_input_as_handled()
			return
		var speed := hud.speed_button_at(pos)
		if speed > 0:
			Game.speed = float(speed)
			Audio.play("click")
			get_viewport().set_input_as_handled()
			return
		if hud.settings_button_at(pos):
			_open_settings()
			Audio.play("click")
			get_viewport().set_input_as_handled()
			return
		if hud.pause_button_at(pos):
			Game.paused = not Game.paused
			hud.paused = Game.paused
			Audio.play("click")
			get_viewport().set_input_as_handled()
			return
		if hud.controls.on_bar(pos, get_viewport_rect().size):
			get_viewport().set_input_as_handled()
			return
		if hud.controls.inspected_id >= 0:
			hud.controls.select_station(-1)


func _sandbox_input(event: InputEvent) -> bool:
	var ui = hud.controls
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_B or (event.keycode == KEY_ESCAPE and ui.placing):
			ui.placing = not ui.placing
			return true
	if not event is InputEventMouseButton or not event.pressed:
		return false
	if event.button_index == MOUSE_BUTTON_RIGHT and ui.placing:
		ui.placing = false
		return true
	if event.button_index != MOUSE_BUTTON_LEFT:
		return false
	var action: String = ui.hit(event.position)
	if action == "build":
		ui.placing = not ui.placing
		return true
	if not ui.placing:
		return false
	if action.begins_with("build_"):
		ui.build_shape = int(action.trim_prefix("build_"))
		return true
	if ui.on_bar(event.position, get_viewport_rect().size) or action != "" or hud.stock_icon_at(event.position) != "" or hud.line_chip_at(event.position) >= 0:
		ui.placing = false
		return false
	var pt: Vector2 = (get_canvas_transform().affine_inverse() * event.position).round()
	var stops := []
	for st in network.stations:
		stops.append([st.pos.x, st.pos.y])
	var reason := Game.Workshop.site_error(network, stops, pt)
	if not reason.is_empty():
		hud.show_toast(Loc.t("请靠近地图中央设站", "Place closer to the map center") if not Game.Workshop.AREA.has_point(pt) else reason)
	else:
		network.add_station(pt, ui.build_shape).opened_at = simulation.elapsed
	return true


func _unhandled_input(event: InputEvent) -> void:
	if account.visible or bulletin.visible:
		get_viewport().set_input_as_handled()
		return
	if hud != null and hud.community.active:
		return
	if hud != null and hud.name_edit_open:
		return
	if hud != null and hud.startup_intro_active:
		# 动画期间吞掉输入；任意点击/按键跳过，避免误触后面的模式卡
		if (event is InputEventKey and event.pressed and not event.echo) \
				or (event is InputEventMouseButton and event.pressed):
			hud.skip_startup_intro()
			get_viewport().set_input_as_handled()
		return
	if hud != null and hud.line_cancel_id >= 0:
		if event is InputEventKey and event.pressed and not event.echo \
				and event.keycode == KEY_ESCAPE:
			_close_line_dialog()
		return
	if hud != null and hud.tutorial_active:
		# 教程期间由引导和设置接管输入。
		if hud.week_modal:
			_handle_week_input(event)
		elif hud.settings_menu:
			_handle_settings_input(event)
		return
	if hud != null and hud.shop_open:
		_handle_shop_input(event)
		return
	if hud != null and hud.development_mode and not hud.mode_menu \
			and not hud.settings_menu and not hud.week_modal and not hud.game_over and not _ending_focus \
			and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_B:
		_open_shop()
		get_viewport().set_input_as_handled()
		return
	if hud != null and hud.records.mode != "":
		get_viewport().set_input_as_handled()
		match hud.records.input(event):
			"import": _download_hall_map()
			"daily": _daily_entry()
		return
	if hud != null and hud.settings_menu:
		_handle_settings_input(event)
		return
	if hud != null and hud.mode_menu:
		_handle_mode_menu_input(event)
		return
	if hud != null and hud.week_modal:
		_handle_week_input(event)
		return
	if hud != null and hud.game_over:
		var action := ""
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			hud.dialogs.focus_key = ""
			action = hud.dialogs.hit(event.position)
		elif event is InputEventKey and event.pressed and not event.echo:
			action = hud.dialogs.nav_key(event)
			if action == "@focus":
				return
			match event.keycode:
				KEY_G: action = "atlas"
				KEY_R:
					if hud.dialogs.hits.has("retry"):
						action = "retry"
				KEY_B:
					if hud.dialogs.hits.has("reuse"):
						action = "reuse"
				KEY_M, KEY_ESCAPE: action = "menu"
				KEY_ENTER, KEY_KP_ENTER:
					if action.is_empty() and hud.dialogs.hits.has("next"):
						action = "next"
		if hud.dialogs.review_action(action):
			return
		match action:
			"atlas": _open_atlas()
			"share_puzzle": hud.community.certify(Game.design)
			"reuse":
				Game.pending_puzzle_routes = editor.puzzle_routes()
				_restart(true)
			"new", "retry": _restart(action == "retry")
			"menu": _back_to_menu()
			"next":
				var index := DispatchPuzzles.IDS.find(Game.config.puzzle_id()) + 1
				if index < DispatchPuzzles.IDS.size():
					Game.puzzle_target = 0
					_choose_config(RunConfig.from_key("puzzle_" + DispatchPuzzles.IDS[index]))
		return
	if _ending_focus or not (event is InputEventKey):
		return
	if not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_C:
			if level.campaign:
				campaign.show()
		KEY_F1:
			_open_settings()
			hud.handbook.open()
		KEY_HOME:
			gestures.reset(camera, level.world_size, simulation.current_camera_zoom)
		KEY_G:
			_open_atlas()
		KEY_D:
			_open_room()
		KEY_P:
			_open_blueprints()
		KEY_Q:
			if simulation.mission != null and simulation.mission.id in DispatchPuzzles.IDS:
				_open_reports(true)
		KEY_I:
			_open_reports()
		KEY_H:
			if not hud.tutorial_active:
				hud.heatmap = not hud.heatmap
		KEY_S:
			if event.ctrl_pressed and (Game.is_development() or level.sandbox):
				_save_game("manual")
		KEY_SPACE:
			Game.paused = not Game.paused
		KEY_1:
			Game.speed = 1.0
		KEY_2:
			Game.speed = 2.0
		KEY_3:
			Game.speed = 3.0
		KEY_R:
			_request_exit(true)
		KEY_M:
			_request_exit()


func _community_input(event: InputEvent) -> void:
	var panel := hud.community
	if panel.field != null and panel.field.visible:
		# 输入法和粘贴按键交给 LineEdit，菜单快捷键仍被模态页拦截。
		if event is InputEventKey and event.keycode != KEY_ESCAPE:
			return
		if event is InputEventMouseButton and panel.field.get_global_rect().has_point(event.position):
			return
	get_viewport().set_input_as_handled()
	match panel.input(event):
		"create":
			_open_workshop(true)
		"edit":
			panel.active = false
			_open_workshop()
			if hud.departures.studio.edit_copy(panel.current.design):
				hud.show_toast(Loc.t("已打开副本，撤销可还原上一份草稿", "Copy opened. Undo restores your previous draft."))
			else:
				hud.show_toast(Loc.t("无法编辑，草稿未修改", "Cannot edit this copy. Draft intact."))
		"puzzle":
			Game.saved_draft = Game.design.duplicate(true)
			Game.design = panel.current.design.duplicate(true)
			Game.community_id = panel.current.id
			panel.active = false
			_choose_config(RunConfig.from_key("puzzle_workshop"))
		"replay":
			panel.active = false
			hud.atlas.open_shared(panel.current)


func _open_workshop(for_puzzle := false) -> void:
	hud.departures.switch_to("workshop")
	if hud.departures.studio == null:
		hud.departures.studio = preload("res://ui/workbench.gd").new(hud)
	hud.departures.studio.open(hud.menu_cities[hud.city_index].id, for_puzzle)


func _handle_mode_menu_input(event: InputEvent) -> void:
	var action := ""
	if hud.departures.page == "workshop":
		get_viewport().set_input_as_handled()
		action = hud.departures.studio.input(event)
		if action != "":
			_menu_action(action)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var menu = hud.departures
		var swap_records: bool = menu.page == "puzzles" and event.keycode == KEY_L and menu.has_old_records()
		if not swap_records:
			action = menu.nav_key(event)
		if action == "@focus":
			get_viewport().set_input_as_handled()
			return
		if action != "":
			get_viewport().set_input_as_handled()
			_menu_action(action)
			return
		if event.keycode == KEY_ESCAPE:
			action = "settings" if menu.page == "" else "back"
		elif menu.page == "puzzles":
			if event.keycode in range(KEY_1, KEY_6 + 1):
				var index: int = (menu.puzzle_index / 6) * 6 + event.keycode - KEY_1
				if index < DispatchPuzzles.IDS.size():
					action = DispatchPuzzles.IDS[index]
			elif event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
				action = DispatchPuzzles.IDS[menu.puzzle_index]
			elif swap_records:
				action = "toggle_records"
			elif event.keycode in [KEY_LEFT, KEY_RIGHT]:
				menu.focus_key = ""
				action = "puzzles_prev" if event.keycode == KEY_LEFT else "puzzles_next"
		elif menu.page == "honors" and event.keycode in [KEY_LEFT, KEY_RIGHT]:
			action = "medal_prev" if event.keycode == KEY_LEFT else "medal_next"
		elif menu.page in ["", "setup"]:
			if event.keycode in range(KEY_1, KEY_6 + 1):
				action = "option_%d" % (event.keycode - KEY_1)
				if menu.page == "":
					menu.switch_to("setup")
			match event.keycode:
				KEY_ENTER, KEY_KP_ENTER: action = menu.ticket_action() if menu.page == "" else "start"
				KEY_N: action = "new"
				KEY_T: action = "tutorial"
				KEY_F1: action = "guide"
				KEY_E: action = "editor"
				KEY_D: action = "daily"
				KEY_H: action = "hall"
				KEY_L: action = "map_rank"
				KEY_LEFT, KEY_RIGHT:
					if menu.page == "":
						menu.switch_to("setup")
					action = "prev" if event.keycode == KEY_LEFT else "next"
				KEY_B: action = "bulletin"
				KEY_C: action = "campaign"
				KEY_W: action = "community"
				KEY_P: action = "puzzles"
				KEY_F: action = "workshop"
				KEY_A: action = "honors"
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		hud.departures.focus_key = ""
		action = hud.departures.hit(event.position)
	if action == "":
		return
	get_viewport().set_input_as_handled()
	_menu_action(action)


func _menu_action(action: String) -> void:
	hud.departures.hits.clear()
	if action not in ["prev", "next"]:
		Audio.play("click")
	if hud.departures.handle_book(action):
		return
	match action:
		"account": _open_account()
		"bulletin": _open_bulletin()
		"campaign": campaign.select_city()
		"community": hud.community.open()
		"guide": hud.handbook.open()
		"news": hud.handbook.open(hud.handbook.NEWS)
		"share_puzzle": hud.community.certify(Game.design)
		"back": hud.departures.switch_to(hud.departures.back_page)
		"new": hud.departures.switch_to("setup")
		"more": hud.departures.switch_to("more")
		"puzzles", "resume":
			hud.departures.legacy_records = false
			hud.departures.switch_to(action)
		"toggle_records": hud.departures.legacy_records = not hud.departures.legacy_records
		"workshop", "builder": _open_workshop(action == "builder")
		"honors", "awards", "challenges":
			hud.departures.switch_to("honors")
			hud.departures.city_goals = action == "challenges"
		"sandbox", "puzzle_workshop": _choose_config(RunConfig.from_key(action))
		"load_sandbox": _load_game("sandbox")
		"load_auto", "load_manual": _load_game(action.trim_prefix("load_"))
		"cities", "city_title", "choose_city":
			hud.departures.switch_to("cities")
			hud.departures.city_page = hud.city_index / 12
		"cities_prev", "cities_next":
			hud.departures.city_page = posmod(hud.departures.city_page + (1 if action == "cities_next" else -1), ceili(hud.menu_cities.size() / 12.0))
		"prev": _cycle_city(-1)
		"next": _cycle_city(1)
		"terrain_toggle": hud.departures.preview_routes = not hud.departures.preview_routes
		"start": _start_menu_config()
		"settings": _open_settings()
		"editor": _open_map_editor()
		"hall": _open_map_hall()
		"map_rank": _open_map_leaderboard()
		"tutorial": _choose_config(RunConfig.tutorial())
		"daily": _open_daily_leaderboard()
		_:
			if action in DispatchPuzzles.IDS:
				var i := DispatchPuzzles.IDS.find(action)
				Game.puzzle_index = i
				Game.puzzle_target = hud.departures.tier + 1 if i == hud.departures.puzzle_index else 0
				_choose_config(RunConfig.from_key("puzzle_" + action))
			elif action.begins_with("challenge_"):
				hud.city_index = CityMaps.index_of(action.trim_prefix("challenge_"))
				hud.departures.switch_to("setup")
				_refresh_mode_bests()
				hud.show_toast(Loc.t("已选该城市，任选常规模式发车", "City selected. Start with any regular mode."))
			elif action.begins_with("city_"):
				hud.city_index = int(action.trim_prefix("city_"))
				hud.departures.switch_to("setup")
			elif action.begins_with("option_"):
				match int(action.trim_prefix("option_")):
					0: hud.menu_config.base = "classic"
					1: hud.menu_config.base = "development"
					2: hud.menu_config.endless = false
					3: hud.menu_config.endless = true
					4: hud.menu_config.manager = false
					5: hud.menu_config.manager = true
			_refresh_mode_bests()


func _open_settings() -> void:
	if hud == null:
		return
	if hud.name_edit_open:
		hud.hide_name_editor()
	_cancel_unfinished_edit()
	_settings_resume = not Game.paused
	Game.paused = true
	hud.show_settings()
	hud.leave_saves = not hud.mode_menu and _can_save()
	_sync_settings_values()
	if editor != null:
		editor.set_process_unhandled_input(false)


func _inspect_station(id: int) -> void:
	if hud.tutorial_active or hud.mode_menu or hud.game_over or hud.controls.placing or simulation.mission != null:
		return
	hud.controls.select_station(id)


func _open_room(passenger: Passenger = null) -> void:
	if simulation == null or not simulation.is_development() or simulation.is_over or editor.is_busy() or hud.tutorial_active:
		return
	var running := not Game.paused
	var selected := network.line_by_id(editor.focus_id)
	var station: Station = hud.controls.inspected() if passenger == null else null
	if station != null and not station.line_ids.is_empty():
		if selected == null or selected.id not in station.line_ids:
			selected = network.line_by_id(station.line_ids[0])
	elif station == null and passenger == null:
		station = editor.hover_station
	if hud.reports.active:
		running = _reports_resume
		selected = hud.reports.managed
		station = hud.reports.selected
		hud.reports.close()
	hud.room.open(simulation, running, selected, passenger, station)
	Game.paused = true
	hud.paused = true
	editor.set_process_unhandled_input(false)


func _open_blueprints() -> void:
	if simulation == null or simulation.is_over or editor.is_busy() or hud.tutorial_active:
		return
	hud.blueprints.open(editor, not Game.paused)
	Game.paused = true
	hud.paused = true
	editor.set_process_unhandled_input(false)


func _open_reports(timetable := false) -> void:
	if simulation == null or simulation.is_over or editor.is_busy() or hud.tutorial_active:
		return
	_reports_resume = not Game.paused
	Game.paused = true
	hud.paused = true
	var chosen: Station = hud.controls.inspected()
	hud.reports.open(simulation, chosen if chosen != null else editor.hover_station)
	if timetable:
		hud.reports.show_mission()
	editor.set_process_unhandled_input(false)


func _handle_report_input(event: InputEvent) -> void:
	var action := ""
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_D: action = "room"
			KEY_I, KEY_ESCAPE: action = "close"
			KEY_Q:
				if hud.reports.tab == 5:
					action = "close"
				else:
					hud.reports.show_mission()
			KEY_1: hud.reports.tab = 0
			KEY_2: hud.reports.tab = 1
			KEY_3:
				if Game.is_development():
					hud.reports.tab = 2
			KEY_4:
				if Game.is_development():
					hud.reports.tab = 3
			KEY_5:
				if simulation.milestones.enabled:
					hud.reports.tab = 4
			KEY_LEFT: hud.reports.cycle(1 if hud.reports.tab == 2 else -1)
			KEY_RIGHT: hud.reports.cycle(-1 if hud.reports.tab == 2 else 1)
			KEY_S:
				if event.ctrl_pressed and (Game.is_development() or level.sandbox):
					action = "save"
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		action = hud.reports.click(event.position)
	match action:
		"save": _save_game("manual")
		"room": _open_room()
		"close", "locate":
			var stop: Station = hud.reports.selected
			hud.reports.close()
			if action == "locate" and stop != null:
				hud.controls.select_station(stop.id)
				var size := get_viewport_rect().size
				gestures.locate(camera,size,level.world_size,stop.pos,hud.controls.map_area(size))
			Game.paused = not _reports_resume
			hud.paused = Game.paused
			editor.set_process_unhandled_input(true)


func _open_shop() -> void:
	if hud == null or simulation == null or not Game.is_development():
		return
	if hud.mode_menu or hud.settings_menu or hud.week_modal or hud.game_over:
		return
	_cancel_unfinished_edit()
	_shop_resume_after_close = not Game.paused
	Game.paused = true
	hud.paused = true
	hud.show_shop()
	if editor != null:
		editor.set_process_unhandled_input(false)


func _close_shop() -> void:
	if hud == null:
		return
	hud.hide_shop()
	if editor != null and not hud.mode_menu:
		editor.set_process_unhandled_input(true)
	if _shop_resume_after_close:
		Game.paused = false
		hud.paused = false
	_shop_resume_after_close = false


func _handle_shop_input(event: InputEvent) -> void:
	var action := ""
	if event is InputEventKey and event.pressed and not event.echo:
		action = "close" if event.keycode in [KEY_ESCAPE, KEY_B] else hud.dialogs.nav_key(event)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		action = hud.dialogs.hit(event.position)
	if action == "close":
		_close_shop()
	elif action.begins_with("buy_"):
		var id := action.trim_prefix("buy_")
		var item := ShopCatalog.get_item(id)
		var price := simulation.shop_price(id)
		if simulation.purchase(id):
			hud.shop_feedback = Loc.t("%s  +1    支出 %d    下次售价 %d", "%s  +1    Paid %d    Next price %d") % [item.title, price, simulation.shop_price(id)]
			Audio.play("stamp")
		else:
			var gap := price - simulation.coins + simulation.reserved_refund
			hud.show_toast(Loc.t("还差 %d 金币", "Need %d more coins") % gap if gap > 0 else Loc.t("本局不可购买", "Unavailable this run"))
	if not action.is_empty():
		get_viewport().set_input_as_handled()


func _close_settings() -> void:
	if hud == null:
		return
	hud.hide_name_editor()
	hud.hide_settings()
	Game.paused = not _settings_resume or hud.game_over
	if editor != null and not hud.mode_menu and not hud.game_over:
		editor.set_process_unhandled_input(true)


func _sync_settings_values() -> void:
	if hud == null or Save == null:
		return
	hud.settings_values = {
		"master_volume": float(Save.get_setting("master_volume", 0.8)),
		"music_volume": float(Save.get_setting("music_volume", 0.7)),
		"sfx_volume": float(Save.get_setting("sfx_volume", 1.0)),
		"fullscreen": bool(Save.get_setting("fullscreen", false)),
		"language": String(Save.get_setting("language", "zh")),
		"player_name": String(Save.get_setting("player_name", "玩家")),
		"adaptive_music": bool(Save.get_setting("adaptive_music", true)),
		"show_tips": bool(Save.get_setting("show_tips", true)),
		"city_events": bool(Save.get_setting("city_events", true)),
		"accessible_colors": bool(Save.get_setting("accessible_colors", false)),
		"station_remove_time": float(Save.get_setting("station_remove_time", 0.8)),
		"font_step": int(Save.get_setting("font_step", 0)),
		"reduce_motion": bool(Save.get_setting("reduce_motion", false)),
		"autosave_interval": int(Save.get_setting("autosave_interval", 60)),
		"pause_on_blur": bool(Save.get_setting("pause_on_blur", true)),
		"submit_scores": bool(Save.get_setting("submit_scores", true)),
	}


func _apply_editor_settings() -> void:
	if editor != null and Save != null:
		editor.dwell_remove_time = float(Save.get_setting("station_remove_time", 0.8))


func _on_player_name_submitted(player_name: String) -> void:
	if hud.naming_design:
		hud.departures.studio.rename(player_name)
		hud.naming_design = false
		return
	if Save != null:
		Save.mark_player_name(player_name)
	_sync_settings_values()
	if _daily_name_pending:
		_daily_name_pending = false
		_choose_config(RunConfig.daily())


func _request_exit(restart := false) -> void:
	var from_settings := hud.settings_menu
	if not from_settings:
		_open_settings()
	if restart and Game.config.is_campaign():
		_close_settings()
		_restart() # 战役本身会询问是否回到阶段起点。
		return
	hud.exit_from_settings = from_settings
	hud.restart_prompt = restart and not Game.is_daily() and not Game.config.is_challenge()
	hud.leave_prompt = true
	hud.leave_saves = not restart and _can_save()
	hud.dialogs.focus_key = "stay"
	hud.dialogs.hits.clear()
	hud.toast_left = 0.0


func _exit_choice(choice: String) -> void:
	if choice == "stay":
		if not hud.exit_from_settings:
			_close_settings()
			return
		hud.leave_prompt = false
		hud.leave_saves = _can_save()
		hud.restart_prompt = false
		hud.exit_from_settings = false
		hud.dialogs.focus_key = "row_0"
		hud.dialogs.hits.clear()
	elif choice == "leave":
		if hud.leave_saves and not _save_game("auto"):
			hud.show_toast(Loc.t("保存失败，已保留本局", "Save failed. Your run is still open."))
			hud.dialogs.focus_key = "stay"
			return
		var restart := hud.restart_prompt
		_close_settings()
		if restart:
			_restart()
		else:
			_back_to_menu(true)


func _handle_settings_input(event: InputEvent) -> void:
	var action := ""
	var panel = hud.dialogs
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		action = panel.hit(event.position)
		panel.focus_key = ""
	elif event is InputEventKey and event.pressed and not event.echo:
		if hud.leave_prompt:
			action = "stay" if event.keycode == KEY_ESCAPE else panel.nav_key(event)
		else:
			match event.keycode:
				KEY_ESCAPE: action = "row_0"
				KEY_F1: action = "open_guide"
				KEY_TAB: action = "section/%d" % posmod(hud.settings_section + (-1 if event.shift_pressed else 1), 4)
				KEY_UP, KEY_DOWN:
					var order: Array = panel.hits.keys()
					if order.is_empty():
						return
					var i := order.find(panel.focus_key)
					if i < 0 and event.keycode == KEY_UP:
						i = 0
					panel.focus_key = order[posmod(i + (-1 if event.keycode == KEY_UP else 1), order.size())]
					Audio.play("focus")
					return
				KEY_LEFT, KEY_RIGHT:
					var key: String = panel.focus_key
					if key.begins_with("more_") or key.begins_with("less_"):
						action = ("less_" if event.keycode == KEY_LEFT else "more_") + key.get_slice("_", 1)
						panel.focus_key = action
					else:
						action = "section/%d" % posmod(hud.settings_section + (-1 if event.keycode == KEY_LEFT else 1), 4)
				_: action = panel.nav_key(event)
	if action.is_empty() or action == "@focus":
		return
	get_viewport().set_input_as_handled()
	if hud.leave_prompt:
		_exit_choice(action)
		return
	if action.begins_with("section/"):
		hud.settings_section = action.get_slice("/", 1).to_int()
		panel.focus_key = action if event is InputEventKey else ""
		panel.hits.clear()
	elif action.begins_with("less_") or action.begins_with("more_"):
		_step_setting(action.get_slice("_", 1), -1 if action.begins_with("less_") else 1)
	else:
		_activate_setting(action)
	Audio.play("snap" if action.ends_with("_sfx") else "click")


func _step_setting(id: String, direction: int) -> void:
	match id:
		"font":
			var step := int(Save.get_setting("font_step")) + direction
			Save.set_setting("font_step", clampi(step, 0, Profile.FONT_SCALES.size()-1))
		"save":
			var i := Profile.INTERVALS.find(Save.get_setting("autosave_interval"))
			Save.set_setting("autosave_interval", Profile.INTERVALS[clampi(i+direction, 0, Profile.INTERVALS.size()-1)])
			_schedule_save()
		"1", "2", "sfx":
			var key: String = {"1":"master_volume", "2":"music_volume", "sfx":"sfx_volume"}[id]
			Save.set_setting(key, clampi(roundi(float(Save.get_setting(key)) * 10.0) + direction, 0, 10) / 10.0)
		"5":
			var value := float(Save.get_setting("station_remove_time", 0.8))
			Save.set_setting("station_remove_time", clampi(roundi(value * 10.0) + direction, 4, 20) / 10.0)
			_apply_editor_settings()
	_sync_settings_values()


func _activate_setting(action: String) -> void:
	match action:
		"row_0": _close_settings()
		"account": _open_account()
		"row_4": _toggle_language()
		"row_6": hud.show_name_editor("" if Save.needs_player_name() else Save.player_name())
		"row_11", "row_12": _request_exit(action == "row_11")
		"open_guide", "news": hud.handbook.open(0 if action == "open_guide" else hud.handbook.NEWS)
		_:
			var key: String = {
				"row_3":"fullscreen", "row_7":"accessible_colors", "row_8":"adaptive_music",
				"row_9":"show_tips", "row_10":"city_events", "motion":"reduce_motion",
				"pause":"pause_on_blur", "submit":"submit_scores",
			}.get(action, "")
			if key.is_empty():
				return
			Save.set_setting(key, not bool(hud.settings_values[key]))
			if key == "accessible_colors":
				network.set_accessible(bool(Save.get_setting(key)))
			elif key == "show_tips":
				hud.controls.show_tips = bool(Save.get_setting(key))
				hud.controls.tips.hidden = false
			elif key == "city_events" and simulation != null:
				_apply_city_events()
	_sync_settings_values()


func _apply_city_events() -> void:
	if level.campaign:
		simulation.city.events.configure(true, network, simulation.elapsed)
		return
	var enabled := not Game.config.is_special() and bool(Save.get_setting("city_events", true))
	simulation.city.events.configure(enabled, network, simulation.elapsed)


func _toggle_language() -> void:
	if Save == null:
		return
	var current := String(Save.get_setting("language", "zh"))
	Save.set_setting("language", "en" if current == "zh" else "zh")
	if hud.mode_menu:
		hud.departures.reload_slots()
	if simulation != null:
		if simulation.mission != null:
			hud.map_name = simulation.mission.title()
		else:
			hud.map_name = Game.config.title() if Game.is_tutorial() else Game.city.display_name()
		_refresh_tutorial_hud()
	_refresh_mode_bests()


func _handle_week_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_1:
			_choose_upgrade(0)
		elif event.keycode == KEY_2:
			_choose_upgrade(1)
		else:
			var key := hud.dialogs.nav_key(event)
			if key.begins_with("select_"):
				_choose_upgrade(key.get_slice("_", 1).to_int())
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var index := hud.card_at((event as InputEventMouseButton).position)
		if index >= 0:
			_choose_upgrade(index)


func _on_week_completed(cards: Array, week_number: int) -> void:
	_cancel_unfinished_edit()
	if hud != null:
		hud.show_week(cards, week_number,
			simulation.pending_reward_title if simulation != null else "")
	Audio.play("upgrade")
	if editor != null:
		editor.set_process_unhandled_input(false)


func _choose_upgrade(index: int) -> void:
	if simulation == null or hud == null or not hud.week_modal \
			or index < 0 or index >= simulation.pending_cards.size():
		return
	Audio.play("click")
	simulation.choose_upgrade(index)
	hud.hide_week()
	if editor != null:
		editor.set_process_unhandled_input(true)


## 从 HUD 库存图标拖到地图上：放列车 / 挂车厢 / 放换乘中心。
func _on_stock_drop(kind: String, pos: Vector2) -> void:
	if simulation == null:
		return
	var ok := false
	match kind:
		"train":
			ok = simulation.place_train(simulation.nearest_line(pos), pos)
			if ok:
				Audio.play("board")
			else:
				hud.show_toast(Loc.t("把列车拖到一条线路上", "Drop the train onto a line"))
		"express":
			ok = simulation.place_train(simulation.nearest_line(pos), pos, true)
			if ok:
				Audio.play("board")
			else:
				hud.show_toast(Loc.t("把新干线拖到一条线路上", "Drop the Shinkansen onto a line"))
		"carriage":
			ok = simulation.place_carriage(pos)
			if ok:
				Audio.play("board")
			else:
				hud.show_toast(Loc.t("把车厢拖到一列车上", "Drop the carriage onto a train"))
		"interchange":
			var st := network.station_at(pos, editor.station_radius(Shape.STATION_RADIUS + 14.0))
			ok = simulation.place_interchange(st)
			if ok:
				Audio.play("upgrade")
			else:
				hud.show_toast(Loc.t("把换乘中心拖到容量 6 的车站上",
					"Drop the interchange onto a capacity-6 station"))
	if ok:
		hud.queue_redraw()


func _handle_station_pick(event: InputEvent) -> void:
	pass


# ---------------------------------------------------------------------------
# 世界 / UI 装配
# ---------------------------------------------------------------------------

func _on_game_over(_station: Station) -> void:
	if level.campaign:
		campaign.show()
		return
	_cancel_unfinished_edit()
	_record_build()
	Game.paused = true
	if Game.config.is_challenge() and simulation.delivered >= simulation.challenge_target:
		Audio.play("upgrade")
	else:
		Audio.play("gameover")
	hud.failure = ServiceReport.inspect(simulation, _station) if _station != null else {}
	var score := Game.score_value(simulation)
	_record_run_result()
	_ending_score = score
	_ending_best = maxi(score, _best_for_mode())
	_ending_can_restart = not Game.is_daily()
	_ending_station = _station
	_ending_timer = 0.0
	_ending_overlay_shown = false
	_ending_focus = _station != null
	if hud != null:
		hud.ending_focus = true
	if editor != null:
		editor.set_process_unhandled_input(false)
	if not _ending_focus and hud != null:
		hud.show_game_over(_ending_score, _ending_best, _ending_can_restart)


func _on_puzzle_ended(won: bool) -> void:
	if not won:
		_on_game_over(null)
		return
	Game.paused = true
	_cancel_unfinished_edit()
	_record_build()
	var mission := simulation.mission
	if mission.id == "workshop" and Game.community_id == "":
		Game.author_recorded = preload("res://data/gallery.gd").record_win(simulation, Game.design)
	if mission.id in DispatchPuzzles.IDS:
		Save.record_puzzle(mission.id, mission.stars, simulation.elapsed)
		hud.dialogs.earned = _unlock_puzzles()
	editor.set_process_unhandled_input(false)
	hud.show_game_over(mission.progress, mission.stars)
	Audio.play("upgrade")


func _on_contract_paid(amount: int) -> void:
	hud.show_toast(Loc.t("周目标达成  +%d 金币", "Weekly goal  +%d coins") % amount)
	Audio.play("upgrade")


func _on_accounts_closed(number: int, cost: int) -> void:
	var line := Loc.t("第 %d 周  ·  维护 %d    %s    查看周报","W%d  ·  Upkeep %d    %s    View bill") % [
		number,cost,simulation.ops.spend_label(1)]
	hud.show_toast(line)
	hud.receipt_week = number
	hud.toast_left = 6.0


func _on_journey_finished(person: Passenger, station: Station) -> void:
	if hud.controls.watch.rider == person:
		hud.controls.watch.set_rider(null)
		hud.show_toast(Loc.t("追踪乘客抵达 #%02d · 共 %.1f 秒 · 换乘 %d 次", "Rider arrived at #%02d · %.1f s · %d transfers") % [
			station.id + 1, maxf(0.0, simulation.elapsed - person.spawn_time), person.transfers])


func _on_passengers_delivered(station: Station, count: int) -> void:
	if fx_layer != null:
		fx_layer.spawn_delivery(station.pos, count)
	Audio.play("deliver")


func _on_station_snapped(station: Station) -> void:
	if fx_layer != null:
		fx_layer.spawn_snap(station.pos)
	Audio.play("snap",station.shape)


func _on_overload_started(station: Station) -> void:
	if fx_layer != null:
		fx_layer.spawn_overload(station.pos)
	Audio.play("warn")


func _record_build() -> void:
	if simulation != null and not Game.is_tutorial() and not _restoring:
		simulation.journal.capture(network, simulation.elapsed)


func _on_station_added(_station: Station) -> void:
	if _demo or _restoring:
		return
	Audio.play("station")


func _build_world() -> void:
	# 世界相机：固定看向地图中心，随城镇发展逐渐拉远
	camera = Camera2D.new()
	camera.name = "Camera"
	camera.position = level.world_size * 0.5
	camera.zoom = Vector2(2.0, 2.0)
	camera.enabled = true
	add_child(camera)

	var world := Node2D.new()
	world.name = "World"
	add_child(world)

	map_view = MapView.new()
	map_view.name = "MapLayer"
	map_view.z_index = 0
	world.add_child(map_view)
	map_view.setup(level, network)

	heat_layer.name = "FlowHeat"
	heat_layer.z_index = 95
	heat_layer.visible = false
	world.add_child(heat_layer)

	line_layer = LineLayer.new()
	line_layer.name = "LineLayer"
	line_layer.z_index = 100
	world.add_child(line_layer)

	legacy_line_layer = LegacyLineLayer.new()
	legacy_line_layer.name = "LegacyLineLayer"
	legacy_line_layer.z_index = 99
	world.add_child(legacy_line_layer)

	bridge_layer = BridgeLayer.new()
	bridge_layer.name = "BridgeLayer"
	bridge_layer.z_index = 110
	world.add_child(bridge_layer)

	river_dash_layer = RiverDashLayer.new()
	river_dash_layer.name = "RiverDashLayer"
	river_dash_layer.z_index = 105
	world.add_child(river_dash_layer)

	relocation_ghost_layer = RelocationGhostLayer.new()
	relocation_ghost_layer.name = "RelocationGhostLayer"
	relocation_ghost_layer.z_index = 140
	world.add_child(relocation_ghost_layer)

	near_line_layer = NearLineMarkerLayer.new()
	near_line_layer.name = "NearLineMarkerLayer"
	near_line_layer.z_index = 145
	world.add_child(near_line_layer)

	train_layer = TrainLayer.new()
	train_layer.name = "TrainLayer"
	train_layer.z_index = 150
	world.add_child(train_layer)

	station_layer = StationLayer.new()
	station_layer.name = "StationLayer"
	station_layer.z_index = 200
	world.add_child(station_layer)

	passenger_layer = PassengerLayer.new()
	passenger_layer.name = "PassengerLayer"
	passenger_layer.z_index = 215
	world.add_child(passenger_layer)

	var overlay := Node2D.new()
	overlay.name = "OverlayLayer"
	overlay.z_index = 300
	world.add_child(overlay)

	editor = LineEditor.new()
	editor.name = "LineEditor"
	overlay.add_child(editor)

	fx_layer = FxLayer.new()
	fx_layer.name = "FxLayer"
	fx_layer.z_index = 350
	world.add_child(fx_layer)

	line_layer.setup(network)
	legacy_line_layer.setup(network)
	bridge_layer.setup(network)
	river_dash_layer.setup(network)
	relocation_ghost_layer.setup(network)
	near_line_layer.setup(network)
	train_layer.setup(network)
	station_layer.setup(network)
	passenger_layer.setup(network)
	editor.setup(network, level, station_layer)
	_apply_editor_settings()


func _build_ui() -> void:
	var ui := CanvasLayer.new()
	ui.name = "UI"
	ui.layer = 10
	add_child(ui)

	hud = Hud.new()
	hud.name = "Hud"
	ui.add_child(hud)
	account.name = "Account"
	ui.add_child(account)
	bulletin.name = "DispatchBoard"
	ui.add_child(bulletin)
	bulletin.join_requested.connect(_enter_event)
	hud.account_surface = account.board
	hud.setup(network, level)
	hud.controls.editor = editor
	hud.track_detail.terrain = map_view.terrain
	hud.controls.show_tips = bool(Save.get_setting("show_tips", true)) and not _skip_onboarding and not Game.is_daily() and not _demo
	editor.toast_requested.connect(hud.show_toast)
	editor.settings_requested.connect(_open_settings)
	editor.stock_drop_requested.connect(_on_stock_drop)
	editor.passenger_picked.connect(_open_room)
	editor.station_picked.connect(_inspect_station)
	editor.station_snapped.connect(_on_station_snapped)
	hud.name_submitted.connect(_on_player_name_submitted)
	if Cloud != null:
		Cloud.updated.connect(_on_cloud_updated)

	var grain_layer := CanvasLayer.new()
	grain_layer.name = "Grain"
	grain_layer.layer = 5
	add_child(grain_layer)
	var grain := ColorRect.new()
	grain.name = "GrainRect"
	grain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = PAPER_GRAIN
	grain.material = mat
	grain_layer.add_child(grain)

	# ---------------------------------------------------------------------------
# 开局内容 / 演示姿态
# ---------------------------------------------------------------------------

func _start_session() -> void:
	Game.author_recorded = false
	if _pose == "week":
		level.week_seconds = 7.0
	if _pose == "night":
		level.start_hour = 19.0
	simulation = Simulation.new(network, level, Game.rng)
	if Game.config.is_challenge():
		simulation.challenge_limit = Game.config.event.seconds
		simulation.challenge_target = Game.config.event.target
		_event_best = Dispatch.best(Game.config.event.id)
	_schedule_save()
	simulation.milestones.enabled = not Game.config.is_special() and not Game.city.is_custom \
		and not _demo and _smoke_ticks < 0 and _shot_path.is_empty() and _pose.is_empty()
	hud.simulation = simulation
	heat_layer.sim = simulation
	if level.urban:
		var markers := preload("res://view/urban_layer.gd").new()
		markers.sim = simulation
		markers.z_index = 213
		station_layer.add_child(markers)
		markers.z_as_relative = false
	_apply_city_events()
	simulation.screen_size = get_viewport_rect().size
	if camera != null:
		simulation.current_camera_zoom = camera.zoom.x
	if hud != null:
		hud.map_name = Game.city.display_name() if Game.city != null else ""
	if editor != null:
		editor.simulation = simulation
	simulation.game_over.connect(_on_game_over)
	simulation.week_completed.connect(_on_week_completed)
	simulation.passengers_delivered.connect(_on_passengers_delivered)
	simulation.journey_finished.connect(_on_journey_finished)
	simulation.overload_started.connect(_on_overload_started)
	simulation.puzzle_ended.connect(_on_puzzle_ended)
	simulation.contract_paid.connect(_on_contract_paid)
	simulation.accounts_closed.connect(_on_accounts_closed)
	simulation.passenger_boarded.connect(func(id: int): Audio.play("board", id))
	simulation.passenger_transferred.connect(func(st: Station): Audio.play("transfer", st.shape))
	simulation.train_deployed.connect(func(id: int): Audio.play("depart", id))
	network.station_added.connect(_on_station_added)

	if not Game.resume_data.is_empty():
		_restoring = true
		var saved := Game.resume_data
		Game.resume_data = {}
		var loaded := NetworkCheckpoint.restore(simulation, saved)
		_restoring = false
		if loaded:
			_apply_city_events()
			if level.campaign:
				Game.speed = saved.speed
				campaign.start(true)
				return
			if simulation.current_camera_zoom <= 0.0:
				simulation.current_camera_zoom = simulation.framed_zoom_target()
			camera.zoom = Vector2.ONE * simulation.current_camera_zoom
			Game.speed = clampf(saved.speed, 1.0, 3.0)
			Game.paused = true
			_schedule_save()
			hud.show_toast(Loc.t("运营已恢复，点击播放继续", "Service restored · press Play to resume"))
			return
		_reject_start(Loc.t("无法恢复这份进度，原存档已保留。", "Could not restore this run. Your save is intact."))
		return
	if level.campaign:
		campaign.start(false)
	elif level.sandbox:
		camera.zoom = Vector2.ONE
		simulation.current_camera_zoom = 1.0
		for stop in Game.design.stops:
			network.add_station(Vector2(stop[0], stop[1]), stop[2])
		Game.paused = true
	elif Game.is_puzzle():
		camera.zoom = Vector2.ONE
		simulation.current_camera_zoom = 1.0
		simulation.mission.populate(network)
		if editor.reuse_puzzle_routes(Game.pending_puzzle_routes):
			hud.show_toast(Loc.t("已沿用线路。可重新分配车辆和换乘中心。", "Routes restored. Reassign your fleet and hubs."))
		Game.pending_puzzle_routes = {}
		if simulation.mission.id == "workshop" and Game.community_id == "":
			simulation.solution_history = preload("res://sim/solution_history.gd").new()
		simulation.ops.generated = network.total_waiting()
		Game.paused = true
		hud.map_name = simulation.mission.title()
	elif _demo:
		# 所有演示都用自适应布局，适配 2400×1200 大地图与新增水系
		var demo_seed := 3
		if Game.city_id != CityMaps.default_city_id():
			demo_seed = hash("citydemo-" + Game.city_id)
		DemoSetup.build_adaptive(network, level, demo_seed)
		DemoSetup.seed_passengers(network)
		_advance_sim(480)
		_apply_pose()
	elif Game.is_tutorial():
		_setup_tutorial()
	else:
		if Game.is_manager():
			# 管理模式：固定 1x，一次性生成 40 座车站，之后不再生成
			if camera != null:
				camera.zoom = Vector2.ONE
				simulation.current_camera_zoom = 1.0
			simulation.spawner.spawn_rect = simulation.spawn_world_rect()
			simulation.spawner.spawn_manager_layout(network, 40, level.station_shape_weights)
		else:
			# 开局固定三座基础车站：圆形（居民区）、三角形（商务区）、方形（车站）
			simulation.spawner.spawn_rect = simulation.spawn_world_rect()
			simulation.spawner.spawn_starting_trio(network)
		if network.stations.size() < (40 if Game.is_manager() else 3):
			_reject_start(Loc.t("可连通的陆地不足，请调整地形或选择其他城市。",
				"Not enough connected land. Adjust terrain or choose another city."))


## 自制地图可能没有满足间距和桥隧预算的开局。空局不记分，也不覆盖已有进度。
func _reject_start(message: String) -> void:
	_restoring = true
	Game.paused = true
	Game.menu_notice = message
	Game.menu_page = "cities"
	editor.set_process_unhandled_input(false)
	get_tree().reload_current_scene.call_deferred()


## 新手教程：三座固定位置的实际站台，不随机生成，不自动配车。
func _setup_tutorial() -> void:
	if camera != null:
		camera.zoom = Vector2(2.0, 2.0)
		simulation.current_camera_zoom = 2.0
	_tutorial_station_a = network.add_station(Vector2(850, 500), Shape.Kind.CIRCLE)
	_tutorial_station_b = network.add_station(Vector2(1250, 500), Shape.Kind.SQUARE)
	_tutorial_station_c = network.add_station(Vector2(1050, 780), Shape.Kind.TRIANGLE)
	network.touch()
	_tutorial = TutorialController.new()
	_tutorial.setup(network, simulation, _tutorial_station_a,
		_tutorial_station_b, _tutorial_station_c)
	_tutorial.step_changed.connect(_on_tutorial_step_changed)
	_tutorial.finished.connect(_on_tutorial_finished)
	_tutorial_upgrade_offered = false
	if hud != null:
		hud.map_name = Loc.t("新手教程", "Tutorial")
	_refresh_tutorial_hud()


func _on_tutorial_step_changed(_index: int) -> void:
	Audio.play("stamp")
	_refresh_tutorial_hud()
	if _tutorial != null and _tutorial.step == 11 and not _tutorial_upgrade_offered:
		_tutorial_upgrade_offered = true
		# 复用正式周结算：HUD 周卡弹窗、暂停和选卡逻辑都不另写一套
		simulation.offer_week_reward()


func _refresh_tutorial_hud() -> void:
	if hud == null or _tutorial == null:
		return
	hud.tutorial_active = true
	hud.tutorial_complete = _tutorial.completed
	hud.tutorial_step = _tutorial.step
	hud.tutorial_total = TutorialController.TOTAL_STEPS
	hud.tutorial_title = _tutorial.title()
	hud.tutorial_body = _tutorial.body()
	hud.tutorial_hint = _tutorial.hint()
	hud.tutorial_highlights = _tutorial.highlights()
	hud.queue_redraw()


func _on_tutorial_finished() -> void:
	if Save != null:
		Save.mark_tutorial_done()
	Game.paused = true
	if editor != null:
		editor.set_process_unhandled_input(false)
	_refresh_tutorial_hud()


func _finish_tutorial_to_menu() -> void:
	Game.paused = false
	_tutorial = null
	if hud != null:
		hud.tutorial_active = false
	Game.pending_config = null
	Game.pending_mode = -1
	get_tree().reload_current_scene()


func _start_after_tutorial() -> void:
	Game.paused = false
	_tutorial = null
	if hud != null:
		hud.tutorial_active = false
	Game.pending_config = RunConfig.classic()
	Game.pending_mode = -1
	Game.pending_city = Game.city_id
	get_tree().reload_current_scene()


func _apply_pose() -> void:
	if _pose in ["insert", "riders", "pick", "interchange"] \
			and (network.lines.is_empty() or network.stations.size() < 7):
		return
	match _pose:
		"shop":
			_open_shop()
		"carriages":
			if not network.lines.is_empty() and not network.lines[0].trains.is_empty():
				var carriage_train: Train = network.lines[0].trains[0]
				carriage_train.carriages = 3
				carriage_train.refresh_capacity()
				var carriage_line: MetroLine = network.lines[0]
				if carriage_line.geometry.is_drawable():
					var mid := carriage_line.geometry.total_length * 0.45
					carriage_train.dist = mid
					carriage_train.target_dist = mid
					carriage_train.state = Train.State.MOVING
		"draft":
			var st := network.add_station(Vector2(1300, 880), Shape.Kind.TRIANGLE)
			editor.begin_gesture(st.pos)
			editor.move_gesture(Vector2(1470, 720))
			editor.move_gesture(Vector2(1080, 520))
			editor.set_process_unhandled_input(false)
		"insert":
			var line: MetroLine = network.lines[0]
			var offs := line.geometry.stop_offsets
			var mid := Vector2.ZERO
			for i in range(offs.size() - 1):
				var candidate := line.geometry.sample((offs[i] + offs[i + 1]) * 0.5).origin
				if network.station_at(candidate, 48.0) == null:
					mid = candidate
					break
			editor.begin_gesture(mid)
			editor.move_gesture(network.stations[6].pos)
			editor.set_process_unhandled_input(false)
		"riders":
			var line: MetroLine = network.lines[0]
			if not line.trains.is_empty() and line.stops.size() >= 4:
				var train: Train = line.trains[0]
				train.riders.clear()
				for i in mini(train.capacity, 6):
					train.riders.append(Passenger.new(Shape.Kind.TRIANGLE))
				var seg := 2
				train.stop_index = seg
				train.target_index = seg + 1
				train.target_dist = line.geometry.stop_offsets[seg + 1]
				train.dist = (line.geometry.stop_offsets[seg] + line.geometry.stop_offsets[seg + 1]) * 0.5
				train.state = Train.State.MOVING
				train.line_version = line.version
			editor.set_process_unhandled_input(false)
		"interchange":
			var st: Station = network.stations[6]
			st.capacity = 12
			for i in 5:
				st.waiting.append(Passenger.new(Shape.Kind.SQUARE))
			_advance_sim(90)
		"overload":
			var st := network.add_station(Vector2(1450, 900), Shape.Kind.DIAMOND)
			for i in 9:
				st.waiting.append(Passenger.new(Shape.Kind.CIRCLE))
			_advance_sim(420)
		"gameover":
			level.overload_grace = 3.0
			var st := network.add_station(Vector2(1450, 900), Shape.Kind.DIAMOND)
			for i in 9:
				st.waiting.append(Passenger.new(Shape.Kind.CIRCLE))
			_advance_sim(300)
		"pick":
			# 演示：从底栏把一列车拖到线路上
			simulation.inventory_trains += 1
			simulation.inventory_interchanges += 1
			if not network.lines.is_empty():
				var line: MetroLine = network.lines[0]
				var drop := line.geometry.sample(line.geometry.total_length * 0.5).origin
				editor.begin_stock_drag("train", hud.stock_icon_center("train"))
				editor.move_gesture(drop)
				editor.set_process_unhandled_input(false)
		"settings":
			Game.paused = true
			hud.show_settings()
			_sync_settings_values()
			if _name_edit_arg and Save != null:
				hud.show_name_editor(String(Save.get_setting("player_name", "玩家")))
			editor.set_process_unhandled_input(false)
		"cancel":
			if not network.lines.is_empty():
				hud.show_line_cancel(network.lines[0].id)
				Game.paused = true
				editor.set_process_unhandled_input(false)
		"overlap":
			# 调试姿态：让前两条线完全重叠，检查渲染偏移与端点手柄错开
			if network.lines.size() >= 2:
				var src: MetroLine = network.lines[0]
				var dst: MetroLine = network.lines[1]
				dst.stops.clear()
				for st in src.stops:
					dst.stops.append(st)
				dst.is_loop = src.is_loop
				dst.bend_flips = src.bend_flips.duplicate()
				dst.detours = src.detours.duplicate()
				dst.rebuild()
				network.touch()
		"carriages":
			simulation.apply_upgrade("carriage")
			simulation.apply_upgrade("carriage")
			_advance_sim(30)
			var placed := 0
			for line in network.lines:
				if line.trains.is_empty():
					continue
				var train: Train = line.trains[0]
				var pos := line.geometry.sample(train.dist).origin
				if simulation.place_carriage(pos):
					placed += 1
				if placed >= 2:
					break
			_advance_sim(30)
		"loop":
			if network.lines.size() >= 1 and network.stations.size() > 7:
				var line: MetroLine = network.lines[0]
				line.stops.clear()
				for index in [1, 2, 7, 6]:
					line.add_stop(network.stations[index])
				line.is_loop = true
				line.rebuild()
				network.touch()
				_advance_sim(90)
		"legacy":
			# 演示：编辑线路后，列车沿旧线跑完，旧线以浅色保留
			if not network.lines.is_empty() and network.lines[0].stops.size() > 3:
				var line: MetroLine = network.lines[0]
				if not line.trains.is_empty():
					var train: Train = line.trains[0]
					# 先把车放到旧线中段，保证旧线收尾过程可见
					train.dist = line.geometry.total_length * 0.5
					train.speed = 0.0
					var nearest := 0
					var best := INF
					for i in line.geometry.stop_offsets.size():
						var diff := absf(line.geometry.stop_offsets[i] - train.dist)
						if diff < best:
							best = diff
							nearest = i
					train.stop_index = nearest
					train.dir = 1
					train.target_index = mini(nearest + 1, line.stops.size() - 1)
					train.target_dist = line.geometry.stop_offsets[train.target_index]
					train.state = Train.State.MOVING
					train.line_version = line.version
				editor._push_undo()
				# 交换两个中途站，让旧线和新线明显不同
				var swapped: Station = line.stops[1]
				line.stops[1] = line.stops[2]
				line.stops[2] = swapped
				line.rebuild()
				network.touch()
				_advance_sim(4)
		"near-line":
			# 演示：在弯折前放一个 12px 远的站，白线会跨过折点、跟着线路转弯
			if not network.lines.is_empty():
				var line: MetroLine = network.lines[0]
				var marker_offset := line.geometry.total_length * 0.55
				for entry in line.geometry.curve_entries:
					var bend_offset := float(entry.x)
					if bend_offset < 50.0:
						continue
					var candidate_offset := bend_offset - 45.0
					var candidate := line.geometry.sample(candidate_offset).origin
					if network.station_at(candidate, 90.0) == null:
						marker_offset = candidate_offset
						break
				var xf := line.geometry.sample(marker_offset)
				var normal := xf.x.rotated(PI * 0.5)
				network.add_station(xf.origin + normal * 12.0, Shape.Kind.STAR)
				_advance_sim(2)
		"segment-dwell":
			# 演示：拖线段时在端点站上停留，红色进度环
			if not network.lines.is_empty() and network.lines[0].stops.size() >= 2:
				var line: MetroLine = network.lines[0]
				var offsets := line.geometry.stop_offsets
				var mid := line.geometry.sample((offsets[0] + offsets[1]) * 0.5).origin
				editor.begin_gesture(mid)
				editor.move_gesture(line.stops[0].pos)
				editor.advance(1.0)
				editor.set_process_unhandled_input(false)
		"relocate":
			# 演示：拖车换线时，车先靠站下客，目标位置显示浅色车
			if network.lines.size() >= 2 and not network.lines[0].trains.is_empty():
				var from_line: MetroLine = network.lines[0]
				var to_line: MetroLine = network.lines[1]
				var train: Train = from_line.trains[0]
				var target := to_line.geometry.sample(to_line.geometry.total_length * 0.5).origin
				simulation.request_train_relocation(train, from_line, to_line, target)
				_advance_sim(40)
		"metropolis":
			# 演示：城镇发展到大都市，车站变多，相机拉到最远
			var shapes := [
				Shape.Kind.CIRCLE, Shape.Kind.SQUARE, Shape.Kind.TRIANGLE,
				Shape.Kind.PLUS, Shape.Kind.STAR, Shape.Kind.DIAMOND,
				Shape.Kind.PENTAGON, Shape.Kind.HEXAGON, Shape.Kind.OCTAGON,
				Shape.Kind.RING, Shape.Kind.SEMICIRCLE, Shape.Kind.CLOVER,
			]
			for i in 30:
				var candidate := Vector2(320.0 + float(i % 6) * 360.0,
					260.0 + float(i / 6) * 200.0)
				if network.station_at(candidate, 90.0) == null \
						and not network.is_point_in_water(candidate):
					network.add_station(candidate, shapes[i % shapes.size()])
			_advance_sim(30)
			if camera != null:
				var target_zoom := simulation.camera_zoom_target()
				camera.zoom = Vector2(target_zoom, target_zoom)
		"landmark":
			# 演示：把鼠标"放"在一座车站上，显示地标名称
			if not network.stations.is_empty():
				editor.hover_station = network.stations[0]
				_advance_sim(2)
		"train-drag":
			if network.lines.size() >= 2 and not network.lines[0].trains.is_empty():
				var source_line: MetroLine = network.lines[0]
				var train: Train = source_line.trains[0]
				editor.begin_gesture(source_line.geometry.sample(train.dist).origin)
				var target_line: MetroLine = network.lines[network.lines.size() - 1]
				editor.move_gesture(
					target_line.geometry.sample(target_line.geometry.total_length * 0.5).origin
				)
				editor.set_process_unhandled_input(false)
		"boarding":
			# 演示：列车停站后逐个上下客（每 0.5s 一名），站上有呼吸提示环
			if not network.lines.is_empty() and network.lines[0].stops.size() >= 2:
				var line: MetroLine = network.lines[0]
				var station: Station = line.stops[0]
				if line.trains.is_empty():
					simulation._spawn_train_at(line, station.pos)
				var train: Train = line.trains[0]
				train.dist = line.geometry.stop_offsets[0]
				train.stop_index = 0
				train.target_index = 1
				train.speed = 0.0
				train.riders.clear()
				for i in 4:
					station.waiting.append(Passenger.new(line.stops[1].shape))
				simulation._begin_stop(train, line, station)
				train.state = Train.State.DWELL
				_advance_sim(20)
				editor.set_process_unhandled_input(false)
		"express":
			# 演示：新干线 + 放大后的资源图标
			simulation.inventory_high_speed = 2
			if network.lines.size() >= 2:
				var line: MetroLine = network.lines[1]
				var mid := line.geometry.sample(line.geometry.total_length * 0.5).origin
				simulation.place_train(line, mid, true)
			_advance_sim(30)
		"paused":
			Game.paused = true
			hud.paused = true
			editor.set_process_unhandled_input(false)
		"night":
			_advance_sim(60)
		_:
			pass


func _advance_sim(ticks: int) -> void:
	for i in ticks:
		if simulation != null:
			simulation.tick(Simulation.STEP)


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			_shot_path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--shot-delay="):
			_shot_delay = maxf(0.1, float(arg.trim_prefix("--shot-delay=")))
		elif arg.begins_with("--seed="):
			_seed = int(arg.trim_prefix("--seed="))
		elif arg.begins_with("--smoke="):
			_smoke_ticks = int(arg.trim_prefix("--smoke="))
		elif arg.begins_with("--pose="):
			_pose = arg.trim_prefix("--pose=")
		elif arg.begins_with("--mode="):
			var mode_key := arg.trim_prefix("--mode=")
			Game.pending_config = RunConfig.from_key(mode_key)
			_mode_arg = -1
		elif arg.begins_with("--lang="):
			_lang_arg = arg.trim_prefix("--lang=")
		elif arg.begins_with("--city="):
			_city_arg = arg.trim_prefix("--city=")
		elif arg.begins_with("--open="):
			_open_arg = arg.trim_prefix("--open=")
		elif arg == "--name-edit":
			_name_edit_arg = true
		elif arg == "--cloud-post-test":
			_cloud_post_test = true
		elif arg == "--demo":
			_demo = true
		elif arg == "--skip-onboarding":
			_skip_onboarding = true
		elif arg == "--force-onboarding":
			_force_onboarding = true


func _print_stats() -> void:
	print("SMOKE_OK mode=%s stations=%d lines=%d trains=%d delivered=%d waiting=%d seed=%d" % [
		Game.mode_key,
		network.stations.size(),
		network.lines.size(),
		network.train_count(),
		0 if simulation == null else simulation.delivered,
		network.total_waiting(),
		Game.run_seed,
	])


func _run_smoke() -> void:
	await get_tree().process_frame
	if simulation != null:
		_advance_sim(_smoke_ticks)
	_print_stats()
	await Audio.finish()
	get_tree().quit(0)


func _run_cloud_post_test() -> void:
	await get_tree().create_timer(0.5).timeout
	if Cloud != null:
		Cloud.submit_best("classic", "cloud_smoke_city", 42)
	await get_tree().create_timer(3.0).timeout
	print("CLOUD_POST_TEST_DONE")
	await Audio.finish()
	get_tree().quit(0)


func _capture_and_quit() -> void:
	await get_tree().create_timer(_shot_delay).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var err := image.save_png(_shot_path)
	_print_stats()
	print("SCREENSHOT ", _shot_path, " err=", err)
	await Audio.finish()
	get_tree().quit(0 if err == OK else 1)
