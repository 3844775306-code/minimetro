extends RefCounted
## 屏幕绘制与点击共用矩形，基准画布 2400×1200，超宽或窄屏居中扩展。
const Style := preload("res://ui/rail_style.gd")
const INK := Style.INK
const MUTED := Style.SUB
const FAINT := Style.HAIRLINE
const PAPER := Style.PAPER
const WHITE := Style.WHITE
const TEAL := Style.TEAL
const RED := Style.RUST
const GOLD := Style.AMBER
const SKY := Color("#C2E4EB")
const MINT := Style.MINT
const BRIGHT := Style.BRIGHT
const LIGHT := Style.LIGHT
const DEEP := Style.DEEP

var focus_key := ""
var _transitions := {}

var h
var vp: Vector2
var origin: Vector2
var mouse: Vector2
var hits := {}
var direct_only := {}
var font: Font
var _space := Transform2D.IDENTITY
var _old_mouse := Vector2.ZERO
var _old_origin := Vector2.ZERO
var _prior := 0
var _window := Vector2i.ZERO
var _text_floor := 0.0
var _canvas_scale := 1.0
## 布局测试可订阅实际排字的越界。正常游玩时只在超长自定义名称处进入省略分支。
static var overflow_check := Callable()
const JUSTIFY := TextServer.JUSTIFICATION_WORD_BOUND | TextServer.JUSTIFICATION_KASHIDA


func _init(owner) -> void:
	h = owner


func begin(size: Vector2) -> void:
	var window: Vector2i = h.get_viewport().get_window().size
	if window != _window or size != vp:
		_window = window
		_canvas_scale = float(window.x) / maxf(1.0, h.get_viewport().get_visible_rect().size.x)
		_text_floor = 12.0 * preload("res://input/map_gestures.gd").units_per_dp(h.get_viewport())
	font = h.font
	vp = size
	origin = (vp - Vector2(2400, 1200)) * 0.5
	mouse = h.get_local_mouse_position()
	hits.clear()
	direct_only.clear()


## 窄屏把横向分栏改为上下分区。绘图和命中矩形使用同一个变换。
func narrow() -> bool:
	return vp.y > vp.x * 0.94


func fit_region(extent: Vector2) -> void:
	var factor := minf(vp.x / extent.x, vp.y / extent.y)
	region((vp - extent * factor) * 0.5, factor)


func region(offset: Vector2, factor: float) -> void:
	_old_mouse = mouse
	_old_origin = origin
	_prior = hits.size()
	origin = Vector2.ZERO
	_space = Transform2D(0.0, Vector2.ONE * factor, 0.0, offset)
	mouse = _space.affine_inverse() * mouse
	h.draw_set_transform_matrix(_space)


func finish_region() -> void:
	var keys := hits.keys()
	for i in range(_prior, keys.size()):
		var key: String = keys[i]
		# 这里只做正向等比缩放和平移。宽高单独变换，避免两端坐标相减带来的舍入误差。
		var rect: Rect2 = hits[key]
		hits[key] = Rect2(_space * rect.position, _space.basis_xform(rect.size))
	mouse = _old_mouse
	origin = _old_origin
	_space = Transform2D.IDENTITY
	h.draw_set_transform_matrix(_space)


func hit(point: Vector2) -> String:
	for key in hits:
		if hits[key].has_point(point):
			return key
	return ""


## 触屏保留原始矩形，空隙内才在 48 dp 候选区中选最近的一项。
## 视觉排列紧凑时不跨过相邻按钮的边界，也不扩大丢弃或清空操作。
static func touch_bounds(box: Rect2, bounds: Rect2, dp: float) -> Rect2:
	var extent := box.size.max(Vector2.ONE*48.0*dp).min(bounds.size)
	var start := (box.get_center()-extent*0.5).clamp(bounds.position,bounds.end-extent)
	return Rect2(start,extent)


