extends RefCounted
## 建设回放保留绘制折线、站序和时刻，绝不将外部轨道写回正在运行的模拟。
const Journal := preload("res://model/construction_log.gd")
const T := preload("res://data/shared_terrain.gd")
const MAX_STEPS := 2000
const MAX_ROUTES := 128
const MAX_POINTS := 100000


static func encode(entries: Array) -> Array:
	if entries.size() > MAX_STEPS:
		return []
	var out := []
	var remaining := MAX_POINTS
	for frame in entries:
		var adds := []
		var changes := []
		for s in frame.stops:
			adds.append([roundi(s[0].x * 16), roundi(s[0].y * 16), s[1]])
		for line in frame.up:
			remaining -= line[2].size()
			if remaining < 0:
				return []
			var path := []
			for pt in line[2]:
				path.append(roundi(pt.x * 16))
				path.append(roundi(pt.y * 16))
			changes.append([line[0], line[1].to_html(false), path, Array(line[3]), line[4]])
		out.append([roundi(frame.time * 60.0), adds, changes, Array(frame.gone)])
	return out


static func decode(raw: Variant) -> Array:
	if not raw is Array or raw.is_empty() or raw.size() > MAX_STEPS:
		return []
	var frames := []
	var active := {}
	var stations := 0
	var remaining := MAX_POINTS
	var built := false
	for step in raw:
		if not step is Array or step.size() != 4 or not T.integer(step[0], 0, 2147483647) \
				or not step[1] is Array or not step[2] is Array or not step[3] is Array \
				or step[1].size() + stations > 96 or step[2].size() > MAX_ROUTES or step[3].size() > MAX_ROUTES:
			return []
		var item := {"time": float(step[0]) / 60.0, "stops": [], "up": [], "gone": PackedInt32Array()}
		for st in step[1]:
			if not st is Array or st.size() != 3 or not T.integer(st[0], 0, 2400 * 16) \
					or not T.integer(st[1], 0, 1200 * 16) or not T.integer(st[2], 0, Shape.Kind.size() - 1):
				return []
			stations += 1
			item.stops.append([Vector2(st[0], st[1]) / 16.0, int(st[2])])
		for id in step[3]:
			if not T.integer(id, 0, 999999) or not active.erase(int(id)):
				return []
			item.gone.append(int(id))
		var changed := {}
		for row in step[2]:
			if not row is Array or row.size() != 5 or not T.integer(row[0], 0, 999999) \
					or not row[1] is String or row[1].length() != 6 or not row[1].is_valid_hex_number() \
					or not row[2] is Array or row[2].size() % 2 != 0 or row[2].size() < 4 \
					or row[2].size() > mini(32768, remaining * 2) or not row[3] is Array \
					or not row[4] is bool or row[3].size() < (3 if row[4] else 2) or row[3].size() > stations:
				return []
			var key := int(row[0])
			if changed.has(key):
				return []
			changed[key] = true
			active[key] = true
			if active.size() > MAX_ROUTES:
				return []
			built = true
			var ids := PackedInt32Array()
			for index in row[3]:
				if not T.integer(index, 0, stations - 1) or ids.has(int(index)):
					return []
				ids.append(int(index))
			var path := PackedVector2Array()
			for i in range(0, row[2].size(), 2):
				var x: Variant = row[2][i]
				var y: Variant = row[2][i+1]
				if not T.integer(x, -1600, 40000) or not T.integer(y, -1600, 20800):
					return []
				path.append(Vector2(x,y) / 16.0)
			remaining -= path.size()
			item.up.append([key, Color.from_string("#" + row[1], Color.BLACK), path, ids, row[4]])
		frames.append(item)
	return frames if built and Journal.valid(frames, 96, 36000000.0) else []
