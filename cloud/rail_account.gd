extends Node
## 玩家主动打开账号页才会验证已保存的登录。不读取旧社区身份，也不改动设备 ID。
signal finished(operation: String, error: String)
const Records := preload("res://cloud/account_records.gd")
const Store := preload("res://data/local_store.gd")
const WEB := "https://josalpkewgzritmwbocs.supabase.co/functions/v1/railweft-account"
const NATIVE := "https://139.224.40.126/railweft/v1/account"
# Native clients use the public TLS certificate. The browser uses the trusted HTTPS gateway.
const CERTIFICATE := """-----BEGIN CERTIFICATE-----
MIIEUTCCArmgAwIBAgIUEMOqnNah6oWmb8yzX/EL7f5DkwAwDQYJKoZIhvcNAQEL
BQAwHDEaMBgGA1UEAwwRcm9vbXMuY3IuaW50ZXJuYWwwHhcNMjYxMjI3MDcyNjMy
WhcNMjkwMzMxMDcyNjMyWjAcMRowGAYDVQQDDBFyb29tcy5jci5pbnRlcm5hbDCC
AaIwDQYJKoZIhvcNAQEBBQADggGPADCCAYoCggGBAKjM6W44J1y8M0VeHmyw/Acc
5899i6JSQY+vAvZwFVBQNDLxY5lqeNcisdNWtRnlrsiLp6wMPGzKLOJUteEPKotd
thxgX5Ct2kXSs1scgypWIM2CGjNlG4NNBp3cX2D2ZdljQ4XJNytCWKvExKumcXtL
cjgMfL4b7gMRGWa8r1FVNduGWNbGcKa0pEWC3IwQnEfAQucMowJ/4cnv7gmDqF2T
iFsjxCAwQQ5UfzT3VzZ5Gslu74kYQVz3Sk0ywHaKKxlau4qQuyZq5O4V0PQEgbuN
OrcPUC2nnGiyLJzeuQUbpFYo2EzyP/x3c/0x/sw6WTY4m38eTavDczHLtKnjISh3
sFbEuZdgzZOBc6FvHsX/sdKSMMznvCWSKoAMuyOCe3mIdYrw7m3mffbgkdkG5EJ7
KPe6YJsQ9/CsrTsa2JgKYQQXeuPZX2gDLBEoGMYmsaGMOnFVIRFvf0TdoQAj9j9E
2jjQ1GiAEZfi33FAyrTArj7YiUQWCnRUGaNbDU8fkQIDAQABo4GKMIGHMB0GA1Ud
DgQWBBSBQaottnepIjKcU0opFFryDS63MDAfBgNVHSMEGDAWgBSBQaottnepIjKc
U0opFFryDS63MDAiBgNVHREEGzAZghFyb29tcy5jci5pbnRlcm5hbIcEi+AofjAM
BgNVHRMBAf8EAjAAMBMGA1UdJQQMMAoGCCsGAQUFBwMBMA0GCSqGSIb3DQEBCwUA
A4IBgQBiKWt/0upC+TSMg2laP0AR+RZKR7MsdPBkXzrwKqy+iBQQ1CbCSjV0Xhle
Er3X/xqD9oIln0u/ARdLdDz4IkBL9ZxmXFHHHYiGWwtzGQB2joR9rLpdDvWhU1Hy
7tRX5buqgX4Od8M17c/E4fyHt+RLPQfcB/TMn9CTR8Yclpa7PBEyRID4Ew7OqXVL
lrkbYFMoDYNrmi5k4pngvd1VT/JJ58XXlXY5XlbXbvfMT3kJvrWy8sGBPK0JZUX9
Z5uzz+uUpzdep/SK+70Uf8twjTOlY8Af7byPHOQugEnOp//TpZJ+cgO6/+LaSz1I
zQZGw1Lr8wTN5FZ16HLCVuY5vBaievBik63XqozCbjn1XeZCVw4vQ7c2iPYIgCMz
/lM6zqPSSrdnbc1Rfwz2rx37iqlNH1wwn+zBL5WXgQUmBrWBgDTdBsrElrSxLs/l
WIPs0qE10qXB9Hj4hwLClRunDm5nbZrIGxyrxLyJTtExyKAD103/pIGlmdyaVk4D
zurwIYY=
-----END CERTIFICATE-----
"""
const TICKET := "user://railweft_login.json"
const PRIVATE := ["me", "sync", "delete", "logout"]
const PUBLIC := ["bind", "login", "reset", "send"]
const EMAIL_PATTERN := "^[a-z0-9_%+-]+(?:[.][a-z0-9_%+-]+)*@(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z]{2,63}$"
var busy := ""
var hint := ""
var synced := 0
var verified := false
var _expires := 0
var _session := ""
var _cooldown := {}
var _sending_to := ""
var _remember := false
var _path := TICKET
var _headless_test_port := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	restore()