func touch_hit(point: Vector2, dp: float, protected := Rect2()) -> String:
	var direct := hit(point)
	if direct!="" or protected.has_point(point):
		return direct
	var best := INF
	var choice := ""
	var screen := Rect2(Vector2.ZERO,vp)
	for key in hits:
		var box: Rect2 = hits[key]
		if not box.has_area() or not touch_bounds(box,screen,dp).has_point(point):
			continue
		var edge := point.clamp(box.position,box.end)
		var score := point.distance_squared_to(edge)
		if score<best:
			best = score
			choice = "" if direct_only.has(key) or key in ["discard","delete","clear","remove","abandon","erase"] else key
	return choice


func at(x: float, y: float) -> Vector2:
	return origin + Vector2(x, y)


func r(x: float, y: float, width: float, height: float) -> Rect2:
	return Rect2(at(x, y), Vector2(width, height))


func fill(rect: Rect2, color: Color, radius := 16.0, edge := Color.TRANSPARENT, weight := 2.0) -> void:
	var path := DrawUtil.rounded_rect(rect, radius, 7)
	h.draw_colored_polygon(path, color)
	if edge.a > 0.0:
		h.draw_polyline(DrawUtil.closed(path), edge, weight, true)


func rule(x1: float, y: float, x2: float, color := FAINT) -> void:
	h.draw_line(at(x1, y), at(x2, y), color, 2.0, true)


## 竖排面板还有一次局部缩放。为实际屏幕字号选择采样密度，
## 以 1/4 为档，避免调整窗口时为每个细小的缩放差异另建字形缓存。
func _raster_scale() -> float:
	return clampf(ceilf(_canvas_scale * _space.x.x * 5.0) * 0.25, 0.5, 2.0)


## 单行组件共用字形测量、视觉基线和收纳规则。标题按语言调字距，
## 线路、时间和库存使用等宽数字；字母、标点与汉字仍按自己的宽度排。
func _title_font(size: int) -> Font:
	var tracking := 2 if size >= 56 else 1
	if Loc.is_english():
		tracking = -1 if size >= 48 else 0
	return UiFonts.get_font(UiFonts.TITLE, true, tracking)


func _single_line(text: String, rect: Rect2, requested: int, style: Font,
		tint: Color, align: HorizontalAlignment) -> void:
	if text.is_empty() or rect.size.x < 1.0 or rect.size.y < 1.0:
		return
	var px := mini(requested, floori(rect.size.y * 0.88))
	if px < 1:
		return
	var room := maxf(1.0, rect.size.x - 2.0)
	var width := style.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if width > room:
		var minimum := mini(14, px)
		px = maxi(minimum, floori(px * room / width))
		width = style.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		while px > minimum and width > room:
			px -= 1
			width = style.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	# 两种字体的大写字母和汉字的墨迹中心均在基线上方约 0.37 em。
	# 避免按整条回退链的最大行高居中时，纯英文按钮与时钟向下偏。
	var pos := Vector2(roundf(rect.position.x), roundf(rect.get_center().y + px * 0.37))
	if width > rect.size.x:
		if overflow_check.is_valid():
			overflow_check.call("line", text, px, rect.size, Vector2(width, px))
		# 超长自定义名称按字形簇省略，不截断组合字符。
		var line := TextLine.new()
		line.add_string(text, style, px)
		line.width = rect.size.x
		line.alignment = align
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.draw(h.get_canvas_item(), pos - Vector2(0, line.get_line_ascent()), tint)
		return
	h.draw_string(style, pos, text, align, rect.size.x, px, tint, JUSTIFY,
		TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, _raster_scale())


