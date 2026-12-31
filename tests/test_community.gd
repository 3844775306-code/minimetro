extends RefCounted
## 真正的 Godot RPC 客户端和工坊面板。只替换传输层，不读取真实会话或发出网络请求。
const CommunityView := preload("res://ui/community.gd")
const Gallery := preload("res://data/gallery.gd")
const Store := preload("res://data/local_store.gd")
const CONFIG := {"community_v2":true, "url":"https://test.invalid/", "key":"sb_publishable_for_test"}


class Transport extends "res://cloud/cloud_service.gd":
	var outgoing := []

	func _request(path: String, method: int, body: String, callback: Callable, token := "") -> void:
		outgoing.append({"path":path, "method":method, "data":JSON.parse_string(body) if body != "" else null,
			"callback":callback, "token":token})

	func save_data() -> void:
		pass

	func next() -> Dictionary:
		return outgoing.front() if not outgoing.is_empty() else {}

	func answer(code: int, body: Variant, raw := false) -> void:
		if outgoing.is_empty():
			return
		var call_data: Dictionary = outgoing.pop_front()
		var text: String = body if raw else JSON.stringify(body)
		call_data.callback.call(code, text.to_utf8_buffer())


static func run(h: TestHarness) -> void:
	var old := NetworkCheckpoint.slot_prefix
	NetworkCheckpoint.slot_prefix = "user://test_rpc_%d_%d_" % [OS.get_process_id(), Time.get_ticks_usec()]
	var mock := Transport.new()
	var api := mock.community
	var saved := Cloud.community
	var file := NetworkCheckpoint.slot_prefix + "session.json"
	_settings(h, mock)
	api.setup(mock, true)
	api._token_path = file
	_session(h, mock)
	_leaderboards(h, mock)
	Cloud.community = api
	_workshop(h, mock)
	Cloud.community = saved
	mock.outgoing.clear()
	mock.free()
	for file_name in [file, NetworkCheckpoint.slot_prefix+"gallery.json", NetworkCheckpoint.slot_prefix+"gallery.json.bak"]:
		if FileAccess.file_exists(file_name):
			DirAccess.remove_absolute(file_name)
	NetworkCheckpoint.slot_prefix = old


static func _settings(h: TestHarness, mock: Transport) -> void:
	h.section("community/offline")
	var answers := []
	var done := func(code, data): answers.append([code, data])
	for bad in [{"enabled":false}, {"url":"http://test.invalid"}, {"key":"sb_secret_not_public"},
			{"key":"foo\nbar"}, {"url":[]}, {"key":""}, {"community_v2":"true"}]:
		var config := CONFIG.duplicate()
		config.merge(bad, true)
		mock._configure(config)
		h.check(not mock._remote_enabled, "无效的 v2 配置不回落到旧版写入")
	mock._configure(CONFIG)
	h.eq(mock._remote_url, "https://test.invalid", "移除根地址尾斜杠")
	h.check(mock._remote_enabled and mock._community_configured, "显式启用社区")
	mock.community.setup(mock, true)
	mock.community.request("metro_catalog", {}, done)
	mock._remote_live = true
	mock.community.setup(mock, false)
	mock.community.request("metro_react", {}, done)
	mock.community.setup(mock, true)
	mock.community.request("review", {}, done)
	h.check(mock.outgoing.is_empty() and answers == [[0,null],[0,null],[0,null]], "离线、未部署与管理方法不发请求")
	h.eq(mock._headers().size(), 3, "publishable key 无需伪造访问令牌")
	h.check(mock._headers("abc").has("Authorization: Bearer abc"), "会话单独发送")


