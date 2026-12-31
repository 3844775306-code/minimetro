extends RefCounted
## 站牌、票面和调度图共用的视觉规范。线路颜色仍由地图与高对比选项决定。
const INK := Color("#0B2D3A")
const SUB := Color("#486467")
const HAIRLINE := Color("#C9D5CA")
const PAPER := Color("#F8F6EB")
const WHITE := Color("#FFFDF6")
const TEAL := Color("#006E69")
const RUST := Color("#AE3B21")
const AMBER := Color("#E99C18")
const MINT := Color("#DCF1E4")
const BRIGHT := Color("#4AE1BB")
const LIGHT := Color("#BBD4D1")
const DEEP := Color("#143E49")
const RED_LIGHT := Color("#FFAD83")

## 城市剪影图集独立于城市选择的排序，按编号取图。
const CITIES := preload("res://art/cities.svg")
const SKYLINES := ["wuhan", "hongkong", "paper", "london", "paris", "newyork",
	"berlin", "tokyo", "shanghai", "chongqing", "guangzhou", "beijing"]
const SYMBOLS := preload("res://art/wayfinding.svg")
const CELL := 128
const ICONS := {
	"back": 0, "go": 1, "prev": 2, "next": 3, "train": 4,
	"tune": 5, "clock": 6, "award": 7, "route": 8, "grid": 9,
	"map": 10, "book": 11, "sound": 12, "off": 13, "close": 14,
	"check": 15, "edit": 16, "focus": 17, "flow": 18, "play": 19,
	"pause": 20, "bridge": 21, "hill": 22, "alert": 23, "undo": 24,
	"redo": 25, "star": 26, "flag": 27, "chart": 28, "wait": 29,
	"coin": 30, "work": 31, "switch": 32, "target": 33, "sun": 34,
	"moon": 35, "info": 36, "erase": 37, "plus": 38, "minus": 39,
	"offline": 40, "search": 41, "retry": 42, "save": 43,
	"pad": 44, "globe": 45, "ledger": 46, "rank": 47,
}


## 收藏页与局内进度页按同一成就编号取图，排序改变也不会串换徽章。
const MEDAL_ICONS := {
	"first": "train", "hundred": "wait", "thousand": "map", "loop": "route",
	"served": "grid", "engineer": "bridge", "transfer": "switch", "happy": "clock",
	"fares": "coin", "peak": "flow", "puzzles": "target", "stars": "star",
	"paper": "train", "london": "clock", "paris": "route", "newyork": "switch",
	"berlin": "grid", "tokyo": "wait", "shanghai": "bridge", "chongqing": "hill",
	"hongkong": "map", "wuhan": "flow", "guangzhou": "work", "beijing": "target",
}


static func city_art(canvas: CanvasItem, id: String, target: Rect2) -> void:
	var i := SKYLINES.find(id)
	if i < 0:
		return
	var source := Rect2(16 + i % 3 * 752, 16 + i / 3 * 272, 720, 240)
	canvas.draw_texture_rect_region(CITIES, target, source)


static func glyph(canvas: CanvasItem, key: String, pos: Vector2, size: float, tint := INK) -> void:
	var i: int = ICONS[key]
	var source := Rect2(i % 8 * CELL, i / 8 * CELL, CELL, CELL)
	var extent := Vector2.ONE * size
	canvas.draw_texture_rect_region(SYMBOLS, Rect2(pos - extent * 0.5, extent), source, tint)


static func station_icon(h: CanvasItem, pos: Vector2, kind: int, radius: float, edge := INK, face := WHITE) -> void:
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
