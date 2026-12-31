extends Node
## 排行榜 / 云端成绩 / 地图大厅。
##
## 双后端：
## 1. Supabase（cloud/supabase_config.json 配置 URL + publishable key）
##    读写实时同步；拉取失败时保留本地缓存/示例数据，离线可玩。
## 2. 本地缓存 user://cloud_sim.json（离线 fallback + 首屏数据）。
##
## UI 只调用同步接口；联网请求在后台通过 HTTPRequest 完成，完成后发 updated 信号。

const PATH := "user://cloud_sim.json"
const CONFIG_PATH := "res://cloud/supabase_config.json"
const USER_CONFIG_PATH := "user://cloud_config.json"
const REMOTE_DAILY_PATH := "/rest/v1/metro_daily_scores"
const REMOTE_BEST_PATH := "/rest/v1/metro_best_scores"
const REMOTE_MAPS_PATH := "/rest/v1/metro_maps"

signal updated
const Audit := preload("res://data/score_audit.gd")
const Terrain := preload("res://data/shared_terrain.gd")

var community := preload("res://cloud/community_service.gd").new()
var _community_configured := false
var _data := {}
var _remote_url := ""
var _remote_key := ""
var _remote_enabled := false
## 是否实际发请求：headless 测试默认只走本地缓存，避免测试写真实云端。
var _remote_live := false
var _refresh_id := 0
var _remote_pending := 0
var _remote_loaded := false
var _remote_failed := false
## Web 端不能依赖 Godot HTTPRequest 的 gzip 解码：用浏览器 fetch 拿明文文本，
## 再通过 JavaScriptBridge 回调把结果交回 GDScript。
var _web_bridge_ready := false
var _web_callback: Variant = null
var _web_next_id := 0
var _web_requests := {}


func _ready() -> void:
	load_data()
	_load_config()
	_remote_live = _remote_enabled and DisplayServer.get_name() != "headless"
	community.setup(self, _community_configured)
	print("CLOUD_CONFIG enabled=", _remote_enabled, " live=", _remote_live, " community=", community.enabled)
	# 测试/headless 不自动联网，避免测试受网络影响；游戏窗口/移动端自动刷新。
	if _remote_live:
		refresh_remote()


func _load_config() -> void:
	# 只有明确配置了公开地址和公开密钥的安装才联网。
	_remote_url = ""
	_remote_key = ""
	_community_configured = false
	for path in [USER_CONFIG_PATH, CONFIG_PATH]:
		if not FileAccess.file_exists(path):
			continue
		var data := preload("res://data/local_store.gd").load_dict(path, 16384)
		if data.is_empty():
			_remote_enabled = false
		else:
			_configure(data)
		return
	_configure({})


func _configure(data: Dictionary) -> void:
	_remote_enabled = false
	if not data.get("community_v2", false) is bool:
		return
	_community_configured = data.get("community_v2", false)
	var url: Variant = data.get("url", _remote_url)
	var key: Variant = data.get("key", _remote_key)
	if not url is String or not key is String or not data.get("enabled", true) is bool or not data.get("enabled", true):
		return
	if data.has("url") != data.has("key"):
		return
	_remote_url = url.strip_edges().trim_suffix("/")
	_remote_key = key.strip_edges()
	if _remote_key.is_empty() or _remote_key.begins_with("sb_secret_") \
			or not community._token(_remote_key, 8192) or not community._token(_remote_url, 2048):
		return
	# 不允许因 v2 配置不可用而回退到旧版匿名写接口。
	_remote_enabled = _remote_url.begins_with("https://") or (not _community_configured and _remote_url.begins_with("http://"))


func is_remote() -> bool:
	return _remote_live


## 给 UI 显示的云端状态，避免把本地示例数据误认为真实排行。
func refreshing() -> bool:
	return _remote_live and _remote_pending > 0


func ranks_are_live() -> bool:
	return _remote_live and _remote_loaded and not _remote_failed and _remote_pending == 0


