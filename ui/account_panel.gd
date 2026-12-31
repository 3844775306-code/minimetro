extends "res://ui/account_view.gd"
## 账号页只在玩家选择操作后联网。弹窗和输入框不属于游戏存档。
var page := ""
var _remember := false
var _status := ""
var _bad := false
var _remaining := -1


func _ready() -> void:
	super()
	RailAccount.finished.connect(_completed)


func open() -> void:
	if visible:
		return
	_remember = false
	_font_scale = float(Profile.FONT_SCALES[Save.get_setting("font_step", 0)])
	visible = true
	set_process(true)
	_layout()
	var previous := RailAccount.has_ticket()
	_show("profile" if previous else "bind")
	if previous and RailAccount.busy.is_empty():
		_run("me")


func close() -> void:
	if not visible:
		return
	_finger = -1
	visible = false
	set_process(false)
	_wipe()
	page = ""
	_status = ""
	_hide_keyboard()


func _reflow() -> void:
	var data := {}
	for id in fields:
		data[id] = fields[id].text
	var focus := get_viewport().gui_get_focus_owner()
	var key: Variant = fields.find_key(focus) if focus is LineEdit else null
	_show(page, _status, _bad)
	for id in fields:
		fields[id].text = data.get(id, "")
	if key != null and fields.has(key):
		fields[key].grab_focus()
		fields[key].caret_column = fields[key].text.length()
	_update_send()


func _show(next: String, message := "", is_error := false) -> void:
	var mail := String(fields.email.text) if fields.has("email") else ""
	_wipe()
	page = next
	_decor = page in ["profile", "delete"]
	board.queue_redraw()
	if page == "profile":
		_profile()
	elif page == "delete":
		_remove_account()
	else:
		_auth_form()
		fields.email.text = mail
	var dismiss := Rect2(_width - 55, -89, 55,55) if _phone else Rect2(_width - 55,0,55,55)
	_button("close", "×", dismiss, "exit", 32).tooltip_text = Loc.t("关闭", "Close")
	var label := _note("status", "", Rect2(0,491,_width,69), 17,MUTED,false,true)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message(message, is_error)
	_lock()
	_position_card.call_deferred()


func _auth_form() -> void:
	if page == "reset":
		_button("back",Loc.t("返回","Back"), Rect2(0,0,110,55),"tab",19)
		_note("title", Loc.t("重置密码", "Reset password"), Rect2(128,0,_width-192,55),25,INK,true)
	else:
		var half := (_width - (10 if _phone else 83)) * 0.5
		_button("bind", Loc.t("绑定邮箱","Link email"), Rect2(0,0,half,55), "selected" if page=="bind" else "tab")
		_button("login", Loc.t("登录","Sign in"), Rect2(half+10,0,half,55), "selected" if page=="login" else "tab")
	_field("email", Loc.t("邮箱地址","Email address"),"name@example.com",65,_width)
	var code := page != "login"
	if code:
		_field("code", Loc.t("验证码","Email code"),Loc.t("6 位数字","6 digits"),168,_width-176)
		_button("send",Loc.t("获取验证码","Send code"),Rect2(_width-166,204,166,58),"soft",19)
	var y := 271 if code else 168
	var title := Loc.t("游戏密码","Game password")
	if page == "bind":
		title = Loc.t("设置游戏密码","Create a game password")
	elif page == "reset":
		title = Loc.t("新游戏密码","New game password")
	var placeholder := Loc.t("至少 10 个字符","At least 10 characters") if code else Loc.t("输入账号密码","Your password")
	_field("password", title,placeholder,y,_width-103)
	_button("reveal",Loc.t("显示","Show"),Rect2(_width-94,y+36,94,58),"soft",19)
	if page != "reset":
		_button("remember","",Rect2(0,371 if code else 273,_width,51),"link",18)
		buttons.remember.draw.connect(_draw_remember)
		_update_remember()
	if page == "login":
		_button("forgot",Loc.t("忘记密码？","Forgot password?"),Rect2(0,349,_width,53),"link",19)
	if page == "reset":
		_note("logout_notice",Loc.t("重置后，所有设备都需重新登录。","All devices will need to sign in again."),Rect2(0,368,_width,55),17,MUTED,false,true)
	var caption: String = {
		"bind":Loc.t("验证并绑定","Verify & link"),
		"login":Loc.t("登录","Sign in"),
		"reset":Loc.t("确认重置","Reset password")
	}[page]
	_button("submit",caption,Rect2(0,428,_width,60),"key",23)