static func _session(h: TestHarness, mock: Transport) -> void:
	h.section("community/session")
	var api := mock.community
	var answers := []
	var done := func(code, data): answers.append([code, data])
	api.request("metro_item", {"p_id":"sample"}, done)
	h.eq(mock.next().get("path"), "/rest/v1/rpc/metro_item", "浏览无须注册")
	h.eq(mock.next().get("token"), "", "公共请求不带会话")
	mock.answer(200, "sample")
	h.eq(answers.pop_back(), [200,"sample"], "正确解码 JSON 标量")
	h.check(not FileAccess.file_exists(api._token_path), "只读用户不保存会话")
	var args := {"p_data":{"score":7}}
	api.request("metro_result", args, done)
	args.p_data.score = 42
	api.request("metro_flag", {"p_id":"abc","p_reason":"spam"}, done)
	h.check(mock.outgoing.size() == 1 and mock.next().get("path") == "/auth/v1/signup", "并发写入只注册一次")
	h.eq(mock.next().get("data"), {"data":{}}, "身份由服务器创建")
	mock.answer(200, {"access_token":"a1","refresh_token":"r1","expires_in":3600})
	h.eq(mock.outgoing.size(), 2, "按顺序执行等待的请求")
	h.eq(mock.next().get("data"), {"p_data":{"score":7.0}}, "排队时保留提交内容")
	h.eq(mock.next().get("token"), "a1", "写入带登录凭证")
	h.eq(Store.load_dict(api._token_path), {"refresh_token":"r1"}, "只持久化刷新令牌")
	mock.answer(401, null)
	h.eq(mock.next().get("path"), "/rest/v1/rpc/metro_flag", "首次登录后第二次写入")
	api.request("metro_react", {}, done)
	h.eq(mock.outgoing.back().data, {"refresh_token":"r1"}, "401 后刷新而非换号")
	mock.answer(200,true)
	h.eq(mock.next().get("path"), "/auth/v1/token?grant_type=refresh_token", "使用刷新地址")
	mock.answer(200, {"access_token":"a2","refresh_token":"r2"})
	h.eq(mock.next().get("token"), "a2", "新会话发送")
	mock.answer(200,true)
	h.eq(answers, [[401,null],[200,true],[200,true]], "每个回调仅触发一次")
	answers.clear()
	api.request("metro_item", {}, done)
	mock.answer(401, null)
	api.request("metro_publish", {}, done)
	h.eq(mock.next().get("token"), "a2", "公共请求失败不清空有效身份")
	mock.answer(200, "pending")
	api._until = 0
	answers.clear()
	for bad in [{"access_token":"a3","refresh_token":"r3","expires_in":[]},
			{"access_token":"a3\r\n","refresh_token":"r3"}, {"access_token":"a3","refresh_token":""},
			{"access_token":"a".repeat(8193),"refresh_token":"r3"}, {"access_token":"a3","refresh_token":"r3","expires_in":0}]:
		api.request("metro_flag", {}, done)
		mock.answer(200, bad)
		h.check(mock.outgoing.is_empty() and answers.pop_back() == [401, null], "异常登录信息终止写入")
	h.eq(Store.load_dict(api._token_path), {"refresh_token":"r2"}, "无效响应不覆盖持久化身份")
	api.request("metro_flag", {}, done)
	api.request("metro_react", {}, done)
	mock.answer(0,null)
	h.eq(answers, [[0,null],[0,null]], "断网释放整个队列")
	api.request("metro_react", {}, done)
	mock.answer(200, {"access_token":"a3","refresh_token":"r3"})
	mock.answer(200,true)
	h.check(api._access == "a3" and mock.outgoing.is_empty(), "重试恢复原会话")
	api.request("metro_catalog", {}, done)
	mock.answer(200, "{broken", true)
	h.eq(answers.back(), [200,null], "无效 JSON 安全返回")
	h.check(api._json(200, (" ".repeat(1048576)+"0").to_utf8_buffer()) == null, "限制回复长度")