func remote_status() -> String:
	if not _remote_live:
		return Loc.t("本机记录", "On this device")
	if _remote_pending > 0:
		return Loc.t("云端连接中…", "Connecting…")
	if _remote_failed:
		return Loc.t("本机缓存 · 云端连接失败", "Cached · offline")
	return Loc.t("云端已连接", "Connected") if _remote_loaded else Loc.t("本机缓存", "Cached")


func load_data() -> void:
	_data = {}
	if FileAccess.file_exists(PATH):
		var file := FileAccess.open(PATH, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			file.close()
			if parsed is Dictionary:
				_data = parsed
	if _data.is_empty():
		_seed()
		save_data()


func save_data() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(_data))
	file.close()


func player_name() -> String:
	if is_inside_tree():
		var save_node := get_node_or_null("/root/Save")
		if save_node != null:
			return save_node.player_name()
	return "玩家"


func player_id() -> String:
	if is_inside_tree():
		var save_node := get_node_or_null("/root/Save")
		if save_node != null:
			return save_node.player_id()
	return "00000000-0000-0000-0000-000000000000"


## 最近 days 天（含今天）的日期，最新在前。
func recent_dates(days: int = 7) -> Array[String]:
	var out: Array[String] = []
	var now := Time.get_unix_time_from_system()
	# get_date_string_from_unix_time 是 UTC；日榜使用本地日期，需要加时区偏移。
	var bias_minutes := int(Time.get_time_zone_from_system().get("bias", 0))
	var local_now := now + float(bias_minutes) * 60.0
	for i in days:
		out.append(Time.get_date_string_from_unix_time(int(local_now - float(i) * 86400.0)))
	return out


# ---------------------------------------------------------------------------
# 读取（先返回缓存；Supabase 拉取完成后刷新）
# ---------------------------------------------------------------------------

func daily_leaderboard(date: String, limit: int = 8) -> Array[Dictionary]:
	if _data.is_empty():
		load_data()
	var all: Array = _data.get("daily", {}).get(date, [])
	var entries: Array[Dictionary] = []
	for raw in all:
		if raw is Dictionary:
			entries.append((raw as Dictionary).duplicate())
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("score", 0)) > int(b.get("score", 0)))
	if entries.size() > limit:
		entries.resize(limit)
	return entries


func recent_daily_lines(days: int = 7, per_day: int = 3) -> Array[String]:
	var lines: Array[String] = []
	for date in recent_dates(days):
		var board := daily_leaderboard(date, per_day)
		var parts: Array[String] = []
		for entry in board:
			parts.append("%s %d" % [String(entry.get("name", "?")), int(entry.get("score", 0))])
		lines.append("%s   %s" % [date, "   ".join(parts) if not parts.is_empty() else Loc.t("暂无成绩", "No scores yet")])
	return lines


func best_leaderboard(mode_key: String, city_id: String, limit: int = 8) -> Array[Dictionary]:
	if _data.is_empty():
		load_data()
	var key := "%s|%s" % [mode_key, city_id]
	var all: Array = _data.get("best", {}).get(key, [])
	var entries: Array[Dictionary] = []
	for raw in all:
		if raw is Dictionary:
			entries.append((raw as Dictionary).duplicate())
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("score", 0)) > int(b.get("score", 0)))
	if entries.size() > limit:
		entries.resize(limit)
	return entries


func maps(limit: int = 20) -> Array[Dictionary]:
	if _data.is_empty():
		load_data()
	var all: Array = _data.get("maps", [])
	var result: Array[Dictionary] = []
	for raw in all:
		if raw is Dictionary:
			result.append((raw as Dictionary).duplicate())
	if result.size() > limit:
		result.resize(limit)
	return result


# ---------------------------------------------------------------------------
# 写入。v2 只在服务器确认后刷新榜单与地图大厅。
# ---------------------------------------------------------------------------