func restore() -> void:
	if not FileAccess.file_exists(_path):
		return
	var parsed := JSON.new()
	if parsed.parse(Store.text(_path, 1024)) == OK and parsed.data is Dictionary:
		var data: Dictionary = parsed.data
		if _token_ok(data.get("session")) and _future(data.get("expires")):
			_session = data.session
			_expires = int(data.expires)
			return
	_clear()


func has_ticket() -> bool:
	return not _session.is_empty() and _future(_expires)


static func _future(value: Variant) -> bool:
	return Profile._is_number(value) and value > Time.get_unix_time_from_system() and value < 9e12


static func _token_ok(value: Variant) -> bool:
	return value is String and value.length() == 43 and RegEx.create_from_string("^[A-Za-z0-9_-]{43}$").search(value) != null


static func normalize(address: String) -> String:
	return address.strip_edges().to_lower()


static func valid_email(address: String) -> bool:
	var value := normalize(address)
	return value.length() <= 254 and value.get_slice("@", 0).length() <= 64 \
		and RegEx.create_from_string(EMAIL_PATTERN).search(value) != null


static func valid_password(password: String) -> bool:
	return password.length() >= 10 and password.to_utf8_buffer().size() <= 128 and not password.strip_edges().is_empty()


static func valid_pin(pin: String) -> bool:
	return pin.length() == 6 and RegEx.create_from_string("^[0-9]{6}$").search(pin) != null


func wait_seconds(address: String) -> int:
	var until: int = _cooldown.get(normalize(address).sha256_text(), 0)
	return maxi(0, ceili(float(until - Time.get_ticks_msec()) / 1000.0))


func _drop_file() -> bool:
	var ok := true
	for suffix in ["", ".tmp", ".bak"]:
		var file: String = _path + suffix
		if FileAccess.file_exists(file) and DirAccess.remove_absolute(file) != OK:
			ok = false
	return ok


func _clear() -> bool:
	_expires = 0
	_session = ""
	synced = 0
	hint = ""
	verified = false
	return _drop_file()


func _auth_error(op: String, data: Dictionary) -> String:
	if op not in PUBLIC and op not in PRIVATE:
		return "input"
	if op in PRIVATE:
		if op != "logout" and not has_ticket():
			return "expired"
		if op == "sync" and (Save.read_only or Save.profile == null):
			return "readonly"
	else:
		if not valid_email(data.get("email", "")):
			return "email"
		if op == "send":
			if data.get("purpose", "") not in ["bind", "reset"]:
				return "input"
			if wait_seconds(data.email) > 0:
				return "slow"
		if op in ["bind", "reset"] and not valid_pin(data.get("code", "")):
			return "code"
	if op in ["bind", "login", "reset", "delete"] and not valid_password(data.get("password", "")):
		return "password"
	return ""


func perform(op: String, data := {}) -> void:
	if not busy.is_empty():
		return
	var error := _auth_error(op, data)
	if not error.is_empty():
		if error == "expired":
			_clear()
		finished.emit(op, error)
		return
	var body := {"op": op}
	_remember = false
	_sending_to = ""
	if op in PRIVATE:
		body.session = _session
	else:
		body.email = normalize(data.email)
	match op:
		"send":
			_sending_to = String(body.email).sha256_text()
			body.purpose = data.purpose
			body.lang = Loc.language
		"sync":
			body.records = Records.collect(Save.profile)
	if op in ["bind", "login"]:
		_remember = data.get("remember", false) == true
		body.remember = _remember
	if op in ["bind", "reset"]:
		body.code = data.code
	if op in ["bind", "login", "reset", "delete"]:
		body.password = data.password
	busy = op
	_post(body)