static func _leaderboards(h: TestHarness, mock: Transport) -> void:
	h.section("community/boards")
	mock._data = {"maps":[], "best":{}, "daily":{}}
	mock.refresh_remote()
	mock.refresh_remote()
	h.check(mock.next().path.contains("metro_daily_top") and not mock.next().path.contains("player_id"), "新版按日取榜且不读取账号")
	mock.answer(200, [])
	h.check(mock.next().path.contains("metro_best_top") and not mock.next().path.contains("player_id"), "新版按城市与模式取榜")
	mock.answer(200, [{"mode":"classic", "city_id":"wuhan", "display_name":"旧数据", "score":456}])
	mock.answer(200, [])
	h.check(mock._remote_pending == 3 and mock._data.best.is_empty(), "旧请求完成不覆盖最新一轮")
	var date := mock.recent_dates(1).front() as String
	mock.answer(200, [{"date":date,"display_name":"玩家","score":7}, {"date":[],"score":10,"display_name":"坏日期"}])
	var scores := [{"mode":"daily","city_id":"tokyo","display_name":"错榜","score":10},
		{"mode":"classic","city_id":"wuhan","display_name":"武汉选手","score":42,"player_id":"omit"},
		{"mode":"classic","city_id":"wuhan","display_name":"坏\n名称","score":50},
		{"mode":false,"city_id":"wuhan","display_name":"坏模式","score":70}]
	mock.answer(200, scores)
	var map: Dictionary = mock._seed_maps()[0]
	var bad := map.duplicate()
	bad.start_trains = 999999
	var official := map.duplicate()
	official.id = "london"
	mock.answer(200, [map, bad, official, null])
	h.eq(mock.best_leaderboard("classic","wuhan"), [{"name":"武汉选手", "score":42}], "排除无效成绩及账号字段")
	h.eq(mock.daily_leaderboard(date), [{"name":"玩家","score":7}], "每日榜单独分组")
	h.check(mock.maps().size() == 1 and mock._remote_loaded, "过滤超量资源以及与官方重名的地图")
	mock.refresh_remote()
	mock.answer(200, "{}", true)
	mock.answer(200, "{broken", true)
	mock.answer(200, [bad])
	h.check(mock._remote_failed and mock._remote_pending == 0, "非法响应显示本机数据状态")
	h.check(mock.daily_leaderboard(date).size() == 1 and mock.maps().size() == 1 \
		and mock.best_leaderboard("classic","wuhan").size() == 1, "榜单和地图大厅保留有效缓存")
	mock.submit_best("classic","wuhan",400, {"score":400})
	h.eq(mock.next().get("path"), "/rest/v1/rpc/metro_result", "新版正式榜必须提交结算证据")
	mock.answer(200,false)
	h.check(mock.best_leaderboard("classic","wuhan").size() == 1, "服务器拒绝的分数不会先进入榜单")
	var notices := []
	var callback := func(state): notices.append(state)
	h.check(mock.upload_map(map, callback), "有身份后上传旧版地形")
	h.check(mock.next().get("path") == "/rest/v1/rpc/metro_map" and not mock.next().data.p_data.has("p_uploader_id"), "不指定地图作者账号")
	mock.answer(200, false)
	h.check(notices == ["failed"] and mock.maps().size() == 1, "地图被拒绝不展示成功提示")
	map.id = "custom_moderated"
	mock.upload_map(map, callback)
	mock.answer(200,true)
	h.check(notices == ["failed","pending"] and mock.maps().size() == 1, "进入审核的地图不预先冒充公开地图")
	for i in 3:
		mock.answer(200, [])
	h.check(mock._data.best.is_empty() and mock._data.daily.is_empty() and mock._data.maps.is_empty() \
		and mock._remote_loaded and not mock._remote_failed, "成功收到空结果时清理过时内容")