func submit_daily(date: String, score: int, evidence := {}) -> void:
	if date == "" or score < 0 or score > 100000000 or (_remote_live and evidence.is_empty()):
		return
	if community.enabled:
		_rank(evidence)
		return
	if _data.is_empty():
		load_data()
	var daily: Dictionary = _data.get("daily", {})
	var entries: Array = daily.get(date, [])
	var pid := player_id()
	for i in range(entries.size() - 1, -1, -1):
		var entry: Dictionary = entries[i]
		if String(entry.get("player_id", "")) == pid \
				or (String(entry.get("player_id", "")) == "" and String(entry.get("name", "")) == player_name()):
			entries.remove_at(i)
	var my_entry := {"name": player_name(), "score": score, "player_id": pid}
	entries.append(my_entry)
	daily[date] = entries
	_data["daily"] = daily
	save_data()
	emit_signal("updated")
	if _remote_live:
		_rpc("submit_daily_score", {
			"p_date": date,
			"p_player_id": pid,
			"p_display_name": player_name(),
			"p_score": score,
		})


func submit_best(mode_key: String, city_id: String, score: int, evidence := {}) -> void:
	if score < 0 or score > 100000000 or mode_key == "daily" or not Audit.mode_allowed(mode_key) \
			or city_id not in Audit.CITIES or (_remote_live and evidence.is_empty()):
		return
	if community.enabled:
		_rank(evidence)
		return
	if _data.is_empty():
		load_data()
	var best: Dictionary = _data.get("best", {})
	var key := "%s|%s" % [mode_key, city_id]
	var entries: Array = best.get(key, [])
	var pid := player_id()
	for i in range(entries.size() - 1, -1, -1):
		var entry: Dictionary = entries[i]
		if String(entry.get("player_id", "")) == pid \
				or (String(entry.get("player_id", "")) == "" and String(entry.get("name", "")) == player_name()):
			entries.remove_at(i)
	entries.append({"name": player_name(), "score": score, "player_id": pid})
	best[key] = entries
	_data["best"] = best
	save_data()
	emit_signal("updated")
	if _remote_live:
		_rpc("submit_best_score", {
			"p_mode": mode_key,
			"p_city_id": city_id,
			"p_player_id": pid,
			"p_display_name": player_name(),
			"p_score": score,
		})


func _rank(evidence: Dictionary) -> void:
	if not evidence.is_empty():
		community.request("metro_result", {"p_data": evidence, "p_name": player_name()}, _confirmed)


func _confirmed(code: int, result: Variant) -> void:
	if code == 200 and result is bool and result:
		refresh_remote()
	else:
		_remote_failed = true
		updated.emit()


func upload_map(map: Dictionary, done := Callable()) -> bool:
	if not CustomMapStore._valid_map(map):
		return false
	var copy := map.duplicate(true)
	copy["author"] = player_name()
	copy["downloads"] = int(copy.get("downloads", 0))
	if community.enabled:
		# 未通过审核前，保持最近一次公开目录不变。
		if _remote_maps([copy]).is_empty():
			return false
		community.request("metro_map", {"p_data":_map_request(copy)}, _map_done.bind(done))
		return true
	if _data.is_empty():
		load_data()
	var maps_list: Array = _data.get("maps", [])
	copy["uploaded_at"] = Time.get_datetime_string_from_system()
	var replaced := false
	for i in maps_list.size():
		if String(maps_list[i].get("id", "")) == String(copy.get("id", "")):
			maps_list[i] = copy
			replaced = true
			break
	if not replaced:
		maps_list.append(copy)
	_data["maps"] = maps_list
	save_data()
	emit_signal("updated")
	if _remote_live:
		var data := _map_request(copy)
		data["p_uploader_id"] = player_id()
		_request("/rest/v1/rpc/upload_metro_map", HTTPClient.METHOD_POST, JSON.stringify(data),
			func(code: int, _response: PackedByteArray): _map_done(code, true, done))
	elif done.is_valid():
		done.call("local")
	return true


func _map_done(code: int, result: Variant, done: Callable) -> void:
	var accepted: bool = code >= 200 and code < 300 and result is bool and result
	if done.is_valid():
		done.call(("pending" if community.enabled else "public") if accepted else "failed")
	_confirmed(200 if accepted else 0, accepted)


