extends RefCounted
## 不使用真实邮箱和真实登录记录。
const Client := preload("res://cloud/rail_account.gd")
const Records := preload("res://cloud/account_records.gd")


class Fake extends "res://cloud/rail_account.gd":
	var sent := []
	var errors := []

	func _post(data: Dictionary) -> void:
		sent.append(data)

	func answer(status: int, data: Dictionary) -> void:
		_complete(status, data)


static func run(h: TestHarness) -> void:
	h.section("邮箱/本机验证")
	for email in ["person@example.invalid", "  NAME+game@My.Domain.net  ", "test.one@example.com"]:
		h.check(Client.valid_email(email), "支持邮箱别名")
	for email in ["", "unknown", "one..two@domain.net", "test@.invalid", "test@abc", "a\nb@site.com", "a".repeat(65)+"@example.invalid"]:
		h.check(not Client.valid_email(email), "拦截非法邮箱")
	h.check(Client.valid_pin("000123") and not Client.valid_pin("12e456") and not Client.valid_pin("2345678"),"验证码支持前导零")
	h.check(Client.valid_password("private-game-pw") and not Client.valid_password("123456789"),"校验密码下限")
	h.check(not Client.valid_password("铁".repeat(43)) and not Client.valid_password(" ".repeat(10)), "校验 UTF-8 字节上限与空白")

	h.section("邮箱/数据合并")
	var p := Profile.new()
	p.settings.player_id = "local-private-id"
	p.settings.player_name = "private-name"
	p.daily = {"2026-01-01": 888}
	p.daily_attempts = {"2026-01-02": true}
	p.best = {"daily": 888, "classic": 120, "my_stage": 27}
	p.map_best = {"classic|paper": 100, "manager|custom": 999}
	p.record_puzzle("orbit", 2, 76.1)
	var snapshot := Records.collect(p)
	h.eq(snapshot.best, {"classic":120}, "不上传每日或自定义成绩")
	h.eq(snapshot.map_best, {"classic|paper":100}, "不包含自定义地图")
	h.check(not JSON.stringify(snapshot).contains("private"),"没有玩家身份及公开昵称")
	var result := Records.merged(p, {"best":{"classic":90}, "map_best":{"classic|paper":220},
		"campaigns":{"beijing":3}, "puzzle_stars":{"orbit":3}, "puzzle_best":{"orbit":80.9}})
	h.check(result != null, "读取新版进度")
	if result != null:
		h.eq(result.best.classic,120,"常规分取高")
		h.eq(result.settings.puzzle_stars.orbit,3,"解谜取高")
		h.near(result.settings.puzzle_best.orbit,76.1,0.001,"解谜时间取低")
		h.eq(result.settings.campaigns.beijing,3,"城市战役通关记录")
		h.eq(result.map_best["classic|paper"],220,"分城纪录取高")
		h.eq(result.settings.player_id,p.settings.player_id,"保持设备身份")
		h.eq(result.daily_attempts,p.daily_attempts,"保留本机每日机会")
		h.eq(result.map_best["manager|custom"],999,"保留自制作品纪录")
		h.eq(Records.collect(Records.merged(result,snapshot)),Records.collect(result),"重复合并不会累计分数")
	for bad in [{"profile":{}},{"settings":{}},{"puzzle_stars":{"orbit":4}},{"honors":{"first":"ok"}},{"best":{"classic":INF}},{"best":{"manager":false}},{"campaigns":{"unknown":1}},{"map_best":{"classic|paper|extra":22}}]:
		h.check(Records.merged(p,bad) == null,"整包拒绝损坏的云纪录")
	h.eq(p.settings.puzzle_stars.orbit,2,"原对象不被部分写入")
	p.source_version = Profile.VERSION + 1
	h.check(Records.merged(p,{})==null,"未来版本保护")

	h.section("邮箱/会话")
	var mock := Fake.new()
	mock._path = "user://test_ticket_%d_%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
	mock.finished.connect(func(_op, err): mock.errors.append(err))
	var form := {"email":"  Someone@example.invalid ", "purpose":"bind", "password":"test-password", "code":"000123", "remember":true}
	mock.perform("send",form)
	mock.perform("send",form)
	h.eq(mock.sent.size(),1,"合并重复点击")
	h.check(not mock.sent[0].has("password") and not mock.sent[0].has("code"),"请求验证码不夹带口令")
	mock.answer(200,{"ok":true,"retry":60})
	h.check(mock.wait_seconds("someone@example.invalid")>0,"规范化邮箱共享冷却")
	mock.perform("send",form)
	h.eq(mock.errors.back(),"slow","倒计时内不可重发")
	h.check(mock.wait_seconds("other@example.invalid")==0,"不同地址独立倒计时")
	mock.perform("bind",form)
	mock.answer(200,{"ok":true,"session":"bad"})
	h.check(not mock.has_ticket() and not FileAccess.file_exists(mock._path),"损坏回复不建立登录")
	mock.perform("login",form)
	mock.answer(200,{"ok":true, "session":"x".repeat(43), "expires":int(Time.get_unix_time_from_system())+3600, "hint":"s***@e***.invalid","synced":0})
	h.check(mock.has_ticket() and mock.verified, "登录成功")
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(mock._path))
	h.check(data is Dictionary and data.size() == 2 and data.get("session") == mock._session and data.get("expires") == mock._expires, "本机票据只有会话和有效期")
	mock.verified = false
	mock._session = ""
	mock.restore()
	h.check(mock.has_ticket() and not mock.verified,"重新启动需要服务端复核")
	mock.perform("me")
	mock.answer(0,{})
	h.check(mock.has_ticket() and not mock.verified,"临时断网保留会话")
	mock.perform("me")
	mock.answer(401,{"ok":false,"error":"expired"})
	h.check(not mock.has_ticket() and not FileAccess.file_exists(mock._path), "失效即清除缓存")
	mock.perform("sync")
	h.eq(mock.errors.back(),"expired","游客不会合并")
	mock.free()
