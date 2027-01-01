class_name Profile
extends RefCounted
## 玩家档案：设置 + 各模式最高分 + 每日成绩。
## 纯数据对象，文件读写交给 Save 自动加载；测试只测序列化与记录逻辑。

## 无版本字段的旧档按第 0 版读取。保留来源版本，防止旧程序改写新格式。
const VERSION := 2
const RELEASE := "1.2.0"
const INTERVALS := [30, 60, 120]
const FONT_SCALES := [1.0, 1.12, 1.24]
const DEFAULT_SETTINGS := {
	"master_volume": 0.8,
	"music_volume": 0.7,
	"sfx_volume": 1.0,
	"fullscreen": false,
	"language": "zh",
	"city": "paper",
	"player_name": "玩家",
	"player_id": "",
	"accessible_colors": false,
	"show_tips": true,
	"city_events": true,
	"adaptive_music": true,
	"puzzle_stars": {},
	"honors": {},
	"campaigns": {},
	"puzzle_best": {},
	"legacy_puzzle_stars": {},
	"legacy_puzzle_best": {},
	"has_player_name": false,
	"tutorial_done": false,
	"onboarding_version": 0,
	"station_remove_time": 0.8,
	"font_step": 0,
	"reduce_motion": false,
	"pause_on_blur": true,
	"autosave_interval": 60,
	"submit_scores": true,
	"seen_release": "",
}

var source_version := VERSION
var settings := {}
## 模式 key -> 最高分
var best := {}
## 日期 "YYYY-MM-DD" -> 当日最高分
var daily := {}
## 每日挑战已用机会：日期 -> true
var daily_attempts := {}
## "mode|city_id" -> 该地图最高分
var map_best := {}


func _init() -> void:
	settings = DEFAULT_SETTINGS.duplicate(true)
	best = {}
	daily = {}
	daily_attempts = {}
	map_best = {}


func get_setting(setting_key: String, fallback: Variant = null) -> Variant:
	return settings.get(setting_key, fallback)


func set_setting(setting_key: String, value: Variant) -> void:
	settings[setting_key] = value


## 改版前后的解谜时间分开显示。成就按每一关跨版本的最高星级统计，不重复相加。
func medal_ratings() -> Dictionary:
	var current: Dictionary = settings.puzzle_stars.duplicate()
	for id in settings.legacy_puzzle_stars:
		current[id] = maxi(current.get(id, 0), settings.legacy_puzzle_stars[id])
	return current


func record_puzzle(id: String, stars: int, seconds: float) -> void:
	if id not in DispatchPuzzles.IDS or stars < 1 or stars > 3 or seconds <= 0.0 or not is_finite(seconds):
		return
	var ratings: Dictionary = settings["puzzle_stars"]
	var times: Dictionary = settings["puzzle_best"]
	ratings[id] = maxi(stars, int(ratings.get(id, 0)))
	times[id] = minf(seconds, float(times.get(id, seconds)))


## 记录一局成绩；返回是否刷新了该模式最高分。
func record_score(mode_key: String, score: int) -> bool:
	var previous := int(best.get(mode_key, 0))
	if score > previous:
		best[mode_key] = score
		return true
	return false


func best_score(mode_key: String) -> int:
	return int(best.get(mode_key, 0))


## 记录每日成绩；返回是否刷新当日最高分。
func record_daily(date_string: String, score: int) -> bool:
	if date_string == "":
		return false
	var previous := int(daily.get(date_string, 0))
	if score > previous:
		daily[date_string] = score
		return true
	return false


func daily_best(date_string: String) -> int:
	return int(daily.get(date_string, 0))


func daily_attempt_used(date_string: String) -> bool:
	return bool(daily_attempts.get(date_string, false))


func mark_daily_attempt(date_string: String) -> void:
	if date_string != "":
		daily_attempts[date_string] = true


func map_best_score(mode_key: String, city_id: String) -> int:
	return int(map_best.get("%s|%s" % [mode_key, city_id], 0))


func record_map_score(mode_key: String, city_id: String, score: int) -> bool:
	var key := "%s|%s" % [mode_key, city_id]
	var previous := int(map_best.get(key, 0))
	if score > previous:
		map_best[key] = score
		return true
	return false


func to_json() -> String:
	return JSON.stringify({
		"version": VERSION,
		"settings": settings,
		"best": best,
		"daily": daily,
		"daily_attempts": daily_attempts,
		"map_best": map_best,
	})


