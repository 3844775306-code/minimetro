class_name ServiceReport
extends RefCounted
## 暂停调度和失败复盘共用一份诊断。只读取现有状态，预测不推进时钟和 RNG。

static func busiest(net: MetroNetwork) -> Station:
	var result: Station
	var pressure := -1.0
	for st in net.stations:
		var load := st.waiting.size() / float(st.capacity) + st.overload_timer / net.level.overload_grace
		if load > pressure:
			result = st
			pressure = load
	return result


static func forecast(sim: Simulation) -> Array[float]:
	var points: Array[float] = []
	for hour in 25:
		points.append(sim.demand_per_minute(float(hour)))
	return points


## 全网只沿有车的线路搜索一次可达区域，避免空线误报为可换乘。
static func served_shapes(net: MetroNetwork, origin: Station) -> Dictionary:
	var queue := [origin]
	var reached := {}
	var lines := {}
	while not queue.is_empty():
		var st: Station = queue.pop_back()
		reached[st.shape] = true
		reached[-2 - st.id] = true
		for id in st.line_ids:
			if lines.has(id):
				continue
			lines[id] = true
			var line := net.line_by_id(id)
			if line == null or not line.has_service():
				continue
			queue.append_array(line.stops)
	return reached


static func inspect(sim: Simulation, station: Station) -> Dictionary:
	var served := served_shapes(sim.network, station)
	var blocked := 0
	var target := -1
	var largest := 0
	var counts := {}
	var specific := {}
	var longest := 0.0
	for p in station.waiting:
		longest = maxf(longest, sim.elapsed - p.queued_at)
		counts[p.target_shape] = int(counts.get(p.target_shape, 0)) + 1
		if p.destination_id >= 0:
			specific[p.destination_id] = int(specific.get(p.destination_id, 0)) + 1
		if not served.has(p.route_key()):
			blocked += 1
		if counts[p.target_shape] > largest:
			largest = counts[p.target_shape]
			target = p.target_shape
	var eta := INF
	var active := 0
	var free := 0
	for id in station.line_ids:
		var line := sim.network.line_by_id(id)
		if line == null or line.stops.size() < 2:
			continue
		for train in line.trains:
			if train.relocating or train.legacy_active or line.skips(train, line.stops.find(station)):
				continue
			active += 1
			free += maxi(0, train.capacity - train.riders.size())
			var d := sim._train_distance_to_station(train, line, station)
			var speed := train.speed_limit() * (sim.level.express_bonus if train.high_speed else 1.0)
			if line.limited(train):
				speed *= MetroLine.LIMITED_SPEED
			# 沿线距离含折返。按巡航速度和剩余停站时间估算，未来上下客可能延长。
			var seconds := d / (speed * 0.82)
			if d > 1.0:
				seconds += maxf(0.0, train.dwell_left)
				seconds += maxf(0.0, speed - train.speed) / (2.0 * Train.ACCEL)
			eta = minf(eta, seconds)
	var cause := "ok"
	if station.line_ids.is_empty():
		cause = "unlinked"
	elif active == 0:
		cause = "idle"
	elif blocked > 0:
		cause = "disconnected"
	elif not station.waiting.is_empty() and (free == 0 or (station.last_full >= 0.0 \
			and sim.elapsed - station.last_full < 18.0)):
		cause = "full"
	elif station.waiting.size() >= station.capacity or longest >= 25.0:
		cause = "interval"
	return {"station": station.id, "cause": cause, "queue": station.waiting.size(),
		"capacity": station.capacity, "peak": station.peak_waiting, "blocked": blocked,
		"target": target, "target_count": largest, "specific": specific, "longest": ceili(longest),
		"trains": active, "eta": -1 if is_inf(eta) else ceili(eta),
		"last_visit": -1 if station.last_visit < 0 else int(sim.elapsed - station.last_visit)}


static func diagnosis(info: Dictionary) -> String:
	match info.get("cause", ""):
		"unlinked": return Loc.t("车站尚未接入线路", "Station not connected")
		"idle": return Loc.t("接入线路暂无运营列车", "No train in service")
		"disconnected": return Loc.t("%d 人的目的地暂时不可达", "%d riders have no route") % info["blocked"]
		"full": return Loc.t("列车运力紧张", "Trains are filling up")
		"interval": return Loc.t("候车积压，班次间隔偏长", "Long gaps between services")
		_: return Loc.t("车站运行平稳", "Service is steady")


static func advice(info: Dictionary) -> String:
	match info.get("cause", ""):
		"unlinked": return Loc.t("把邻近线路拖到这座站，或从这里开一条新线。", "Drag a nearby route here or start a new one.")
		"idle": return Loc.t("将库存列车放到这条线上，或从低负载线路调车。", "Add a train or move one from a quieter line.")
		"disconnected": return Loc.t("让两条有车的线路在同一站换乘，接通缺失的目的地。", "Join staffed routes at a shared station to reach missing destinations.")
		"full": return Loc.t("给途经的列车加挂车厢，或增开一条分流线路。", "Attach a carriage or split demand across two routes.")
		"interval": return Loc.t("缩短线路，或在远离首车的区间增开一列车。", "Shorten the route or space a second train away from the first.")
		_: return Loc.t("留意下一次高峰，给最繁忙的站点预留运力。", "Watch the next peak and reserve capacity for busy stops.")
