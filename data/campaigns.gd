extends RefCounted
## 站址和分期均为虚构的规划场景。地图沿用正式地形，分期坐标独立于选城预览。
## 城市标题、任务提示、桥/线路上限、末期送达目标、依次开放的车站。
const CITIES := {
	"wuhan": ["一桥三镇", "Three towns, one bridge", "汉口与汉阳之间有轮渡，把唯一的铁路桥留给武昌。", "Use the Han ferry. Save your single rail bridge for Wuchang.", 1, 3, 30,
		[Vector2(757,254), Vector2(680,417), Vector2(1006,254), Vector2(1300,254), Vector2(645,666), Vector2(325,658), Vector2(696,808), Vector2(1406,522), Vector2(1456,675), Vector2(441,253)]],
	"hongkong": ["维港双线", "Two lines, one harbour", "只有两条线。安排好换乘，再把海岛和港岛接入九龙。", "Link Kowloon to the islands and the south bank with just two lines.", 3, 2, 34,
		[Vector2(782,298), Vector2(964,427), Vector2(1145,457), Vector2(1406,404), Vector2(600,298), Vector2(1505,807), Vector2(1759,807), Vector2(1600,240), Vector2(478,912), Vector2(355,947)]],
	"paper": ["从纸上起步", "First tracks", "平原上先建骨干线，再把新区和机场接入老城。", "Grow a starter line into a network serving a new town and an airport.", 2, 4, 26,
		[Vector2(865,580), Vector2(1170,580), Vector2(1170,390), Vector2(1040,260), Vector2(746,260), Vector2(600,435), Vector2(315,435), Vector2(1660,580), Vector2(1840,774), Vector2(2100,774)]],
	"london": ["泰晤士两岸", "Across the Thames", "老城改线受限，提前为南岸和北部新站预留接口。", "Plan ahead for both banks. Old city track changes are limited.", 2, 3, 30,
		[Vector2(705,552), Vector2(893,552), Vector2(1200,652), Vector2(1402,652), Vector2(1402,964), Vector2(1100,1011), Vector2(749,1011), Vector2(1402,357), Vector2(1200,231), Vector2(848,231)]],
	"paris": ["塞纳河之环", "Seine connections", "新校区隔水相望。让两次跨水承担起南北通勤。", "Reserve two crossings to reach the campus on the other bank.", 2, 3, 30,
		[Vector2(811,350), Vector2(1220,350), Vector2(1491,350), Vector2(1220,565), Vector2(1220,870), Vector2(923,870), Vector2(688,975), Vector2(1506,870), Vector2(579,350), Vector2(351,568)]],
	"newyork": ["岛间快线", "Island express", "在狭长的主岛布置换乘站，连接东西两翼。", "Choose transfer stops on the narrow island for both outer branches.", 2, 3, 34,
		[Vector2(765,765), Vector2(958,706), Vector2(1208,516), Vector2(1311,393), Vector2(814,620), Vector2(519,394), Vector2(319,394), Vector2(1357,753), Vector2(1657,753), Vector2(1864,960)]],
	"berlin": ["十字路口", "Crossroads", "用三座桥串起河岸，在交汇处留足换乘空间。", "Use three bridges. Keep space at the centre for transfers.", 3, 3, 32,
		[Vector2(853,302), Vector2(925,572), Vector2(1122,572), Vector2(1401,572), Vector2(1122,235), Vector2(1470,204), Vector2(1122,923), Vector2(782,952), Vector2(1467,923), Vector2(1744,996)]],
	"tokyo": ["潮汐通勤", "Tidal commute", "潮汐高峰来得快，给长线补车，别让末端久等。", "Strengthen the long corridor for the sharp commuter peaks.", 2, 3, 38,
		[Vector2(901,320), Vector2(1192,320), Vector2(1192,576), Vector2(1071,804), Vector2(655,572), Vector2(655,288), Vector2(350,572), Vector2(854,804), Vector2(1510,320), Vector2(1880,320)]],
	"shanghai": ["浦江新城", "Pudong rising", "两岸逐步开发，规划一条穿过换乘枢纽的跨江骨干线。", "Build a trunk across the river as neighbourhoods grow on both banks.", 3, 3, 36,
		[Vector2(758,612), Vector2(999,612), Vector2(1315,468), Vector2(1740,453), Vector2(758,244), Vector2(563,244), Vector2(758,1007), Vector2(1816,686), Vector2(1816,968), Vector2(2123,968)]],
	"chongqing": ["穿岭越江", "Ridges and rivers", "山中车速降低。权衡绕行时间与隧道支出。", "Trains slow in the hills. Weigh a detour against the cost of tunnelling.", 3, 3, 32,
		[Vector2(630,580), Vector2(938,696), Vector2(1184,696), Vector2(938,333), Vector2(893,1005), Vector2(1164,1005), Vector2(1651,656), Vector2(1092,214), Vector2(1357,214), Vector2(1523,369)]],
	"guangzhou": ["珠水南拓", "Pearl River south", "从北岸向南扩展，大学城和新区需要各自的进城通道。", "Expand south from the business belt to the campus and the new town.", 2, 3, 34,
		[Vector2(829,269), Vector2(992,269), Vector2(1568,269), Vector2(1815,269), Vector2(829,470), Vector2(829,739), Vector2(1050,739), Vector2(1695,355), Vector2(1695,619), Vector2(1435,626)]],
	"beijing": ["环城通勤", "Around the capital", "避开保护区，分担早晚高峰进出内城的客流。", "Route around protected land. Share the load at both rush hours.", 1, 3, 37,
		[Vector2(916,886), Vector2(1212,886), Vector2(1512,886), Vector2(1770,687), Vector2(916,655), Vector2(861,461), Vector2(631,461), Vector2(1512,664), Vector2(1512,449), Vector2(1667,245)]],
}
const SHAPES := [Shape.Kind.CIRCLE, Shape.Kind.TRIANGLE, Shape.Kind.SQUARE, Shape.Kind.CIRCLE,
	Shape.Kind.PLUS, Shape.Kind.PENTAGON, Shape.Kind.HEXAGON, Shape.Kind.DIAMOND, Shape.Kind.CIRCLE, Shape.Kind.STAR]