func _map_request(copy: Dictionary) -> Dictionary:
	return {
		"p_id": String(copy.get("id", "")),
		"p_name_zh": String(copy.get("name_zh", "自定义地图")),
		"p_name_en": String(copy.get("name_en", "Custom Map")),
		"p_author": player_name(),
		"p_width": float(copy.get("width", 100.0)),
		"p_rivers": CustomMapStore.pack_layers(copy),
		"p_start_lines": int(copy.get("start_lines", 3)),
		"p_start_trains": int(copy.get("start_trains", 3)),
		"p_start_carriages": int(copy.get("start_carriages", 0)),
		"p_start_interchanges": int(copy.get("start_interchanges", 0)),
		"p_start_bridges": int(copy.get("start_bridges", 2)),
	}


func download_map(map_id: String) -> Dictionary:
	if _data.is_empty():
		load_data()
	var maps_list: Array = _data.get("maps", [])
	for i in maps_list.size():
		if String(maps_list[i].get("id", "")) == map_id:
			var map: Dictionary = (maps_list[i] as Dictionary).duplicate(true)
			map["downloads"] = int(map.get("downloads", 0)) + 1
			maps_list[i] = map
			_data["maps"] = maps_list
			save_data()
			if _remote_live:
				_rpc("increment_map_downloads", {"p_id": map_id})
			return map
	return {}


# ---------------------------------------------------------------------------
# Supabase 后台同步
# ---------------------------------------------------------------------------

## 手动刷新（启动时自动调用；测试/调试也可以直接调用）。
func refresh_remote() -> void:
	if not _remote_live:
		return
	_refresh_id += 1
	_remote_pending = 3
	_remote_failed = false
	_remote_loaded = false
	var daily := REMOTE_DAILY_PATH + "?select=date,player_id,display_name,score"
	var best := REMOTE_BEST_PATH + "?select=mode,city_id,player_id,display_name,score"
	var daily_order := "date.desc,score.desc"
	var best_order := "score.desc"
	if community.enabled:
		daily_order = "date.desc,place.asc"
		best_order = "mode.asc,city_id.asc,place.asc"
		daily = "/rest/v1/metro_daily_top?select=date,display_name,score"
		best = "/rest/v1/metro_best_top?select=mode,city_id,display_name,score"
	_request(daily + "&date=gte." + recent_dates(7)[6] + "&order=" + daily_order + "&limit=500",
		HTTPClient.METHOD_GET, "", _received.bind("daily", _refresh_id))
	_request(best + "&order=" + best_order + "&limit=1000",
		HTTPClient.METHOD_GET, "", _received.bind("best", _refresh_id))
	_request(REMOTE_MAPS_PATH
		+ "?select=id,name_zh,name_en,author,width,rivers,start_lines,start_trains,"
		+ "start_carriages,start_interchanges,start_bridges,downloads&order=created_at.desc&limit=30",
		HTTPClient.METHOD_GET, "", _received.bind("maps", _refresh_id))


func _remote_done() -> void:
	_remote_pending = maxi(0, _remote_pending - 1)
	if _remote_pending == 0:
		if not _remote_failed:
			_remote_loaded = true
		emit_signal("updated")


func _headers(token := "") -> PackedStringArray:
	var headers := PackedStringArray(["apikey: " + _remote_key, "Content-Type: application/json",
		# Godot Web 的 HTTP 层不总是能解码 gzip；让 Supabase 直接回明文
		"Accept-Encoding: identity"])
	# Legacy anon JWT 需要 Authorization；新版 sb_publishable_* 只需 apikey。
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	elif _remote_key.begins_with("eyJ"):
		headers.append("Authorization: Bearer " + _remote_key)
	return headers


func _rpc(function_name: String, body: Dictionary) -> void:
	_request("/rest/v1/rpc/" + function_name, HTTPClient.METHOD_POST,
		JSON.stringify(body), _on_write_done)


