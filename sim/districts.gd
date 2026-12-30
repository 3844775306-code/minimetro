extends RefCounted
## 站点先积累开发度，到达 20 后，周边形成一个有独立需求的站区。
enum Zone { HOME, OFFICE, INDUSTRY, VISITOR }
enum Site { NONE, RAIL, NEW_TOWN, CAMPUS, AIRPORT }
const K := Shape.Kind
const LANDMARKS := [
	[K.CIRCLE, K.PLUS, K.RING, K.CLOVER],
	[K.TRIANGLE, K.PENTAGON, K.HEXAGON],
	[K.SQUARE, K.HEXAGON],
	[K.DIAMOND, K.STAR, K.SEMICIRCLE, K.OCTAGON, K.CLOVER],
]
const COLORS := [Color("#328B72"), Color("#397ABA"), Color("#B76531"), Color("#955694")]


static func name_for(zone: int) -> String:
	match zone:
		Zone.HOME: return Loc.t("住宅区", "Residential")
		Zone.OFFICE: return Loc.t("商业区", "Business")
		Zone.INDUSTRY: return Loc.t("工业区", "Industrial")
		Zone.VISITOR: return Loc.t("旅游区", "Tourism")
	return Loc.t("发展中", "Emerging")


static func detail(zone: int) -> String:
	match zone:
		Zone.HOME: return Loc.t("早间向商圈和工业区送客，傍晚回流。", "Morning commuters return home in the evening.")
		Zone.OFFICE: return Loc.t("工作日吸引通勤，傍晚集中离开。", "Weekday arrivals and evening departures.")
		Zone.INDUSTRY: return Loc.t("早班和夜班各有一波换班客流。", "Shift changes draw early and late riders.")
		Zone.VISITOR: return Loc.t("周末和假期吸引更多游客。", "More visitors on weekends and holidays.")
	return Loc.t("保持通车，开发度达到 20 后形成站区。", "Keep trains running. A district forms at 20.")


## 常规发展局按站点出现顺序解锁地标。实际中心要靠列车服务形成。
static func site(level: LevelData, id: int) -> int:
	if not level.urban:
		return Site.NONE
	if level.campaign:
		return {2: Site.RAIL, 4: Site.NEW_TOWN, 6: Site.CAMPUS, 9: Site.AIRPORT}.get(id, Site.NONE)
	return {5: Site.RAIL, 9: Site.NEW_TOWN, 14: Site.CAMPUS, 21: Site.AIRPORT,
		29: Site.NEW_TOWN, 36: Site.RAIL, 43: Site.CAMPUS, 52: Site.NEW_TOWN}.get(id, Site.NONE)


static func site_name(kind: int) -> String:
	return ["", Loc.t("火车站", "Rail station"), Loc.t("新城区", "New town"),
		Loc.t("大学城", "Campus"), Loc.t("国际机场", "Airport")][kind]


static func site_info(kind: int) -> String:
	return ["", Loc.t("早晚集中接驳城际列车", "Intercity connections at rush hour"),
		Loc.t("早高峰出发，晚高峰回家", "Morning departures, evening returns"),
		Loc.t("开课前到校，下午集中离校", "Morning classes and afternoon departures"),
		Loc.t("全天到发，周末需求更高", "All-day flights, busiest on weekends")][kind]


static func attraction(kind: int, hour: float, weekend: bool, peak: int, outbound: bool) -> float:
	match kind:
		Site.RAIL: return 2.6 if peak != 0 else 1.35
		Site.NEW_TOWN: return 2.75 if peak == (1 if outbound else -1) else 1.0
		Site.CAMPUS:
			var start := 15.0 if outbound else 7.0
			return 3.2 if not weekend and hour >= start and hour < start + 4.0 else 1.15
		Site.AIRPORT: return 2.45 if weekend else 1.7
	return 1.0


static func site_destination(net: MetroNetwork, origin: Station, hour: float, weekend: bool,
		peak: int, rng: RandomNumberGenerator) -> Station:
	if not net.level.urban or net.stations.size() < (3 if net.level.campaign else 6):
		return null
	if rng.randf() > (0.31 if net.level.campaign else 0.19):
		return null
	var weight := 0.0
	var target: Station = null
	for st in net.stations:
		var kind := site(net.level, st.id)
		if st == origin or st.closed or kind == Site.NONE:
			continue
		var draw := attraction(kind, hour, weekend, peak, false)
		weight += draw
		if rng.randf() * weight < draw:
			target = st
	return target


