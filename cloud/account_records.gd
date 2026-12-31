extends RefCounted
## 只传递内置城市的数字纪录。本机身份、公开昵称、游戏设置和创作内容不属于账号备份。
const Medals := preload("res://sim/milestones.gd")
const FIELDS := ["best", "map_best", "campaigns", "honors", "puzzle_stars",
	"legacy_puzzle_stars", "puzzle_best", "legacy_puzzle_best"]
const STARS := ["campaigns", "puzzle_stars", "legacy_puzzle_stars"]
const SECONDS := ["puzzle_best", "legacy_puzzle_best"]


static func _valid_key(field: String, key: String, modes: Array[String]) -> bool:
	match field:
		"best": return key in modes
		"map_best":
			var pair := key.split("|")
			return pair.size() == 2 and pair[0] in modes and pair[1] in Medals.CITIES
		"honors": return key in Medals.GOALS or key in Medals.CITIES
		"campaigns": return key in Medals.CITIES
		_: return key in DispatchPuzzles.IDS


static func _scores(profile: Profile, field: String) -> Dictionary:
	match field:
		"best": return profile.best
		"map_best": return profile.map_best
		_: return profile.settings[field]


static func _modes() -> Array[String]:
	var modes: Array[String] = []
	for config in RunConfig.leaderboard_configs():
		modes.append(config.key())
	return modes


static func _valid(field: String, value: Variant) -> bool:
	if not Profile._is_number(value) or value <= 0 or value > 9007199254740991:
		return false
	if field in SECONDS:
		return value <= 31536000
	return float(value) == floorf(value) and (field not in STARS or value <= 3)


static func collect(profile: Profile) -> Dictionary:
	var snapshot := {}
	var modes := _modes()
	for field in FIELDS:
		var table := _scores(profile, field)
		var row := {}
		for key in table:
			if key is String and _valid_key(field, key, modes) and _valid(field, table[key]):
				row[key] = table[key]
		if not row.is_empty():
			snapshot[field] = row
	return snapshot


## 检查整份回复之后才合并。网络请求期间玩家取得的新纪录也会被保留。
static func merged(profile: Profile, snapshot: Variant) -> Profile:
	if not snapshot is Dictionary or profile.source_version > Profile.VERSION:
		return null
	var modes := _modes()
	var updated := Profile.new()
	updated.settings = profile.settings.duplicate(true)
	updated.best = profile.best.duplicate()
	updated.map_best = profile.map_best.duplicate()
	updated.daily = profile.daily.duplicate()
	updated.daily_attempts = profile.daily_attempts.duplicate()
	for field in snapshot:
		if field not in FIELDS or not snapshot[field] is Dictionary:
			return null
		var table := _scores(updated, field)
		for key in snapshot[field]:
			var value: Variant = snapshot[field][key]
			if not key is String or not _valid_key(field, key, modes) or not _valid(field, value):
				return null
			if field in SECONDS:
				table[key] = minf(table.get(key, value), value)
			else:
				table[key] = maxi(table.get(key, 0), int(value))
	Medals.merge(updated.settings.honors, Medals.puzzle_totals(updated.medal_ratings()))
	return updated
