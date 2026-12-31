extends RefCounted
## 选城、运营小图和主地图共享的地形图例。所有裁剪、等高线和斜纹只在换图时计算。
const WATER := Color("#B1DFE3")
const NIGHT_WATER := Color("#27586A")
const FORBIDDEN := Color("#AD4736")
const HILL := Color("#BDD6BB")

var water: Array[PackedVector2Array] = []
var hills: Array[PackedVector2Array] = []
var contours: Array[PackedVector2Array] = []
var _terraces: Array[PackedVector2Array] = []
var _insets: Array[PackedVector2Array] = []
var reserves: Array[PackedVector2Array] = []
var stripes: Array[PackedVector2Array] = []
var signs: Array[Vector2] = []
var _origin := Vector2.ZERO
var _scale := Vector2.ONE
var _weight := 1.0
var _name_view := Rect2()
var _name_boxes: Array[Rect2] = []


func build(level: LevelData, mask: PackedVector2Array, origin := Vector2.ZERO, scale := Vector2.ONE) -> void:
	_origin = origin
	_scale = scale
	_weight = maxf(0.6, minf(scale.x, scale.y))
	water = _clip(level.rivers, mask)
	hills = _clip(level.mountain_zones, mask)
	reserves = _clip(level.restricted_zones, mask)
	contours.clear()
	_terraces.clear()
	_insets.clear()
	stripes.clear()
	signs.clear()
	for hill in hills:
		for depth in [15.0, 31.0, 48.0, 66.0, 86.0, 108.0]:
			var paths := Geometry2D.offset_polygon(hill, -depth * _weight, Geometry2D.JOIN_ROUND)
			if paths.is_empty():
				break
			for part in paths:
				if part.size() >= 3:
					contours.append(DrawUtil.closed(part))
					if depth in [15.0, 48.0, 86.0] and not Geometry2D.triangulate_polygon(part).is_empty():
						_terraces.append(part)
	for area in reserves:
		for boundary in Geometry2D.offset_polygon(area, -7.0 * _weight):
			if boundary.size() >= 3:
				_insets.append(DrawUtil.closed(boundary))
		var rect := Rect2(area[0], Vector2.ZERO)
		for p in area:
			rect = rect.expand(p)
		var x := rect.position.x - rect.size.y
		var anchor := rect.get_center()
		var best := -1.0
		while x < rect.end.x:
			var diag := PackedVector2Array([Vector2(x, rect.end.y), Vector2(x + rect.size.y, rect.position.y)])
			for stripe in Geometry2D.intersect_polyline_with_polygon(diag, area):
				if stripe.size() >= 2:
					stripes.append(stripe)
					# 凹多边形的包围盒中心可能在禁区外，用区内最宽处放禁止标记。
					var mid := (stripe[0] + stripe[-1]) * 0.5
					var score := stripe[0].distance_to(stripe[-1]) - mid.distance_to(rect.get_center())
					if score > best:
						best = score
						anchor = mid
			x += 18.0 * _weight
		if Geometry2D.is_point_in_polygon(rect.get_center(), area):
			anchor = rect.get_center()
		if minf(rect.size.x, rect.size.y) > 27.0 * _weight and Geometry2D.is_point_in_polygon(anchor, area):
			signs.append(anchor)


func _clip(polygons: Array[PackedVector2Array], mask: PackedVector2Array) -> Array[PackedVector2Array]:
	var patches: Array[PackedVector2Array] = []
	for poly in polygons:
		var mapped := PackedVector2Array()
		for pos in poly:
			mapped.append(_origin + pos * _scale)
		for part in Geometry2D.intersect_polygons(mapped, mask):
			if part.size() >= 3 and not Geometry2D.triangulate_polygon(part).is_empty():
				patches.append(part)
	return patches