func _profile() -> void:
	var confirmed := RailAccount.verified and RailAccount.has_ticket()
	var who := RailAccount.hint if confirmed else Loc.t("本机保存了登录信息","Saved sign-in")
	_note("title",who,Rect2(0,0,_width-66,54),27,INK,true)
	var sync := RailAccount.synced
	var when := Loc.t("尚未合并进度","No records merged yet")
	if sync > 0:
		when = Loc.t("最近合并  ","Last merge  ") + Time.get_datetime_string_from_unix_time(sync, true).left(16) + " UTC"
	_note("stamp", when if confirmed else Loc.t("重新连接后可合并纪录。","Reconnect to merge your records."),Rect2(0,56,_width,44),17,TEAL)
	_note("local", Loc.t("本机纪录", "On this device"),Rect2(0,111,_width,37),19,MUTED,true)
	var medals := preload("res://sim/milestones.gd")
	var stars := 0
	var cities := 0
	var profile: Profile = Save.profile
	for id in DispatchPuzzles.IDS:
		stars += int(profile.settings.puzzle_stars.get(id,0))
	for id in medals.CITIES:
		cities += int(profile.settings.campaigns.get(id,0))
	var stats := [
		[Loc.t("经典最高分","Classic best"), str(profile.best_score("classic"))],
		[Loc.t("解谜星数","Puzzle stars"), str(stars)+"/36"],
		[Loc.t("战役阶段","Campaign"), str(cities)+"/36"],
	]
	var unit := _width / 3.0
	for i in 3:
		var data: Array = stats[i]
		var box := Rect2(i*unit,150,unit,55)
		var value := _note("v"+str(i),data[1],box,31,INK,true)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.add_theme_font_override("font",UiFonts.get_font(UiFonts.TITLE,true))
		while value.get_theme_font_size("font_size") > 12 and value.get_theme_font("font").get_string_size(value.text,HORIZONTAL_ALIGNMENT_LEFT,-1,value.get_theme_font_size("font_size")).x > box.size.x:
			value.add_theme_font_size_override("font_size",value.get_theme_font_size("font_size")-1)
		var title := _note("k"+str(i), data[0],Rect2(i*unit,205,unit,34),17,MUTED)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note("merge_info", Loc.t("合并本机和云端的常规成绩、成就、解谜与战役纪录。高分和较快用时优先，对局与作品留在本机。",
		"Keep higher scores, better times, medals and campaign progress on both sides. Runs and creations stay local."), Rect2(0,244,_width,100),17,MUTED,false,true)
	if confirmed:
		_button("sync", Loc.t("合并进度","Merge records"),Rect2(0,352,_width,60),"key",22)
	else:
		_button("me", Loc.t("重新连接","Reconnect"),Rect2(0,352,_width,60),"key",22)
	if confirmed:
		_button("forgot",Loc.t("修改密码","Reset"),Rect2(0,423,_width*0.32,55),"link",18)
		_button("remove",Loc.t("注销账号","Delete"),Rect2(_width*0.34,423,_width*0.32,55),"warning",18)
	_button("logout",Loc.t("退出登录","Sign out"),Rect2(_width*0.68,423,_width*0.32,55),"tab",18)


func _remove_account() -> void:
	_note("title",Loc.t("注销账号","Delete account"),Rect2(0,0,_width-70,55),28,RED,true)
	_note("email",RailAccount.hint,Rect2(0,63,_width,50),23,INK,true)
	_note("caution",Loc.t("注销后，此账号的云端纪录会永久删除，所有已登录设备都会退出。此操作无法撤回。本机游戏进度和作品不受影响。",
		"This permanently deletes the account and cloud records and signs out all devices. Local runs and creations are kept. This cannot be undone."),Rect2(0,112,_width,139),18,INK,false,true)
	_field("password",Loc.t("输入游戏密码以确认","Confirm your game password"),Loc.t("当前密码","Current password"),262,_width)
	_button("back",Loc.t("取消","Cancel"),Rect2(0,406,_width*0.38,64),"tab")
	_button("delete",Loc.t("永久注销","Delete forever"),Rect2(_width*0.41,406,_width*0.59,64),"danger",20)