const YEARS := [1990, 2010, 2035]
const COUNTS := [4, 7, 10]
const HOURS := [104, 124, 148]
const HUBS := [2, 6, 9]
const VISITS := [2, 3, 4]
const INCIDENTS := ["closure", "control", "repair"]
const FERRY := Vector2i(1, 4)


static func name_for(id: String) -> String:
	return Loc.t(CITIES[id][0], CITIES[id][1])


static func pitch(id: String) -> String:
	return Loc.t(CITIES[id][2], CITIES[id][3])


static func phase(index: int) -> String:
	return [Loc.t("铁路接驳", "Rail connection"), Loc.t("大学城与新区", "Campus & new town"),
		Loc.t("空港走廊", "Airport corridor")][index]


static func goal(id: String, index: int) -> int:
	return [12, 22, CITIES[id][6]][index]


static func limits(id: String) -> String:
	return Loc.t("最多 %d 条线  ·  %d 座桥", "Max %d lines  ·  %d bridges") % [CITIES[id][5], CITIES[id][4]]


static func slot(id: String, index := -1) -> String:
	return "campaign_%s_%s" % [id, "live" if index < 0 else str(index)]


static func configure(level: LevelData) -> void:
	var spec: Array = CITIES[level.city_id]
	level.development_mode = true
	level.urban = true
	level.campaign = true
	level.no_station_spawn = true
	level.start_lines = spec[5]
	level.max_lines = level.start_lines
	level.start_bridges = spec[4]
	level.max_bridges = level.start_bridges
	level.start_trains = 4
	level.start_carriages = 2
	level.start_coins = 38
	level.overload_grace = 26.0
	level.passenger_spawn_start = 2.55
	level.passenger_spawn_end = 1.52
	level.passenger_ramp_seconds = 245.0
	if level.city_id == "wuhan":
		level.ferry = FERRY