func _post(body: Dictionary) -> void:
	var request := HTTPRequest.new()
	request.timeout = 22.0
	request.max_redirects = 0
	request.body_size_limit = 32768
	request.accept_gzip = false
	add_child(request)
	var url := WEB if OS.has_feature("web") else NATIVE
	if DisplayServer.get_name() == "headless":
		if not OS.is_debug_build() or _headless_test_port < 1024 or _headless_test_port > 65535:
			request.queue_free()
			_complete(0, {})
			return
		url = "http://127.0.0.1:%d/railweft/v1/account" % _headless_test_port
	elif not OS.has_feature("web"):
		var cert := X509Certificate.new()
		if cert.load_from_string(CERTIFICATE) != OK:
			request.queue_free()
			_complete(0, {})
			return
		request.set_tls_options(TLSOptions.client(cert))
	request.request_completed.connect(_received.bind(request), CONNECT_ONE_SHOT)
	var headers := PackedStringArray(["Content-Type: application/json", "X-Railweft-Client: 1"])
	if request.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(body)) != OK:
		request.queue_free()
		_complete(0, {})


func _received(result: int, status: int, _headers: PackedStringArray, raw: PackedByteArray, request: HTTPRequest) -> void:
	request.queue_free()
	var parsed := JSON.new()
	if result != HTTPRequest.RESULT_SUCCESS or raw.size() > 32768 or parsed.parse(raw.get_string_from_utf8()) != OK or not parsed.data is Dictionary:
		_complete(429 if status == 429 else 0, {})
		return
	_complete(status, parsed.data)


func _complete(status: int, response: Dictionary) -> void:
	var op := busy
	if op.is_empty():
		return
	busy = ""
	var error := ""
	if status == 429:
		error = "slow"
	elif status == 0:
		error = "network"
	elif status != 200 or response.get("ok") != true:
		var reason: Variant = response.get("error")
		error = reason if reason is String and reason in ["email","password","code","expired","login","records","busy","input"] else "network"
	if op == "send" and error in ["", "slow"]:
		var retry: Variant = response.get("retry", 60)
		var wait := clampi(int(retry), 1, 3600) if Profile._is_number(retry) and retry < 3600 and retry > 0 else 60
		_cooldown[_sending_to] = Time.get_ticks_msec() + wait * 1000
	_sending_to = ""
	if op == "logout":
		error = ("" if error in ["", "expired"] else "local_logout") if _clear() else "forget"
	elif error == "expired" or (op in ["reset", "delete"] and error == ""):
		if not _clear():
			error = "forget"
	elif error == "":
		match op:
			"me", "bind", "login": error = _accept(op, response)
			"sync": error = _apply_records(response)
	finished.emit(op, error)


func _accept(op: String, data: Dictionary) -> String:
	var stamp: Variant = data.get("synced")
	var label: Variant = data.get("hint")
	if not Profile._is_number(stamp) or stamp < 0 or stamp > 9e12 or not label is String or label.length() > 28 or not label.contains("***@"):
		return "network"
	if op != "me":
		if not _token_ok(data.get("session")) or not _future(data.get("expires")):
			return "network"
		_session = data.session
		_expires = int(data.expires)
	hint = label
	synced = int(stamp)
	verified = true
	if op != "me":
		if not _drop_file():
			return "forget"
		if _remember and not Store.write(_path, JSON.stringify({"session":_session, "expires":_expires}), 1024, false):
			_drop_file()
			return "remember"
	return ""


func _apply_records(data: Dictionary) -> String:
	var stamp: Variant = data.get("synced")
	if not Profile._is_number(stamp) or stamp <= 0 or stamp > 9e12:
		return "network"
	if Save.read_only:
		return "readonly"
	var previous: Profile = Save.profile
	var updated := Records.merged(previous, data.get("records"))
	if updated == null:
		return "records"
	Save.profile = updated
	if not Save.save_profile():
		Save.profile = previous
		return "disk"
	synced = int(stamp)
	return ""
