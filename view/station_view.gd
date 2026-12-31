class_name StationView
extends Node2D
## 单个站点的表现：白色形状 + 深色描边 + 悬停环 + 出现弹出 + 超载计时环。
## 超载时描边变红、外圈出现红色计时环——玩家一眼能看出"这站要炸了"。

const FILL := Color("#FFFFFF")
const STROKE := Color("#0B2D3A")
const Traffic := preload("res://view/traffic.gd")
const HOVER_RING := Color(0.16, 0.17, 0.19, 0.42)
const OVERLOAD_RING := Color("#D44431")
const OVERLOAD_TINT := Color(0.84, 0.27, 0.27, 0.10)

var station: Station = null
var hovered: bool = false
## 超载宽限时长（来自 LevelData），默认与设计值一致。
var overload_grace: float = 30.0

var _last_capacity := -1
var _last_facilities := -1
var _last_overload := -1.0
var _last_boarding := false
var radius_factor := 1.0
var reduce_motion := false:
	set(value):
		if value != reduce_motion:
			reduce_motion = value
			queue_redraw()
var _arrival := 0.0
const ARRIVAL_TIME := 0.55


func setup(st: Station, grace: float = 30.0) -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	station = st
	overload_grace = grace
	position = st.pos
	# 批量开站时略微错开，命中位置和站距始终使用模型里的原始坐标。
	_arrival = -0.022 * (st.id % 7)
	scale = Vector2.ONE * 0.38
	modulate.a = 0.2
	queue_redraw()


func set_hovered(value: bool) -> void:
	if hovered == value:
		return
	hovered = value
	queue_redraw()


func _process(delta: float) -> void:
	if station == null:
		return
	if _arrival < ARRIVAL_TIME:
		_arrival = ARRIVAL_TIME if reduce_motion else minf(_arrival + delta, ARRIVAL_TIME)
		scale = Vector2.ONE * (0.38 + 0.69 * smoothstep(0.0, 0.24, _arrival) - 0.07 * smoothstep(0.24, 0.42, _arrival))
		modulate.a = 0.2 + 0.8 * smoothstep(0.0, 0.21, _arrival)
		queue_redraw()
	# 最后一帧也要刷新，否则进度环退到零时或空站升级后仍然显示上一帧。
	var facilities := station.platforms * 10 + station.transfer_level
	if station.overload_timer != _last_overload or station.capacity != _last_capacity \
			or facilities != _last_facilities \
			or station.boarding != _last_boarding or (station.boarding and not reduce_motion):
		_last_overload = station.overload_timer
		_last_capacity = station.capacity
		_last_facilities = facilities
		_last_boarding = station.boarding
		queue_redraw()


func _draw() -> void:
	if station == null:
		return
	# 枢纽用双环，设施用下缘短点。单独扩容不改变地标尺寸。
	var r := Shape.STATION_RADIUS * radius_factor * (1.18 if station.is_hub() else 1.0)
	if _arrival > 0.0 and _arrival < ARRIVAL_TIME:
		var progress := _arrival / ARRIVAL_TIME
		draw_arc(Vector2.ZERO, r + 6 + 28 * progress, 0, TAU, 48,
			Color("#087E7C", 0.46 * (1.0 - progress)), 3.0 - 1.7 * progress, true)
	var overloading := station.overload_timer > 0.0
	var progress: float = 0.0
	if overloading:
		progress = clampf(station.overload_timer / maxf(overload_grace, 0.001), 0.0, 1.0)
		Traffic.badge(self,Vector2.ZERO,0,(r+15.0)/22.0,Color(OVERLOAD_TINT,0.10+0.14*progress))

	Traffic.station(self,station.shape,overloading,r/Shape.STATION_RADIUS)
	if hovered:
		draw_arc(Vector2.ZERO, r + 13.0, 0.0, TAU, 48, HOVER_RING, 2.5, true)
	if station.boarding:
		# 正在逐个上下客：轻微呼吸环，配合等待图标逐个减少
		var pulse := 0.0 if reduce_motion else 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
		Traffic.badge(self,Vector2.ZERO,1,(r+8.0)/21.0,Color(STROKE,0.18+0.16*pulse))
	if station.is_hub():
		# 换乘站再加一圈细描边，和普通站的"更大"一起构成视觉区别
		draw_arc(Vector2.ZERO, r + 7.0, 0.0, TAU, 48, Color(STROKE, 0.58), 2.0, true)
	if station.platforms > 1 or station.transfer_level > 0 or station.expansions > 0:
		var ranks := [station.platforms - 1, station.transfer_level, station.expansions]
		for k in 3:
			if ranks[k] > 0:
				var point := Vector2((k - 1) * 8.0, r + 3.0)
				draw_circle(point, 5.0, FILL, true, -1, true)
				draw_circle(point, 3.5, Color("#006964"), true, -1, true)
				if ranks[k] == 1:
					draw_circle(point, 1.7, FILL, true, -1, true)
	if overloading:
		draw_arc(Vector2.ZERO, r + 11.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 64,
			OVERLOAD_RING, 5.0, true)
