extends RefCounted
## 屏幕绘制与点击共用矩形，基准画布 2400×1200，超宽或窄屏居中扩展。
const INK := Color("#172E38")
const MUTED := Color("#50656B")
const FAINT := Color("#D5DDDA")
const PAPER := Color("#F7F6EF")
const WHITE := Color("#FFFDF8")
const TEAL := Color("#086F71")
const RED := Color("#B84836")
const GOLD := Color("#EDAA38")
const SKY := Color("#C2E4EB")
const MINT := Color("#D8EEE8")

var h
var vp: Vector2
var origin: Vector2
var mouse: Vector2
var hits := {}
var font: Font
var _space := Transform2D.IDENTITY
var _old_mouse := Vector2.ZERO
var _old_origin := Vector2.ZERO
var _prior := 0


func _init(owner) -> void:
	h = owner


func begin(size: Vector2) -> void:
	font = h.font
	vp = size
	origin = (vp - Vector2(2400, 1200)) * 0.5
	mouse = h.get_local_mouse_position()
	hits.clear()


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
		hits[key] = _space * (hits[key] as Rect2)
	mouse = _old_mouse
	origin = _old_origin
	_space = Transform2D.IDENTITY
	h.draw_set_transform_matrix(_space)


func hit(point: Vector2) -> String:
	for key in hits:
		if hits[key].has_point(point):
			return key
	return ""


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


## 先按显示比例放大短标签，再用字体实际宽度约束英文长句和玩家自定义名称。
func label(text: String, rect: Rect2, size: int, color := INK, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if text == "" or rect.size.x <= 0.0:
		return
	var px := mini(int(h._scaled_size(size)), floori(rect.size.y * 0.84))
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if width > rect.size.x:
		px = maxi(14, floori(px * rect.size.x / width))
	var y := rect.get_center().y + (font.get_ascent(px) - font.get_descent(px)) * 0.5
	h.draw_string(font, Vector2(rect.position.x, roundf(y)), text, align, rect.size.x, px, color)


func center(text: String, rect: Rect2, size: int, color := INK) -> void:
	label(text, rect, size, color, HORIZONTAL_ALIGNMENT_CENTER)


func right(text: String, rect: Rect2, size: int, color := INK) -> void:
	label(text, rect, size, color, HORIZONTAL_ALIGNMENT_RIGHT)


func body(text: String, rect: Rect2, size: int, color := MUTED) -> void:
	var px: int = h._scaled_size(size)
	var flags := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	while px > 18 and font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x, px, -1, flags).y > rect.size.y:
		px -= 1
	h.draw_multiline_string(font, rect.position + Vector2(0, font.get_ascent(px)), text,
		HORIZONTAL_ALIGNMENT_LEFT, rect.size.x, px, -1, color, flags)


func button(key: String, rect: Rect2, text: String, selected := false, size := 29,
		accent := TEAL, solid := false) -> void:
	hits[key] = rect
	var over := rect.has_point(mouse)
	var bg := MINT if over else WHITE
	if selected:
		bg = accent.lightened(0.09) if over else accent
	fill(rect, bg, minf(19.0, rect.size.y * 0.26), Color.TRANSPARENT if selected or solid else (accent if over else FAINT))
	center(text, rect.grow_individual(-15, 0, -15, 0), size, WHITE if selected else INK)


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
	var points := Shape.polygon(kind, radius)
	var thickness := maxf(2.0, radius * 0.25)
	if points.is_empty():
		h.draw_circle(pos, radius, face, true, -1, true)
		h.draw_arc(pos, radius, 0.0, TAU, 40, edge, thickness, true)
		if kind == Shape.Kind.RING:
			h.draw_circle(pos, radius * 0.4, edge, true, -1, true)
	else:
		for i in points.size():
			points[i] += pos
		h.draw_colored_polygon(points, face)
		h.draw_polyline(DrawUtil.closed(points), edge, thickness, true)
