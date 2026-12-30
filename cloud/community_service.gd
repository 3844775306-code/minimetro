extends RefCounted
## 只有配置已部署的 P12 服务并由玩家发起操作，才会为写入创建 Supabase Auth 匿名会话。
## 不接受客户端指定作者 ID。会话保存在独立的 user:// 文件，不进入作品和玩家档案。
const Store := preload("res://data/local_store.gd")
const PUBLIC := ["metro_catalog", "metro_item"]
const PRIVATE := ["metro_publish", "metro_react", "metro_flag", "metro_unlist", "metro_result", "metro_map"]
var enabled := false
var _cloud
var _access := ""
var _until := 0.0
var _token_path := ""
var _queue := []
var _logging_in := false


func setup(cloud: Node, active: bool) -> void:
	_cloud = cloud
	enabled = active and cloud.is_remote() and cloud._remote_url.begins_with("https://") \
		and _token(cloud._remote_key, 8192) and not cloud._remote_key.begins_with("sb_secret_")
	_token_path = "user://metro_session_" + cloud._remote_url.sha256_text().left(16) + ".json"


func request(method: String, args: Dictionary, done: Callable) -> void:
	if not enabled or (method not in PUBLIC and method not in PRIVATE):
		_reply(done, 0, null)
	elif method in PUBLIC:
		_call(method, args, done, "")
	elif _access != "" and _until > Time.get_unix_time_from_system() + 45:
		_call(method, args, done, _access)
	else:
		_queue.append([method, args.duplicate(true), done])
		if _logging_in:
			return
		_logging_in = true
		var session := Store.load_dict(_token_path, 8192)
		var token: Variant = session.get("refresh_token", "")
		var renew := _token(token, 4096)
		if not renew and FileAccess.file_exists(_token_path):
			_session(401, PackedByteArray())
			return
		var path := "/auth/v1/token?grant_type=refresh_token" if renew else "/auth/v1/signup"
		var body := {"refresh_token": token} if renew else {"data": {}}
		_cloud._request(path, HTTPClient.METHOD_POST, JSON.stringify(body), _session)


static func _token(value: Variant, limit: int) -> bool:
	if not value is String or value.is_empty() or value.length() > limit:
		return false
	for i in value.length():
		var c: int = value.unicode_at(i)
		if c < 33 or c > 126:
			return false
	return true


func _session(code: int, body: PackedByteArray) -> void:
	_logging_in = false
	_access = ""
	_until = 0
	var parsed: Variant = _json(code, body)
	if parsed is Dictionary and _token(parsed.get("access_token"), 8192) \
			and _token(parsed.get("refresh_token"), 4096):
		var lifetime: Variant = parsed.get("expires_in", 3600)
		if (lifetime is int or lifetime is float) and is_finite(lifetime) and lifetime > 0 \
				and Store.write(_token_path, JSON.stringify({"refresh_token": parsed.refresh_token}), 8192, false):
			_access = parsed.access_token
			_until = Time.get_unix_time_from_system() + minf(lifetime, 86400.0)
	# 离线、过期或损坏的响应都不能替换原身份，也不能用公共 key 代发。
	var requests := _queue
	_queue = []
	for row in requests:
		if _access.is_empty():
			_reply(row[2], code if code < 200 or code >= 300 else 401, null)
		else:
			_call(row[0], row[1], row[2], _access)


func _call(method: String, args: Dictionary, done: Callable, token: String) -> void:
	_cloud._request("/rest/v1/rpc/" + method, HTTPClient.METHOD_POST, JSON.stringify(args),
		func(code: int, body: PackedByteArray):
			if code == 401 and not token.is_empty() and token == _access:
				_until = 0
			_reply(done, code, _json(code, body))
	, token)


static func _json(code: int, body: PackedByteArray) -> Variant:
	if code < 200 or code >= 300 or body.size() > 1024 * 1024:
		return null
	var parser := JSON.new()
	return parser.data if parser.parse(body.get_string_from_utf8()) == OK else null


static func _reply(callback: Callable, code: int, result: Variant) -> void:
	if callback.is_valid():
		callback.call(code, result)
