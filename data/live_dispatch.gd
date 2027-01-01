extends RefCounted
## 公告数据只含纯文本与内置规则。分组和活动纪录都留在本机，不进入邮箱档案。
const Store := preload("res://data/local_store.gd")
const FILE := "user://dispatch-v1.json"
const LIMIT := 16384
const PLATFORMS := ["windows", "android", "web"]
const MAX_TARGET := {180: 60, 300: 110, 480: 210}
const BONUSES := ["standard", "train", "carriage", "crossings"]
const TONES := ["news", "update", "service"]


static func platform() -> String:
	if OS.has_feature("web"):
		return "web"
	if OS.has_feature("android"):
		return "android"
	return "windows" if OS.has_feature("windows") else ""


static func _number(n: Variant, low: int, high: int) -> bool:
	return typeof(n) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(n)) and n >= low and n <= high and n == floor(n)


static func _text(s: Variant, max_length: int, optional := false) -> bool:
	if not s is String or s.length() > max_length or (not optional and s.strip_edges().is_empty()):
		return false
	if "<" in s or ">" in s:
		return false
	for i in s.length():
		var point: int = s.unicode_at(i)
		if point < 32 and point != 10 or point >= 0x202a and point <= 0x202e or point >= 0x2066 and point <= 0x2069:
			return false
	return true


static func _version(value: Variant) -> int:
	if not value is String or value.length() > 11:
		return -1
	var parts: PackedStringArray = value.split(".")
	if parts.size() != 3:
		return -1
	var version := 0
	for part in parts:
		if not part.is_valid_int() or part.length() > 3 or part != str(part.to_int()) or part.to_int() < 0:
			return -1
		version = version * 1000 + part.to_int()
	return version


static func _valid(item: Variant, event: bool, now: int) -> bool:
	if not item is Dictionary or not _number(item.get("starts"),1735689600,now) \
			or not _number(item.get("ends"),now+1,4102444800) or item.ends - item.starts > 90*86400:
		return false
	if not _text(item.get("title"),26) or not _text(item.get("title_en"),48,true):
		return false
	if not event:
		return item.size() == 7 and item.get("tone") in TONES and _text(item.get("body"),360) \
			and _text(item.get("body_en"),720,true)
	if item.size() != 10 or not _text(item.get("id"),24) or item.id.length() != 24 \
			or not item.id.is_valid_hex_number(false) or not item.get("city") in preload("res://data/campaigns.gd").CITIES:
		return false
	if not _number(item.get("seconds"),180,480) or not MAX_TARGET.has(int(item.seconds)):
		return false
	return item.get("bonus") in BONUSES and _number(item.get("seed"),1,999999999) \
		and _number(item.get("target"),5,MAX_TARGET[int(item.seconds)])


## {} 表示不支持的响应。合法空白返回只含 now，永不复用旧公告。
static func decode(raw: Variant, device: String, bucket: int, version := Profile.RELEASE) -> Dictionary:
	if not raw is Dictionary or not _number(raw.get("schema"),1,1) or not _number(raw.get("now"),1735689600,4102444800):
		return {}
	if not raw.has_all(["notice", "event"]):
		return {}
	var result := {"now": int(raw.now)}
	if raw.notice == null and raw.event == null:
		return result
	if raw.size() != 7 or not raw.get("platforms") is Array or not _number(raw.get("percent"),1,100) \
			or _version(raw.get("min_version")) < 1002000:
		return {}
	if not device in PLATFORMS or not device in raw.platforms or bucket < 1 or bucket > raw.percent \
			or _version(version) < _version(raw.min_version):
		return result
	for key in ["notice","event"]:
		if raw[key] == null:
			continue
		if not _valid(raw[key], key == "event", result.now):
			return {}
		result[key] = raw[key].duplicate()
		for k in ["starts","ends","seconds","seed","target"]:
			if result[key].has(k):
				result[key][k] = int(result[key][k])
	return result


static func text(item: Dictionary, field: String) -> String:
	var en: String = item.get(field + "_en", "")
	return Loc.t(item[field], en if not en.is_empty() else item[field])


static func bonus_name(key: String) -> String:
	match key:
		"train": return Loc.t("增援 1 辆列车", "One extra train")
		"carriage": return Loc.t("增援 1 节车厢", "One extra carriage")
		"crossings": return Loc.t("有河加 1 座桥，有山加 1 条隧道", "+1 bridge by water, +1 tunnel in mountains")
	return Loc.t("标准开局", "Standard start")


static func configure(level: LevelData, item: Dictionary) -> void:
	match item.bonus:
		"train":
			level.start_trains += 1
			level.max_trains = maxi(level.start_trains,level.max_trains)
		"carriage":
			level.start_carriages += 1
			level.max_carriages = maxi(level.start_carriages,level.max_carriages)
		"crossings":
			if not level.rivers.is_empty():
				level.start_bridges += 1
				level.max_bridges = maxi(level.max_bridges,level.start_bridges)
			if not level.mountain_zones.is_empty():
				level.start_tunnels += 1
				level.max_tunnels = maxi(level.max_tunnels,level.start_tunnels)


static func group(path := FILE) -> int:
	var data := Store.load_dict(path,LIMIT)
	if not _number(data.get("group"),1,100):
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		data.group = rng.randi_range(1,100)
		if not Store.write(path,JSON.stringify(data),LIMIT):
			return 0
	return int(data.group)


static func best(id: String, path := FILE) -> int:
	var data := Store.load_dict(path,LIMIT)
	var score: Variant = data.scores.get(id) if data.get("scores") is Dictionary else null
	return int(score) if _number(score,0,1000000) else 0


static func record(id: String, score: int, path := FILE) -> bool:
	if id.length() != 24 or not id.is_valid_hex_number(false) or score < 0 or score > 1000000:
		return false
	var data := Store.load_dict(path,LIMIT)
	var scores: Dictionary = data.scores if data.get("scores") is Dictionary else {}
	if _number(scores.get(id),0,1000000) and scores[id] >= score:
		return true
	scores.erase(id)
	scores[id] = score
	while scores.size() > 64:
		scores.erase(scores.keys()[0])
	data.scores = scores
	return Store.write(path,JSON.stringify(data,"",false),LIMIT)