func _message(message: String, is_error := false) -> void:
	_status = message
	_bad = is_error
	if message.is_empty():
		match page:
			"bind": message = Loc.t("验证码有效期 5 分钟。已有账号请登录。","Valid for 5 minutes. Already linked? Sign in.")
			"login": message = Loc.t("登录不会覆盖本机进度。","Signing in keeps your local progress.")
			"reset": message = Loc.t("仅已绑定的邮箱能收到重置码。","Reset codes go to linked addresses only.")
	var px := roundi(17 * _font_scale)
	var style: Font = notes.status.get_theme_font("font")
	while px > 15 and style.get_multiline_string_size(message,HORIZONTAL_ALIGNMENT_LEFT,_width,px).y > 64:
		px -= 1
	notes.status.add_theme_font_size_override("font_size", px)
	notes.status.text = message
	notes.status.add_theme_color_override("font_color", RED if is_error else (MUTED if _status.is_empty() else TEAL))


func _update_remember() -> void:
	var label := Loc.t("记住登录（仅限私人设备）","Stay signed in (private device)")
	buttons.remember.text = "      " + label
	buttons.remember.add_theme_stylebox_override("normal",_box(MINT if _remember else Color.TRANSPARENT))


func _draw_remember() -> void:
	var item: Button = buttons.remember
	var font := item.get_theme_font("font")
	var pixels := item.get_theme_font_size("font_size")
	var width := font.get_string_size(item.text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var center := Vector2((item.size.x - width) * 0.5 + 10, item.size.y * 0.5)
	item.draw_style_box(_box(TEAL if _remember else WHITE,5,TEAL,2),Rect2(center-Vector2(12,12), Vector2(24,24)))
	if _remember:
		Palette.glyph(item, "check", center, 21, WHITE)


func _update_send() -> void:
	if "send" not in buttons:
		return
	var left := RailAccount.wait_seconds(fields.email.text)
	buttons.send.disabled = left > 0 or not RailAccount.busy.is_empty()
	if left == _remaining:
		return
	_remaining = left
	buttons.send.text = (Loc.t("%d 秒后重发","Resend %ds") % left) if left > 0 else Loc.t("获取验证码","Send code")


func _process(_delta: float) -> void:
	if not visible:
		return
	if _keyboard_height() != _keyboard:
		_position_card()
	_update_send()


func _typing(_text: String) -> void:
	if _bad:
		_message("")
	_update_send()


func _submitted(_text: String, id: String) -> void:
	if not RailAccount.busy.is_empty():
		return
	if id == "email":
		if page == "login":
			_focus_field(fields.password)
		else:
			buttons.send.grab_focus()
	elif id == "code":
		_focus_field(fields.password)
	elif page != "delete":
		_choose("submit")


func _choose(id: String) -> void:
	if not visible:
		return
	if id == "close":
		if page in ["delete","reset"] and RailAccount.busy.is_empty():
			_choose("back")
		else:
			close()
		return
	if not RailAccount.busy.is_empty():
		return
	match id:
		"bind", "login":
			if page != id:
				_show(id)
		"back":
			_show("profile" if RailAccount.has_ticket() else "login")
		"remove":
			_show("delete")
		"forgot":
			_show("reset")
		"remember":
			_remember = not _remember
			_update_remember()
		"reveal":
			fields.password.secret = not fields.password.secret
			buttons.reveal.text = Loc.t("显示","Show") if fields.password.secret else Loc.t("隐藏","Hide")
		"send":
			_run("send", {"email":fields.email.text, "purpose":page})
		"submit":
			var data := {"email":fields.email.text, "password":fields.password.text, "remember":_remember}
			if "code" in fields:
				data.code = fields.code.text.strip_edges()
			_run(page, data)
		"sync", "logout", "me":
			_run(id)
		"delete":
			_run("delete", {"password":fields.password.text})


func _run(op: String, data := {}) -> void:
	_hide_keyboard()
	RailAccount.perform(op, data)
	if not RailAccount.busy.is_empty():
		_lock()


func _lock() -> void:
	var locked := not RailAccount.busy.is_empty()
	for field in fields.values():
		field.editable = not locked
	for id in buttons:
		buttons[id].disabled = locked and id != "close"
	_remaining = -1
	_update_send()
	if locked:
		_message(Loc.t("正在连接…","Connecting…"))


func _completed(op: String, error: String) -> void:
	if not visible:
		return
	_lock()
	if error in ["expired","local_logout"] or (error == "forget" and not RailAccount.has_ticket()):
		_show("login", _explain(error), true)
		return
	if not error.is_empty():
		if error in ["remember","forget"] and RailAccount.verified:
			_show("profile",_explain(error),true)
			return
		if error == "login" and fields.has("password"):
			fields.password.clear()
		_message(_explain(error), true)
		return
	match op:
		"send":
			_message(Loc.t("请查收验证码并检查垃圾邮件。已有账号请登录。","Check your inbox and spam. Already linked? Sign in.") if page == "bind" else
				Loc.t("如已绑定，请查收重置码并检查垃圾邮件。","If linked, check your inbox and spam for a reset code."))
			if fields.has("code"):
				fields.code.clear()
				fields.code.grab_focus()
		"bind": _show("profile", Loc.t("邮箱已绑定。点合并进度可备份本机纪录。","Email linked. Merge to back up your records."))
		"login": _show("profile", Loc.t("已登录。本机进度未改变。","Signed in. Local progress is unchanged."))
		"me": _show("profile")
		"sync": _show("profile", Loc.t("进度已合并。未结束的对局与作品仍在本机。","Records merged. Your runs and creations stay local."))
		"reset":
			_clear_private()
			_show("login", Loc.t("密码已重置，请重新登录。","Password reset. Please sign in again."))
		"logout", "delete":
			_clear_private()
			_show("login",Loc.t("已退出，本机进度保留。","Signed out. Local progress kept.") if op=="logout" else
				Loc.t("账号已注销，本机进度保留。","Account deleted. Local progress kept."))


func _clear_private() -> void:
	_remember = false
	if "email" in fields:
		fields.email.clear()


func _explain(kind: String) -> String:
	match kind:
		"email": return Loc.t("请填写有效的邮箱地址。","Enter a valid email address.")
		"password": return Loc.t("密码至少 10 个字符，最多 128 字节。","Use 10 or more characters, up to 128 bytes.")
		"code": return Loc.t("请输入正确的 6 位验证码，5 分钟内有效。","Use the correct 6 digits within 5 minutes.")
		"login": return Loc.t("邮箱或密码不正确。","Email or password is incorrect.")
		"slow": return Loc.t("操作过于频繁，请稍后再试。","Too many requests. Please try again later.")
		"expired": return Loc.t("登录已失效，请重新登录。","Session expired. Please sign in again.")
		"busy": return Loc.t("服务暂时繁忙，请稍后再试。","Service busy. Please try again later.")
		"records": return Loc.t("纪录格式不兼容，本机进度未改动。","Unsupported records. Local progress kept.")
		"disk": return Loc.t("云端已合并，本机保存失败，请重试。","Cloud updated. Local save failed. Retry the merge.")
		"readonly": return Loc.t("本机档案只读，暂时无法合并。","Read-only profile. Merge unavailable.")
		"remember": return Loc.t("已登录，无法在本机记住登录。","Signed in for this session only.")
		"forget": return Loc.t("本机登录信息清理失败，请检查存储权限。","Cannot clear saved sign-in. Check device storage.")
		"local_logout": return Loc.t("本机已退出，服务器未确认。","Signed out locally. Server unavailable.")
	return Loc.t("未能确认操作结果。请检查网络，仍可离线游玩。","Check your connection. Offline play is still available.")