func _on_write_done(code: int, _response: PackedByteArray) -> void:
	if code < 200 or code >= 300:
		push_warning("Supabase 写入失败 (%d)" % code)
		return
	refresh_remote()


func _request(path: String, method: int, body: String, callback: Callable, token := "") -> void:
	if OS.has_feature("web") and _request_web(path, method, body, callback, token):
		return
	var http := HTTPRequest.new()
	http.timeout = 18
	http.body_size_limit = 4 * 1024 * 1024
	http.max_redirects = 0
	add_child(http)
	http.request_completed.connect(func(_result: int, code: int, _headers_r: PackedStringArray,
			response: PackedByteArray) -> void:
		callback.call(code, response)
		http.queue_free()
	)
	var err := http.request(_remote_url + path, _headers(token), method, body)
	if err != OK:
		http.queue_free()
		callback.call(0, PackedByteArray())


func _ensure_web_bridge() -> void:
	if _web_bridge_ready:
		return
	_web_callback = JavaScriptBridge.create_callback(_on_web_http_done)
	var js := """
window.__minimetro_http = function(id, url, method, headersJson, body, cb) {
	var abort = new AbortController();
	var timer = setTimeout(function(){ abort.abort(); }, 18000);
	var opts = { method: method, headers: JSON.parse(headersJson), redirect: "error", signal: abort.signal };
	if (body !== null && body !== "") opts.body = body;
	fetch(url, opts).then(async function(r) {
		var text = await r.text();
		if (text.length > 4194304) throw new Error('Response too large');
		cb(id, r.status, text);
	}).catch(function(e) {
		cb(id, 0, String(e));
	}).finally(function(){ clearTimeout(timer); });
};
"""
	JavaScriptBridge.eval(js)
	_web_bridge_ready = true


func _request_web(path: String, method: int, body: String, callback: Callable, token := "") -> bool:
	if _remote_url == "":
		return false
	_ensure_web_bridge()
	if _web_callback == null:
		return false
	var headers := {}
	for raw_header in _headers(token):
		var header := String(raw_header)
		var split := header.find(":")
		if split <= 0:
			continue
		var key := header.substr(0, split).strip_edges()
		if key.to_lower() == "accept-encoding":
			continue
		headers[key] = header.substr(split + 1).strip_edges()
	var method_name := "POST" if method == HTTPClient.METHOD_POST else "GET"
	var request_id := _web_next_id
	_web_next_id += 1
	_web_requests[request_id] = callback
	var window: JavaScriptObject = JavaScriptBridge.get_interface("window")
	window.__minimetro_http(request_id, _remote_url + path, method_name,
		JSON.stringify(headers), body, _web_callback)
	return true


func _on_web_http_done(args: Array) -> void:
	if args.size() < 3:
		return
	var request_id := int(args[0])
	var code := int(args[1])
	var text := String(args[2])
	var callback: Callable = _web_requests.get(request_id, Callable())
	_web_requests.erase(request_id)
	if callback.is_valid():
		callback.call(code, text.to_utf8_buffer())


## 保留最近一次成功的缓存。并发刷新时旧响应不能覆盖当前榜单或提前结束加载状态。
func _received(code: int, response: PackedByteArray, kind: String, request_id: int) -> void:
	if request_id != _refresh_id:
		return
	var parser := JSON.new()
	var ok := code >= 200 and code < 300 and response.size() <= 4 * 1024 * 1024 \
			and parser.parse(response.get_string_from_utf8()) == OK and parser.data is Array
	if ok:
		var rows: Array = parser.data
		var value: Variant = _remote_maps(rows) if kind == "maps" else _scores(rows, kind)
		if rows.is_empty() or not value.is_empty():
			_data[kind] = value
			save_data()
		else:
			ok = false
	if not ok:
		_remote_failed = true
	_remote_done()


