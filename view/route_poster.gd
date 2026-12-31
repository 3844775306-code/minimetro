extends RefCounted
## 原生预览、无界面元素的 PNG 和矢量图共用同一套绘图指令。
const Ink := preload("res://view/terrain_ink.gd")
const DARK := Color("#17333D")
const TEAL := Color("#0B7072")
const WHITE := Color("#FFFDF7")
const PAPER := Color("#F3F1E7")
const OFFSET := Vector2(80, 170)
const FOLDER := "user://route_maps/"
var size := Vector2i(2560, 1570)
var title := ""
var shapes := []


func _line(points: PackedVector2Array, color: Color, width: float) -> void:
	if points.size() >= 2:
		shapes.append(["line", points, color, width])


func _poly(points: PackedVector2Array, color: Color) -> void:
	if points.size() >= 3:
		shapes.append(["fill", points, color])


func _circle(pos: Vector2, radius: float, color: Color) -> void:
	shapes.append(["dot", pos, color, radius])


func _text(value: String, pos: Vector2, px: int, color: Color, width: float, weight := UiFonts.MEDIUM) -> void:
	var font := UiFonts.get_font(weight, true)
	var actual := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if actual > width:
		px = maxi(12, floori(width / actual * px))
	shapes.append(["text", pos, color, px, value, weight])


func _station(pos: Vector2, kind: int, interchange: bool) -> void:
	if interchange:
		_circle(pos, 25, DARK)
		_circle(pos, 21.5, WHITE)
	var icon := Shape.polygon(kind, 15)
	if icon.is_empty():
		_circle(pos, 17.5, DARK)
		_circle(pos, 12.4, WHITE)
		if kind == Shape.Kind.RING:
			_circle(pos, 5.7, DARK)
	else:
		var points := DrawUtil.offset(icon, pos)
		_poly(points, WHITE)
		_line(DrawUtil.closed(points), DARK, 4.8)


func compose(frame: Dictionary, level: LevelData, caption: String) -> void:
	shapes.clear()
	title = caption
	var routes: Array = frame.lines
	var stops: Array = frame.stops
	var rows := maxi(1, ceili(routes.size() / 8.0))
	size.y = 1500 + 76 * rows
	_poly(DrawUtil.rounded_rect(Rect2(Vector2.ZERO, Vector2(size)), 0.01), PAPER)
	_poly(DrawUtil.rounded_rect(Rect2(80, 63, 15, 68), 7), TEAL)
	_text(title, Vector2(128, 119), 61, DARK, 1450, UiFonts.TITLE)
	var route_count := Loc.t("路网图     %d 条线路", "NETWORK     %d line" if routes.size() == 1 else "NETWORK     %d lines") % routes.size()
	var stop_count := Loc.t("%d 座车站", "%d stop" if stops.size() == 1 else "%d stops") % stops.size()
	_text(route_count + "    /    " + stop_count, Vector2(1703, 109), 37, TEAL, 768, UiFonts.ACTION)
	var mask := DrawUtil.rounded_rect(Rect2(OFFSET, level.world_size), 30)
	_poly(mask, WHITE)
	var land := Ink.new()
	land.build(level, mask, OFFSET)
	for hill in land.hills:
		_poly(hill, Color("#D5E1C8"))
	for contour in land.contours:
		_line(contour, Color("#B5C7AC"), 1.8)
	for area in land.water:
		_poly(area, Ink.WATER)
	for area in land.reserves:
		_poly(area, Color("#F5DFD5"))
		_line(DrawUtil.closed(area), Ink.FORBIDDEN, 2.3)
	for stripe in land.stripes:
		_line(stripe, Color("#D3A490"), 2.0)
	_line(DrawUtil.closed(mask), Color("#D8DEDB"), 2.0)
	var links := {}
	var marks := []
	var occupied: Array[Vector2] = []
	for stop in stops:
		occupied.append(stop[0])
	for line in routes:
		for index in line[3]:
			links[index] = int(links.get(index, 0)) + 1
		var path: PackedVector2Array = line[2]
		var geo := LineGeometry.new()
		geo.points = path
		geo._rebuild_lengths()
		var survey := TerrainSurvey.new(level, geo)
		for span in survey.water:
			var deck := DrawUtil.offset(geo.points_between(span.x, span.y), OFFSET)
			_line(deck, DARK, 24)
			_line(deck, WHITE, 19)
		marks.append([geo, survey])
	for row in routes:
		_line(DrawUtil.offset(row[2], OFFSET), WHITE, 17)
	for i in routes.size():
		var row: Array = routes[i]
		var color: Color = row[1]
		var geo: LineGeometry = marks[i][0]
		_line(DrawUtil.offset(row[2], OFFSET), color, 12)
		for span in marks[i][1].tunnels:
			var t: float = span.x
			while t < span.y:
				_line(DrawUtil.offset(geo.points_between(t, minf(t + 11.0, span.y)), OFFSET), WHITE, 4)
				t += 24
		var start: Vector2 = row[2][0]
		var label_pos := _free_label(start, occupied)
		if label_pos != Vector2.INF:
			occupied.append(label_pos)
			_line(PackedVector2Array([start + OFFSET, label_pos + OFFSET]), color, 4)
			_badge(label_pos + OFFSET, color, row[0] + 1)
		var key := Vector2(109 + i % 8 * 300, 1460 + i / 8 * 76)
		_badge(key, color, row[0] + 1)
		var count := Loc.t("%d 站", "%d stop" if row[3].size() == 1 else "%d stops") % row[3].size()
		if row[4]:
			count += Loc.t("   环线", "   Loop")
		_text(count, key + Vector2(44, 11), 30, DARK, 211)
	for i in stops.size():
		_station(stops[i][0] + OFFSET, stops[i][1], links.get(i, 0) > 1)
	var foot := Vector2(80, size.y - 35)
	_text(Loc.t("双圈  换乘站      白色虚线  隧道      双边线  桥梁", "Double ring  Interchange       Dashes  Tunnel       Rails  Bridge"), foot, 25, TEAL, 1620)
	_text(Loc.t("城市轨道交通示意图", "SCHEMATIC TRANSIT MAP"), foot + Vector2(1900, 0), 25, TEAL, 480)


