extends RefCounted
## 便携分享包。摘要只检查内容一致性，身份和通关分别由社区服务和独立模拟核对。
const T := preload("res://data/shared_terrain.gd")
const Work := preload("res://data/workshop.gd")
const Replay := preload("res://data/build_replay.gd")
const Solution := preload("res://sim/solution_check.gd")
const PREFIX := "MT12."
const SCHEMA := 1
const MAX_CODE := 512 * 1024
const MAX_TEXT := 2 * 1024 * 1024


static func snapshot(draft: Dictionary) -> Dictionary:
	var d := Work.validated(draft)
	if d.is_empty() or not d.puzzle:
		return {}
	var level := Work.terrain(d.city, d.get("terrain", {}))
	d["terrain"] = T.capture(Work.source(d), level)
	return d


static func design_key(draft: Dictionary) -> String:
	var d := snapshot(draft)
	if d.is_empty():
		return ""
	d.erase("name")
	return JSON.stringify(d).sha256_text()


static func make_puzzle(draft: Dictionary, plan: Dictionary, score: Dictionary, author: String) -> Dictionary:
	var d := snapshot(draft)
	if d.is_empty() or plan.is_empty() or score.is_empty():
		return {}
	var title := String(d.name).strip_edges()
	if title.is_empty():
		title = Work.source(d).display_name().left(20)
	return {"version": SCHEMA, "kind": "puzzle", "title": title, "author": author,
		"design": d, "layout": plan, "score": score}


static func make_replay(city: CityMap, world: LevelData, entries: Array, title: String, author: String) -> Dictionary:
	var frames := Replay.encode(entries)
	if frames.is_empty():
		return {}
	return {"version": SCHEMA, "kind": "replay", "title": title.left(48), "author": author,
		"terrain": T.capture(city, world), "steps": frames}


static func encode(payload: Dictionary) -> String:
	if payload.is_empty():
		return ""
	var text := JSON.stringify(payload)
	var raw := text.to_utf8_buffer()
	if raw.size() > MAX_TEXT:
		return ""
	var content := Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE))
	var code := PREFIX + content.sha256_text() + "." + content
	return code if code.length() <= MAX_CODE else ""


static func _bounded(text: String) -> bool:
	var depth := 0
	var quoted := false
	var escape := false
	for i in text.length():
		var c := text.unicode_at(i)
		if escape:
			escape = false
		elif c == 92 and quoted:
			escape = true
		elif c == 34:
			quoted = not quoted
		elif not quoted:
			if c == 91 or c == 123:
				depth += 1
				if depth > 14:
					return false
			elif c == 93 or c == 125:
				depth -= 1
				if depth < 0:
					return false
	return depth == 0 and not quoted


static func read(code: String) -> Dictionary:
	if code.length() > MAX_CODE or code.length() < 78 or not code.begins_with(PREFIX) or code[69] != ".":
		return {}
	var digest := code.substr(5, 64)
	var content := code.substr(70)
	var format := RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}$")
	if content.length() % 4 or format.search(content) == null or content.sha256_text() != digest:
		return {}
	var binary := Marshalls.base64_to_raw(content)
	if binary.size() < 6 or binary[0] != 120:
		return {}
	var data := binary.decompress_dynamic(MAX_TEXT, FileAccess.COMPRESSION_DEFLATE)
	if data.is_empty():
		return {}
	var text := data.get_string_from_utf8()
	if not _bounded(text):
		return {}
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	var d: Dictionary = json.data
	if not T.integer(d.get("version"), SCHEMA, SCHEMA) or not T.words(d.get("author"), 24) \
			or not T.words(d.get("title"), 48) or d.get("kind") not in ["puzzle", "replay"]:
		return {}
	var out := {"id": digest, "title": d.title, "author": d.author, "kind": d.kind, "code": code}
	if d.kind == "puzzle":
		if d.size() != 7 or not d.get("score") is Dictionary or d.score.size() != 3 \
				or not d.get("layout") is Dictionary or not d.get("design") is Dictionary \
				or not d.design.has("terrain") or not T.words(d.design.get("name"), 20, true):
			return {}
		var design := Work.validated(d.design)
		if design.is_empty() or not design.puzzle or not T.integer(d.score.get("ticks"), 1, design.time * 60) \
				or not T.integer(d.score.get("stars"), 1, 3) or not T.integer(d.score.get("delivered"), design.goal, 2000):
			return {}
		out["design"] = design
		out["layout"] = d.layout
		out["score"] = {"ticks": int(d.score.ticks), "stars": int(d.score.stars), "delivered": int(d.score.delivered)}
		out["city"] = Work.source(design)
		out["count"] = design.stops.size()
		out["category"] = design.rule
	else:
		var city := T.read(d.get("terrain"))
		if d.size() != 6 or city == null:
			return {}
		var frames := Replay.decode(d.get("steps"))
		if frames.is_empty():
			return {}
		out["frames"] = frames
		out["city"] = city
		out["count"] = frames.size()
		out["category"] = "replay"
	return out


## 每次接收或公开关卡都要在独立世界完成一次复算，成绩逐项匹配。
static func check(item: Dictionary) -> Solution:
	if item.get("kind") != "puzzle":
		return null
	var verifier := Solution.new()
	return verifier if verifier.start(item.design, item.layout) else null


static func passed(item: Dictionary, verifier: Solution) -> bool:
	return verifier != null and verifier.done and not verifier.score.is_empty() and verifier.score == item.score