func _scores(rows: Array, kind: String) -> Dictionary:
	var grouped := {}
	var dates := recent_dates(7)
	for row in rows:
		if not row is Dictionary or not Terrain.integer(row.get("score"), 0, 100000000) \
				or not Terrain.words(row.get("display_name"), 16):
			continue
		var key := ""
		if kind == "daily":
			if not row.get("date") is String or row.date not in dates:
				continue
			key = row.date
		else:
			if row.get("city_id") not in Audit.CITIES or not row.get("mode") is String \
					or not Audit.mode_allowed(row.mode) or row.mode == "daily":
				continue
			key = row.mode + "|" + row.city_id
		if not grouped.has(key):
			grouped[key] = []
		if grouped[key].size() >= 10:
			continue
		var entry := {"name": row.display_name, "score": int(row.score)}
		if not community.enabled and Terrain.words(row.get("player_id"), 40):
			entry["player_id"] = row.player_id
		grouped[key].append(entry)
	return grouped


func _remote_maps(rows: Array) -> Array:
	var clean := []
	for row in rows.slice(0, 30):
		if not row is Dictionary or not Terrain.words(row.get("id"), 128) \
				or not (row.id.begins_with("custom_") or row.id.begins_with("hall_")) \
				or not Terrain.words(row.get("name_zh"), 80) or not Terrain.words(row.get("author"), 24) \
				or not Terrain.integer(row.get("downloads"), 0, 2147483647) \
				or not (row.get("width") is int or row.get("width") is float) or not is_finite(row.width) \
				or row.width < 40.0 or row.width > 240.0:
			continue
		var map := CustomMapStore.unpack_layers(row)
		if map.is_empty() or not Terrain.integer(map.get("start_lines"), 1, 20) \
				or not Terrain.integer(map.get("start_trains"), 1, 60) or not Terrain.integer(map.get("start_tunnels",0), 0, 60) \
				or not Terrain.integer(map.get("start_bridges"), 0, 60) or not Terrain.integer(map.get("start_carriages",0), 0, 60) \
				or not Terrain.integer(map.get("start_interchanges",0), 0, 30):
			continue
		if not Terrain.words(map.get("name_en"), 80):
			map["name_en"] = row.name_zh
		var remaining := Terrain.MAX_POINTS
		var shapes := Terrain.MAX_SHAPES
		for layer in Terrain.LAYERS:
			shapes -= map.get(layer, []).size()
			for polygon in map.get(layer, []):
				remaining -= polygon.size()
				for point in polygon:
					if absf(point[0]) > 8192.0 or absf(point[1]) > 8192.0:
						remaining = -1
						break
		if remaining >= 0 and shapes >= 0:
			clean.append(map)
	return clean


# ---------------------------------------------------------------------------
# 本地示例数据（离线 fallback）
# ---------------------------------------------------------------------------

func _seed() -> void:
	_data = {"daily": {}, "best": {}, "maps": _seed_maps()}


func _seed_maps() -> Array:
	var maps: Array = []
	var samples := [
		{"name": "双河小镇", "en": "Twin Rivers", "line": PackedVector2Array([
			Vector2(240, 200), Vector2(680, 430), Vector2(1000, 300), Vector2(1500, 600),
			Vector2(2100, 430)])},
		{"name": "环形水湾", "en": "Round Bay", "line": PackedVector2Array([
			Vector2(400, 1100), Vector2(800, 700), Vector2(1400, 900), Vector2(1900, 500)])},
		{"name": "北方运河", "en": "Northern Canal", "line": PackedVector2Array([
			Vector2(300, 150), Vector2(700, 500), Vector2(1300, 420), Vector2(2000, 800)])},
	]
	for i in samples.size():
		var sample: Dictionary = samples[i]
		var river := CityMaps.editor_band(sample["line"], 110.0)
		var encoded: Array = []
		for p in river:
			encoded.append([p.x, p.y])
		maps.append({
			"id": "hall_%d" % (i + 1),
			"name_zh": String(sample["name"]),
			"name_en": String(sample["en"]),
			"author": "Railweft",
			"downloads": 0,
			"rivers": [encoded],
			"start_lines": 3,
			"start_trains": 3,
			"start_bridges": 2,
			"width": 110.0,
		})
	return maps
