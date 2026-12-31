extends Node
## 存档与设置：读写 user://profile.json，并把设置应用到音频 / 窗口 / 语言。
## 注意：在受限沙箱里 user:// 可能不可写，此时只警告、不崩溃（游戏照常运行）。

const PROFILE_PATH := "user://profile.json"
var profile_path := PROFILE_PATH

var profile: Profile = null
var recovered := false
var read_only := false
var write_failed := false


func _ready() -> void:
	profile = Profile.new()
	# 命令行实验和测试使用自己的主循环与临时存档，不迁移玩家的正式档案。
	if DisplayServer.get_name() == "headless" and get_tree().get_script() != null:
		return
	var had_profile := load_profile()
	ensure_player_id()
	_migrate_onboarding(had_profile)
	if profile.source_version < Profile.VERSION:
		save_profile()
	apply_settings()


## 旧档保留已完成的标记，新玩家可以直接开局，按需开启完整教程。
func _migrate_onboarding(had_profile: bool) -> void:
	if int(profile.get_setting("onboarding_version", 0)) >= 1:
		return
	if had_profile:
		# 不以“有档案”推断玩家同意公开署名。
		profile.set_setting("tutorial_done", true)
	else:
		profile.set_setting("has_player_name", false)
		profile.set_setting("tutorial_done", false)
	profile.set_setting("onboarding_version", 1)
	save_profile()


func needs_player_name() -> bool:
	return not bool(profile.get_setting("has_player_name", false))


func mark_player_name(value: String) -> void:
	profile.set_setting("player_name", value)
	profile.set_setting("has_player_name", true)
	save_profile()


func tutorial_done() -> bool:
	return bool(profile.get_setting("tutorial_done", false))


func record_puzzle(id: String, stars: int, seconds: float) -> void:
	profile.record_puzzle(id, stars, seconds)
	save_profile()


func mark_tutorial_done() -> void:
	profile.set_setting("tutorial_done", true)
	save_profile()


## 云端排行榜的匿名玩家 ID（一机一号，随档案保存）。
func ensure_player_id() -> String:
	var existing := String(profile.get_setting("player_id", ""))
	if existing != "":
		return existing
	var bytes := Crypto.new().generate_random_bytes(16)
	var hex := bytes.hex_encode()
	var pid := "%s-%s-%s-%s-%s" % [
		hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4),
		hex.substr(16, 4), hex.substr(20, 12),
	]
	profile.set_setting("player_id", pid)
	save_profile()
	return pid


func player_id() -> String:
	return ensure_player_id()


func _read_profile(path: String) -> Profile:
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var text := file.get_as_text()
	file.close()
	return Profile.from_json(text)


func load_profile() -> bool:
	recovered = false
	read_only = false
	for path in [profile_path, profile_path + ".bak"]:
		var loaded := _read_profile(path)
		if loaded != null:
			profile = loaded
			recovered = path != profile_path
			read_only = loaded.source_version > Profile.VERSION
			return true
	return false


## 先写到同目录，校验后再替换。中断写入时不截断主档，损坏的主档不覆盖上次备份。
func save_profile() -> bool:
	write_failed = not _write_profile()
	return not write_failed


func _write_profile() -> bool:
	if read_only or profile.source_version > Profile.VERSION:
		return false
	var previous := _read_profile(profile_path)
	if previous != null and previous.source_version > Profile.VERSION:
		read_only = true
		return false
	# 常规备份会轮换，额外保留首次升级前的原始档案。
	var original := previous
	var original_path := profile_path
	if original == null and profile.source_version < Profile.VERSION:
		original_path += ".bak"
		original = _read_profile(original_path)
	if original != null and original.source_version < Profile.VERSION:
		var backup := profile_path + (".pre12" if original.source_version == 0 else ".pre13")
		if not FileAccess.file_exists(backup) and DirAccess.copy_absolute(original_path, backup) != OK:
			return false
	var staging := profile_path + ".tmp"
	var file := FileAccess.open(staging, FileAccess.WRITE)
	if file == null:
		push_warning("无法写入存档（user:// 不可写）: %s" % str(FileAccess.get_open_error()))
		return false
	var data := profile.to_json()
	file.store_string(data)
	file.close()
	if FileAccess.get_file_as_string(staging) != data:
		push_warning("玩家档案写入不完整，已保留原档")
		return false
	if previous != null:
		if DirAccess.copy_absolute(profile_path, profile_path + ".bak") != OK:
			push_warning("玩家档案备份失败，已保留原档")
			return false
	if DirAccess.rename_absolute(staging, profile_path) != OK:
		push_warning("玩家档案替换失败，可从备份读取")
		return false
	profile.source_version = Profile.VERSION
	return true


func get_setting(setting_key: String, fallback: Variant = null) -> Variant:
	return profile.get_setting(setting_key, fallback)


func set_setting(setting_key: String, value: Variant) -> void:
	profile.set_setting(setting_key, value)
	apply_settings()
	save_profile()


## 记录一局成绩（每日模式同时写当日成绩）。
func record_run(mode_key: String, score: int, daily_date: String = "") -> void:
	profile.record_score(mode_key, score)
	if daily_date != "":
		profile.record_daily(daily_date, score)
	save_profile()


func best_score(mode_key: String) -> int:
	return profile.best_score(mode_key)


func daily_best(date_string: String) -> int:
	return profile.daily_best(date_string)


func daily_attempt_used(date_string: String) -> bool:
	return profile.daily_attempt_used(date_string)


func mark_daily_attempt(date_string: String) -> void:
	profile.mark_daily_attempt(date_string)
	save_profile()


func map_best(mode_key: String, city_id: String) -> int:
	return profile.map_best_score(mode_key, city_id)


func record_map_run(mode_key: String, city_id: String, score: int) -> void:
	profile.record_map_score(mode_key, city_id, score)
	save_profile()


func shares_scores() -> bool:
	return not read_only and not needs_player_name() and bool(get_setting("submit_scores", true))


func player_name() -> String:
	return String(profile.get_setting("player_name", "玩家"))


func apply_settings() -> void:
	var master := clampf(float(profile.get_setting("master_volume", 0.8)), 0.0, 1.0)
	var music := clampf(float(profile.get_setting("music_volume", 0.7)), 0.0, 1.0)
	if has_node("/root/Audio"):
		var audio := get_node("/root/Audio")
		audio.adaptive = bool(profile.get_setting("adaptive_music", true))
		audio.apply_volumes(master, music, float(profile.get_setting("sfx_volume", 1.0)))
	Loc.set_language(String(profile.get_setting("language", "zh")))
	if DisplayServer.get_name() != "headless":
		var fullscreen := bool(profile.get_setting("fullscreen", false))
		DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		)