func draw(surface: CanvasItem, night := 0.0) -> void:
	var green := HILL.lerp(Color("#285450"), night)
	# 黄昏时背景会经过中灰色。线条须与底色保持亮度差，避免同步插值时融为一片。
	var edge := green.darkened(0.29) if night < 0.6 else green.lightened(0.37)
	var border := FORBIDDEN if night < 0.45 else Color("#FFC4A8")
	for area in hills:
		surface.draw_colored_polygon(area, green)
		surface.draw_polyline(DrawUtil.closed(area), edge, 2.2 * _weight, true)
	for top in _terraces:
		surface.draw_colored_polygon(top, Color("#F2F7CA", 0.20 if night < 0.6 else 0.08))
	for stroke in contours:
		surface.draw_polyline(stroke, Color(edge, 0.70), 1.8 * _weight, true)
		if _scale.x >= 0.9:
			surface.draw_polyline(DrawUtil.offset(stroke, Vector2(-1.6, -1.8)), Color("#F7FBCF", 0.38), _weight, true)
	for patch in water:
		surface.draw_colored_polygon(patch, WATER.lerp(NIGHT_WATER, night))
	for area in reserves:
		surface.draw_colored_polygon(area, Color("#F0D5C8").lerp(Color("#76504C"), night))
		surface.draw_polyline(DrawUtil.closed(area), border, 2.8 * _weight, true)
	for stripe in stripes:
		surface.draw_polyline(stripe, Color(border, 0.48), 2.6 * _weight, true)
	for inset in _insets:
		surface.draw_polyline(inset, Color("#FFF7EA", 0.82), 3.2 * _weight, true)
	for pos in signs:
		var radius := _weight * (18.0 if _scale.x > 0.9 else 22.0)
		surface.draw_circle(pos + Vector2(1, 3) * _weight, radius + 5.0 * _weight, Color(border, 0.26), true, -1, true)
		surface.draw_circle(pos, radius + 3.0 * _weight, Color("#FFFAF2"), true, -1, true)
		surface.draw_circle(pos, radius, FORBIDDEN, true, -1, true)
		surface.draw_line(pos - Vector2.RIGHT * radius * 0.62, pos + Vector2.RIGHT * radius * 0.62,
			Color("#FFFAF2"), radius * 0.27, true)


## 镜头移动只比较已测量的地名边界。整条文字进出可视区域时才重画，
## 包括先前未显示的名字，避免在地图边缘露出半个字。
func update_name_view(area: Rect2) -> bool:
	if area == _name_view:
		return false
	var previous := _name_view
	_name_view = area
	if not previous.has_area() or not area.has_area():
		return previous.has_area() != area.has_area()
	for box in _name_boxes:
		if previous.encloses(box) != area.encloses(box):
			return true
	return false


func _register_name(box: Rect2) -> bool:
	if not _name_view.has_area():
		return true
	_name_boxes.append(box)
	return _name_view.encloses(box)


func draw_names(surface: CanvasItem, landmarks: Array, size: int, night := 0.0,
		network: MetroNetwork = null, sampling := 0.0) -> void:
	_name_boxes.clear()
	if size < 1:
		return
	var font := UiFonts.get_font(UiFonts.MEDIUM)
	var occupied: Array[Rect2] = []
	for pos in signs:
		var pad := 25.0 * _weight
		occupied.append(Rect2(pos, Vector2.ZERO).grow(pad))
	for row in landmarks:
		var name := Loc.t(row[2], row[3])
		var pos := _origin + Vector2(row[0], row[1]) * _scale
		var width := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var box := Rect2(pos - Vector2(width, size) / 2, Vector2(width, size)).grow(6.0)
		if not _register_name(box):
			continue
		var protected_site := TerrainSurvey.index_at(pos, reserves) >= 0
		if (protected_site and _scale.x < 0.9) or _busy(box, occupied, network):
			continue
		occupied.append(box)
		var wet := TerrainSurvey.index_at(pos, water) >= 0
		var high := TerrainSurvey.index_at(pos, hills) >= 0
		var col := Color("#265965") if wet else (Color("#405E40") if high else Color("#60675E"))
		var paper := WATER if wet else (HILL if high else Color("#F8F5EC"))
		if protected_site:
			paper = Color("#FFF3E7")
			col = Color("#853D2F")
			surface.draw_colored_polygon(DrawUtil.rounded_rect(box.grow(1.0), 8.0), paper)
		elif night >= 0.45:
			col = Color("#DAF2F0")
			paper = NIGHT_WATER if wet else Color("#173341")
		var origin := pos + Vector2(-width * 0.5, size * 0.37)
		surface.draw_string_outline(font, origin, name, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(paper, 0.83),
			TextServer.JUSTIFICATION_WORD_BOUND, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, sampling)
		surface.draw_string(font, origin, name, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col,
			TextServer.JUSTIFICATION_WORD_BOUND, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, sampling)


func _busy(box: Rect2, occupied: Array[Rect2], network: MetroNetwork) -> bool:
	for other in occupied:
		if box.intersects(other):
			return true
	if network == null:
		return false
	for st in network.stations:
		if box.grow(40.0).has_point(st.pos):
			return true
	for line in network.lines:
		var points := line.geometry.track().points
		for i in range(points.size() - 1):
			var closest := Geometry2D.get_closest_point_to_segment(box.get_center(), points[i], points[i + 1])
			if box.grow(maxf(14.0, box.size.y * 0.36)).has_point(closest):
				return true
	return false
