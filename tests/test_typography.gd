extends RefCounted
## 验证引擎实际选用的中英字重与排版结果，不依赖开发机安装的字体。


static func run(h: TestHarness) -> void:
	h.section("typography/fallback")
	h.check(not UiFonts.LATIN.allow_system_fallback and not UiFonts.HAN.allow_system_fallback,
		"随包字形优先于设备字体")
	var regular := UiFonts.get_font()
	var server := TextServerManager.get_primary_interface()
	var axis := server.name_to_tag("wght")
	for value in "织轨武汉重庆香港广州北京开始旅程桥梁隧道":
		h.check(UiFonts.HAN.has_char(value.unicode_at(0)), "可变中文字体包含 " + value)
	for value in "龘鱻":
		var cp := value.unicode_at(0)
		h.check(UiFonts.FULL.has_char(cp) and regular.has_char(cp), "自定义站名完整字体回退 " + value)
	for weight in [UiFonts.BODY, UiFonts.MEDIUM, UiFonts.ACTION, UiFonts.TITLE]:
		h.section("typography/%d" % weight)
		var face := UiFonts.get_font(weight, true)
		h.check(face == UiFonts.get_font(weight, true), "同一款式复用字形资源")
		var rids := face.get_rids()
		h.eq(rids.size(), 3, "拉丁字母、中文和完整回退字体")
		if rids.size() != 3:
			continue
		for i in 2:
			var coords := server.font_get_variation_coordinates(rids[i])
			h.eq(int(coords.get(axis, 400)), weight, "实际字重 " + server.font_get_name(rids[i]))
			h.near(server.font_get_embolden(rids[i]), 0, 0.001, "未启用合成加粗")
		for size in [17, 25, 32, 37, 40, 43, 51]:
			var w := _width(face, "11:11", size)
			h.eq(_width(face, "20:08", size), w, "时钟不会跳宽 %d" % size)
			h.eq(_width(face, "客流 111", size), _width(face, "客流 888", size), "客流数字等宽")
			h.eq(_width(face, "01 / 19", size), _width(face, "83 / 72", size), "站号数字等宽")
	h.section("typography/map")
	h.eq(MapView.landmark_size(1.0), 23, "近景保留原定地名字号")
	h.check(MapView.landmark_size(0.18) * 0.18 >= 10, "手机远景地名仍可辨认")
	h.eq(MapView.landmark_size(0.10), 0, "过远时隐藏无法辨认的地名")
	var ink := MapView.TerrainInk.new()
	var full := Rect2(0, 0, 300, 180)
	var text := Rect2(30, 56, _width(regular, "Kowloon", 25) + 12, 37)
	h.check(ink._register_name(text), "无镜头裁剪的选城图可以显示地名")
	h.check(ink.update_name_view(full) and ink._register_name(text), "完整地名位于地图内")
	h.check(not ink.update_name_view(full.grow(-2)), "移动两像素且地名完整时无需重画")
	var cropped := full.grow_individual(-31, 0, 0, 0)
	h.check(ink.update_name_view(cropped) and not ink._register_name(text), "地名左侧越界时整条隐藏")
	h.check(ink.update_name_view(full) and ink._register_name(text), "镜头移回时恢复地名")
	h.check(ink.update_name_view(Rect2(0, 0, 300, 92)), "进入底栏的地名需要重画")
	h.section("typography/throughput")
	const Controls := preload("res://ui/network_controls.gd")
	var previous := Loc.language
	Loc.set_language("en")
	h.eq(Controls.rate_text(0, false), "0 trips / 30s", "英文零客流")
	h.eq(Controls.rate_text(1, false), "1 trip / 30s", "英文首次送达")
	h.eq(Controls.rate_text(1.2, false), "1 trip / 30s", "按显示值确定单复数")
	h.eq(Controls.rate_text(1.8, false), "2 trips / 30s", "英文复数")
	h.eq(Controls.rate_text(1, true), "1 gold / 30s", "英文票款")
	Loc.set_language("zh")
	h.eq(Controls.rate_text(1, false), "1 人 / 30 秒", "中文客流")
	h.eq(Controls.rate_text(1, true), "1 金 / 30 秒", "中文票款")
	Loc.set_language(previous)
	h.section("typography/spacing")
	var title := UiFonts.get_font(UiFonts.TITLE, true)
	var spaced := UiFonts.get_font(UiFonts.TITLE, true, 2)
	h.check(_width(spaced, "武汉重庆", 45) > _width(title, "武汉重庆", 45), "中文字距应用到回退字族")
	h.check(_width(spaced, "Metro", 45) > _width(title, "Metro", 45), "英文字距应用到主字族")
	h.section("typography/body")
	h.check(_width(regular, "111", 40) < _width(regular, "888", 40), "正文保留比例数字")
	h.check(_width(UiFonts.get_font(UiFonts.ACTION, true), "III", 40) <
		_width(UiFonts.get_font(UiFonts.ACTION, true), "WWW", 40), "数字样式不改变英文字母的比例")


static func _width(face: Font, value: String, px: int) -> float:
	return face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
