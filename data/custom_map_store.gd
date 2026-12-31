class_name CustomMapStore
extends RefCounted
## 玩家自定义地图存储：user://custom_maps.json。
## 河流、山体和保护区直接用多边形点列保存（编辑器已把笔触转成轮廓），
## 因此分享/导入不需要重复计算，也不会依赖曲线算法版本。

const PATH := "user://custom_maps.json"
const MAX_MAPS := 24
const REASONS := {
	"wetland": ["湿地生态保护区", "Wetland reserve"],
	"heritage": ["历史遗址保护区", "Heritage site"],
	"runway": ["机场跑道安全区", "Runway safety zone"],
	"unstable": ["地质沉降风险区", "Subsidence hazard"],
}


const Store := preload("res://data/local_store.gd")
const FILE_LIMIT := 32 * 1024 * 1024


static func _catalog(path := PATH) -> Dictionary:
	if not FileAccess.file_exists(path) and not FileAccess.file_exists(path+".bak"):
		return {"maps":[]}
	return Store.load_dict(path, FILE_LIMIT)


static func load_maps(path := PATH) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var list: Variant = _catalog(path).get("maps", [])
	if list is Array:
		for raw in list:
			if raw is Dictionary and _valid_map(raw):
				result.append(raw)
	return result


## 不清理未识别的旧条目，也不降级写入新版目录。
static func _writable(path := PATH) -> bool:
	var source := _catalog(path)
	var list: Variant = source.get("maps")
	if not list is Array or source.get("version",1) not in [1,2,1.0,2.0]:
		return false
	for raw in list:
		if not raw is Dictionary or not _valid_map(raw):
			return false
	return true


static func save_maps(maps: Array, path := PATH) -> bool:
	if maps.size() > MAX_MAPS or not _writable(path):
		return false
	for map in maps:
		if not map is Dictionary or not _valid_map(map):
			return false
	return Store.write(path, JSON.stringify({"version":2,"maps":maps}), FILE_LIMIT)


## 正常保存可以更新正在编辑的地图。导入只会创建副本。
static func import_copy(source: Dictionary, path := PATH) -> bool:
	if not _valid_map(source):
		return false
	var maps := load_maps(path)
	if maps.size() >= MAX_MAPS:
		return false
	var used := {}
	for old in maps:
		used[old.id] = true
	var map := source.duplicate(true)
	var serial := Time.get_ticks_usec()
	map.id = "custom_%d" % serial
	while used.has(map.id):
		serial += 1
		map.id = "custom_%d" % serial
	maps.append(map)
	return save_maps(maps,path)


static func save_map(map: Dictionary, path := PATH) -> bool:
	if not _valid_map(map):
		return false
	var maps := load_maps(path)
	var found := false
	for i in maps.size():
		if String(maps[i].get("id", "")) == String(map.get("id", "")):
			maps[i] = map
			found = true
			break
	if not found:
		maps.append(map)
	return save_maps(maps,path)


static func delete_map(map_id: String) -> bool:
	var maps := load_maps()
	for i in range(maps.size() - 1, -1, -1):
		if String(maps[i].get("id", "")) == map_id:
			maps.remove_at(i)
	return save_maps(maps)


static func new_map(polygons: Array, width: float, name: String = "",
		mountains: Array = [], zones: Array = [], reasons: Array = []) -> Dictionary:
	var map := {
		"id": "custom_%d" % int(Time.get_ticks_usec()),
		"name_zh": name if name != "" else "自定义地图",
		"name_en": name if name != "" else "Custom Map",
		"rivers": _encode_polygons(polygons),
		"start_lines": 3,
		"start_trains": 3,
		"start_bridges": 0 if polygons.is_empty() else 2,
		"width": width,
	}
	if not mountains.is_empty() or not zones.is_empty():
		map["mountains"] = _encode_polygons(mountains)
		map["restricted_zones"] = _encode_polygons(zones)
		map["reasons"] = []
		for i in zones.size():
			map.reasons.append(reasons[i] if i < reasons.size() and REASONS.has(reasons[i]) else "wetland")
		map["start_tunnels"] = 0 if mountains.is_empty() else 2
	return map


## 地图大厅原有接口接受 JSON 数组。纯水系保持旧格式，新地形作为带版本的附加层。
static func pack_layers(map: Dictionary) -> Array:
	var payload: Array = map.get("rivers", []).duplicate(true)
	if map.has("mountains") or map.has("restricted_zones"):
		payload.append({"terrain_version": 2, "mountains": map.get("mountains", []),
			"restricted_zones": map.get("restricted_zones", []), "reasons": map.get("reasons", []),
			"start_tunnels": map.get("start_tunnels", 0)})
	return payload