## JSON 数字通常会读成浮点。逐项检查，单个异常字段不应导致其他进度丢失。
static func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _valid_scores(raw: Variant, table: String) -> Dictionary:
	var result := {}
	if raw is Dictionary:
		for key in raw:
			var value: Variant = raw[key]
			if table == "daily_attempts":
				if value is bool:
					result[key] = value
				continue
			if not _is_number(value) or value <= 0:
				continue
			if table in ["puzzle_best", "legacy_puzzle_best"]:
				result[key] = float(value)
			elif value < 9.0e18 and float(value) == floorf(value) and (table not in ["puzzle_stars", "legacy_puzzle_stars", "campaigns"] or value <= 3):
				result[key] = int(value)
	return result


static func _read_setting(key: String, value: Variant) -> Variant:
	var fallback: Variant = DEFAULT_SETTINGS[key]
	if fallback is Dictionary:
		return _valid_scores(value, key)
	if fallback is float or fallback is int:
		if not _is_number(value):
			return fallback
		match key:
			"master_volume", "music_volume", "sfx_volume": return clampf(value, 0.0, 1.0)
			"station_remove_time": return clampf(value, 0.4, 2.0)
			"onboarding_version": return int(clampf(value, 0, 100000))
			"font_step": return int(value) if value >= 0 and value < FONT_SCALES.size() and value == floorf(value) else fallback
			"autosave_interval": return int(value) if value >= 0 and value <= INTERVALS.back() and value == floorf(value) and INTERVALS.has(int(value)) else fallback
	if typeof(value) != typeof(fallback) or (key == "language" and value not in ["zh", "en"]):
		return fallback
	return value


## 解析失败时返回 null，调用方可尝试上一份档案。
static func from_json(text: String) -> Profile:
	var parser := JSON.new()
	if parser.parse(text) != OK or not (parser.data is Dictionary):
		return null
	var data: Dictionary = parser.data
	var version: Variant = data.get("version", 0)
	if not _is_number(version) or version < 0 or version != floorf(version):
		return null
	var profile := Profile.new()
	profile.source_version = int(minf(version, VERSION + 1))
	var loaded_settings: Variant = data.get("settings", {})
	if loaded_settings is Dictionary:
		var source: Dictionary = loaded_settings
		for key in DEFAULT_SETTINGS:
			if source.has(key):
				profile.settings[key] = _read_setting(key, source[key])
		if profile.source_version == 0 and not source.has("has_player_name"):
			var name := String(profile.settings.player_name).strip_edges()
			profile.settings.has_player_name = name != "" and name != DEFAULT_SETTINGS.player_name
	profile.best = _valid_scores(data.get("best"), "best")
	profile.daily = _valid_scores(data.get("daily"), "daily")
	profile.daily_attempts = _valid_scores(data.get("daily_attempts"), "daily_attempts")
	profile.map_best = _valid_scores(data.get("map_best"), "map_best")
	if profile.source_version == 0:
		# 旧的经典模式组合曾使用完整名称。保留两种写法中的较高纪录。
		for table in [profile.best, profile.map_best]:
			for old in table.keys():
				var mode := String(old).get_slice("|", 0)
				if mode not in ["classic_endless", "classic_manager"]:
					continue
				var canonical := String(old).trim_prefix("classic_")
				table[canonical] = maxi(table[old], table.get(canonical, 0))
				table.erase(old)
	if profile.source_version < 2:
		profile._upgrade_medals()
	return profile


func _upgrade_medals() -> void:
	const Medals := preload("res://sim/milestones.gd")
	settings.legacy_puzzle_stars = settings.puzzle_stars
	settings.legacy_puzzle_best = settings.puzzle_best
	settings.puzzle_stars = {}
	settings.puzzle_best = {}
	# 旧成就到达目标就停止计数。三档客运量共用同一项统计，按可信的最高值补齐。
	# 只采信内置城市的常规生存分榜。无尽为 30 秒均值，发展为票款，不能换算成人数。
	var history: Dictionary = settings.honors
	var riders := maxi(history.get("first", 0), maxi(history.get("hundred", 0), history.get("thousand", 0)))
	var fares := int(history.get("fares", 0))
	for city in Medals.CITIES:
		for mode in ["classic", "manager"]:
			riders = maxi(riders, map_best_score(mode, city))
			fares = maxi(fares, map_best_score("development" if mode == "classic" else "development_manager", city))
	Medals.merge(history, {"first": riders, "hundred": riders, "thousand": riders, "fares": fares})
	Medals.merge(history, Medals.puzzle_totals(medal_ratings()))