func _free_label(pos: Vector2, occupied: Array[Vector2]) -> Vector2:
	for step in 8:
		var p := pos + Vector2.UP.rotated(PI / 4 * step) * 63.0
		if not Rect2(32, 32, 2336, 1136).has_point(p):
			continue
		var clear := true
		for other in occupied:
			if other.distance_squared_to(p) < 55 * 55:
				clear = false
				break
		if clear:
			return p
	return Vector2.INF


func _badge(pos: Vector2, color: Color, number: int) -> void:
	_circle(pos, 29, WHITE)
	_circle(pos, 25, color)
	var px := 26 if number < 100 else 19
	var w := UiFonts.get_font(UiFonts.ACTION, true).get_string_size(str(number), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var ink := Color.BLACK if color.srgb_to_linear().get_luminance() > 0.179 else Color.WHITE
	_text(str(number), pos + Vector2(-minf(40, w) * 0.5, px * 0.34), px, ink, 40, UiFonts.ACTION)


func paint(surface: CanvasItem) -> void:
	for s in shapes:
		match s[0]:
			"line": surface.draw_polyline(s[1], s[2], s[3], true)
			"fill": surface.draw_colored_polygon(s[1], s[2])
			"dot": surface.draw_circle(s[1], s[3], s[2], true, -1.0, true)
			"text": surface.draw_string(UiFonts.get_font(s[5], true), s[1], s[4], HORIZONTAL_ALIGNMENT_LEFT, -1, s[3], s[2])


func svg() -> String:
	var lines := PackedStringArray([
		'<?xml version="1.0" encoding="UTF-8"?>',
		'<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" stroke-linecap="round" stroke-linejoin="round">' % [size.x, size.y, size.x, size.y],
		'<title>%s</title>' % title.xml_escape(),
	])
	for s in shapes:
		var color: String = "#" + s[2].to_html(false)
		match s[0]:
			"line", "fill":
				var points := PackedStringArray()
				for p in s[1]:
					points.append("%.2f,%.2f" % [p.x, p.y])
				if s[0] == "line":
					lines.append('<polyline points="%s" stroke="%s" stroke-width="%.2f" fill="none"/>' % [" ".join(points), color, s[3]])
				else:
					lines.append('<polygon points="%s" fill="%s"/>' % [" ".join(points), color])
			"dot":
				lines.append('<circle cx="%.2f" cy="%.2f" fill="%s" r="%.2f"/>' % [s[1].x, s[1].y, color, s[3]])
			"text":
				lines.append('<text x="%.2f" y="%.2f" fill="%s" font-size="%d" font-family="Inter, Noto Sans SC, Microsoft YaHei, sans-serif" font-weight="%d" style="font-variant-numeric:tabular-nums">%s</text>' % [s[1].x, s[1].y, color, s[3], s[5], s[4].xml_escape()])
	lines.append("</svg>")
	return "\n".join(lines)


func export_map(parent: Node, format: String, folder := FOLDER) -> String:
	if format not in ["svg", "png"] or shapes.is_empty() or not folder.begins_with("user://") or ".." in folder:
		return ""
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return ""
	var stem := "metro-" + Time.get_datetime_string_from_system().replace(":", "-")
	var path := folder.path_join(stem + "." + format)
	var serial := 1
	while FileAccess.file_exists(path):
		serial += 1
		path = folder.path_join(stem + "-%d." % serial + format)
	if format == "svg":
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return ""
		file.store_string(svg())
		file.flush()
		var ok := file.get_error() == OK
		file.close()
		return path if ok else ""
	if DisplayServer.get_name() == "headless" or not is_instance_valid(parent):
		return ""
	var vp := SubViewport.new()
	vp.size = size
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	var view := Node2D.new()
	vp.add_child(view)
	view.draw.connect(paint.bind(view))
	parent.add_child(vp)
	view.queue_redraw()
	await RenderingServer.frame_post_draw
	if not is_instance_valid(vp):
		return ""
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null or img.is_empty() or img.save_png(path) != OK:
		return ""
	return path