func label(text: String, rect: Rect2, size: int, color := INK, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var style := _title_font(size) if size >= 44 else UiFonts.get_font(UiFonts.MEDIUM, true)
	_single_line(text, rect, maxi(h._scaled_size(size), _print_size(size)), style, color, align)


func center(text: String, rect: Rect2, size: int, color := INK) -> void:
	label(text, rect, size, color, HORIZONTAL_ALIGNMENT_CENTER)


func right(text: String, rect: Rect2, size: int, color := INK) -> void:
	label(text, rect, size, color, HORIZONTAL_ALIGNMENT_RIGHT)


func body(text: String, rect: Rect2, size: int, color := MUTED) -> void:
	_prose(text, rect, h._scaled_size(size), color)


func button(key: String, rect: Rect2, text: String, selected := false, size := 29,
		accent := TEAL, solid := false) -> void:
	hits[key] = rect
	var over := rect.has_point(mouse)
	var bg := MINT if over else WHITE
	if selected:
		bg = accent.lightened(0.09) if over else accent
	fill(rect, bg, minf(15.0, rect.size.y * 0.20), Color.TRANSPARENT if selected or solid else (accent if over else FAINT))
	_single_line(text, rect.grow_individual(-15, 0, -15, 0), maxi(h._scaled_size(size), _print_size(size)), h.strong_font,
		WHITE if selected else INK, HORIZONTAL_ALIGNMENT_CENTER)


func chevron(key: String, rect: Rect2, forward: bool) -> void:
	hits[key] = rect
	var tint := TEAL if rect.has_point(mouse) else INK
	var c := rect.get_center()
	h.draw_circle(c, rect.size.y * 0.43, MINT if rect.has_point(mouse) else WHITE, true, -1, true)
	h.draw_arc(c, rect.size.y * 0.43, 0.0, TAU, 48, FAINT, 2.0, true)
	var dx := 8.0 if forward else -8.0
	h.draw_polyline(PackedVector2Array([c + Vector2(-dx, -16), c + Vector2(dx, 0), c + Vector2(-dx, 16)]), tint, 5.0, true)


func stars(where: Vector2, count: int, radius: float) -> void:
	for i in 3:
		star(where + Vector2(i * radius * 2.55, 0), radius, GOLD if i < count else FAINT)


func star(where: Vector2, radius: float, tint: Color) -> void:
	var pts := Shape.polygon(Shape.Kind.STAR, radius)
	for p in pts.size():
		pts[p] += where
	h.draw_colored_polygon(pts, tint)


func dot(pos: Vector2, radius: float, color := INK, inner := WHITE) -> void:
	h.draw_circle(pos, radius, color, true, -1, true)
	h.draw_circle(pos, radius * 0.62, inner, true, -1, true)


func banner(title: String, desc: String) -> void:
	h.draw_rect(Rect2(Vector2.ZERO, vp), PAPER)
	button("back", r(106, 60, 188, 88), Loc.t("返回", "Back"))
	label(title, r(354, 42, 1530, 112), 56)
	label(desc, r(358, 150, 1935, 64), 27, MUTED)
	rule(106, 246, 2294)


func mask_screen() -> void:
	h.draw_rect(Rect2(Vector2.ZERO, vp), Color("#102631", 0.64))


static func time_string(seconds: float) -> String:
	var s := maxi(0, ceili(seconds))
	return "%02d:%02d" % [s / 60, s % 60]


static func on_route(color: Color) -> Color:
	return Color.BLACK if color.srgb_to_linear().get_luminance() > 0.179 else Color.WHITE


func station_icon(pos: Vector2, kind: int, radius: float, edge := INK, face := WHITE) -> void:
	Style.station_icon(h, pos, kind, radius, edge, face)


## 使用 2400 × 1320 的横向稿或 840 × 1580 的纵向稿。返回实际可用范围，
## 供贴边工具栏使用。调用方绘制结束后调用 finish_region()。
func rail_layout(wide := Vector2(2400, 1320), tall := Vector2(840, 1580)) -> Rect2:
	var extent := tall if narrow() else wide
	var k := minf(vp.x / extent.x, vp.y / extent.y)
	var offset := (vp - extent * k) * 0.5
	region(offset, k)
	return Rect2(-offset / k, vp / k)


## 以弹层自身的左上角为原点，安全边距始终在面板外侧。
func modal_layout(extent: Vector2, margin := 45.0) -> void:
	var k := minf(vp.x / (extent.x + 2*margin), vp.y / (extent.y + 2*margin))
	region((vp - extent*k)*0.5, k)


func glyph(key: String, pos: Vector2, size: float, tint := INK) -> void:
	Style.glyph(h, key, pos, size, tint)


## 先换算当前分栏的实际字高，再应用字号偏好。窄格里的长标题仍按各自边界收纳。
func _print_size(size: int) -> int:
	var minimum := _text_floor/maxf(0.1,_space.x.x)
	return roundi(clampf(minimum,size,size*1.38)*float(h.type_scale))


func title_face(text: String, rect: Rect2, size: int, tint := INK) -> void:
	_single_line(text, rect, _print_size(size), _title_font(size), tint, HORIZONTAL_ALIGNMENT_LEFT)


func face(text: String, rect: Rect2, size: int, tint := INK, bold := true,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var style: Font = h.strong_font if bold else UiFonts.get_font(UiFonts.MEDIUM, true)
	if bold and size >= 44:
		style = _title_font(size)
	_single_line(text, rect, _print_size(size), style, tint, align)


func mid(text: String, rect: Rect2, size: int, tint := INK, bold := true) -> void:
	face(text, rect, size, tint, bold, HORIZONTAL_ALIGNMENT_CENTER)


func trailing(text: String, rect: Rect2, size: int, tint := INK, bold := false) -> void:
	face(text, rect, size, tint, bold, HORIZONTAL_ALIGNMENT_RIGHT)


func paragraph(text: String, rect: Rect2, size: int, tint := MUTED) -> void:
	_prose(text, rect, _print_size(size), tint)


func _prose(text: String, rect: Rect2, px: int, tint: Color) -> void:
	if text.is_empty() or rect.size.x <= 0 or rect.size.y <= 0:
		return
	# 正文优先留出行距。空间有限时，先收回额外行距，再缩小字号。
	var style := UiFonts.get_font(UiFonts.BODY, false, 0, 3)
	var metrics := style.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	var width := metrics.x
	var latin_only := metrics.y < style.get_height(px) - 1
	if not text.contains("\n") and width > rect.size.x and width <= rect.size.x * 1.12:
		px = maxi(17, floori(px * (rect.size.x - 2) / width))
	var flags := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	var wrap := rect.size.x
	var height := style.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, wrap, px, -1, flags).y
	if height > rect.size.y:
		style = font
		height = style.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, wrap, px, -1, flags).y
		while px > 17 and height > rect.size.y:
			px -= 1
			height = style.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, wrap, px, -1, flags).y
	if height > rect.size.y and overflow_check.is_valid():
		overflow_check.call("body", text, px, rect.size, Vector2(wrap, height))
	# 短段落优先在分句处断行，仍放不下时沿用原来的自动折行。
	if not text.contains("\n") and height > style.get_height(px) and width > wrap and width < wrap * 1.65:
		var clause := text.find("，") + 1
		if clause > 0 and absf(float(clause) / text.length() - 0.5) <= 0.18:
			var split := text.insert(clause, "\n")
			if style.get_multiline_string_size(split, HORIZONTAL_ALIGNMENT_LEFT, wrap, px, -1, flags).y <= minf(height + 6.0, rect.size.y):
				text = split
		elif width < wrap * 1.4:
			var balanced := ceilf(wrap * 0.79)
			if style.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, balanced, px, -1, flags).y <= height:
				wrap = balanced
	# 纯拉丁段落的首行不占用汉字字框上方的留白。
	var ascent := UiFonts.LATIN.get_ascent(px) if latin_only else style.get_ascent(px)
	h.draw_multiline_string(style, rect.position + Vector2(0, ascent), text,
		HORIZONTAL_ALIGNMENT_LEFT, wrap, px, -1, tint, flags, JUSTIFY,
		TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, _raster_scale())


