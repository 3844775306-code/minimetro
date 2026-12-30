extends RefCounted
## 成绩先对账，再提交原始计数。服务器使用同一套口径重算可接受范围。
const CITIES := ["paper", "london", "paris", "newyork", "berlin", "tokyo",
	"shanghai", "chongqing", "hongkong", "wuhan", "guangzhou", "beijing"]


static func mode_allowed(mode: String) -> bool:
	return mode == "daily" or RunConfig.from_key(mode).key() == mode and not RunConfig.from_key(mode).is_special()


static func result(sim: Simulation, cfg: RunConfig, city: CityMap, run_seed: int,
		day: String, score: int) -> Dictionary:
	if sim == null or cfg == null or city == null or city.is_custom or city.id not in CITIES \
			or not mode_allowed(cfg.key()) or sim.level.city_id != city.id or sim.level.sandbox \
			or sim.mission != null or sim.story != null or sim.level.unlimited or sim.edit_in_progress \
			or sim.level.endless != cfg.endless or sim.is_development() != cfg.is_development() \
			or sim.level.manager_mode != cfg.manager or not is_finite(sim.elapsed) or sim.elapsed <= 0:
		return {}
	if cfg.is_daily():
		if day == "" or GameMode.daily_seed(day) != run_seed or CITIES[GameMode.daily_city_index(day,CITIES.size())] != city.id:
			return {}
	elif day != "":
		return {}
	var net := sim.network
	var riding := 0
	for line in net.lines:
		if line.stops.size() < 2 or net.line_survey(line).blocked_index >= 0:
			return {}
		for train in line.trains:
			riding += train.riders.size()
	var ticks := roundi(sim.elapsed * 60.0)
	var waiting := net.total_waiting()
	var delivered := sim.delivered
	var fares := sim.coins_earned
	var amount := fares if cfg.is_development() else delivered
	var earnings := sim.endless_best_value() if cfg.endless else amount
	if net.lines.size() > sim.level.start_lines or net.available_works().x < 0 or net.available_works().y < 0 \
			or net.stations.size() < 3 or net.stations.size() > sim.level.max_stations \
			or ticks <= 0 or ticks > 2147483647 or sim.ops.generated != waiting + riding + delivered \
			or sim.ops.generated > 4 + ticks / 4 or delivered != sim.score or delivered != sim.ops.trips \
			or delivered < 0 or score < 0 or score != earnings or score > amount:
		return {}
	if cfg.is_development() and (fares < delivered * 2 or fares > delivered * 6):
		return {}
	if not cfg.is_development() and fares != 0:
		return {}
	return {"mode": cfg.key(), "city": city.id, "day": day, "seed": run_seed if cfg.is_daily() else 0,
		"score": score, "ticks": ticks, "generated": sim.ops.generated, "delivered": delivered,
		"riding": riding, "waiting": waiting, "fares": fares, "stations": net.stations.size()}