static func _workshop(h: TestHarness, mock: Transport) -> void:
	h.section("community/panel")
	var panel := CommunityView.new(null)
	var item := Gallery.Pack.read(Store.text("res://data/samples/chongqing.mt12", Gallery.Pack.MAX_CODE).strip_edges())
	var meta := Gallery.summary(item)
	var other := Gallery.Pack.read(Store.text("res://data/samples/wuhan.mt12", Gallery.Pack.MAX_CODE).strip_edges())
	panel.open()
	panel.scope = "online"
	panel.query = "重庆"
	panel._filter()
	h.eq(mock.next().get("data"), {"p_query":"重庆","p_category":"all","p_offset":0.0}, "请求分页和筛选")
	panel.open()
	mock.answer(200, [meta])
	h.check(panel.rows.is_empty() and not panel._syncing, "关闭再打开后丢弃过期响应")
	panel.scope = "online"
	panel._filter()
	var bad := meta.duplicate()
	bad.id = "-" + "a".repeat(63)
	mock.answer(200, [bad, null, {"id":"x"}, meta])
	h.check(panel.rows.size() == 1 and panel.current.is_empty(), "只显示合法条目且不自动下载")
	panel._download()
	mock.answer(200, other.code)
	h.check(panel.failed and panel.library.items.is_empty(), "拒绝与目录不符的下载内容")
	panel._download()
	mock.answer(200, item.code)
	h.check(panel.dialog=="preview" and panel.incoming.kind=="replay" and not panel.failed, "合法下载先预览只读回放")
	h.check(panel.library.items.is_empty() and panel.scope=="online", "预览不自动保存")
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	panel.input(escape)
	h.check(panel.incoming.is_empty() and panel.library.items.is_empty(),"取消在线预览不写入")
	panel._download()
	mock.answer(200,item.code)
	panel._dialog_action("confirm")
	h.check(panel.scope == "local" and panel.pick.get("remote",false) and not panel.pick.get("mine",true), "下载回放成为本机副本")
	panel._change("favorite", true)
	h.eq(mock.next().get("data"), {"p_id":item.id,"p_rating":0.0,"p_favorite":true}, "收藏不附带账号")
	mock.answer(0, null)
	panel.open()
	h.check(panel.pick.get("favorite",false) and not panel._syncing, "断网后收藏仍在")
	panel._change("rating", 4)
	h.eq(mock.next().get("token"), "a3", "评价复用有效会话")
	mock.answer(200, true)
	panel._change("reason","broken")
	h.eq(mock.next().get("path"), "/rest/v1/rpc/metro_flag", "举报不走评价接口")
	mock.answer(200,true)
	h.check(panel.rows.is_empty() and panel.library.get_item(item.id).reported, "已举报的内容从默认列表移除")
	panel.scope = "hidden"
	panel._refresh()
	panel._item_action("restore")
	h.check(panel.rows.is_empty(), "取消隐藏会立即更新过滤结果")
	panel.library.remove(item.id)
	panel.library.add(item, null, true)
	panel.open()
	panel._publish()
	h.eq(mock.next().get("path"), "/rest/v1/rpc/metro_publish", "提交自己的回放")
	h.check(not mock.next().data.p_meta.has("mine") and not mock.next().data.p_meta.has("reported"), "本机标记不上传")
	mock.answer(200, "pending")
	h.check(panel.pick.get("remote", false), "待审核的作品允许撤下")
	panel._unlist()
	mock.answer(200, true)
	h.check(not panel.pick.get("remote", true) and not panel.library.read(item.id).is_empty(), "撤下保留本机回放")
	panel.library.remove(item.id)
	panel.scope = "online"
	panel._filter()
	mock.answer(200, [Gallery.summary(other)])
	panel._download()
	mock.answer(200, other.code)
	h.check(panel.dialog=="preview" and panel.verifier==null and panel.library.items.is_empty(),"预览分享关卡不自动复算")
	panel._dialog_action("confirm")
	h.check(panel.verifier != null and panel.library.items.is_empty(), "下载关卡必须完成复算")
	while panel.verifier != null:
		panel.advance()
	h.check(panel.library.get_item(other.id).get("remote", false) and not panel.failed, "真实参考方案复算通过")
	panel.library.remove(other.id)
	h.check(mock.outgoing.is_empty(), "已处理所有请求")
