class_name FxLayer
extends Node2D
## 轻量反馈特效：送达飘字、超载扩散环。
## 用列表 + 集中 _draw 实现，不产生/销毁节点，帧开销稳定。

const INK := Color("#153E41")
const PAPER := Color("#FFFDF6")
const GROUP_TIME := 0.5
const WARN := Color("#D64545")
const SNAP := Color("#16816F")
var reduce_motion := false:
	set(value):
		if value and not reduce_motion:
			_rings.clear()
			queue_redraw()
		reduce_motion = value

var font: Font = null
var _badge := StyleBoxFlat.new()
var _texts: Array[Dictionary] = []
var _rings: Array[Dictionary] = []


func _ready() -> void:
	font = UiFonts.get_font(UiFonts.ACTION, true)
	_badge.set_corner_radius_all(12)


## 送达 N 名乘客：在站点上方飘出 "+N"。
func spawn_delivery(pos: Vector2, count: int) -> void:
	if count <= 0:
		return
	# 连续进站的车共用一个计数。保留第一批的起始时间，避免繁忙站的数字一直不消退。
	for i in range(_texts.size() - 1, -1, -1):
		var item := _texts[i]
		if item.age >= GROUP_TIME:
			break
		if item.pos == pos:
			item.count += count
			queue_redraw()
			return
	_texts.append({
		"pos": pos,
		"age": 0.0,
		"life": 1.0,
		"count": count,
	})
	queue_redraw()


## 站点开始超载：向外扩散的红环。
func spawn_overload(pos: Vector2) -> void:
	if reduce_motion:
		return
	_rings.append({"pos": pos, "age": 0.0, "life": 1.1, "snap": false})
	queue_redraw()


## 只响应已接入的车站，不随指针悬停或重绘反复播放。
func spawn_snap(pos: Vector2) -> void:
	if reduce_motion:
		return
	_rings.append({"pos": pos, "age": 0.0, "life": 0.11, "snap": true})
	queue_redraw()


func _process(delta: float) -> void:
	if _texts.is_empty() and _rings.is_empty():
		return
	var index := _texts.size() - 1
	while index >= 0:
		_texts[index]["age"] = float(_texts[index]["age"]) + delta
		if float(_texts[index]["age"]) >= float(_texts[index]["life"]):
			_texts.remove_at(index)
		index -= 1
	index = _rings.size() - 1
	while index >= 0:
		_rings[index]["age"] = float(_rings[index]["age"]) + delta
		if float(_rings[index]["age"]) >= float(_rings[index]["life"]):
			_rings.remove_at(index)
		index -= 1
	queue_redraw()


func _draw() -> void:
	if font == null:
		return
	# 远景中保留可读的字高。浅色底衬同时适合夜间陆地和浅色河面。
	var zoom := maxf(0.01, get_global_transform_with_canvas().get_scale().x)
	var size := clampi(roundi(17.0 / zoom), 20, 36)
	for item in _texts:
		var t: float = float(item["age"]) / float(item["life"])
		var alpha := 1.0 - smoothstep(0.34, 1.0, t)
		var text := "+%d" % item.count
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
		var pos: Vector2 = item.pos - Vector2(0.5 * width, 39.0 + 2.0 * size * (0.0 if reduce_motion else t))
		var bounds := Rect2(pos - Vector2(0.24, 0.93) * size, Vector2(width + 0.48 * size, 1.12 * size))
		_badge.bg_color = Color(PAPER, 0.94 * alpha)
		draw_style_box(_badge, bounds)
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, Color(INK, alpha))
	for item in _rings:
		var t: float = float(item["age"]) / float(item["life"])
		var radius := 28.0+18.0*t if item.snap else 30.0+44.0*t
		var col := SNAP if item.snap else WARN
		draw_arc(item.pos, radius, 0.0, TAU, 48, Color(col, 0.9*(1.0-t)), 5.0 if item.snap else 3.0, true)