func tab_button(key: String, rect: Rect2, title: String, active := false, size := 30, accent := INK) -> void:
	hits[key] = rect
	var over := rect.has_point(mouse) or key == focus_key
	var bg := accent.lightened(0.08) if over else accent
	fill(rect, bg if active else (MINT if over else WHITE), 14, Color.TRANSPARENT if active else FAINT)
	mid(title, rect.grow_individual(-13, 0, -13, 0), size, WHITE if active else INK, active)


func flat_step(less: String, more: String, value: String, rect: Rect2, size := 32) -> void:
	var unit := minf(rect.size.y, rect.size.x * 0.32)
	for side in 2:
		var key := less if side == 0 else more
		var target := Rect2(rect.position + Vector2(side*(rect.size.x-unit),0), Vector2(unit,rect.size.y))
		hits[key] = target
		var over := target.has_point(mouse) or focus_key == key
		fill(target.grow(-6), MINT if over else WHITE, 14, TEAL if over else FAINT)
		glyph("minus" if side == 0 else "plus",target.get_center(),minf(39,unit*0.55),TEAL if over else INK)
	mid(value, rect.grow_individual(-unit,0,-unit,0), size)


func action_button(key: String, rect: Rect2, text: String, bright := false, size := 32) -> void:
	hits[key] = rect
	var over := rect.has_point(mouse) or key == focus_key
	var bg := BRIGHT if bright else TEAL
	var fg := INK if bright else WHITE
	fill(rect, bg.lightened(0.08) if over else bg, 15)
	face(text, rect.grow_individual(-30, 0, -81, 0), size, fg)
	var offset := 5.0 if over and not h.reduce_motion else 0.0
	glyph("go", Vector2(rect.end.x - 47 + offset, rect.get_center().y), minf(46, rect.size.y * 0.56), fg)


