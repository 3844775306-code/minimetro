extends RefCounted
## 城市特征只使用本项目示意图坐标。定向客保留真实目的站，普通客继续按地标出行。
const K := Shape.Kind
const TOWNS := [Vector2(889, 333), Vector2(654, 842), Vector2(1344, 614)]
const OLD_CITY := Rect2(990, 300, 488, 355)

var net: MetroNetwork
var id: String
var events := preload("res://sim/city_events.gd").new()


func _init(network: MetroNetwork) -> void:
	net = network
	id = net.level.city_id


static func rush(hour: float, weekend: bool) -> int:
	if weekend:
		return 0
	if hour >= 6.5 and hour < 10.0:
		return 1
	return -1 if hour >= 16.5 and hour < 20.0 else 0


## 分区边界沿示意图上的河道中线插值，不依赖玩家的缩放比例。
static func _boundary(at: float, pairs: Array) -> float:
	for i in range(2, pairs.size(), 2):
		if at <= pairs[i]:
			return remap(at, pairs[i - 2], pairs[i], pairs[i - 1], pairs[i + 1])
	return pairs.back()


func area(p: Vector2) -> int:
	match id:
		"beijing":
			return 1 if ((p - Vector2(1215, 605)) / Vector2(362, 280)).length() < 1.0 else 0
		"guangzhou":
			var river := _boundary(p.x, [0,420, 516,525, 757,589, 1046,513, 1323,555, 1671,492, 1832,576])
			return 1 if p.y < river and p.x >= 745 and p.x <= 1832 else 0
		"hongkong":
			if p.x < 780 and p.y > 630:
				return 2
			return 1 if p.y > 680 else 0
		"wuhan":
			var east_bank := _boundary(p.y, [-36,1782, 135,1704, 262,1580, 393,1250,
				605,1116, 821,885, 1011,663, 1253,560])
			if p.x > east_bank:
				return 2
			var han := _boundary(p.x, [-40,317, 236,503, 429,426, 588,576, 828,492, 944,578, 1118,612])
			return 0 if p.y < han else 1
		"london":
			return 1 if OLD_CITY.has_point(p) else 0
	return 0


func area_name(st: Station) -> String:
	var zone := area(st.pos)
	match id:
		"beijing":
			return Loc.t("内城", "Central") if zone else Loc.t("外围", "Outer")
		"guangzhou":
			return Loc.t("珠江商务带", "Business belt") if zone else Loc.t("居住片区", "Residential")
		"hongkong":
			return [Loc.t("九龙及北岸", "Kowloon / North"), Loc.t("港岛", "HK Island"), Loc.t("离岛", "Islands")][zone]
		"wuhan":
			return [Loc.t("汉口", "Hankou"), Loc.t("汉阳", "Hanyang"), Loc.t("武昌", "Wuchang")][zone]
		"london":
			return Loc.t("老城", "Old city") if zone else ""
		"tokyo":
			if st.line_ids.size() >= 2:
				return Loc.t("通勤枢纽", "Rush hub")
	return ""


func origin_factor(st: Station, peak: int) -> float:
	var factor := events.origin_factor(st)
	match id:
		"beijing", "guangzhou":
			if peak:
				var outgoing := 0 if peak > 0 else 1
				factor *= 2.25 if area(st.pos) == outgoing else 0.62
			if id == "guangzhou":
				factor *= 1.4 if compatible(st) else 0.86
		"hongkong":
			if peak != 0 and area(st.pos) == (0 if peak > 0 else 1):
				factor *= 1.65
		"wuhan":
			var town := area(st.pos)
			var core := 1.0 - smoothstep(90.0, 375.0, st.pos.distance_to(TOWNS[town]))
			factor *= 1.0 + 1.1 * core
		"tokyo":
			if st.line_ids.size() >= 2:
				factor *= 1.8 if peak != 0 else 1.32
	return factor


func compatible(st: Station) -> bool:
	return st.shape == (K.TRIANGLE if area(st.pos) == 1 else K.CIRCLE)


## 定向客只占一部分，不改变各地标图形的普通出行规则。没有对岸或合适站时回退。
func destination(origin: Station, peak: int, rng: RandomNumberGenerator) -> Station:
	var special: Station = events.destination(net, origin, rng)
	if special != null:
		return special
	var zone := area(origin.pos)
	var probability := 0.0
	match id:
		"beijing", "guangzhou":
			if peak != 0 and zone == (0 if peak > 0 else 1):
				probability = 0.61 if id == "beijing" else 0.48
		"hongkong":
			if zone != 2:
				probability = 0.58
		"wuhan":
			probability = 0.40
		"tokyo":
			probability = 0.41 if peak else 0.18
	if probability == 0.0 or rng.randf() >= probability:
		return null
	var pool: Array[Station] = []
	var cumulative: Array[float] = []
	var total := 0.0
	for st in net.stations:
		if st == origin:
			continue
		var other := area(st.pos)
		var weight := 0.0
		match id:
			"beijing", "guangzhou":
				if other != zone:
					weight = 4.0 if compatible(st) else 1.0
			"hongkong":
				if other == 1 - zone:
					weight = 1.0 + float(compatible(st))
			"wuhan":
				var d := st.pos.distance_to(TOWNS[other])
				weight = (125.0 / maxf(85.0, d)) ** 2.0
				if other == zone:
					weight *= 3.4
			"tokyo":
				if st.line_ids.size() >= 2:
					weight = float(st.line_ids.size())
				elif st.pos.distance_to(origin.pos) > 600.0:
					weight = 0.35
		if weight > 0:
			total += weight
			cumulative.append(total)
			pool.append(st)
	if pool.is_empty():
		return null
	return pool[mini(cumulative.bsearch(rng.randf() * total), pool.size() - 1)]


static func protection_notice(peak: int) -> String:
	return Loc.t("老城通车段受保护 · %s 后可改线", "Old city · edit active tracks after %s") % ("10:00" if peak > 0 else "20:00")


## 繁忙时段保护已通车的老城区间。未改动的旧站对、老城以外的延长线不受限。
func alteration_limit(line: MetroLine, plan: TerrainSurvey, peak: int) -> String:
	if id != "london" or not peak or not line.has_service():
		return ""
	for i in line.segment_count():
		var a := line.stops[i]
		var b := line.segment_end(i)
		var key := LineGeometry.segment_key(a.id, b.id)
		if plan != null:
			var j := plan.stop_ids.find(a.id)
			var count := plan.stop_ids.size()
			if j >= 0 and (j + 1 < count or plan.path.is_loop_geometry) \
					and plan.stop_ids[(j + 1) % count] == b.id \
					and line.bend_flips.has(key) == plan.flips.has(key) \
					and line.detours.get(key) == plan.detours.get(key):
				continue
		var start := line.geometry.stop_offsets[i]
		var end := line.geometry.stop_offsets[i + 1] if i + 1 < line.stops.size() else line.geometry.total_length
		var points := line.geometry.points_between(start, end)
		for k in range(1, points.size()):
			if OLD_CITY.has_point(points[k]) or not Geometry2D.intersect_polyline_with_polygon(
					PackedVector2Array([points[k-1], points[k]]), PackedVector2Array([
						OLD_CITY.position, Vector2(OLD_CITY.end.x, OLD_CITY.position.y),
						OLD_CITY.end, Vector2(OLD_CITY.position.x, OLD_CITY.end.y)])).is_empty():
				return protection_notice(peak)
	return ""
