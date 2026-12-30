class_name CityMap
extends Resource
## 每个城市使用一份示意地形，供选城、运营和存档共用。

@export var id: String = ""
@export var name_zh: String = ""
@export var name_en: String = ""
@export var rivers: Array[PackedVector2Array] = []
@export var start_lines: int = 3
@export var start_trains: int = 3
@export var start_bridges: int = 2
@export var start_tunnels: int = 0
## 是否为玩家自定义/地图大厅下载的地图（每日挑战只在官方地图里随机）
var is_custom := false
var difficulty := 2
var accent := Color("#247F87")
var rule_zh := "自建水系，自由规划"
var rule_en := "Design around custom waterways"
var mountains: Array[PackedVector2Array] = []
var restricted_zones: Array[PackedVector2Array] = []
var restrictions: Array = []
var landmarks: Array = []
var layout_version := 2


func rule_text() -> String:
	return Loc.t(rule_zh, rule_en)


## 同一份配置驱动选城预览、普通对局、每日挑战和离线模拟。
func configure(level: LevelData) -> void:
	level.city_id = id
	level.start_lines = start_lines
	level.start_trains = start_trains
	level.start_bridges = start_bridges
	level.start_tunnels = start_tunnels
	level.rivers.assign(rivers)
	level.mountain_zones.assign(mountains)
	level.restricted_zones.assign(restricted_zones)
	level.restrictions = restrictions
	level.landmarks = landmarks
	level.title = display_name()
	level.station_margin = 245.0
	match id:
		"paper":
			level.demand_scale = 0.90
			level.passenger_ramp_seconds = 520.0
			level.station_spawn_interval = 13.8
			level.rush_strength = 0.12
			level.overload_grace = 34.0
			level.station_margin = 265.0
		"london":
			level.shape_bias = {Shape.Kind.TRIANGLE: 1.45}
			level.rush_strength = 0.24
		"paris":
			level.station_min_distance = 88.0
			level.station_spawn_interval = 11.7
			level.station_margin = 295.0
		"newyork":
			level.demand_scale = 1.08
			level.shape_bias = {Shape.Kind.SQUARE: 1.65}
		"berlin":
			level.start_interchanges = 2
			level.shape_bias = {Shape.Kind.PENTAGON: 2.1, Shape.Kind.HEXAGON: 1.8}
		"tokyo":
			level.station_min_distance = 82.0
			level.station_spawn_interval = 10.5
			level.start_express = 1
			level.express_bonus = 1.12
			level.rush_strength = 0.52
			level.demand_scale = 1.10
		"shanghai":
			level.station_spawn_interval = 11.0
			level.demand_scale = 1.10
			level.rush_strength = 0.29
		"chongqing":
			level.station_min_distance = 96.0
			level.station_margin = 222.0
			level.start_carriages = 1
			level.demand_scale = 0.96
		"hongkong":
			# 维港两岸可建腹地较窄。允许开发港岛南缘，保留站台与岸线间隙。
			level.station_min_distance = 86.0 if layout_version >= 2 else 91.0
			level.station_margin = 178.0 if layout_version >= 2 else 220.0
			if layout_version >= 2:
				level.station_water_clearance = 30.0
			level.weekend_scale = 1.35
			level.shape_bias = {Shape.Kind.STAR: 2.5, Shape.Kind.DIAMOND: 1.8}
		"wuhan":
			level.start_interchanges = 2
			level.station_min_distance = 96.0
			level.shape_bias = {Shape.Kind.HEXAGON: 2.8}
		"guangzhou":
			if layout_version >= 2:
				level.station_margin = 216.0
				level.station_min_distance = 100.0
			level.rush_strength = 0.30
			level.weekend_scale = 1.18
			level.shape_bias = {Shape.Kind.OCTAGON: 2.6, Shape.Kind.PLUS: 1.6}
		"beijing":
			level.rush_strength = 0.60
			level.start_carriages = 2
			level.shape_bias = {Shape.Kind.CIRCLE: 1.5, Shape.Kind.TRIANGLE: 1.3}
	if not is_custom and id != "paper":
		level.line_colors[0] = accent
		# 首线与其余线路保持足够的色相和明度差。
		var source := LevelData.new().line_colors
		for i in range(1, source.size()):
			level.line_colors[i] = Color.from_hsv(
				fposmod(source[i].h + accent.h - source[0].h, 1.0),
				source[i].s, clampf(source[i].v, 0.60, 0.88))
	level.line_palette.assign(level.line_colors)


func display_name() -> String:
	return Loc.t(name_zh, name_en)
