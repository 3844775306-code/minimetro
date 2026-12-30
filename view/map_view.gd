class_name MapView
extends Node2D
## 地图底图：水色背景 + 纸色陆地（圆角矩形）+ 河道（并集填充 + 单条海岸线）。
## 河道填充不做逐条描边，重叠/汇流处不会出现内部接缝；只描合并后的水岸轮廓。

const TerrainInk := preload("res://view/terrain_ink.gd")
const WATER := TerrainInk.WATER
const PAPER := Color("#F3EFE6")
const PAPER_EDGE := Color("#E2DAC9")
const RIVER_EDGE := Color("#B7D3DB")
const PAPER_SHADOW := Color(0.10, 0.12, 0.14, 0.07)
## 地图外的"桌面"颜色：相机拉远后看到的是桌面/地图外框，不是海水
const DESK := Color("#D8D0C1")

var level: LevelData = null
var _land := PackedVector2Array()
var terrain := TerrainInk.new()
var _network: MetroNetwork
var _version := -1
var _banks: Array[PackedVector2Array] = []
## 0 = 白天，1 = 夜晚。只改变地面/水面/桌面颜色，不盖全屏暗色滤镜。
var _night := 0.0
var _grain: Array[Vector2] = []
var old_city_peak := 0:
	set(value):
		if old_city_peak != value:
			old_city_peak = value
			queue_redraw()


func set_night_strength(value: float) -> void:
	var next := snappedf(clampf(value, 0.0, 1.0), 1.0 / 96.0)
	if not is_equal_approx(next, _night):
		_night = next
		queue_redraw()


func _process(_delta: float) -> void:
	if _network != null and _version != _network.version:
		_version = _network.version
		queue_redraw()


func setup(p_level: LevelData, net: MetroNetwork = null) -> void:
	_network = net
	level = p_level
	var rect := Rect2(Vector2.ZERO, level.world_size).grow(-level.land_margin)
	_land = DrawUtil.rounded_rect(rect, level.land_corner_radius)
	# 水系为跨界计算而延长。仅绘制陆地之内的部分，防止远景时画到地图外框。
	terrain.build(level, _land)
	_banks.clear()
	for polygon in merge_rivers(level.rivers):
		for bank in Geometry2D.intersect_polyline_with_polygon(DrawUtil.closed(polygon), _land):
			if bank.size() >= 2:
				_banks.append(bank)
	# 固定种子的纸面颗粒，增加纸张质感而不影响碰撞/布局
	_grain.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261118
	for i in 140:
		_grain.append(Vector2(rng.randf_range(0.0, level.world_size.x),
			rng.randf_range(0.0, level.world_size.y)))
	queue_redraw()


func _draw() -> void:
	if level == null or _land.is_empty():
		return
	# 夜晚只让地面/桌面变暗；河流始终保持白天的颜色。
	var land_color := PAPER.lerp(Color("#4A4E52"), _night)
	var water_color := WATER
	var desk_color := DESK.lerp(Color("#393C3F"), _night)
	var edge_color := PAPER_EDGE.lerp(Color("#2E3134"), _night)
	var river_edge := RIVER_EDGE
	var shadow := Color(0.10, 0.12, 0.14, lerpf(0.07, 0.18, _night))
	# 相机拉远时看到世界外圈：是桌面/地图外框，不是水
	draw_rect(Rect2(Vector2(-1600.0, -1600.0),
		level.world_size + Vector2(3200.0, 3200.0)), desk_color)
	draw_rect(Rect2(Vector2.ZERO, level.world_size), water_color)
	draw_colored_polygon(DrawUtil.offset(_land, Vector2(9, 11)), shadow)
	draw_colored_polygon(_land, land_color)
	draw_polyline(DrawUtil.closed(_land), edge_color, 3.0, true)
	terrain.draw(self, _night)
	for bank in _banks:
		draw_polyline(bank, Color("#FAF9EA", 0.38 if _night < 0.5 else 0.16), 6.5, true)
		draw_polyline(bank, river_edge, 2.5, true)
	if old_city_peak != 0:
		var area := Simulation.CityDynamics.OLD_CITY
		var ink := Color("#94622D").lerp(Color("#F6CC77"), _night)
		draw_rect(area, Color(ink, 0.075))
		var corners := [area.position, Vector2(area.end.x, area.position.y),
			area.end, Vector2(area.position.x, area.end.y)]
		for i in 4:
			draw_dashed_line(corners[i], corners[(i + 1) % 4], Color(ink, 0.84), 3, 10, true, true)
		var names := [[area.get_center().x, area.position.y + 106.0, "老城 · 高峰保护", "Old city · protected"]]
		names.append_array(level.landmarks)
		terrain.draw_names(self, names, 23, _night, _network)
	else:
		terrain.draw_names(self, level.landmarks, 23, _night, _network)
	# 纸面微颗粒与内侧暖边，让大面积纸色不再平板
	var grain_color := Color(0.20, 0.18, 0.15, lerpf(0.045, 0.030, _night))
	for point in _grain:
		draw_circle(point, 0.8, grain_color, true, -1.0, true)
	draw_polyline(DrawUtil.closed(_land), Color(1.0, 1.0, 1.0, 0.34), 1.0, true)


## 把多条河道多边形合并成水面并集；重叠或汇流处不会留下内部边界。
## 返回的多边形里，反向绕行的形状代表"水中的岛"，用于描外岸线。
static func merge_rivers(rivers: Array) -> Array[PackedVector2Array]:
	var merged: Array[PackedVector2Array] = []
	var islands: Array[PackedVector2Array] = []
	for raw in rivers:
		var river: PackedVector2Array = raw
		if river.size() < 3:
			continue
		# 只吸收相交的片区。分离的支流原样保留一次，不能在每次合并时重复插入。
		for index in range(merged.size() - 1, -1, -1):
			var parts := Geometry2D.merge_polygons(merged[index], river)
			var outer: Array[PackedVector2Array] = []
			var holes: Array[PackedVector2Array] = []
			for part in parts:
				if Geometry2D.is_polygon_clockwise(part):
					holes.append(part)
				else:
					outer.append(part)
			if outer.size() != 1:
				continue
			river = outer[0]
			merged.remove_at(index)
			islands.append_array(holes)
		merged.append(river)
	merged.append_array(islands)
	return merged
