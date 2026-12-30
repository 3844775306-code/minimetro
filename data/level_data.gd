class_name LevelData
extends Resource
## 一局的地图 / 资源 / 节奏配置。
## M1 起由 Game.start_run() 直接 new() 出默认值；M4 起支持手写河道多边形。

@export var title: String = "纸城 · 手势原型"
var city_id := "custom"
## 城市运营参数。自定义地图和教程沿用温和的默认值。
var demand_scale := 1.0
var rush_strength := 0.18
var weekend_scale := 1.0
var shape_bias := {}
var mountain_zones: Array[PackedVector2Array] = []
var restricted_zones: Array[PackedVector2Array] = []
## 每个禁建多边形对应一条双语说明。索引与 restricted_zones 一致。
var restrictions: Array = []
var landmarks: Array = []
var express_bonus := 1.0
var start_express := 0
var line_palette: Array[Color] = []
var accessible_colors := false
var mission_id := ""
var mission_spec := {}
var sandbox := false
var campaign := false
var urban := false
var ferry := Vector2i(-1, -1)
var unlimited := false
var sandbox_flow := 30
var sandbox_design := {}

@export_group("地图")
@export var world_size: Vector2 = Vector2(2400, 1200)
@export var land_margin: float = 110.0
@export var land_corner_radius: float = 80.0
## 开局相机只显示中央 1920×1080，站点必须留在这个可见区域内
@export var station_margin: float = 300.0
## 管理模式：固定 1x 视角、开局 40 站、不再生成新车站
@export var manager_mode: bool = false
@export var no_station_spawn: bool = false

@export_group("地形与通行")
## 同一段连续水面占一座桥，同一段连续山体占一条隧道。
@export var rivers: Array[PackedVector2Array] = []
## 站点离河道边缘至少这么远（避免"贴着河岸没地方画线"）。
@export var station_water_clearance: float = 36.0
@export var max_bridges: int = 6
@export var max_tunnels: int = 6

@export_group("站点生成")
@export var start_station_count: int = 3
@export var max_stations: int = 60
@export var station_min_distance: float = 105.0
@export var station_spawn_interval: float = 13.0
## 形状权重：越大越常见。后期形状（度假区/景点/体育场/公园等）更稀有。
@export var station_shape_weights: Dictionary = {
	Shape.Kind.CIRCLE: 5.0,
	Shape.Kind.TRIANGLE: 4.0,
	Shape.Kind.SQUARE: 4.0,
	Shape.Kind.PLUS: 1.0,
	Shape.Kind.PENTAGON: 0.9,
	Shape.Kind.HEXAGON: 0.9,
	Shape.Kind.DIAMOND: 1.2,
	Shape.Kind.STAR: 0.8,
	Shape.Kind.OCTAGON: 0.7,
	Shape.Kind.RING: 0.7,
	Shape.Kind.SEMICIRCLE: 0.6,
	Shape.Kind.CLOVER: 0.5,
}

@export_group("乘客与压力")
## 基础客流时间曲线。另叠加站数、城市和通勤时段影响。
@export var passenger_spawn_start: float = 2.6
@export var passenger_spawn_end: float = 0.9
## 从 start 降到 end 所需的游戏时长（秒）。
@export var passenger_ramp_seconds: float = 420.0
## 站点超载后多久判定游戏结束（秒）。
@export var overload_grace: float = 30.0

@export_group("初始资源（库存，从 HUD 图标拖到地图上使用）")
@export var start_lines: int = 3
@export var start_trains: int = 3
@export var start_carriages: int = 0
@export var start_interchanges: int = 1
@export var start_bridges: int = 2
@export var start_tunnels: int = 0

@export_group("资源上限与周循环")
## 每周时长（游戏小时）。1 现实秒 = 1 游戏小时，所以 168 小时 = 168 秒/周。
@export var week_seconds: float = 168.0
## 一局从几点开始（游戏小时，0~24）。
@export var start_hour: float = 7.0
@export var max_lines: int = 7
@export var max_trains: int = 6
@export var max_carriages: int = 3
@export var max_interchanges: int = 3

@export_group("模式")
## 无尽模式：站点超载只显示计时环，不会判负。
@export var endless: bool = false
## 发展模式：送达乘客获得金币，商店购买资源，不发放周奖励。
@export var development_mode: bool = false
## 发展模式开局金币
@export var start_coins: int = 0

@export_group("线路配色")
@export var line_colors: Array[Color] = [
	Color("#D64545"),
	Color("#2D6CDF"),
	Color("#E8A33D"),
	Color("#3FA34D"),
	Color("#8E44AD"),
	Color("#E67E22"),
	Color("#17A2B8"),
	Color("#E84393"),
]


func restriction_text(index: int) -> String:
	if index < 0 or index >= restrictions.size():
		return Loc.t("保护区", "Protected area")
	var row: Array = restrictions[index]
	return Loc.t(row[0], row[1])


## 默认河道：竖着把地图切成左右两半，带轻微弯曲。
static func default_river(world_size: Vector2) -> PackedVector2Array:
	var top := Vector2(world_size.x * 0.62, world_size.y * 0.08)
	var bottom := Vector2(world_size.x * 0.64, world_size.y * 0.92)
	var width := world_size.x * 0.10
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var steps := 5
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var y := lerpf(top.y, bottom.y, t)
		var center_x := lerpf(top.x, bottom.x, t) + sin(t * TAU) * world_size.x * 0.03
		left.append(Vector2(center_x - width * 0.5, y))
		right.append(Vector2(center_x + width * 0.5, y))
	var poly := PackedVector2Array()
	for point in left:
		poly.append(point)
	for i in range(right.size() - 1, -1, -1):
		poly.append(right[i])
	return poly