static func unpack_layers(raw: Dictionary) -> Dictionary:
	var map := raw.duplicate(true)
	var water: Variant = map.get("rivers")
	if not water is Array:
		return {}
	if not water.is_empty() and water.back() is Dictionary:
		var layers: Dictionary = water.pop_back()
		if layers.get("terrain_version") != 2:
			return {}
		for key in ["mountains", "restricted_zones", "reasons", "start_tunnels"]:
			map[key] = layers.get(key)
	return map if _valid_map(map) else {}


## 把保存的字典变成游戏可直接使用的 CityMap。
static func to_city_map(map: Dictionary) -> CityMap:
	var city := CityMap.new()
	city.id = String(map.get("id", ""))
	city.is_custom = true
	city.name_zh = String(map.get("name_zh", "自定义地图"))
	city.name_en = String(map.get("name_en", "Custom Map"))
	city.start_lines = int(map.get("start_lines", 3))
	city.start_trains = int(map.get("start_trains", 3))
	city.start_bridges = int(map.get("start_bridges", 2))
	for key in ["rivers", "mountains", "restricted_zones"]:
		var encoded: Variant = map.get(key, [])
		if encoded is Array:
			for raw_poly in encoded:
				var points := _decode_polygon(raw_poly)
				if points.size() >= 3:
					city.get(key).append(points)
	if not city.mountains.is_empty():
		city.start_tunnels = int(map.get("start_tunnels", 2))
	for i in city.restricted_zones.size():
		var reasons: Array = map.get("reasons", [])
		var code: String = reasons[i] if i < reasons.size() else "wetland"
		city.restrictions.append(REASONS.get(code, REASONS.wetland))
	if not city.mountains.is_empty() or not city.restricted_zones.is_empty():
		city.rule_zh = "自建地形，自由规划"
		city.rule_en = "Plan around custom terrain"
	return city


static func load_cities() -> Array[CityMap]:
	var cities: Array[CityMap] = []
	for map in load_maps():
		var city := to_city_map(map)
		if not city.id.is_empty():
			cities.append(city)
	return cities


## 分享码：整张地图 JSON 的 Base64，方便复制/粘贴。
static func share_code(map: Dictionary) -> String:
	return Marshalls.utf8_to_base64(JSON.stringify(map))


static func decode_share(code: String) -> Dictionary:
	var cleaned := code.strip_edges()
	if cleaned.is_empty() or cleaned.length() > FILE_LIMIT or cleaned.length() % 4 != 0:
		return {}
	var valid := RegEx.new()
	valid.compile("^[A-Za-z0-9+/]+={0,2}$")
	if valid.search(cleaned) == null:
		return {}
	var text := Marshalls.base64_to_utf8(cleaned)
	var parser := JSON.new()
	if parser.parse(text) != OK or not (parser.data is Dictionary):
		return {}
	var map: Dictionary = parser.data
	if not _valid_map(map):
		return {}
	return map


static func _valid_map(map: Dictionary) -> bool:
	if not map.get("id") is String or map.id.is_empty():
		return false
	var count := 0
	for layer in ["rivers", "mountains", "restricted_zones"]:
		var list: Variant = map.get(layer, [])
		if not list is Array:
			return false
		count += list.size()
		for raw_poly in list:
			if _decode_polygon(raw_poly).size() < 3:
				return false
	var reasons: Variant = map.get("reasons", [])
	if not reasons is Array or reasons.size() != map.get("restricted_zones", []).size():
		return false
	for code in reasons:
		if not code is String or not REASONS.has(code):
			return false
	for field in ["width", "start_tunnels", "start_bridges", "start_lines", "start_trains"]:
		var n: Variant = map.get(field, 0)
		if typeof(n) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(n) or n < 0:
			return false
	return count > 0


static func _encode_polygons(polygons: Array) -> Array:
	var out: Array = []
	for raw_poly in polygons:
		var points := PackedVector2Array()
		if raw_poly is PackedVector2Array:
			points = raw_poly
		elif raw_poly is Array:
			for p in raw_poly:
				if p is Vector2:
					points.append(p)
		if points.size() < 3:
			continue
		var encoded: Array = []
		for p in points:
			encoded.append([p.x, p.y])
		out.append(encoded)
	return out


static func _decode_polygon(raw_poly: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not (raw_poly is Array):
		return out
	for raw_point in raw_poly:
		if not raw_point is Array or raw_point.size() < 2:
			return PackedVector2Array()
		if typeof(raw_point[0]) not in [TYPE_INT, TYPE_FLOAT] or typeof(raw_point[1]) not in [TYPE_INT, TYPE_FLOAT]:
			return PackedVector2Array()
		var point := Vector2(raw_point[0], raw_point[1])
		if not point.is_finite():
			return PackedVector2Array()
		out.append(point)
	return out
