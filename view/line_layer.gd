class_name LineLayer
extends Node2D
## 线路视图容器：每条线路一个 Line2D。
## 轮询 line.version，版本变化才重建点集；线路对象被 undo 重建时按 id 自动替换。

var network: MetroNetwork = null
var _views := {}

const LINE_WIDTH := 12.0
const CLOSE_LINE_WIDTH := 10.0
var stroke_width := LINE_WIDTH
var reduce_motion := false
var _night := 0.0


func set_night_strength(value: float) -> void:
	var next := snappedf(value, 1.0 / 32.0)
	if not is_equal_approx(next, _night):
		_night = next
		_revision = -1
		queue_redraw()


func _route_color(tint: Color) -> Color:
	# 深色线路在夜景中适当提亮，保留线路本身的色相以及存档里的原始色值。
	return tint.lightened(_night * (0.35 - tint.get_luminance() * 0.25))


func _edge() -> Color:
	return Color("#FFFDF9", 0.9).lerp(Color("#061E2B", 0.94), _night)


## 只在相机靠近时减轻线条，远景保留原宽度。缩放不影响线路几何或拾取。
static func width_for_zoom(zoom: float) -> float:
	return lerpf(LINE_WIDTH, CLOSE_LINE_WIDTH, smoothstep(1.25, 2.0, zoom))


func setup(net: MetroNetwork) -> void:
	network = net
	network.sync_tracks()
	_sync()


var _revision := -1
var _width := 0.0
var _motions := {}
var focus_id := -1
var _previous_focus := -1
const DURATION := 0.235


func _process(delta: float) -> void:
	if network == null:
		return
	if network.version != _revision or not is_equal_approx(_width, stroke_width) or focus_id != _previous_focus:
		_sync()
	if _motions.is_empty():
		return
	for id in _motions.keys():
		var state: Dictionary = _motions[id]
		state.age += DURATION if reduce_motion else delta
		if state.age >= DURATION:
			if _views.has(id):
				_views[id].visible = true
			_motions.erase(id)
	queue_redraw()


func _sync() -> void:
	_revision = network.version
	_previous_focus = focus_id
	_width = stroke_width
	var live := {}
	for line in network.lines:
		live[line.id] = line
	for id in _views.keys():
		if not live.has(id):
			var dead: Line2D = _views[id]
			_begin(id, dead.points, PackedVector2Array(), dead.default_color)
			dead.queue_free()
			_views.erase(id)
	for line in network.lines:
		var view: Line2D = _views.get(line.id)
		if view == null:
			view = _make_view(line)
			_views[line.id] = view
		var focused := focus_id == line.id
		view.width = stroke_width + (2.0 if focused else 0.0)
		view.modulate.a = 1.0 if focused or focus_id < 0 else 0.22
		view.z_index = 1 if focused else 0
		view.default_color = _route_color(line.color)
		var outline := view.get_child(0) as Line2D
		outline.default_color = _edge()
		outline.width = view.width + 4.0
		var track := line.geometry.track()
		if view.get_meta("version", -1) != line.version or view.get_meta("track", self) != track:
			# 别的线路增删造成的分轨变化只调整位置，不把既有线路整条重画。
			if view.get_meta("version", -1) != line.version:
				_begin(line.id, view.points, track.points, line.color)
			else:
				_motions.erase(line.id)
			view.set_meta("track", track)
			view.set_meta("version", line.version)
			view.points = track.points
			outline.points = track.points
			view.visible = not _motions.has(line.id)


## 只让新增或替换的区段生长。首端延伸时从原有端点向外绘制。
static func changed_parts(before: PackedVector2Array, after: PackedVector2Array) -> Dictionary:
	var prefix := 0
	var suffix := 0
	var common := mini(before.size(), after.size())
	while prefix < common and before[prefix].is_equal_approx(after[prefix]):
		prefix += 1
	while suffix + prefix < common and before[-1-suffix].is_equal_approx(after[-1-suffix]):
		suffix += 1
	var old := before.slice(maxi(0, prefix - 1), mini(before.size(), before.size() - suffix + 1))
	var fresh := after.slice(maxi(0, prefix - 1), mini(after.size(), after.size() - suffix + 1))
	if prefix == 0 and suffix > 0:
		old.reverse()
		fresh.reverse()
	return {"head": after.slice(0, prefix), "tail": after.slice(after.size() - suffix), "old": old, "fresh": fresh}


func _begin(id: int, previous: PackedVector2Array, next: PackedVector2Array, tint: Color) -> void:
	_motions.erase(id)
	if reduce_motion or previous == next or maxi(previous.size(), next.size()) < 2:
		return
	var motion := changed_parts(previous, next)
	motion.age = 0.0
	motion.tint = tint
	for key in ["old", "fresh"]:
		var part := LineGeometry.new()
		part.points = motion[key]
		part._rebuild_lengths()
		motion[key] = part
	_motions[id] = motion


func _ink(path: PackedVector2Array, color: Color, width: float) -> void:
	if path.size() < 2:
		return
	draw_polyline(path, Color(_edge(), 0.88 * color.a), width + 4.0, true)
	draw_polyline(path, color, width, true)
	draw_circle(path[0], width * 0.5, color, true, -1, true)
	draw_circle(path[-1], width * 0.5, color, true, -1, true)


func _draw() -> void:
	for id in _motions:
		var m: Dictionary = _motions[id]
		var t := smoothstep(0.0, DURATION, m.age)
		var tone := Color(_route_color(m.tint), 1.0 if focus_id in [id, -1] else 0.22)
		var width := stroke_width + (2.0 if focus_id == id else 0.0)
		_ink(m.head, tone, width)
		_ink(m.tail, tone, width)
		if m.old.total_length > 0.5:
			_ink(m.old.points_between(0, m.old.total_length * (1.0-t)), Color(tone, tone.a * 0.62 * (1.0-t)), width)
		if m.fresh.total_length > 0.5:
			# 吸附时预览虚线会消失。保留淡色的完整轨迹，避免生长动画短暂断开两站。
			if t < 1.0:
				draw_polyline(m.fresh.points, Color(tone, tone.a * 0.42), width, true)
			_ink(m.fresh.points_between(0, m.fresh.total_length * t), tone, width)


func _make_view(line: MetroLine) -> Line2D:
	var view := Line2D.new()
	view.name = "Line%d" % line.id
	view.width = stroke_width
	view.joint_mode = Line2D.LINE_JOINT_ROUND
	view.begin_cap_mode = Line2D.LINE_CAP_ROUND
	view.end_cap_mode = Line2D.LINE_CAP_ROUND
	view.round_precision = 16
	view.antialiased = true
	view.default_color = line.color
	var outline := view.duplicate() as Line2D
	outline.name = "Edge"
	outline.show_behind_parent = true
	view.add_child(outline)
	add_child(view)
	return view
