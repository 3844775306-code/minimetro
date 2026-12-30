extends RefCounted
## 创意工坊的本机目录。分享码独立存放，搜索/筛选不需要反复解压地形或启动模拟。
const Pack := preload("res://data/creation.gd")
const T := preload("res://data/shared_terrain.gd")
const Store := preload("res://data/local_store.gd")
const LIMIT := 400
const CATEGORIES := ["all", "puzzle", "replay", "free", "loop", "lean", "hubs", "twins"]
const REASONS := ["spam", "abuse", "broken"]
var items := []
var _path := ""
var read_only := false


static func _key(id: Variant) -> bool:
	return id is String and id.length() == 64 and id[0] not in ["+", "-"] and id.is_valid_hex_number() and id == id.to_lower()


static func _file(id: String) -> String:
	return NetworkCheckpoint.slot_prefix + "item_" + id + ".mt12"


static func _certificate(draft: Dictionary) -> String:
	return NetworkCheckpoint.slot_prefix + "win_" + Pack.design_key(draft) + ".json"


static func record_win(sim: Simulation, draft: Dictionary) -> bool:
	var layout := Pack.Solution.winning_plan(sim)
	var key := Pack.design_key(draft)
	if layout.is_empty() or key.is_empty() or key != Pack.design_key(sim.mission.spec):
		return false
	var win := {"key": key, "layout": layout, "ticks": roundi(sim.elapsed * 60), "stars": sim.mission.stars,
		"delivered": sim.mission.progress}
	return Store.write(_certificate(draft), JSON.stringify(win), Pack.MAX_TEXT)


static func certificate(draft: Dictionary) -> Dictionary:
	if not draft.get("puzzle", false):
		return {}
	var win := Store.load_dict(_certificate(draft), Pack.MAX_TEXT)
	if win.get("key") != Pack.design_key(draft) or not win.get("layout") is Dictionary \
			or not T.integer(win.get("ticks"), 1, 36000) or not T.integer(win.get("stars"), 1, 3) \
			or not T.integer(win.get("delivered"), 1, 2000):
		return {}
	return win


static func summary(item: Dictionary) -> Dictionary:
	var data := {"id": item.id, "title": item.title, "author": item.author, "kind": item.kind,
		"category": item.category, "city": item.city.name_zh, "city_en": item.city.name_en, "count": item.count,
		"favorite": false, "rating": 0, "reason": "", "reported": false, "mine": false, "remote": false}
	if item.kind == "puzzle":
		data["ticks"] = item.score.ticks
		data["stars"] = item.score.stars
	return data


static func valid_meta(row: Variant) -> bool:
	if not row is Dictionary or not _key(row.get("id")) or not T.words(row.get("title"), 48) \
			or not T.words(row.get("author"), 24) or not T.words(row.get("city"), 80) \
			or not T.words(row.get("city_en"), 80) or row.get("kind") not in ["puzzle","replay"] \
			or row.get("category") not in CATEGORIES.slice(2) or row.get("reason") not in REASONS + [""] \
			or not T.integer(row.get("rating"), 0, 5) or not T.integer(row.get("count"), 1, Pack.Replay.MAX_STEPS):
		return false
	var mean: Variant = row.get("average", 0)
	if not T.integer(row.get("reviews", 0), 0, 2147483647) or not (mean is int or mean is float) \
			or not is_finite(mean) or mean < 0 or mean > 5 or (row.get("reviews", 0) > 0 and mean < 1):
		return false
	for flag in ["mine", "remote", "reported", "favorite"]:
		if not row.get(flag) is bool:
			return false
	if row.kind == "replay":
		return row.category == "replay"
	return row.category != "replay" and T.integer(row.get("ticks"), 1, 36000) and T.integer(row.get("stars"), 1, 3)


func reload() -> void:
	items.clear()
	_path = NetworkCheckpoint.slot_prefix + "gallery.json"
	var list := Store.load_dict(_path)
	read_only = list.has("version") and list.version != 1
	if list.get("version") != 1 or not list.get("items") is Array or list.items.size() > LIMIT:
		return
	var seen := {}
	for row in list.items:
		if valid_meta(row) and not seen.has(row.id):
			seen[row.id] = true
			items.append(row)


func _persist() -> bool:
	if Store.write(_path, JSON.stringify({"version": 1, "items": items})):
		return true
	reload()
	return false


func get_item(id: String) -> Dictionary:
	for item in items:
		if id == item.id:
			return item
	return {}


func read(id: String) -> Dictionary:
	if not _key(id):
		return {}
	var item := Pack.read(Store.text(_file(id), Pack.MAX_CODE))
	return item if item.get("id") == id else {}


func add(item: Dictionary, verifier: Pack.Solution, mine := false, remote := false) -> bool:
	if read_only or item.is_empty() or (item.kind == "puzzle" and not Pack.passed(item, verifier)):
		return false
	var meta := summary(item)
	if not valid_meta(meta):
		return false
	var previous := get_item(meta.id)
	if previous.is_empty() and items.size() >= LIMIT:
		return false
	if not Store.write(_file(meta.id), item.code, Pack.MAX_CODE, false):
		return false
	if not previous.is_empty():
		for key in ["favorite", "rating", "reason", "reported", "mine", "remote"]:
			meta[key] = previous[key]
		items.erase(previous)
	meta.mine = meta.mine or mine
	meta.remote = meta.remote or remote
	items.push_front(meta)
	return _persist()


func change(id: String, key: String, value: Variant) -> bool:
	var meta := get_item(id)
	if read_only or meta.is_empty() or key not in ["favorite", "rating", "reason", "reported", "remote"]:
		return false
	var copy := meta.duplicate()
	copy[key] = value
	if not valid_meta(copy):
		return false
	meta[key] = value
	if key == "reason":
		meta.reported = false
	return _persist()


func remove(id: String) -> bool:
	var meta := get_item(id)
	if read_only or meta.is_empty():
		return false
	items.erase(meta)
	if not _persist():
		return false
	if FileAccess.file_exists(_file(id)):
		DirAccess.remove_absolute(_file(id))
	return true


func search(term := "", category := "all", scope := "local", source := []) -> Array:
	var hits := []
	var query := term.strip_edges().to_lower()
	var rows := source if scope in ["online","samples"] else items
	for item in rows:
		if (scope == "hidden") != (item.reason != ""):
			continue
		if (scope == "favorites" and not item.favorite) or (scope == "mine" and not item.mine):
			continue
		if category not in ["all", item.kind, item.category]:
			continue
		var label := "%s %s %s %s" % [item.title, item.author, item.city, item.city_en]
		if query.is_empty() or label.to_lower().contains(query):
			hits.append(item)
	return hits
