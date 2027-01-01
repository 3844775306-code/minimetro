extends Node
## 只在玩家打开、刷新公告或报名时读取。没有账号、存档、安装编号和可配置的上游地址。
signal changed
const Dispatch := preload("res://data/live_dispatch.gd")
const WEB := "https://josalpkewgzritmwbocs.supabase.co/functions/v1/railweft-dispatch"
const NATIVE := "https://139.224.40.126/railweft/v1/dispatch"
# 公开的游戏只读标记，无管理或数据库权限。
const READER := "X-Railweft-Reader: rw_dispatch_v1_lCLck44R2OOXLLyj5L4AYbCp0W8"
var request: HTTPRequest
var data := {}
var error := ""
var _started := 0
var _wall := 0.0
var _headless_test_port := 0


func cancel() -> void:
	if request != null:
		request.cancel_request()
		request.queue_free()
		request = null
	data.clear()
	error = ""


func refresh() -> void:
	cancel()
	request = HTTPRequest.new()
	request.timeout = 12.0
	request.max_redirects = 0
	request.body_size_limit = 16384
	request.accept_gzip = false
	add_child(request)
	var url := WEB if OS.has_feature("web") else NATIVE
	var headers := PackedStringArray()
	if DisplayServer.get_name() == "headless":
		if not OS.is_debug_build() or _headless_test_port < 1024 or _headless_test_port > 65535:
			_fail("network")
			return
		url = "http://127.0.0.1:%d/railweft/v1/dispatch" % _headless_test_port
	elif OS.has_feature("web"):
		headers.append(READER)
	else:
		var cert := X509Certificate.new()
		if cert.load_from_string(RailAccount.CERTIFICATE) != OK:
			_fail("network")
			return
		request.set_tls_options(TLSOptions.client(cert))
	_started = Time.get_ticks_msec()
	_wall = Time.get_unix_time_from_system()
	request.request_completed.connect(_received.bind(request),CONNECT_ONE_SHOT)
	if request.request(url,headers,HTTPClient.METHOD_GET) != OK:
		_fail("network")


func _fail(reason: String) -> void:
	cancel()
	error = reason
	changed.emit()


func _received(result: int, status: int, _headers: PackedStringArray, bytes: PackedByteArray, source: HTTPRequest) -> void:
	if source != request:
		return
	if result != HTTPRequest.RESULT_SUCCESS or status != 200 or bytes.size() > 16384:
		_fail("slow" if status == 429 else "network")
		return
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK or not json.data is Dictionary:
		_fail("format")
		return
	var raw: Dictionary = json.data
	var bucket := 1
	if raw.get("percent",100) != 100:
		bucket = Dispatch.group()
		if bucket == 0:
			_fail("storage")
			return
	var platform := "windows" if DisplayServer.get_name() == "headless" else Dispatch.platform()
	data = Dispatch.decode(raw,platform,bucket)
	if data.is_empty():
		_fail("format")
		return
	request.queue_free()
	request = null
	expire()
	changed.emit()


func expire() -> bool:
	if data.is_empty():
		return false
	var elapsed := maxf((Time.get_ticks_msec() - _started) * 0.001, Time.get_unix_time_from_system() - _wall)
	var removed := false
	for key in ["notice", "event"]:
		if data.has(key) and data[key].ends <= data.now + elapsed:
			data.erase(key)
			removed = true
	return removed
