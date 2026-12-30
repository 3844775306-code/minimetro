extends RefCounted
## 可携带地形只保存有限的点、名称和说明，不把外部地图注入本机城市表。
const SCALE := 4096.0
const LAYERS := ["rivers", "mountains", "restricted_zones"]
const MAX_POINTS := 8192
const MAX_SHAPES := 128


static func integer(value: Variant, lo: int, hi: int) -> bool:
	return (value is int or value is float) and value >= lo and value <= hi and int(value) == value


static func words(value: Variant, limit: int, optional := false) -> bool:
	if not value is String or value.length() > limit or (not optional and value.strip_edges() == ""):
		return false
	for i in value.length():
		var c: int = value.unicode_at(i)
		if c < 32 or c in [127, 1564, 8206, 8207, 65279] or (c >= 8232 and c <= 8238) or (c >= 8294 and c <= 8297):
			return false
	return true


static func points(path: PackedVector2Array) -> Array:
	var list := []
	for p in path:
		list.append(roundi(p.x * SCALE))
		list.append(roundi(p.y * SCALE))
	return list


static func unpack(raw: Variant, limit: int) -> PackedVector2Array:
	var list := PackedVector2Array()
	if not raw is Array or raw.size() > 2 * limit or raw.size() % 2 != 0:
		return list
	for i in range(0, raw.size(), 2):
		if not integer(raw[i], -4096 * 4096, 8192 * 4096) or not integer(raw[i+1], -4096 * 4096, 8192 * 4096):
			return PackedVector2Array()
		list.append(Vector2(raw[i] / SCALE, raw[i+1] / SCALE))
	return list


static func capture(city: CityMap, level: LevelData) -> Dictionary:
	var terrain := {"id": city.id, "zh": city.name_zh, "en": city.name_en, "custom": city.is_custom,
		"layout": city.layout_version, "reasons": level.restrictions.duplicate(true)}
	var layers := [level.rivers, level.mountain_zones, level.restricted_zones]
	for i in LAYERS.size():
		var encoded := []
		for path in layers[i]:
			encoded.append(points(path))
		terrain[LAYERS[i]] = encoded
	return terrain


static func read(raw: Variant) -> CityMap:
	if not raw is Dictionary or raw.size() != 9 or not words(raw.get("id"), 128) \
			or not words(raw.get("zh"), 80) or not words(raw.get("en"), 80) \
			or not raw.get("custom") is bool or not integer(raw.get("layout"), 1, 2):
		return null
	var city := CityMap.new()
	city.id = raw.id
	city.name_zh = raw.zh
	city.name_en = raw.en
	city.is_custom = raw.custom
	city.layout_version = int(raw.layout)
	var remaining := MAX_POINTS
	var shapes := MAX_SHAPES
	for key in LAYERS:
		if not raw.get(key) is Array or raw[key].size() > shapes:
			return null
		shapes -= raw[key].size()
		for row in raw[key]:
			var polygon := unpack(row, remaining)
			if polygon.size() < 3 or Geometry2D.triangulate_polygon(polygon).is_empty():
				return null
			remaining -= polygon.size()
			city.get(key).append(polygon)
	if not raw.get("reasons") is Array or raw.reasons.size() != city.restricted_zones.size():
		return null
	for item in raw.reasons:
		if not item is Array or item.size() != 2 or not words(item[0], 96) or not words(item[1], 96):
			return null
		city.restrictions.append([item[0], item[1]])
	return city
