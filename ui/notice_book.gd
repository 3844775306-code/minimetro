extends "res://ui/transit_panel.gd"
## 随包许可可以离线翻阅。按文本分段，不依赖外部网页或文件管理器。
const SOURCE := "res://art/THIRD_PARTY_NOTICES.txt"
const ENGINE := "Godot Engine 4.7.2   /"
const COMPONENTS := "\nGodot Engine\n"
var active := false
var section := 0
var page := 0
var _tall := false
var _sections := PackedStringArray()
var _pages := PackedStringArray()


func open() -> void:
	if _sections.is_empty():
		var text := FileAccess.get_file_as_string(SOURCE).replace("\r", "")
		var engine := text.find(ENGINE)
		var components := text.find(COMPONENTS)
		if engine < 0 or components <= engine:
			_sections = PackedStringArray([text, Engine.get_license_text(), "godotengine.org/license"])
		else:
			_sections = PackedStringArray([text.left(engine), text.substr(engine, components - engine), text.substr(components)])
	active = true
	_select(1)


func _select(index: int) -> void:
	section = index
	_pages.clear()
	hits.clear()
	page = 0
	var content := ""
	var lines := 0
	var columns := 55 if _tall else 111
	for row in _sections[section].strip_edges().split("\n"):
		var parts := maxi(1, ceili(float(row.length()) / columns))
		if not content.is_empty() and lines + parts > (27 if _tall else 14):
			_pages.append(content.strip_edges())
			content = ""
			lines = 0
		content += row + "\n"
		lines += parts
	_pages.append(content.strip_edges())


func input(event: InputEvent) -> void:
	var action := ""
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT: action = hit(event.position)
			MOUSE_BUTTON_WHEEL_DOWN: action = "next"
			MOUSE_BUTTON_WHEEL_UP: action = "prev"
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE, KEY_F1: action = "back"
			KEY_LEFT, KEY_PAGEUP: action = "prev"
			KEY_RIGHT, KEY_PAGEDOWN, KEY_SPACE: action = "next"
	match action:
		"back": active = false
		"prev": page = maxi(0, page - 1)
		"next": page = mini(_pages.size() - 1, page + 1)
		"font": _select(0)
		"godot": _select(1)
		"others": _select(2)


func draw(size: Vector2) -> void:
	begin(size)
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	if _tall != narrow():
		var fraction := float(page) / _pages.size()
		_tall = narrow()
		_select(section)
		page = floori(fraction * _pages.size())
	if _tall:
		fit_region(Vector2(1260, 2150))
	var end := 1165 if _tall else 2305
	var foot := 1940 if _tall else 1030
	label(Loc.t("织轨  ·  第三方许可", "Railweft  ·  Licenses"), r(95, 40, end - 385, 99), 48)
	button("back", r(end - 231, 44, 231, 88), Loc.t("返回", "Back"))
	var width := (end - 95.0) / 3.0
	var tabs := ["Noto Sans SC + Inter", "Godot Engine", Loc.t("引擎组件", "Dependencies")]
	for i in 3:
		button(["font", "godot", "others"][i], r(95 + width*i, 167, width-10, 93), tabs[i], i == section)
	fill(r(95, 298, end - 95, foot - 332), WHITE, 23, FAINT)
	body(_pages[page], r(137, 334, end - 179, foot - 408), 29, INK)
	button("prev", r(95, foot, 310, 102), Loc.t("上一页", "Previous"))
	center("%d / %d" % [page+1, _pages.size()], r(420, foot, end - 745, 102), 32)
	button("next", r(end - 310, foot, 310, 102), Loc.t("下一页", "Next"))
	if _tall:
		finish_region()