static func _use_for(st: Station, net: MetroNetwork, business_id: int) -> int:
	if st.id == business_id:
		return Zone.OFFICE
	var scores := [0.0, 0.0, 0.0, 0.0]
	for i in LANDMARKS.size():
		if st.shape in LANDMARKS[i]:
			scores[i] += 2.0
	for neighbor in net.stations:
		if neighbor.district < 0 or neighbor == st:
			continue
		var distance := st.pos.distance_to(neighbor.pos)
		if distance < 310.0:
			scores[neighbor.district] += (1.0 - distance / 310.0) * neighbor.development / 68.0
	return scores.find(scores.max())


## 一秒更新一次，使用上一轮上下客计数。持续拥堵时区域增长减慢。
static func grow(net: MetroNetwork, time: float, business_id: int) -> void:
	for st in net.stations:
		var served := 0
		for id in st.line_ids:
			var line := net.line_by_id(id)
			if line != null and line.has_service():
				served += 1
		var rate := 0.09 if st.development < 15.0 else 0.0
		if served > 0:
			rate = 0.44 + 0.17 * mini(3, served)
			if st.last_visit >= 0.0 and time - st.last_visit < 20.0:
				rate += 0.23
			rate += 0.10 * (st.platforms - 1 + st.transfer_level)
			rate += 0.24 * mini(5, st.activity)
			if st.waiting.size() > st.capacity:
				rate *= 0.42
		if st.closed:
			rate = 0.0
		if st.id == business_id:
			rate += 0.4
			st.development = maxf(20.0, st.development)
			st.district = Zone.OFFICE
		st.activity = 0
		st.development = minf(100.0, st.development + rate)
		if st.district < 0 and st.development >= 20.0:
			st.district = _use_for(st, net, business_id)
		# 多线刚开通仍需积累真实停靠。单线新城和交通枢纽的用地随运营分化。
		if net.level.urban and st.development >= 38.0 and st.id != business_id \
				and st.last_visit >= 0.0 and time - st.last_visit < 25.0 and not st.closed:
			if served >= 2:
				st.district = Zone.OFFICE
			elif served == 1 and (site(net.level, st.id) == Site.NEW_TOWN \
					or st.shape in LANDMARKS[Zone.HOME]):
				st.district = Zone.HOME


## 保留随机扩张的空间。站区成熟且有车服务时，按开发度选取新地标的生长中心。
static func anchor(net: MetroNetwork, rng: RandomNumberGenerator) -> Station:
	var choices: Array[Station] = []
	var weights: Array[float] = []
	var total := 0.0
	for st in net.stations:
		if st.district < 0 or st.line_ids.is_empty() or st.overload_timer > 0:
			continue
		var active := 0
		for id in st.line_ids:
			if net.line_by_id(id).has_service():
				active += 1
		if active:
			total += st.development * sqrt(float(active))
			weights.append(total)
			choices.append(st)
	if choices.is_empty() or rng.randf() > 0.58:
		return null
	return choices[mini(weights.bsearch(rng.randf() * total), choices.size() - 1)]


static func local_weights(weights: Dictionary, focus: Station) -> Dictionary:
	var result := weights.duplicate()
	if focus.district >= 0:
		for shape in LANDMARKS[focus.district]:
			if result.has(shape):
				result[shape] *= 1.0 + 1.9 * focus.development / 100.0
	return result


static func origin_factor(st: Station, hour: float, weekend: bool, peak: int) -> float:
	if st.district < 0:
		return 1.0
	var factor := 1.0 + st.development * 0.0035
	match st.district:
		Zone.HOME:
			if peak > 0:
				factor *= 1.36
		Zone.OFFICE:
			if peak < 0:
				factor *= 1.46
		Zone.INDUSTRY:
			if (hour >= 5.0 and hour < 8.0) or (hour >= 21.0 and hour < 24.0):
				factor *= 1.85
		Zone.VISITOR:
			if weekend:
				factor *= 1.65
	return factor


static func destination(net: MetroNetwork, origin: Station, weekend: bool,
		peak: int, rng: RandomNumberGenerator) -> Station:
	if origin.district < 0:
		return null
	var goals := []
	if weekend:
		goals = [Zone.VISITOR]
	elif peak > 0 and origin.district == Zone.HOME:
		goals = [Zone.OFFICE, Zone.INDUSTRY]
	elif (peak < 0 and origin.district == Zone.OFFICE) or origin.district == Zone.INDUSTRY:
		goals = [Zone.HOME]
	if goals.is_empty() or rng.randf() > 0.26:
		return null
	var candidates: Array[Station] = []
	for st in net.stations:
		if st != origin and not st.closed and st.district in goals:
			candidates.append(st)
	if candidates.is_empty():
		return null
	return candidates[rng.randi_range(0, candidates.size() - 1)]