func tool_button(key: String, rect: Rect2, symbol: String, text := "", dark := false, size := 29) -> void:
	hits[key] = rect
	var hot := rect.has_point(mouse) or focus_key == key
	if hot:
		fill(rect, DEEP if dark else MINT, 13.0)
	var fg := (BRIGHT if hot else WHITE) if dark else (TEAL if hot else INK)
	var icon := minf(rect.size.y * 0.55, size * 1.37)
	var pos := rect.get_center()
	if not text.is_empty():
		pos.x = rect.position.x + icon * 0.5 + 12
		face(text, rect.grow_individual(-icon - 26, 0, -9, 0), size, fg)
	glyph(symbol, pos, icon, fg)


func nav_back(title: String, width: float, key := "back", text := "") -> void:
	var tall := narrow()
	var back := r(18, 12, 84, 88) if tall else r(55, 20, 228, 100)
	var caption := text if not text.is_empty() else Loc.t("返回大厅", "Lobby")
	tool_button(key, back, "back", "" if tall else caption, false, 28)
	var x := 119 if tall else 342
	if not tall:
		h.draw_line(at(305, 43), at(305, 97), FAINT, 2.0)
	title_face(title, r(x, 10, width * 0.52 - x, 90 if tall else 120), 40 if tall else 44)
	rule(30 if tall else 80, 111 if tall else 140, width - (30 if tall else 80))


## Tab 循环焦点，Enter/空格激活。位置来自真实绘制产生的命中表。
func nav_key(event: InputEventKey) -> String:
	if event.keycode == KEY_TAB:
		var keys := hits.keys()
		if keys.is_empty():
			return ""
		var i := keys.find(focus_key)
		if i < 0 and event.shift_pressed:
			i = 0
		focus_key = keys[posmod(i + (-1 if event.shift_pressed else 1), keys.size())]
		return "@focus"
	if event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] and hits.has(focus_key):
		return focus_key
	return ""


func focus_frame() -> void:
	if focus_key.is_empty():
		return
	if not hits.has(focus_key):
		focus_key = ""
		return
	var target: Rect2 = hits[focus_key]
	var points := DrawUtil.closed(DrawUtil.rounded_rect(target.grow(3.0), 16, 5))
	h.draw_polyline(points, WHITE, 10.0, true)
	h.draw_polyline(points, RED, 5.0, true)


func scene_progress(tag: String, duration := 0.22) -> float:
	# 同一页面上的徽章和页面淡入各自计时，防止两者每帧互相重置。
	var track := tag.get_slice("/", 0)
	if not _transitions.has(track) or _transitions[track][0] != tag:
		_transitions[track] = [tag, float(h.ui_time)]
	if h.reduce_motion:
		return 1.0
	return clampf((float(h.ui_time) - float(_transitions[track][1])) / duration, 0.0, 1.0)
