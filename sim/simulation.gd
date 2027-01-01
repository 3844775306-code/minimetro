class_name Simulation
extends RefCounted
## 固定步长模拟：1/60s tick 内推进所有逻辑（生成 / 列车 / 上下车 / 溢出 / 周循环）。
## 视图层只做表现，配置全部来自 LevelData。

signal game_over(station: Station)
## 每周结算：cards 为 1~2 张升级卡（Dictionary），week 为第几周。
signal week_completed(cards: Array, week: int)
## 到站送达：一次停靠送走若干乘客（用于飘字与音效）。
signal passengers_delivered(station: Station, count: int)
signal journey_finished(passenger: Passenger, station: Station)
## 站点第一次超过容量（红色计时环出现）。
signal overload_started(station: Station)
signal contract_paid(amount: int)
signal accounts_closed(number: int, cost: int)
signal passenger_boarded(line_id: int)
signal train_deployed(line_id: int)
signal passenger_transferred(station: Station)
signal puzzle_ended(won: bool)

const STEP := 1.0 / 60.0
## 换乘预报定期刷新。当前站上车则取实时车位和载客数。
var _forecast_at := 0.0
## 时间换算：1 现实秒 = 1 游戏小时。
const HOURS_PER_DAY := 24.0

var network: MetroNetwork
var level: LevelData
var spawner: StationSpawner
var routing := Routing.new()
const Districts := preload("res://sim/districts.gd")
const CityDynamics := preload("res://sim/city_dynamics.gd")
var city: CityDynamics
var ops := preload("res://sim/operations.gd").new()
## 开局以来按真实上车起点和最终到达站累计，换乘不重复记出行。
var od := {}
var mission: DispatchPuzzles
const Campaign := preload("res://sim/campaign.gd")
var story: Campaign
var rng: RandomNumberGenerator

## 已过去的游戏小时（= 现实秒数）。
var elapsed: float = 0.0
## 主循环每帧写入当前相机 zoom；-1 表示测试/无相机时按目标值
var current_camera_zoom := -1.0
## 设计分辨率下的屏幕尺寸（用于把 HUD 顶部安全区换算到世界坐标）
var screen_size := Vector2(2400.0, 1200.0)
var paused: bool = false
var auto_spawn: bool = true
var is_over: bool = false
## 活动以模拟秒为准，暂停与倍速沿用同一时钟。
var challenge_limit := 0
var challenge_target := 0

var score: int = 0
var delivered: int = 0

## 周循环状态
var week_index: int = 1
var week_pending: bool = false
var pending_cards: Array[Dictionary] = []
## 本周/本次奖励的标题（无尽模式显示里程碑而不是"第 N 周"）
var pending_reward_title := ""
## 无尽模式：每 30 秒客运量里程碑（每 +10 人触发一次奖励）
const ENDLESS_MILESTONE_STEP := 10.0
var endless_next_milestone := ENDLESS_MILESTONE_STEP
var endless_best_per_30s := 0.0

## 可用库存（从图标拖到地图上使用）
var inventory_trains: int = 0
var inventory_high_speed: int = 0
var inventory_carriages: int = 0
var inventory_interchanges: int = 0

## 发展模式金币（其他模式也会保持 0）
var coins: int = 0
var coins_earned: int = 0
## 拖拽途中暂退的建设款，到松手后再允许用于周结和其他采购。
var reserved_refund := 0
## 商店每种商品的购买次数（用于动态涨价）
var shop_purchases := {}

## 最近送达时间列表（无尽模式评价指标：近 30 秒平均每 5 秒客运量）
var _delivery_times: Array[float] = []
## 金币收入事件（x=时间，y=金额），用于发展+无尽“每30秒金币”指标
var _coin_events: Array[Vector2] = []
var endless_best_coins_per_30s := 0.0

var _accum: float = 0.0
var _station_spawn_timer: float = 0.0
var _passenger_spawn_timer: float = 0.0
## 下一次周结算对应的游戏小时。
var _week_end_hour: float = 0.0
var _train_id: int = 0
## 已经做过"新线自动配车"判定的线路 id
var _auto_lines := {}
## 玩家正在拖拽/编辑线路时，不要立刻剪掉"暂时不足两站"的草稿线。
var edit_in_progress := false
## 教程关闭自动配车，让玩家自己把库存列车拖上线路。
var auto_assign_lines := true


## 只在作者试玩自制关卡时启用。普通对局和验证副本不保留轨迹。
var solution_history: RefCounted
var journal := preload("res://model/construction_log.gd").new()
var milestones := preload("res://sim/milestones.gd").new()


func _init(p_network: MetroNetwork, p_level: LevelData, p_rng: RandomNumberGenerator) -> void:
	network = p_network
	level = p_level
	city = CityDynamics.new(network)
	city.events.enabled = level.mission_id.is_empty() and not level.sandbox
	if level.campaign:
		story = Campaign.new()
	rng = p_rng
	spawner = StationSpawner.new(level, rng)
	_station_spawn_timer = station_interval()
	_passenger_spawn_timer = level.passenger_spawn_start
	_week_end_hour = level.week_seconds
	inventory_trains = level.start_trains
	inventory_high_speed = level.start_express
	inventory_carriages = level.start_carriages
	inventory_interchanges = level.start_interchanges
	coins = maxi(level.start_coins, 0)
	coins_earned = 0
	if level.mission_id != "":
		mission = DispatchPuzzles.new(level.mission_id, level.mission_spec)


func peak_direction() -> int:
	return city.rush(hour_of_day(), is_weekend())


func is_development() -> bool:
	return level != null and level.development_mode


## 发展模式票价：地铁起步价 2 金币，按直线里程每 500px 加 1，最高 6。
func fare_for(passenger: Passenger, station: Station) -> int:
	if not is_development() or passenger == null or station == null:
		return 0
	var fare := 2
	if passenger.origin_pos != Vector2.ZERO:
		fare += clampi(int(floor(passenger.origin_pos.distance_to(station.pos) / 500.0)), 0, 4)
	return clampi(fare, 2, 6)


func _earn_fare(passenger: Passenger, station: Station) -> void:
	if not is_development():
		return
	var fare := fare_for(passenger, station)
	if fare > 0:
		coins += fare
		coins_earned += fare
		_coin_events.append(Vector2(elapsed, float(fare)))
		var cutoff := elapsed - 30.0
		while not _coin_events.is_empty() and _coin_events[0].x < cutoff:
			_coin_events.pop_front()


## 普通送达、旧线收尾和撤线时就近送达统一入账。
func _deliver(passenger: Passenger, station: Station, line_id: int) -> void:
	ops.deliver(passenger, elapsed, line_id, fare_for(passenger, station))
	if is_development() and passenger.origin_pos != Vector2.ZERO:
		var origin := network.station_at(passenger.origin_pos, 1.0)
		if origin != null and origin != station:
			var pair := Vector2i(origin.id, station.id)
			od[pair] = int(od.get(pair, 0)) + 1
	if mission != null:
		mission.refresh(network)
		mission.count_delivery(line_id, passenger, station)
	_earn_fare(passenger, station)
	score += 1
	delivered += 1
	if story != null:
		story.count_delivery(station)
	if is_development():
		journey_finished.emit(passenger, station)
	_delivery_times.append(elapsed)
	while not _delivery_times.is_empty() and _delivery_times[0] < elapsed - 30.0:
		_delivery_times.pop_front()
	if milestones.enabled:
		milestones.deliver(self, passenger, station, line_id)
		milestones.counters["peak"] = maxi(milestones.counters.get("peak", 0), _delivery_times.size())


## 发展模式的轨道资本。每 2.5 公里一金币，桥梁、隧道另计施工费。
func construction_value(survey: TerrainSurvey) -> int:
	if not is_development() or survey == null or not survey.path.is_drawable():
		return 0
	var costs := survey.cost()
	return ceili(survey.path.total_length / 250.0) + costs.x * 2 \
		+ costs.y * (5 if level.city_id == "chongqing" else 3)


func construction_delta(line: MetroLine, plan: TerrainSurvey) -> int:
	if not is_development():
		return 0
	if line == null:
		return construction_value(plan)
	var delta := construction_value(plan) - construction_value(network.line_survey(line))
	return maxi(-line.capital, delta)


func construction_total() -> int:
	var total := 0
	for line in network.lines:
		total += line.capital
	return total


func account_construction(delta: int) -> void:
	if is_development() and delta != 0:
		coins -= delta
		ops.expense("track", delta)


## 预览阶段只报价。松手或真实接站后才更新这条线的资本余额。
func build_track(line: MetroLine, plan: TerrainSurvey) -> bool:
	if line == null or not network.lines.has(line) or plan == null or plan.path == null:
		return false
	var delta := construction_delta(line, plan)
	if delta > coins or not plan.allowed(network.planning_budget(line)):
		return false
	account_construction(delta)
	line.capital += delta
	line.set_routing(plan)
	return true


## 商店当前价格：同一种商品每买一次，基础价 +25%，没有购买上限。
func shop_price(item_id: String) -> int:
	# 材料和施工分开计价。
	return ShopCatalog.price_for(item_id, int(shop_purchases.get(item_id, 0)))


## 商店购买；返回 true 表示扣款并入库成功。没有资源上限，价格随购买次数递增。
func purchase(item_id: String) -> bool:
	if not is_development():
		return false
	if level.campaign and item_id in ["line", "bridge"]:
		return false
	var item := ShopCatalog.get_item(item_id)
	if item.is_empty() or (item_id == "tunnel" and level.mountain_zones.is_empty()):
		return false
	if item_id == "bridge" and level.rivers.is_empty() and level.start_bridges == 0:
		return false
	var price := shop_price(item_id)
	if coins - reserved_refund < price:
		return false
	coins -= price
	ops.expense(item_id, price)
	shop_purchases[item_id] = int(shop_purchases.get(item_id, 0)) + 1
	var kind := String(item["kind"])
	match kind:
		"line":
			level.start_lines += 1
		"train":
			inventory_trains += 1
		"express":
			inventory_high_speed += 1
		"carriage":
			inventory_carriages += 1
		"bridge":
			level.start_bridges += 1
		"tunnel":
			level.start_tunnels += 1
		"interchange":
			inventory_interchanges += 1
		_:
			return false
	return true


## 由主循环每帧调用；speed 为倍速（倍速 = 多跑 tick，而不是放大 delta）。
func advance(frame_delta: float, speed: float = 1.0) -> void:
	if paused or is_over or week_pending or (story != null and story.status != ""):
		return
	_accum += minf(frame_delta, 0.25) * maxf(speed, 0.0)
	var guard := 0
	while _accum >= STEP and guard < 120:
		tick(STEP)
		_accum -= STEP
		guard += 1
		if story != null and story.status != "":
			_accum = 0.0
			break


func tick(dt: float) -> void:
	if is_over or week_pending or (story != null and story.status != ""):
		return
	elapsed += dt
	var incident := city.events.active
	city.events.sync(network, elapsed)
	if story != null and incident != city.events.active:
		_forecast_at = 0.0
	if auto_spawn:
		_update_spawns(dt)
	_auto_assign_new_lines()
	if solution_history != null:
		solution_history.sample(self)
	if is_development():
		_update_peak_service()
	if routing.version != network.version or elapsed >= _forecast_at \
			or routing.repair_line != city.events.repair_line():
		routing.rebuild(network, true, city.events)
		_forecast_at = elapsed + Routing.FORECAST_INTERVAL
	_update_trains(dt)
	if story != null:
		story.ferry(self, dt)
	_update_stations(dt)
	if is_over:
		return
	if challenge_limit > 0 and elapsed + 0.000001 >= challenge_limit:
		is_over = true
		elapsed = float(challenge_limit)
		game_over.emit(null)
		return
	if mission != null:
		mission.tick(self, dt)
		if mission.won or mission.timed_out:
			is_over = true
			puzzle_ended.emit(mission.won)
		return
	if is_development():
		if elapsed - ops.last_sample >= 0.9999:
			var opening := city.events.business_id if city.events.enabled else -1
			Districts.grow(network, elapsed, opening)
		ops.sample(network, elapsed)
		var bonus := ops.award_due()
		if bonus > 0:
			coins += bonus
			contract_paid.emit(bonus)
	if level.sandbox:
		return
	_update_week()
	if story != null:
		story.tick(self)
	if level.endless:
		if is_development():
			endless_best_coins_per_30s = maxf(endless_best_coins_per_30s,
				recent_coins_per_30s())
		else:
			endless_best_per_30s = maxf(endless_best_per_30s,
				recent_throughput_per_30s())


## 当前游戏时刻（0~24 小时）。
func hour_of_day() -> float:
	return fmod(level.start_hour + elapsed, HOURS_PER_DAY)


## 1/60 秒恰好是一游戏分钟。消除连续累加引起的 23:59 / 00:00 偏差。
func clock_text(hours_ahead := 0) -> String:
	var minutes := (floori(hour_of_day() * 60.0 + 0.00001) + hours_ahead * 60) % 1440
	return "%02d:%02d" % [minutes / 60, minutes % 60]


## 白天 06:00~18:00；其余为夜晚（给 HUD 的时钟用）。
func is_night() -> bool:
	return night_strength(hour_of_day()) >= 0.5


## 夜色浓度：18:00~20:00 渐入、05:00~07:00 渐出，其余夜晚为 1、白天为 0。
static func night_strength(hour: float) -> float:
	var h := fmod(hour, 24.0)
	if h >= 20.0 or h < 5.0:
		return 1.0
	if h >= 18.0:
		return (h - 18.0) / 2.0
	if h < 7.0:
		return (7.0 - h) / 2.0
	return 0.0


func hour_12() -> int:
	var h := int(floor(hour_of_day() + 0.0001)) % 24
	h = h % 12
	return 12 if h == 0 else h


func is_pm() -> bool:
	return hour_of_day() >= 12.0


func day_index() -> int:
	return int(floor(elapsed / HOURS_PER_DAY + 0.0001))


## 星期几（第 0 天 = 周一）。
func weekday_name() -> String:
	var zh := ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
	var en := ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
	var index := day_index() % 7
	return Loc.t(zh[index], en[index])


func is_weekend() -> bool:
	return (day_index() % 7) >= 5


# ---------------------------------------------------------------------------
# 城镇发展：车站类型解锁、数量增长、相机拉远
# ---------------------------------------------------------------------------

## 0=村庄 1=小镇 2=城市 3=大都市 4=都会
func development_stage() -> int:
	var count := network.stations.size()
	if count < 8:
		return 0
	if count < 14:
		return 1
	if count < 20:
		return 2
	if count < 28:
		return 3
	return 4


func stage_name() -> String:
	match development_stage():
		0:
			return Loc.t("村庄", "Village")
		1:
			return Loc.t("小镇", "Town")
		2:
			return Loc.t("城市", "City")
		3:
			return Loc.t("大都市", "Metropolis")
		_:
			return Loc.t("都会", "Cosmopolis")


## 当前阶段允许出现的车站形状与权重：
## 开局固定为居民区/车站/商务区三种基础地标，之后逐步解锁其余 9 种。
func station_shape_weights() -> Dictionary:
	var stage := development_stage()
	var weights := {
		Shape.Kind.CIRCLE: 6.0,
		Shape.Kind.SQUARE: 4.0,
		Shape.Kind.TRIANGLE: 3.0,
	}
	if stage >= 1:
		weights[Shape.Kind.PENTAGON] = 1.2
		weights[Shape.Kind.PLUS] = 1.2
	if stage >= 2:
		weights[Shape.Kind.STAR] = 1.0
		weights[Shape.Kind.HEXAGON] = 1.2
	if stage >= 3:
		weights[Shape.Kind.DIAMOND] = 1.4
		weights[Shape.Kind.SEMICIRCLE] = 1.0
		weights[Shape.Kind.OCTAGON] = 1.0
	if stage >= 4:
		weights[Shape.Kind.RING] = 1.0
		weights[Shape.Kind.CLOVER] = 0.8
	return weights


## 城镇越大，新车站出现得越快。
func station_interval() -> float:
	var factors := [1.5, 1.25, 1.1, 0.95, 0.8]
	return level.station_spawn_interval * float(factors[development_stage()])


## 相机拉远进度：0=开局（较近），1=最远（看到完整 2400×1200 地图）。
func camera_progress() -> float:
	return clampf((float(network.stations.size()) - 3.0) / 32.0, 0.0, 1.0)


## 相机目标缩放：开局 2.0（近看城镇中央），城镇发展后回到 1.0（地图铺满窗口）。
func camera_zoom_target() -> float:
	if level.manager_mode or level.campaign:
		return 1.0
	return lerpf(2.0, 1.0, camera_progress())


## 拐点可超出开局近景。按路网版本重算可见范围，避免相机因移动鼠标来回缩放。
## 只改变取景，站点增长和其他基于车站数的规则照常推进。
var _framed_version := -1
var _detour_zoom := 2.0


func framed_zoom_target() -> float:
	var base := camera_zoom_target()
	if base <= 1.0:
		return base
	if _framed_version != network.version:
		_framed_version = network.version
		_detour_zoom = 2.0
		var half := level.world_size * 0.5
		for line in network.lines:
			for bends: PackedVector2Array in line.detours.values():
				for point in bends:
					var extent := (point - half).abs()
					var horizontal := (half.x - 42.0) / maxf(1.0, extent.x)
					var vertical := (half.y - 110.0) / maxf(1.0, extent.y)
					_detour_zoom = minf(_detour_zoom, minf(horizontal, vertical))
	return clampf(_detour_zoom, 1.0, base)


## 无尽模式指标：最近 30 秒送达的乘客总量（人 / 30 秒）。
func recent_throughput_per_30s() -> float:
	var cutoff := elapsed - 30.0
	var count := 0
	for t in _delivery_times:
		if t >= cutoff:
			count += 1
	return float(count)


## 发展模式近 30 秒赚到的金币。
func recent_coins_per_30s() -> float:
	var cutoff := elapsed - 30.0
	var total := 0.0
	for event in _coin_events:
		if event.x >= cutoff:
			total += event.y
	return total


## 无尽轴当前使用的评价指标：经典看客运量，发展看金币。
func recent_endless_metric() -> float:
	return recent_coins_per_30s() if is_development() else recent_throughput_per_30s()


func endless_best_value() -> int:
	return int(floor(endless_best_coins_per_30s if is_development()
		else endless_best_per_30s))


func endless_best() -> int:
	return int(floor(endless_best_per_30s))


## 当前相机可见的世界范围（用于只生成屏幕内的新车站）。
func visible_world_rect() -> Rect2:
	var zoom := maxf(current_camera_zoom if current_camera_zoom > 0.0
		else camera_zoom_target(), 0.01)
	var view_size := level.world_size / zoom
	var centered := Rect2(level.world_size * 0.5 - view_size * 0.5, view_size)
	return centered.intersection(Rect2(Vector2.ZERO, level.world_size))


## 实际用于生成车站的世界矩形：相机可见范围 + 避开顶部 HUD 安全区。
func spawn_world_rect() -> Rect2:
	# 镜头为绕行拉远时，不能在原本尚未开放的地带提前生成新站。
	var zoom := maxf(current_camera_zoom, camera_zoom_target())
	var size := level.world_size / zoom
	var rect := Rect2((level.world_size - size) * 0.5, size)
	# 离屏幕左右/底部边缘再留一段，避免新站贴在地图/屏幕边上
	var inset_x := minf(rect.size.x * 0.35, 140.0 / zoom)
	var inset_y := minf(rect.size.y * 0.30, 90.0 / zoom)
	rect.position += Vector2(inset_x, inset_y)
	rect.size -= Vector2(inset_x * 2.0, inset_y * 2.0)
	rect.size = Vector2(maxf(rect.size.x, 0.0), maxf(rect.size.y, 0.0))
	# 屏幕 y=220 以上是顶部 HUD；换到世界坐标后作为生成下界
	var safe_top := level.world_size.y * 0.5 + (220.0 - screen_size.y * 0.5) / zoom
	var bottom := rect.end.y
	var top := clampf(safe_top, rect.position.y, bottom)
	return Rect2(Vector2(rect.position.x, top), Vector2(rect.size.x, maxf(0.0, bottom - top)))


## 高斯型"时段热度"（小时, 中心, 宽度）。
func _bell(hour: float, center: float, width: float) -> float:
	var delta := (hour - center) / maxf(width, 0.1)
	return exp(-delta * delta)


## 某个地标类型的"出门/来客"活跃度（0.05~2.5），早晚高峰明显。
func origin_activity(kind: int) -> float:
	var h := hour_of_day()
	var weekend := 1.0 if is_weekend() else 0.0
	var night := 1.0 if (h < 5.5 or h >= 22.0) else 0.0
	var morning := _bell(h, 7.5, 1.7)
	var evening := _bell(h, 18.0, 1.9)
	var midday := _bell(h, 13.0, 3.5)
	var value := 0.0
	match kind:
		Shape.Kind.CIRCLE:
			value = 0.55 + 1.6 * morning + 0.7 * evening - 0.25 * night
		Shape.Kind.SQUARE:
			value = 0.9 + 0.5 * morning + 0.5 * evening + 0.25 * midday - 0.2 * night
		Shape.Kind.TRIANGLE:
			value = 0.45 + 0.6 * midday + 1.5 * evening - 0.25 * night
		Shape.Kind.PLUS:
			value = 0.35 + 0.6 * midday + 0.3 * evening - 0.2 * night
		Shape.Kind.DIAMOND:
			value = 0.4 + 0.8 * midday + 1.2 * weekend - 0.2 * night
		Shape.Kind.STAR:
			value = 0.5 + 0.9 * midday + 1.0 * weekend - 0.2 * night
		Shape.Kind.PENTAGON:
			value = 0.6 + 0.4 * morning + 0.5 * midday - 0.2 * night - 0.3 * weekend
		Shape.Kind.HEXAGON:
			value = 0.45 + 1.1 * morning + 0.6 * midday - 0.2 * night - 0.2 * weekend
		Shape.Kind.OCTAGON:
			value = 0.35 + 1.2 * evening + 0.7 * weekend - 0.1 * night
		Shape.Kind.RING:
			value = 0.45 + 0.9 * midday + 0.7 * weekend - 0.2 * night
		Shape.Kind.SEMICIRCLE:
			value = 0.4 + 0.8 * midday + 0.5 * weekend - 0.2 * night
		Shape.Kind.CLOVER:
			value = 0.4 + 0.7 * midday + 0.6 * weekend - 0.2 * night
	return maxf(value, 0.05)


## 目的地的"吸引力"：不同地标在不同时段更值得去。
func _target_attraction(kind: int) -> float:
	var h := hour_of_day()
	var weekend := 1.0 if is_weekend() else 0.0
	var night := 1.0 if (h < 5.5 or h >= 22.0) else 0.0
	var morning := _bell(h, 7.5, 1.7)
	var evening := _bell(h, 18.0, 1.9)
	var midday := _bell(h, 13.0, 3.5)
	var value := 0.5
	match kind:
		Shape.Kind.CIRCLE:
			value = 0.5 + 0.9 * evening + 0.2 * midday
		Shape.Kind.SQUARE:
			value = 0.9 + 0.2 * morning + 0.2 * evening
		Shape.Kind.TRIANGLE:
			value = 0.5 + 1.3 * morning + 0.3 * midday
		Shape.Kind.PLUS:
			value = 0.7 + 0.4 * midday
		Shape.Kind.DIAMOND:
			value = 0.5 + 0.7 * midday + 0.9 * weekend - 0.3 * night
		Shape.Kind.STAR:
			value = 0.6 + 0.7 * midday + 0.8 * weekend - 0.3 * night
		Shape.Kind.PENTAGON:
			value = 0.6 + 0.5 * midday - 0.3 * weekend
		Shape.Kind.HEXAGON:
			value = 0.5 + 1.0 * morning + 0.5 * midday - 0.3 * weekend
		Shape.Kind.OCTAGON:
			value = 0.4 + 1.1 * evening + 0.8 * weekend - 0.2 * night
		Shape.Kind.RING:
			value = 0.6 + 0.7 * midday + 0.8 * weekend - 0.2 * night
		Shape.Kind.SEMICIRCLE:
			value = 0.6 + 0.6 * midday + 0.6 * weekend - 0.2 * night
		Shape.Kind.CLOVER:
			value = 0.55 + 0.5 * midday + 0.7 * weekend - 0.2 * night
	return maxf(value, 0.05)


## 各"起点地标"对各"目的地地标"的基础偏好（现实生活里的出行倾向）。
func _role_affinity() -> Dictionary:
	return {
		"residential": {
			"business": 1.0, "transit": 1.0, "hospital": 0.5, "university": 0.5,
			"park": 0.5, "museum": 0.4, "garden": 0.4, "stadium": 0.3,
			"civic": 0.25, "resort": 0.3, "landmark": 0.4, "residential": 0.2,
		},
		"transit": {
			"residential": 1.0, "business": 0.8, "university": 0.5, "stadium": 0.5,
			"park": 0.4, "museum": 0.4, "garden": 0.3, "hospital": 0.4,
			"civic": 0.3, "resort": 0.5, "landmark": 0.5, "transit": 0.2,
		},
		"business": {
			"residential": 1.0, "transit": 1.0, "hospital": 0.3, "university": 0.3,
			"civic": 0.5, "stadium": 0.4, "museum": 0.4, "park": 0.35,
			"garden": 0.3, "resort": 0.3, "landmark": 0.4, "business": 0.2,
		},
		"hospital": {
			"residential": 1.0, "transit": 0.7, "park": 0.5, "garden": 0.4,
			"museum": 0.3, "university": 0.3, "hospital": 0.2, "civic": 0.3,
			"business": 0.25, "resort": 0.2, "landmark": 0.3,
		},
		"resort": {
			"transit": 1.0, "landmark": 0.8, "park": 0.6, "stadium": 0.4,
			"garden": 0.5, "museum": 0.5, "residential": 0.5, "business": 0.3,
			"hospital": 0.2, "resort": 0.2,
		},
		"landmark": {
			"transit": 1.0, "resort": 0.7, "park": 0.6, "museum": 0.6,
			"garden": 0.5, "residential": 0.5, "business": 0.35, "hospital": 0.2,
			"stadium": 0.4,
		},
		"university": {
			"transit": 1.0, "park": 0.5, "museum": 0.5, "garden": 0.4,
			"residential": 0.5, "business": 0.3, "stadium": 0.4, "civic": 0.25,
			"hospital": 0.2, "resort": 0.3, "landmark": 0.4, "university": 0.2,
		},
		"civic": {
			"transit": 1.0, "museum": 0.5, "park": 0.4, "residential": 0.4,
			"business": 0.5, "hospital": 0.3, "university": 0.3, "stadium": 0.3,
			"garden": 0.35, "landmark": 0.4, "resort": 0.3,
		},
		"stadium": {
			"transit": 1.0, "residential": 0.4, "park": 0.4, "business": 0.35,
			"hospital": 0.2, "university": 0.3, "museum": 0.3, "garden": 0.3,
			"stadium": 0.2, "resort": 0.3, "landmark": 0.4,
		},
		"park": {
			"transit": 1.0, "residential": 0.6, "museum": 0.5, "garden": 0.5,
			"university": 0.4, "business": 0.3, "hospital": 0.25, "stadium": 0.3,
			"landmark": 0.4, "resort": 0.4, "park": 0.2,
		},
		"museum": {
			"transit": 1.0, "park": 0.5, "garden": 0.5, "residential": 0.5,
			"university": 0.4, "business": 0.35, "hospital": 0.2, "landmark": 0.4,
			"stadium": 0.25, "museum": 0.2,
		},
		"garden": {
			"transit": 1.0, "park": 0.7, "museum": 0.5, "residential": 0.4,
			"university": 0.35, "hospital": 0.2, "business": 0.2, "stadium": 0.25,
			"landmark": 0.4, "resort": 0.3, "garden": 0.2,
		},
	}


## 某地标类型的乘客"想去哪"：目的地吸引力 × 起点地标的出行偏好。
func destination_weights(origin_shape: int) -> Dictionary:
	var affinity: Dictionary = _role_affinity().get(Shape.landmark_role(origin_shape), {})
	var weights := {}
	for kind in [
		Shape.Kind.CIRCLE, Shape.Kind.SQUARE, Shape.Kind.TRIANGLE,
		Shape.Kind.PLUS, Shape.Kind.DIAMOND, Shape.Kind.STAR,
		Shape.Kind.PENTAGON, Shape.Kind.HEXAGON, Shape.Kind.OCTAGON,
		Shape.Kind.RING, Shape.Kind.SEMICIRCLE, Shape.Kind.CLOVER,
	]:
		var target_role := Shape.landmark_role(kind)
		var base := float(affinity.get(target_role, 0.25))
		weights[kind] = maxf(0.01, base * _target_attraction(kind))
	if weights.has(origin_shape):
		weights[origin_shape] = 0.0
	return weights


func total_trains_owned() -> int:
	return inventory_trains + inventory_high_speed + network.train_count()


func total_carriages_owned() -> int:
	return inventory_carriages + network.total_carriages()


func total_interchanges_owned() -> int:
	var upgraded := 0
	for st in network.stations:
		if st.is_hub():
			upgraded += 1
	return inventory_interchanges + upgraded


# ---------------------------------------------------------------------------
# 周循环 / 升级
# ---------------------------------------------------------------------------

func _update_week() -> void:
	var at_boundary := elapsed + 0.000001 >= _week_end_hour
	if level.development_mode:
		if at_boundary:
			var paid := ops.close_week(coins - reserved_refund)
			coins -= paid
			_week_end_hour += maxf(level.week_seconds, 1.0)
			week_index += 1
			accounts_closed.emit(week_index - 1, paid)
		return
	if at_boundary:
		ops.close_week(0)
	if level.endless:
		if at_boundary:
			_week_end_hour += maxf(level.week_seconds, 1.0)
		_update_endless_milestones()
		return
	if not at_boundary:
		return
	_week_end_hour += level.week_seconds
	pending_reward_title = ""
	var cards := _roll_cards()
	if cards.is_empty():
		# 所有资源都满了：跳过这一周
		week_index += 1
		return
	week_pending = true
	pending_cards.clear()
	for card in cards:
		pending_cards.append(card)
	week_completed.emit(pending_cards, week_index)


## 无尽模式：不再按日期/周结算，达到每 30 秒客运量里程碑时给一次升级。
func _update_endless_milestones() -> void:
	var metric := recent_throughput_per_30s()
	endless_best_per_30s = maxf(endless_best_per_30s, metric)
	if metric + 0.001 < endless_next_milestone:
		return
	var hit := int(endless_next_milestone)
	while endless_next_milestone <= metric + 0.001:
		endless_next_milestone += ENDLESS_MILESTONE_STEP
	var cards := _roll_cards()
	if cards.is_empty():
		return
	pending_reward_title = Loc.t("每 30 秒 %d 人里程碑 · 选择升级",
		"%d per 30s milestone · choose an upgrade") % hit
	week_pending = true
	pending_cards.clear()
	for card in cards:
		pending_cards.append(card)
	week_completed.emit(pending_cards, hit)


## 教程用：主动开启一次周升级选择，复用正式周结算的卡片与 HUD 流程。
func offer_week_reward(reward_title: String = "") -> bool:
	if is_development() or week_pending:
		return false
	var cards := _roll_cards()
	if cards.is_empty():
		return false
	pending_cards.clear()
	for card in cards:
		pending_cards.append(card)
	pending_reward_title = reward_title if reward_title != "" \
		else Loc.t("教程 · 选择一张升级卡", "Tutorial · choose an upgrade")
	week_pending = true
	week_completed.emit(pending_cards, week_index)
	return true


## 选择本周末的升级卡（暂停状态下由 UI 调用）。
## 列车/车厢/换乘中心都只是入库，玩家之后从 HUD 图标拖到地图上使用。
func choose_upgrade(index: int) -> void:
	if not week_pending:
		return
	if index < 0 or index >= pending_cards.size():
		return
	var card_id := String(pending_cards[index]["id"])
	pending_cards = []
	apply_upgrade(card_id)
	_finish_week()


func _finish_week() -> void:
	week_pending = false
	pending_cards = []
	pending_reward_title = ""
	week_index += 1
	_accum = 0.0


## 直接应用一张升级卡（测试 / 调试也走这里）。
func apply_upgrade(card_id: String) -> void:
	match card_id:
		"line":
			level.start_lines = mini(level.start_lines + 1, level.max_lines)
			# 选线路奖励时附赠 1 列车（入库后拖到线路上使用）
			inventory_trains += 1
		"train":
			inventory_trains += 1
		"express":
			inventory_high_speed += 1
		"carriage":
			inventory_carriages += 1
		"bridge":
			level.start_bridges = mini(level.start_bridges + 1, level.max_bridges)
		"tunnel":
			if not level.mountain_zones.is_empty():
				level.start_tunnels = mini(level.start_tunnels + 1, level.max_tunnels)
		"interchange":
			inventory_interchanges += 1
		_:
			push_warning("未知的升级卡: " + card_id)


## 从库存拖一辆列车到线路上的任意位置；high_speed=true 时放入新干线。
func place_train(line: MetroLine, pos: Vector2, high_speed: bool = false) -> bool:
	if line == null:
		return false
	if high_speed:
		if inventory_high_speed <= 0:
			return false
	else:
		if inventory_trains <= 0:
			return false
	if line.stops.size() < 2 or not line.geometry.is_drawable():
		return false
	if high_speed:
		if not level.unlimited:
			inventory_high_speed -= 1
	else:
		if not level.unlimited:
			inventory_trains -= 1
	_spawn_train_at(line, pos, high_speed)
	return true


## 从库存拖一节车厢：挂到光标附近（或目标线路上）的列车上。
func place_carriage(pos: Vector2) -> bool:
	if inventory_carriages <= 0:
		return false
	var train := _train_near(pos)
	if train == null:
		return false
	if train.carriages >= level.max_carriages:
		return false
	if not level.unlimited:
		inventory_carriages -= 1
	train.carriages += 1
	if solution_history != null:
		solution_history.mark()
	train.refresh_capacity()
	routing.version = -1
	return true


func upgrade_station(station: Station, item: String) -> bool:
	if not is_development() or station == null or not network.stations.has(station):
		return false
	var price := station.upgrade_price(item)
	if price <= 0 or price > coins - reserved_refund:
		return false
	match item:
		"platform": station.platforms += 1
		"transfer": station.transfer_level += 1
		"capacity":
			station.expansions += 1
			station.capacity += 4
	coins -= price
	ops.expense("station", price)
	routing.version = -1
	return true


## 换乘中心额外增加 6 个候车位，保留玩家已扩建的候车厅。
func place_interchange(station: Station) -> bool:
	if inventory_interchanges <= 0 or station == null:
		return false
	if station.is_hub():
		return false
	if not level.unlimited:
		inventory_interchanges -= 1
	station.capacity += 6
	if solution_history != null:
		solution_history.mark()
	routing.version = -1
	return true


## 光标附近最近的一列车（先看列车位置，其次看所在线路）。
func _train_near(pos: Vector2) -> Train:
	var best: Train = null
	var best_dist := 56.0
	for line in network.lines:
		if not line.geometry.is_drawable():
			continue
		for train in line.trains:
			var d := train.visible_track(line).sample(train.dist).origin.distance_to(pos)
			if d < best_dist:
				best_dist = d
				best = train
	if best != null:
		return best
	var line := nearest_line(pos)
	if line == null:
		return null
	best = null
	best_dist = INF
	for train in line.trains:
		var d := train.visible_track(line).sample(train.dist).origin.distance_to(pos)
		if d < best_dist:
			best_dist = d
			best = train
	return best


## 距离 pos 最近、且在拾取半径内的线路（供拖放资源用）。
func nearest_line(pos: Vector2, max_dist: float = 24.0) -> MetroLine:
	var best: MetroLine = null
	var best_dist := max_dist
	for line in network.lines:
		if line.stops.size() < 2 or not line.geometry.is_drawable():
			continue
		var offset := line.geometry.track().nearest_distance(pos)
		var d := line.geometry.track().sample(offset).origin.distance_to(pos)
		if d < best_dist:
			best_dist = d
			best = line
	return best


## 把列车放到线路上的任意弧长位置；车头朝向距离最近的站台。
func _place_train_at(train: Train, line: MetroLine, pos: Vector2) -> void:
	train.deployment = pos
	train.place_on_line(line, pos)


func _roll_cards() -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	if level.start_lines < level.max_lines:
		var line_card := UpgradeCards.get_card("line").duplicate()
		line_card["weight"] = line_reward_weight()
		pool.append(line_card)
	if total_trains_owned() < level.max_trains:
		pool.append(UpgradeCards.get_card("train"))
		pool.append(UpgradeCards.get_card("express"))
	if total_carriages_owned() < level.max_carriages * 3:
		pool.append(UpgradeCards.get_card("carriage"))
	if not level.rivers.is_empty() and level.start_bridges < level.max_bridges:
		pool.append(UpgradeCards.get_card("bridge"))
	if not level.mountain_zones.is_empty() and level.start_tunnels < level.max_tunnels:
		pool.append(UpgradeCards.get_card("tunnel"))
	if total_interchanges_owned() < level.max_interchanges and _interchange_station() != null:
		pool.append(UpgradeCards.get_card("interchange"))

	var picked: Array[Dictionary] = []
	while picked.size() < 2 and not pool.is_empty():
		var index := _weighted_pick(pool)
		if index < 0:
			break
		picked.append(pool[index])
		pool.remove_at(index)
	return picked


## 前几周线路奖励权重最高，之后逐渐回落到普通权重。
func line_reward_weight() -> float:
	return maxf(3.0, 12.0 - float(maxi(week_index, 1) - 1) * 2.5)


## 容量 6 的车站（换乘中心的目标）。
func _interchange_station() -> Station:
	for st in network.stations:
		if not st.is_hub():
			return st
	return null


func _weighted_pick(pool: Array[Dictionary]) -> int:
	var total := 0.0
	for card in pool:
		total += float(card["weight"])
	if total <= 0.0:
		return -1
	var r := rng.randf() * total
	for i in pool.size():
		r -= float(pool[i]["weight"])
		if r <= 0.0:
			return i
	return pool.size() - 1


# ---------------------------------------------------------------------------
# 生成
# ---------------------------------------------------------------------------

func _update_spawns(dt: float) -> void:
	if not level.no_station_spawn:
		_station_spawn_timer -= dt
		if _station_spawn_timer <= 0.0:
			_station_spawn_timer = station_interval()
			spawner.spawn_rect = spawn_world_rect()
			var anchor := Districts.anchor(network, rng) if is_development() else null
			var opened := spawner.try_spawn(network, station_shape_weights(), anchor)
			if opened != null:
				opened.opened_at = elapsed

	if network.stations.is_empty() or (level.sandbox and level.sandbox_flow == 0):
		return
	_passenger_spawn_timer -= dt
	if _passenger_spawn_timer > 0.0:
		return
	_passenger_spawn_timer = _passenger_interval()
	_spawn_passenger()


func _passenger_interval() -> float:
	return 60.0 / maxf(demand_per_minute(), 0.000001)


## 预测使用与实际发客相同的函数，只固定当前站数，不消耗任何随机数。
func demand_per_minute(seconds_ahead: float = 0.0) -> float:
	if level.sandbox:
		return level.sandbox_flow
	var time := elapsed + seconds_ahead
	var t := clampf(time / maxf(level.passenger_ramp_seconds, 1.0), 0.0, 1.0)
	var rate := 60.0 / maxf(lerpf(level.passenger_spawn_start, level.passenger_spawn_end, t), 0.1)
	if level.mission_id != "":
		return rate
	var count := float(network.stations.size())
	# 城市在第 420 秒之后仍会扩张。管理开局有 40 站，先给玩家一段布线时间。
	var growth := 0.10 * smoothstep(3.0, 19.0, count) + 0.54 * smoothstep(18.0, 60.0, count)
	if level.manager_mode:
		growth *= smoothstep(0.0, 210.0, time)
	var hour := fposmod(level.start_hour + time, HOURS_PER_DAY)
	var weekend := int(floor(time / HOURS_PER_DAY)) % 7 >= 5
	var tide := demand_tide(hour, weekend)
	return rate * (1.0 + growth) * level.demand_scale * tide * (1.0 if level.campaign else city.events.demand_factor(time))


func demand_tide(hour: float, weekend: bool) -> float:
	var rush := _bell(hour, 8.0, 2.0) + _bell(hour, 18.0, 2.2)
	var night := _bell(hour, 2.5, 3.6) + _bell(hour, 26.5, 3.6)
	if weekend:
		return level.weekend_scale * (0.93 + 0.20 * _bell(hour, 14.0, 4.0) - 0.16 * night)
	return 1.0 + level.rush_strength * (rush - 0.16) - 0.18 * night


## 换乘本身已经带来客流。新客主要看地标，不再按每接一条线翻倍。
func origin_weight(station: Station) -> float:
	if station.closed:
		return 0.0
	var links := station.line_ids.size()
	var access := 0.66 if links == 0 else 1.0 + 0.05 * float(mini(links - 1, 3))
	access *= lerpf(0.28, 1.0, smoothstep(0.0, 54.0, elapsed - station.opened_at))
	var peak := peak_direction()
	if is_development():
		access *= Districts.origin_factor(station, hour_of_day(), is_weekend(), peak)
	if level.urban:
		access *= Districts.attraction(Districts.site(level, station.id), hour_of_day(), is_weekend(), peak, true)
	return access * origin_activity(station.shape) * city.origin_factor(station, peak)


## 按"地标活跃度"选起点，再按该地标类型在当前时段的出行规律选目的地：
## 居民区早高峰去商务区/车站，商务区晚高峰回居民区，周末更多去度假区/景点。
func _spawn_passenger() -> void:
	var stations := network.stations
	if stations.size() < 2:
		return
	var station_weights: Array[float] = []
	var total := 0.0
	for st in stations:
		var weight := origin_weight(st)
		station_weights.append(weight)
		total += weight
	if total <= 0.0:
		return
	var r := rng.randf() * total
	var chosen: Station = stations[0]
	for i in stations.size():
		r -= station_weights[i]
		if r <= 0.0:
			chosen = stations[i]
			break

	var exact := Districts.site_destination(network, chosen, hour_of_day(), is_weekend(), peak_direction(), rng)
	if exact == null:
		exact = city.destination(chosen, peak_direction(), rng)
	if exact != null and exact.closed:
		exact = null
	if exact == null and is_development():
		exact = Districts.destination(network, chosen, is_weekend(), peak_direction(), rng)
	if exact != null:
		var traveler := Passenger.new(exact.shape, elapsed, chosen.pos)
		traveler.destination_id = exact.id
		chosen.waiting.append(traveler)
		ops.generated += 1
		return

	var counts := {}
	for st in stations:
		if not st.closed:
			counts[st.shape] = int(counts.get(st.shape, 0)) + 1
	var destination := destination_weights(chosen.shape)
	var shapes: Array[int] = []
	var shape_weights: Array[float] = []
	var weight_total := 0.0
	for raw_shape in destination.keys():
		var shape := int(raw_shape)
		if shape == chosen.shape or not counts.has(shape):
			continue
		var weight := maxf(0.0, float(destination[raw_shape]))
		if weight <= 0.0:
			continue
		shapes.append(shape)
		shape_weights.append(weight)
		weight_total += weight
	if weight_total <= 0.0:
		# 兜底：目的地类型尚未在城镇出现时，按现有形状数量加权
		for raw_shape in counts.keys():
			var shape := int(raw_shape)
			if shape == chosen.shape:
				continue
			shapes.append(shape)
			shape_weights.append(float(counts[shape]))
			weight_total += float(counts[shape])
	if weight_total <= 0.0:
		return
	var pick := rng.randf() * weight_total
	for i in shapes.size():
		pick -= shape_weights[i]
		if pick <= 0.0:
			chosen.waiting.append(Passenger.new(shapes[i], elapsed, chosen.pos))
			ops.generated += 1
			return


# ---------------------------------------------------------------------------
# 列车
# ---------------------------------------------------------------------------

## 只有"新开的线路"才会自动配 1 列车（且库存里还有车）；其余都要玩家手动拖。
func _auto_assign_new_lines() -> void:
	if not auto_assign_lines:
		return
	# 清理已经删除的线路标记
	var live := {}
	for line in network.lines:
		live[line.id] = true
	for id in _auto_lines.keys().duplicate():
		if not live.has(id):
			_auto_lines.erase(id)
	var _invalid_lines: Array[MetroLine] = []
	for line in network.lines:
		if line.stops.size() < 2 or not line.geometry.is_drawable():
			_drop_trains(line)
			if not edit_in_progress:
				_invalid_lines.append(line)
			continue
		if _auto_lines.has(line.id):
			continue
		_auto_lines[line.id] = true
		if inventory_trains > 0:
			if not level.unlimited:
				inventory_trains -= 1
			_spawn_train_at(line, line.stops[0].pos)
	# 编辑手势结束后，失效线路自动取消并释放颜色
	for line in _invalid_lines:
		_auto_lines.erase(line.id)
		network.remove_line(line)


const Schedule := preload("res://sim/schedule.gd")


func set_section(line: MetroLine, train: Train, start: Station = null, end: Station = null) -> bool:
	if line == null or train == null or not line.trains.has(train):
		return false
	var spec := Schedule.read(line)
	if not spec.sections.has(train.id):
		return false
	var span := Train.FULL
	if start != null or end != null:
		if not line.stops.has(start) or not line.stops.has(end) or line.index_of(start) >= line.index_of(end):
			return false
		if start != line.stops[0] or end != line.stops[-1]:
			span = Vector2i(start.id, end.id)
	spec.sections[train.id] = span
	return Schedule.apply(self, spec)


func set_service(line: MetroLine, pattern: String) -> bool:
	if not is_development() or line == null or not network.lines.has(line) or pattern not in MetroLine.SERVICES:
		return false
	line.service = pattern
	routing.version = -1
	return true


func toggle_skip(line: MetroLine, station: Station) -> bool:
	if not is_development() or line == null or not network.lines.has(line) or not line.can_skip(station):
		return false
	var i := line.skip_ids.find(station.id)
	if i < 0:
		line.skip_ids.append(station.id)
	else:
		line.skip_ids.remove_at(i)
	return set_service(line, "custom")


func set_peak_service(line: MetroLine, value: bool) -> bool:
	if not is_development() or line == null or not network.lines.has(line):
		return false
	line.peak_enabled = value
	if not value:
		line.tide = 0
		if Schedule.sync_priority(line, 0):
			routing.version = -1
	return true


func _update_peak_service() -> void:
	var peak := peak_direction()
	for line in network.lines:
		if Schedule.ensure_full(line):
			routing.version = -1
		if Schedule.sync_priority(line, peak):
			routing.version = -1
		var extra: Train
		for train in line.trains:
			if train.peak_extra:
				extra = train
				break
		var window := day_index() * 2 + int(peak < 0)
		if extra == null:
			if peak == 0 or not line.peak_enabled or inventory_trains <= 0 or not line.has_service():
				continue
			if line.priority != 0 and line.tide_window == window:
				continue
			var start := _peak_origin(line) if line.priority == 0 else line.stops[0 if line.priority > 0 else -1]
			if place_train(line, start.pos):
				var vehicle: Train = line.trains.back()
				vehicle.peak_extra = true
				vehicle.duty = line.priority
				if vehicle.duty != 0:
					line.tide_window = window
			continue
		if line.peak_enabled:
			if extra.duty != 0:
				var terminal := line.stops.size() - 1 if extra.duty > 0 else 0
				if extra.state != Train.State.DWELL or extra.stop_index != terminal \
						or not extra.stop_actions.is_empty() or extra.dwell_left > STEP + 0.000001:
					continue
			elif peak != 0:
				continue
		if not extra.relocating and not extra.legacy_active:
			# 不把载客列车直接从线路上抹掉。沿运行方向驶至下一站，清客后归还车辆。
			_clear_stop(extra, line)
			extra.relocating = true
			extra.relocate_line_id = -1
			extra.relocate_docked = false
			routing.version = -1
			if extra.state == Train.State.DWELL:
				_unload_for_relocation(extra, line, extra.stop_index)
			elif extra.line_version != line.version:
				_replan_relocation(extra, line)


## 兼顾候车压力和离前车的距离，避免加班车与原班次在同一点投放。
func _peak_origin(line: MetroLine) -> Station:
	var best := -INF
	var origin := line.stops[0]
	for i in line.stops.size():
		var st := line.stops[i]
		var distance := line.geometry.total_length
		for train in line.trains:
			if train.legacy_active or train.relocating:
				continue
			var gap := absf(line.geometry.stop_offsets[i] - train.dist)
			if line.is_loop:
				gap = minf(gap, line.geometry.total_length - gap)
			distance = minf(distance, gap)
		var pressure := float(st.waiting.size()) / st.capacity
		var score := minf(5.0, distance / 155.0) + 3.0 * pressure
		if score > best:
			best = score
			origin = st
	return origin


func _spawn_train_at(line: MetroLine, pos: Vector2, high_speed: bool = false) -> void:
	var train := Train.new()
	train.id = _train_id
	_train_id += 1
	train.line_id = line.id
	train.line_version = line.version
	train.high_speed = high_speed
	train.carriages = 0
	train.refresh_capacity()
	routing.version = -1
	line.trains.append(train)
	_place_train_at(train, line, pos)
	if solution_history != null:
		solution_history.mark()
	train_deployed.emit(line.id)
	# 首次上下客统一留到运营帧。届时全网已配车，暂停规划时也不会改变候车队列。
	var nearest := 0
	var best_diff := INF
	for i in line.geometry.stop_offsets.size():
		var diff := absf(line.geometry.stop_offsets[i] - train.dist)
		if diff < best_diff:
			best_diff = diff
			nearest = i
	if best_diff <= 1.0:
		train.stop_index = nearest
		train.target_index = nearest
		train.target_dist = train.dist


## 玩家主动取消整条线路（或线路失效）：把列车/车厢退回库存并移除线路。
## 返回退回的列车数量。
func cancel_line(line: MetroLine, refund := true) -> int:
	if line == null or not network.lines.has(line):
		return 0
	var returned := line.trains.size()
	if refund:
		account_construction(-line.capital)
	_drop_trains(line)
	_auto_lines.erase(line.id)
	network.remove_line(line)
	return returned


func _drop_trains(line: MetroLine) -> void:
	if line.trains.is_empty():
		return
	for train in line.trains:
		_clear_stop(train, line)
		_rescue_riders(train, line)
		# 线被编辑到不足两站而失效时，列车不能凭空消失，退回库存
		if level.unlimited:
			continue
		if train.high_speed:
			inventory_high_speed += 1
		else:
			inventory_trains += 1
		inventory_carriages += train.carriages
	line.trains.clear()


func _rescue_riders(train: Train, line: MetroLine) -> void:
	if train.riders.is_empty():
		return
	# 删站后线路可能只剩一站，此时用列车实际行驶的旧几何找回乘客。
	var path := train.legacy_geometry if train.legacy_active else line.geometry
	if path == null or not path.is_drawable():
		path = line.edit_legacy_geometry
	var target: Station = null
	if path != null and path.is_drawable():
		target = network.nearest_station(path.sample(train.dist).origin)
	elif not line.stops.is_empty():
		target = line.stops[0]
	if target == null:
		return
	_unload_riders(train, target)


## 删线或调车放客后，已到目的地的乘客不再困在同形状站点。
func _unload_riders(train: Train, station: Station) -> void:
	var arrivals := 0
	for passenger in train.riders:
		if passenger.arrived_at(station):
			_deliver(passenger, station, train.line_id if train.relocating else -1)
			arrivals += 1
		else:
			passenger.queued_at = elapsed
			passenger.transfers += 1
			ops.transfers += 1
			station.waiting.append(passenger)
	train.riders.clear()
	if arrivals > 0:
		passengers_delivered.emit(station, arrivals)


func _update_trains(dt: float) -> void:
	# 调车完成时会从原线删除并加入目标线。把这些车放到第二轮，保证每车每帧只走一次。
	var relocating: Array[Train] = []
	for line in network.lines:
		if line.stops.size() < 2 or not line.geometry.is_drawable():
			continue
		for train in line.trains:
			if train.relocating:
				relocating.append(train)
			else:
				_update_train(train, line, dt)
	for train in relocating:
		var line := network.line_by_id(train.line_id)
		if line != null and line.trains.has(train):
			_update_relocating_train(train, line, dt)


## 开放线路把去程、回程展开成一圈，环线只与同向列车比较。
## 间距失衡时跟车提前缓行并在站内短候。即使同时投放，较早的车也能先走。
static func spacing_factor(train: Train, line: MetroLine) -> float:
	var length := line.geometry.total_length
	if line.trains.size() < 2 or length < 1.0:
		return 1.0
	var origin := 0.0
	if train.section != Train.FULL:
		var span := line.bounds(train.section)
		origin = line.geometry.stop_offsets[span.x]
		length = line.geometry.stop_offsets[span.y] - origin
		if train.dist < origin or train.dist > origin + length or length < 1.0:
			return 1.0
	var cycle := length if line.is_loop else 2.0 * length
	var ahead := cycle
	var behind := cycle
	var count := 1
	for other in line.trains:
		if other == train or other.legacy_active or other.relocating:
			continue
		if (line.is_loop and train.dir != other.dir) or train.section != other.section:
			continue
		if (train.duty != 0 or other.duty != 0) and other.dir != train.dir:
			continue
		count += 1
		var gap := fposmod((other.dist - origin) * other.dir - (train.dist - origin) * train.dir, cycle)
		if gap < 0.001 or cycle - gap < 0.001:
			gap = cycle if other.id > train.id else 0.0
		ahead = minf(ahead, gap)
		behind = minf(behind, cycle - gap)
	if count == 1:
		return 1.0
	var ideal := cycle / count
	var balance := (behind - ahead) / ideal
	var cap := clampf(1.0 - 0.34 * balance, 0.30, 1.0)
	var safe := minf(ideal * 0.50, 95.0 + 26.0 * train.carriages)
	if ahead < safe:
		cap = minf(cap, maxf(0.0, (ahead - safe * 0.24) / (safe * 0.76)))
	return cap


func _update_train(train: Train, line: MetroLine, dt: float) -> void:
	if train.relocating:
		_update_relocating_train(train, line, dt)
		return
	if train.legacy_active:
		_update_legacy_train(train, line, dt)
		return
	if train.line_version != line.version or train.stop_index >= line.stops.size():
		if train.line_version >= 0 and train.line_version != line.version \
				and line.edit_legacy_valid and line.edit_legacy_geometry != null:
			_start_legacy(train, line)
		else:
			_remap_train(train, line)
		return

	if train.state == Train.State.DWELL:
		var station: Station = line.stops[train.stop_index] \
			if train.stop_index >= 0 and train.stop_index < line.stops.size() else null
		if station != null and not train.stop_actions.is_empty():
			train.action_timer -= dt
			if train.action_timer <= 0.000001:
				_perform_next_stop_action(train, station)
				train.action_timer += train.action_interval
		train.dwell_left -= dt
		if train.dwell_left <= 0.000001 and train.stop_actions.is_empty():
			if train.duty != 0 and train.stop_index == (line.stops.size() - 1 if train.duty > 0 else 0):
				return
			if line.headway > 0:
				if Schedule.held(train, line, elapsed):
					return
				if train.ready_since >= 0.0 and elapsed - train.ready_since > 0.3 and station != null and not station.waiting.is_empty():
					# 候发期间新到站的乘客也可上车。
					train.ready_since = elapsed
					_begin_stop(train, line, station)
					if train.dwell_left > 0.0:
						return
			if train.dwell_left <= -1.5 or spacing_factor(train, line) >= 0.62:
				_depart(train, line)
		return

	var delta := _target_gap(train)
	if delta <= 0.001:
		_arrive(train, line)
		return
	# 目标速度：最高速 / 前方弯道限速 / 需要停站时的刹车曲线，取最小
	var desired := _track_speed(train, line.geometry) * spacing_factor(train, line)
	# 刹车窗外即使需要停车，目标限速也不会低于最高车速。
	var braking_distance := desired * desired / (2.0 * Train.DECEL) + 4.0
	if delta <= braking_distance and (_is_terminal(train, line) or _need_stop(train, line)):
		desired = minf(desired, sqrt(maxf(2.0 * Train.DECEL * delta, 0.0)))

	# 速度不能突变：只按 ACCEL / DECEL 变化
	if desired < train.speed:
		train.speed = maxf(desired, train.speed - Train.DECEL * dt)
	else:
		train.speed = minf(desired, train.speed + Train.ACCEL * dt)
	train.speed = maxf(train.speed, 0.0)

	var step := train.speed * dt
	if step >= delta:
		train.dist = train.target_dist
		_arrive(train, line)
	else:
		train.dist += float(train.dir) * step


## 正常运营、临时改线和换线下客都遵守同一套城市与弯道限速。
func _track_speed(train: Train, geometry: LineGeometry) -> float:
	var desired := train.speed_limit() * (level.express_bonus if train.high_speed else 1.0)
	if level.city_id == "chongqing" and network.is_mountain(geometry.sample(train.dist).origin):
		desired *= 0.70
	var service_line := network.line_by_id(train.line_id)
	if service_line != null and service_line.limited(train):
		desired *= MetroLine.LIMITED_SPEED
	desired *= city.events.speed_factor(train, geometry.total_length if geometry.is_loop_geometry else 0.0)
	if geometry.curve_entries.is_empty():
		return desired
	var lookahead := train.speed * train.speed / (2.0 * Train.DECEL) + 40.0
	for entry in geometry.curve_entries_ahead(train.dist, train.dir, lookahead):
		var limit := entry.y * train.speed_limit()
		var allowed := sqrt(limit * limit + 2.0 * Train.DECEL * maxf(entry.x, 0.0))
		desired = minf(desired, allowed)
	return desired


## 到下一个目标站还有多远（正值；环线 target 可能已加大过全长）。
func _target_gap(train: Train) -> float:
	return (train.target_dist - train.dist) * float(train.dir)


## 到站时按当前停站表、乘客需求和站台设施决定是否停靠。
func _arrive(train: Train, line: MetroLine) -> void:
	train.stop_index = train.target_index
	var station: Station = line.stops[train.stop_index]
	var serving := not station.closed and not line.skips(train, train.target_index) and line.carries(train, train.stop_index,
		line.departure_direction(train, train.stop_index, train.dir))
	if serving:
		station.last_visit = elapsed
	if serving and train.is_full() and not station.waiting.is_empty():
		station.last_full = elapsed
	var terminal := _is_terminal(train, line)
	var needed := _need_stop(train, line)
	if line.is_loop and line.geometry.total_length > 0.001:
		train.dist = fposmod(train.dist, line.geometry.total_length)
	if needed or terminal:
		train.speed = 0.0
		_begin_stop(train, line, station)
		train.state = Train.State.DWELL
	else:
		# 无人上下车：不停站，保持当前速度继续开往下一站
		_depart(train, line)


## 终点站（开放线路的首/末站）必须停一下好掉头；环线没有终点。
func _is_terminal(train: Train, line: MetroLine) -> bool:
	if line.is_loop:
		return false
	var span := line.bounds(train.section)
	return train.target_index == span.x or train.target_index == span.y


## 从"当前站 + 方向"取下一个停靠站的站序；到端点时自动反向（对应掉头）。
func _next_station_index(line: MetroLine, station_index: int, dir: int, train: Train = null) -> int:
	if train != null and not line.is_loop:
		dir = line.departure_direction(train, station_index, dir)
	if line.is_loop and line.stops.size() >= 3:
		var step := 1 if dir >= 0 else -1
		return posmod(station_index + step, line.stops.size())
	var next := station_index + dir
	if next < 0 or next >= line.stops.size():
		next = station_index - dir
	if next < 0 or next >= line.stops.size():
		return -1
	return next


## 预测在某个站会不会有人上下车（用于提前刹车/决定是否驶过）。
func _need_stop(train: Train, line: MetroLine) -> bool:
	if train.target_index < 0 or train.target_index >= line.stops.size():
		return true
	var station_index := train.target_index
	var station: Station = line.stops[station_index]
	if station.closed:
		return false
	if not line.carries(train, station_index, line.departure_direction(train, station_index, train.dir)):
		return not train.riders.is_empty()
	if line.headway > 0 and line.hold_time(train, station_index, elapsed) > 0.00001:
		return true
	if line.skips(train, station_index):
		# 修改停站表或撤走慢车后，车上的既有乘客仍可在原目的站下车。
		for passenger in train.riders:
			if passenger.arrived_at(station):
				return true
		return false
	var next_index := _next_station_index(line, station_index, train.dir, train)
	var next_id := -1 if next_index < 0 else line.stops[next_index].id
	for passenger in train.riders:
		if passenger.arrived_at(station) or next_id < 0:
			return true
		var stay := routing.stay_cost(train.line_id, station.id, next_id, passenger.route_key(), line.limited(train), train.section)
		var leave := routing.board_cost(station.id, passenger.route_key())
		if stay > leave:
			return true
	if train.is_full() or next_id < 0:
		return false
	# 一次预测中每个目的地最多查一次，定向通勤客按具体站点区分。
	var checked := {}
	for waiting in station.waiting:
		var key := waiting.route_key()
		if checked.has(key):
			continue
		checked[key] = true
		if _passenger_should_board(train, line, station, waiting, next_id, checked):
			return true
	return false


## 已到站的车不再收候车时间，对其他列车按驶来的实际方向和载客率计时。
func _passenger_should_board(train: Train, line: MetroLine, station: Station,
		passenger: Passenger, next_departure: int, batch := {}) -> bool:
	var target := passenger.route_key()
	var limited := line.limited(train)
	if next_departure < 0 or (limited and line.skips_in(line.stops.find(station), train.section)):
		return false
	var ride := routing.stay_cost(line.id, station.id, next_departure, target, limited, train.section)
	if ride >= Routing.INF * 0.5:
		return false
	# 避免上错方向，到下一站掉头换回来。环线的另一向可能同样可达。
	var best := routing.board_cost(station.id, target)
	if (not line.is_loop or limited) and ride > best + 0.01:
		return false
	var score := ride + Routing.load_penalty(train.riders.size(), train.capacity)
	# 同一列车在一次停站决策中，所有候车人的备选班次与预计等车时间完全相同。
	if not batch.has("arrivals"):
		batch["arrivals"] = _alternatives(train, station)
	for option in batch["arrivals"]:
		var alt := routing.stay_cost(option[0], station.id, option[1], target, option[2], option[5])
		if alt + option[3] + option[4] + 0.05 < score:
			return false
	return true


func _alternatives(train: Train, station: Station) -> Array:
	var choices := []
	for line_id in station.line_ids:
		var other_line := network.line_by_id(line_id)
		var index := other_line.stops.find(station)
		for other in other_line.trains:
			if other == train or other.relocating or other.legacy_active or other.is_full():
				continue
			if other_line.skips(other, index):
				continue
			var distance := _train_distance_to_station(other, other_line, station)
			var direction := other.dir
			if not other_line.is_loop:
				var gap := other_line.geometry.stop_offsets[index] - other.dist
				if gap * direction < -0.01:
					direction *= -1
			direction = other_line.departure_direction(other, index, direction)
			if not other_line.carries(other, index, direction):
				continue
			var k := _next_station_index(other_line, index, direction, other)
			if k < 0:
				continue
			var limited := other_line.limited(other)
			var speed := other.speed_limit() * (level.express_bonus if other.high_speed else 1.0)
			if limited:
				speed *= MetroLine.LIMITED_SPEED
			var wait := distance / speed
			if distance > 0.1:
				wait += maxf(other.dwell_left, 0.0)
			if other_line.headway > 0:
				wait = maxf(wait, other_line.hold_time(other, index, elapsed))
			choices.append([other_line.id, other_line.stops[k].id, limited, wait,
				Routing.load_penalty(other.riders.size(), other.capacity), other.section])
	return choices


## 列车沿当前方向到某站的沿线距离（线路弧长，不是直线距离）。
func _train_distance_to_station(train: Train, line: MetroLine, station: Station) -> float:
	var idx := line.stops.find(station)
	if idx < 0 or line.geometry.stop_offsets.size() <= idx:
		return Routing.INF
	var target := line.geometry.stop_offsets[idx]
	var total := line.geometry.total_length
	if train.state == Train.State.DWELL and train.stop_index == idx:
		var direction := line.departure_direction(train, idx, train.dir)
		return 0.0 if line.carries(train, idx, direction) else Routing.INF
	if line.is_loop and total > 0.001:
		if train.dir >= 0:
			return fposmod(target - train.dist, total)
		return fposmod(train.dist - target, total)
	# 开放线路按本车实际折返站测距。交路外的车站不会有这列车。
	var origin := 0.0
	if train.section != Train.FULL:
		var span := line.bounds(train.section)
		if idx < span.x or idx > span.y:
			return Routing.INF
		origin = line.geometry.stop_offsets[span.x]
		total = line.geometry.stop_offsets[span.y]
		if train.dist < origin or train.dist > total:
			return absf(train.dist - target)
	if train.dir >= 0:
		if target >= train.dist:
			return target - train.dist
		return (total - train.dist) + (total - target)
	if target <= train.dist:
		return train.dist - target
	return train.dist + target - 2.0 * origin


func _depart(train: Train, line: MetroLine) -> void:
	if train.stop_index >= 0 and train.stop_index < line.stops.size():
		line.stops[train.stop_index].boarding = false
	train.stop_actions.clear()
	if line.is_loop and line.stops.size() >= 3:
		# 环线保持列车的当前方向（可顺时针/逆时针），到末站后回绕
		var step := 1 if train.dir >= 0 else -1
		var next := posmod(train.stop_index + step, line.stops.size())
		train.target_index = next
		var target := line.geometry.stop_offsets[next]
		if step > 0 and target <= train.dist:
			target += line.geometry.total_length
		elif step < 0 and target >= train.dist:
			target -= line.geometry.total_length
		train.target_dist = target
		train.state = Train.State.MOVING
		line.record_departure(train, elapsed)
		return
	train.dir = line.departure_direction(train, train.stop_index, train.dir)
	var next := train.stop_index + train.dir
	if next < 0 or next >= line.stops.size():
		return
	train.target_index = next
	train.target_dist = line.geometry.stop_offsets[next]
	train.state = Train.State.MOVING
	line.record_departure(train, elapsed)


## 先下后上，按站台数分批处理，批次间隔由车站设施决定。
func _begin_stop(train: Train, line: MetroLine, station: Station) -> void:
	var next_departure := _next_departure_station_id(train, line)
	train.stop_actions.clear()
	if station.closed:
		train.dwell_left = 0.0
		station.boarding = false
		return
	var interval := station.service_interval()
	train.action_interval = interval
	train.action_timer = interval
	station.boarding = false

	var staying: Array[Passenger] = []
	for passenger in train.riders:
		if passenger.arrived_at(station):
			train.stop_actions.append({"kind": "deliver", "passenger": passenger})
			continue
		# 继续坐 vs 下车换乘：取剩余代价更小的那条路
		var stay := routing.stay_cost(train.line_id, station.id, next_departure, passenger.route_key(), line.limited(train), train.section)
		var leave := routing.board_cost(station.id, passenger.route_key())
		if next_departure >= 0 and stay <= leave and (train.section == Train.FULL or stay < Routing.INF * 0.5):
			staying.append(passenger)
		else:
			train.stop_actions.append({"kind": "transfer", "passenger": passenger})

	# 先下后上：容量按"下完客后仍在车上的人"预留
	var capacity_left := train.capacity - staying.size()
	if capacity_left > 0 and not station.waiting.is_empty():
		var claimed := _claimed_boardings(train, station)
		var can_board := {}
		for passenger in station.waiting:
			if capacity_left <= 0:
				break
			var shape := passenger.route_key()
			if not can_board.has(shape):
				can_board[shape] = _passenger_should_board(train, line, station, passenger, next_departure, can_board)
			if can_board[shape] and not claimed.has(passenger):
				train.stop_actions.append({"kind": "board", "passenger": passenger})
				capacity_left -= 1

	train.dwell_left = ceilf(float(train.stop_actions.size()) / station.platforms) * interval
	if not train.stop_actions.is_empty():
		station.boarding = true
		# 每个站台可以同时处理一名乘客。
		_perform_next_stop_action(train, station)
		train.action_timer = interval
	if train.stop_actions.is_empty() and train.dwell_left <= 0.0:
		station.boarding = false


## 每个可用站台在本批处理一名乘客。
func _perform_next_stop_action(train: Train, station: Station) -> void:
	for i in mini(station.platforms, train.stop_actions.size()):
		_exchange_one(train, station)


func _exchange_one(train: Train, station: Station) -> void:
	if train.stop_actions.is_empty():
		return
	var action: Dictionary = train.stop_actions.pop_front()
	if station.closed:
		return
	var passenger: Passenger = action["passenger"]
	if is_development():
		station.activity += 1
	match String(action["kind"]):
		"deliver":
			if not train.riders.has(passenger):
				return
			_remove_rider(train, passenger)
			_deliver(passenger, station, train.line_id)
			passengers_delivered.emit(station, 1)
		"transfer":
			if not train.riders.has(passenger):
				return
			_remove_rider(train, passenger)
			passenger.queued_at = elapsed
			passenger.transfers += 1
			ops.transfers += 1
			station.waiting.append(passenger)
			passenger_transferred.emit(station)
		"board":
			var index := station.waiting.find(passenger)
			if index < 0 or train.is_full():
				return
			station.remove_waiting(index)
			train.riders.append(passenger)
			ops.board(passenger, elapsed, train.line_id)
			passenger_boarded.emit(train.line_id)


func _remove_rider(train: Train, passenger: Passenger) -> void:
	var index := train.riders.find(passenger)
	if index >= 0:
		train.riders.remove_at(index)


## 同一名等待乘客可能被同时到站的两列车选中；上下客改成逐个后需要做占用标记。
func _claimed_boardings(except_train: Train, station: Station) -> Dictionary:
	var claimed := {}
	for id in station.line_ids:
		var line := network.line_by_id(id)
		if line == null:
			continue
		for other in line.trains:
			if other == except_train:
				continue
			for action in other.stop_actions:
				if action["kind"] == "board":
					claimed[action["passenger"]] = true
	return claimed


func _next_departure_station_id(train: Train, line: MetroLine) -> int:
	var direction := line.departure_direction(train, train.stop_index, train.dir)
	if not line.carries(train, train.stop_index, direction):
		return -1
	var next := _next_station_index(line, train.stop_index, direction, train)
	return line.stops[next].id if next >= 0 else -1


## 线路被玩家编辑后：按最近站重新落位，避免列车卡在线外。
## 重建线路对象后，把旧列车的状态映射到新几何上（撤销快照用）。
func remap_train(train: Train, line: MetroLine) -> void:
	_remap_train(train, line)


## 线路结构刚被编辑：即使游戏暂停，也要立刻把该线上的列车切换到
## “旧线收尾”或重映射。否则暂停期间再次编辑会覆盖旧几何，列车会在恢复时瞬移。
func on_line_edited(line: MetroLine) -> void:
	if line == null or line.stops.size() < 2 or not line.geometry.is_drawable():
		return
	for train in line.trains:
		if train.legacy_active or train.line_version == line.version:
			continue
		if train.relocating:
			_replan_relocation(train, line)
		elif line.edit_legacy_valid and line.edit_legacy_geometry != null:
			_start_legacy(train, line)
		else:
			_remap_train(train, line)
	# 改线后玩家可在暂停中立即排班，此时全程车可能仍在旧线上收尾。
	if is_development() and Schedule.ensure_full(line):
		routing.version = -1


func _clear_stop(train: Train, line: MetroLine) -> void:
	train.stop_actions.clear()
	if train.state != Train.State.DWELL or train.legacy_active or train.relocating:
		return
	var stops := line.stops
	if train.line_version != line.version and line.edit_legacy_valid:
		stops = line.edit_legacy_stops
	if train.stop_index >= 0 and train.stop_index < stops.size():
		stops[train.stop_index].boarding = false
	train.dwell_left = 0.0


func _remap_train(train: Train, line: MetroLine) -> void:
	# 刚投放、尚未执行第一次上下客的车要保留本站目标，不能被延伸手势直接发走。
	var pending := train.state == Train.State.MOVING and train.target_index == train.stop_index \
		and absf(train.dist - train.target_dist) < 0.01 and train.speed < 0.01
	_clear_stop(train, line)
	train.line_version = line.version
	train.dist = _map_edited_distance(train.dist, line)
	if line.is_loop and line.geometry.total_length > 0.001:
		train.dist = fposmod(train.dist, line.geometry.total_length)
	else:
		train.dist = clampf(train.dist, 0.0, line.geometry.total_length)
	var best := 0
	var best_d := INF
	for i in line.geometry.stop_offsets.size():
		var d := absf(line.geometry.stop_offsets[i] - train.dist)
		if d < best_d:
			best_d = d
			best = i
	train.stop_index = best
	if pending and best_d < 1.0:
		train.dist = line.geometry.stop_offsets[best]
		train.target_dist = train.dist
		train.target_index = best
		return
	var next := _station_after_distance(line, train.dist, train.dir, best)
	if next < 0:
		next = best
	train.target_index = next
	train.target_dist = line.geometry.stop_offsets[next]
	if line.is_loop:
		if train.dir > 0 and train.target_dist < train.dist:
			train.target_dist += line.geometry.total_length
		elif train.dir < 0 and train.target_dist > train.dist:
			train.target_dist -= line.geometry.total_length


## 线路被编辑后，把旧弧长位置映射到新几何上；优先按“同一对相邻站”映射，
## 这样在首/尾延长一站时列车不会突然前进/后退一整站。
func _map_edited_distance(old_dist: float, line: MetroLine) -> float:
	var old_geometry := line.edit_legacy_geometry
	var old_stops := line.edit_legacy_stops
	if old_geometry == null or not old_geometry.is_drawable() or old_stops.size() < 2:
		return old_dist
	var old_offsets := old_geometry.stop_offsets
	var old_total := old_geometry.total_length
	if old_geometry.is_loop_geometry:
		old_dist = fposmod(old_dist, old_total)
	var new_offsets := line.geometry.stop_offsets
	for i in range(old_stops.size() - 1):
		if old_offsets.size() <= i + 1:
			continue
		var a := old_offsets[i]
		var b := old_offsets[i + 1]
		if old_dist >= a - 0.5 and old_dist <= b + 0.5:
			var mapped := _map_pair_fraction(old_stops[i], old_stops[i + 1],
				old_dist, a, b, line)
			if mapped >= 0.0:
				return mapped
	if old_geometry.is_loop_geometry and old_stops.size() >= 3:
		var last := old_stops.size() - 1
		if old_offsets.size() > last and old_dist >= old_offsets[last] - 0.5:
			var mapped := _map_pair_fraction(old_stops[last], old_stops[0],
				old_dist, old_offsets[last], old_total, line)
			if mapped >= 0.0:
				return mapped
	# 中间插入/换序时没有完整对应段：退化为最近的旧站，再取新站偏移
	var best_station: Station = null
	var best_diff := INF
	for i in old_stops.size():
		if old_offsets.size() <= i:
			continue
		var diff := absf(old_offsets[i] - old_dist)
		if diff < best_diff:
			best_diff = diff
			best_station = old_stops[i]
	if best_station != null:
		var idx := line.stops.find(best_station)
		if idx >= 0 and new_offsets.size() > idx:
			return new_offsets[idx]
	return old_dist


func _map_pair_fraction(old_a: Station, old_b: Station, old_dist: float,
		old_start: float, old_end: float, line: MetroLine) -> float:
	var span := old_end - old_start
	if span <= 0.001:
		return -1.0
	var t := clampf((old_dist - old_start) / span, 0.0, 1.0)
	var ia := line.stops.find(old_a)
	var ib := line.stops.find(old_b)
	if ia < 0 or ib < 0:
		return -1.0
	var new_offsets := line.geometry.stop_offsets
	if new_offsets.size() <= maxi(ia, ib):
		return -1.0
	var size := line.stops.size()
	var forward := ib == ia + 1
	var reverse := ib == ia - 1
	var loop_forward := line.is_loop and size >= 3 and ia == size - 1 and ib == 0
	var loop_reverse := line.is_loop and size >= 3 and ib == size - 1 and ia == 0
	if not (forward or reverse or loop_forward or loop_reverse):
		return -1.0
	var na := new_offsets[ia]
	var nb := new_offsets[ib]
	if loop_forward and nb < na:
		nb += line.geometry.total_length
	elif loop_reverse and na < nb:
		na += line.geometry.total_length
	# 两个端点仍与旧站一一对应，即便换序也不应再次反转插值比例。
	return lerpf(na, nb, t)


## 到下一停靠站的索引；列车正好在站上时按方向取真正的下一站。
func _station_after_distance(line: MetroLine, dist: float, dir: int, nearest: int) -> int:
	var offsets := line.geometry.stop_offsets
	var total := line.geometry.total_length
	if offsets.is_empty():
		return -1
	if line.is_loop and total > 0.001:
		if nearest >= 0 and absf(offsets[nearest] - dist) <= 1.0:
			return _next_station_index(line, nearest, dir)
		var best := nearest
		var best_gap := INF
		for i in offsets.size():
			var gap := fposmod(offsets[i] - dist, total) if dir >= 0 \
				else fposmod(dist - offsets[i], total)
			if gap > 1.0 and gap < best_gap:
				best_gap = gap
				best = i
		return best
	if nearest >= 0 and absf(offsets[nearest] - dist) <= 1.0:
		return _next_station_index(line, nearest, dir)
	if dir >= 0:
		for i in offsets.size():
			if offsets[i] > dist + 1.0:
				return i
		return offsets.size() - 1
	for i in range(offsets.size() - 1, -1, -1):
		if offsets[i] < dist - 1.0:
			return i
	return 0


# ---------------------------------------------------------------------------
# 拖动列车到别处：先停靠最近站下客，再移动到目标位置（目标位置显示浅色车）
# ---------------------------------------------------------------------------

func request_train_relocation(train: Train, from_line: MetroLine, to_line: MetroLine,
		pos: Vector2) -> bool:
	if train == null or from_line == null or to_line == null:
		return false
	if train.relocating or train.legacy_active or train.peak_extra:
		return false
	if not from_line.trains.has(train) or not from_line.geometry.is_drawable():
		return false
	if to_line.stops.size() < 2 or not to_line.geometry.is_drawable():
		return false
	if to_line == from_line:
		var gap := absf(to_line.geometry.track().nearest_distance(pos) - train.dist)
		if to_line.is_loop:
			gap = absf(wrapf(gap, -to_line.geometry.total_length * 0.5, to_line.geometry.total_length * 0.5))
		if gap < 20.0:
			return false
	_clear_stop(train, from_line)
	train.relocating = true
	routing.version = -1
	train.ready_since = -1.0
	if to_line != from_line:
		train.section = Train.FULL
	Schedule.ensure_full(from_line)
	train.relocate_line_id = to_line.id
	train.relocate_pos = pos
	if solution_history != null:
		solution_history.move(train, to_line, pos)
	train.relocate_docked = false
	_plan_relocation(train, from_line)
	return true


func _replan_relocation(train: Train, line: MetroLine) -> void:
	train.dist = _map_edited_distance(train.dist, line)
	if train.relocate_docked:
		# 已经下客的车只需等原计时结束，不可再次重复下客。
		train.line_version = line.version
		train.stop_index = clampi(train.stop_index, 0, line.stops.size() - 1)
		train.target_index = train.stop_index
		train.target_dist = train.dist
		return
	_plan_relocation(train, line)


func _plan_relocation(train: Train, line: MetroLine) -> void:
	train.line_version = line.version
	train.speed = 0.0
	train.dwell_left = 0.0
	train.state = Train.State.MOVING
	var total := line.geometry.total_length
	train.dist = fposmod(train.dist, total) if line.is_loop else clampf(train.dist, 0.0, total)
	var best := INF
	for i in line.geometry.stop_offsets.size():
		var delta := line.geometry.stop_offsets[i] - train.dist
		if line.is_loop:
			delta = wrapf(delta, -total * 0.5, total * 0.5)
		if absf(delta) < best:
			best = absf(delta)
			train.stop_index = i
			train.target_index = i
			train.target_dist = train.dist + delta
			train.dir = 1 if delta >= 0.0 else -1
	if best <= 1.0:
		_unload_for_relocation(train, line, train.target_index)


func _update_relocating_train(train: Train, line: MetroLine, dt: float) -> void:
	if train.line_version != line.version or train.target_index >= line.stops.size():
		_replan_relocation(train, line)
	if train.relocate_docked:
		train.dwell_left -= dt
		if train.dwell_left <= 0.0:
			_finish_relocation(train, line)
		return
	var delta := _target_gap(train)
	if delta <= 0.001:
		_unload_for_relocation(train, line, train.target_index)
		return
	var desired := minf(_track_speed(train, line.geometry), sqrt(maxf(2.0 * Train.DECEL * delta, 0.0)))
	if desired < train.speed:
		train.speed = maxf(desired, train.speed - Train.DECEL * dt)
	else:
		train.speed = minf(desired, train.speed + Train.ACCEL * dt)
	var step := train.speed * dt
	if step >= delta:
		train.dist = train.target_dist
		_unload_for_relocation(train, line, train.target_index)
	else:
		train.dist += float(train.dir) * step


## 到最近站：所有乘客下车进站台队列（换乘/重新排队由路由处理）。
func _unload_for_relocation(train: Train, line: MetroLine, station_index: int) -> void:
	var station: Station = line.stops[station_index]
	train.dist = line.geometry.stop_offsets[station_index]
	var count := train.riders.size()
	_unload_riders(train, station)
	train.speed = 0.0
	train.stop_index = station_index
	train.state = Train.State.DWELL
	train.dwell_left = float(count) * Train.DWELL_PER_PASSENGER
	train.relocate_docked = true


func _finish_relocation(train: Train, from_line: MetroLine) -> void:
	var target_line := network.line_by_id(train.relocate_line_id)
	train.relocating = false
	routing.version = -1
	train.relocate_docked = false
	if from_line != null:
		from_line.trains.erase(train)
	if train.peak_extra and train.relocate_line_id < 0:
		inventory_trains += 1
		inventory_carriages += train.carriages
		return
	if target_line == null or target_line.stops.size() < 2 \
			or not target_line.geometry.is_drawable():
		if from_line != null:
			from_line.trains.append(train)
			train.line_version = from_line.version
			train.dist = from_line.geometry.stop_offsets[train.stop_index]
			train.target_dist = train.dist
		return
	target_line.trains.append(train)
	train.line_id = target_line.id
	train.line_version = target_line.version
	_place_train_at(train, target_line, train.relocate_pos)
	train.stop_index = train.target_index
	network.touch()


# ---------------------------------------------------------------------------
# 手动编辑线路后的"旧线收尾"：列车沿编辑前的线路行驶完，旧线画淡
# ---------------------------------------------------------------------------

## 编辑发生时：只有"旧线与新线不一样的那一段"上的列车才进入旧线收尾。
func _start_legacy(train: Train, line: MetroLine) -> void:
	var geometry := line.edit_legacy_geometry
	var old_stops := line.edit_legacy_stops
	if geometry == null or old_stops.size() < 2 or not geometry.is_drawable():
		_remap_train(train, line)
		return
	if geometry.is_loop_geometry:
		train.dist = fposmod(train.dist, geometry.total_length)
	var ranges := _legacy_changed_ranges(geometry, old_stops, line.edit_legacy_flips,
		line.stops, line.bend_flips, line.is_loop, line.edit_legacy_detours, line.detours)
	var found := Vector2(-1.0, -1.0)
	for candidate in ranges:
		# 包含变化段两端：列车刚离开被删站/刚好在站上时也要沿旧线收尾，
		# 否则会被重映射到相邻站，看起来像瞬移。
		if train.dist >= candidate.x - 1.0 and train.dist <= candidate.y + 1.0:
			found = candidate
			break
	if found.x < 0.0:
		# 列车在没变的那一段上（或线路没有实质变化）：直接按新线重映射
		_remap_train(train, line)
		return
	var start_offset: float = found.x
	var end_offset: float = found.y
	_clear_stop(train, line)
	train.legacy_geometry = geometry
	train.legacy_stops = old_stops.duplicate()
	train.legacy_active = true
	routing.version = -1
	train.legacy_finishing = false
	train.legacy_range_start = start_offset
	train.legacy_range_end = end_offset
	train.line_version = line.version
	train.dist = clampf(train.dist, 0.0, geometry.total_length)
	train.speed = 0.0
	train.dwell_left = 0.0
	train.state = Train.State.MOVING
	var offsets := geometry.stop_offsets
	var next := -1
	if train.dir >= 0:
		for i in offsets.size():
			if offsets[i] >= train.dist - 1.0:
				next = i
				break
	else:
		for i in range(offsets.size() - 1, -1, -1):
			if offsets[i] <= train.dist + 1.0:
				next = i
				break
	if next < 0 and geometry.is_loop_geometry:
		next = 0 if train.dir > 0 else offsets.size() - 1
	if next < 0:
		_finish_legacy(train, line)
		return
	train.stop_index = next
	train.target_index = next
	train.target_dist = offsets[next]
	if geometry.is_loop_geometry and train.dir > 0 and train.target_dist < train.dist - 1.0:
		train.target_dist += geometry.total_length
	train.legacy_lap_remaining = old_stops.size() if geometry.is_loop_geometry else 0


## 对比每条"相邻站对"是否在新线里仍是同一段（含弯曲方向一致），
## 返回旧几何上真正变化的若干弧长区间（可处理改弯曲方向、增删站、换序）。
func _legacy_changed_ranges(geometry: LineGeometry, old_stops: Array[Station],
		old_flips: Dictionary, new_stops: Array[Station], new_flips: Dictionary,
		loop: bool, old_detours := {}, new_detours := {}) -> Array[Vector2]:
	var new_pairs := {}
	var new_size := new_stops.size()
	for i in range(new_size - 1):
		var key := _pair_key(new_stops[i], new_stops[i + 1])
		new_pairs[key] = new_flips.has(key)
	if loop and new_size >= 3:
		var key := _pair_key(new_stops[new_size - 1], new_stops[0])
		new_pairs[key] = new_flips.has(key)
	var changed: Array[Vector2] = []
	var old_size := old_stops.size()
	for i in range(old_size - 1):
		var key := _pair_key(old_stops[i], old_stops[i + 1])
		var same: bool = new_pairs.has(key) and bool(new_pairs[key]) == old_flips.has(key) \
			and old_detours.get(key) == new_detours.get(key)
		if not same:
			changed.append(Vector2(geometry.stop_offsets[i], geometry.stop_offsets[i + 1]))
	if geometry.is_loop_geometry and old_size >= 3:
		var key := _pair_key(old_stops[old_size - 1], old_stops[0])
		var same: bool = new_pairs.has(key) and bool(new_pairs[key]) == old_flips.has(key) \
			and old_detours.get(key) == new_detours.get(key)
		if not same:
			changed.append(Vector2(geometry.stop_offsets[old_size - 1], geometry.total_length))
	if changed.is_empty():
		return changed
	changed.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var merged: Array[Vector2] = []
	for segment in changed:
		if merged.is_empty():
			merged.append(segment)
			continue
		var last: Vector2 = merged[merged.size() - 1]
		if segment.x <= last.y + 1.0:
			merged[merged.size() - 1] = Vector2(last.x, maxf(last.y, segment.y))
		else:
			merged.append(segment)
	return merged


static func _pair_key(a: Station, b: Station) -> String:
	return "%d>%d" % [a.id, b.id]


func _legacy_at_boundary(train: Train, offset: float) -> bool:
	return offset <= train.legacy_range_start + 1.0 or offset >= train.legacy_range_end - 1.0


func _update_legacy_train(train: Train, line: MetroLine, dt: float) -> void:
	var geometry := train.legacy_geometry
	if geometry == null:
		_finish_legacy(train, line)
		return
	if train.state == Train.State.DWELL:
		train.dwell_left -= dt
		if train.dwell_left <= 0.0:
			if train.legacy_finishing:
				_finish_legacy(train, line)
			else:
				_legacy_depart(train, line)
		return

	var delta := _target_gap(train)
	if delta <= 0.001:
		_legacy_arrive(train, line)
		return
	var desired := _track_speed(train, geometry)
	if _legacy_need_stop(train) or _legacy_terminal(train, geometry):
		desired = minf(desired, sqrt(maxf(2.0 * Train.DECEL * delta, 0.0)))
	if desired < train.speed:
		train.speed = maxf(desired, train.speed - Train.DECEL * dt)
	else:
		train.speed = minf(desired, train.speed + Train.ACCEL * dt)
	train.speed = maxf(train.speed, 0.0)
	var step := train.speed * dt
	if step >= delta:
		train.dist = train.target_dist
		_legacy_arrive(train, line)
	else:
		train.dist += float(train.dir) * step


func _legacy_terminal(train: Train, geometry: LineGeometry) -> bool:
	if geometry.is_loop_geometry:
		return false
	return train.target_index == 0 or train.target_index == train.legacy_stops.size() - 1


func _legacy_need_stop(train: Train) -> bool:
	if train.legacy_stops.is_empty():
		return true
	var station: Station = train.legacy_stops[train.target_index]
	if _legacy_at_boundary(train, train.legacy_geometry.stop_offsets[train.target_index]):
		return true
	for passenger in train.riders:
		if passenger.arrived_at(station):
			return true
	return false


func _legacy_arrive(train: Train, line: MetroLine) -> void:
	var geometry := train.legacy_geometry
	if geometry == null:
		_finish_legacy(train, line)
		return
	train.stop_index = train.target_index
	var station: Station = train.legacy_stops[train.stop_index]
	train.dist = geometry.stop_offsets[train.stop_index]
	var terminal := _legacy_terminal(train, geometry)
	var boundary := _legacy_at_boundary(train, train.dist)
	var delivered_count := _legacy_deliver(train, station)
	if geometry.is_loop_geometry:
		train.legacy_lap_remaining = maxi(train.legacy_lap_remaining - 1, 0)
		if train.legacy_lap_remaining <= 0:
			train.legacy_finishing = true
	if terminal or boundary:
		train.legacy_finishing = true
	if delivered_count > 0 or terminal or boundary or train.legacy_finishing:
		train.speed = 0.0
		train.state = Train.State.DWELL
		train.dwell_left = float(delivered_count) * Train.DWELL_PER_PASSENGER
		if train.legacy_finishing and delivered_count == 0:
			train.dwell_left = 0.0
	else:
		_legacy_depart(train, line)


## 旧线行驶期间只做"到站送达"：不再接新客/换乘（线路已经改过，路由表也变了）。
func _legacy_deliver(train: Train, station: Station) -> int:
	if station.closed:
		return 0
	var staying: Array[Passenger] = []
	var delivered_count := 0
	for passenger in train.riders:
		if passenger.arrived_at(station):
			_deliver(passenger, station, train.line_id)
			delivered_count += 1
		else:
			staying.append(passenger)
	train.riders = staying
	if delivered_count > 0:
		passengers_delivered.emit(station, delivered_count)
	return delivered_count


func _legacy_depart(train: Train, line: MetroLine) -> void:
	var geometry := train.legacy_geometry
	if geometry == null:
		_finish_legacy(train, line)
		return
	if geometry.is_loop_geometry:
		var next := posmod(train.stop_index + train.dir, train.legacy_stops.size())
		train.target_index = next
		var target := geometry.stop_offsets[next]
		if train.dir > 0 and target <= train.dist:
			target += geometry.total_length
		elif train.dir < 0 and target >= train.dist:
			target -= geometry.total_length
		train.target_dist = target
		train.state = Train.State.MOVING
		return
	var next := train.stop_index + train.dir
	if next < 0 or next >= train.legacy_stops.size():
		_finish_legacy(train, line)
		return
	train.target_index = next
	train.target_dist = geometry.stop_offsets[next]
	train.state = Train.State.MOVING


func _finish_legacy(train: Train, line: MetroLine) -> void:
	# 改线会改变弧长。优先回到同一站，站被移除后按地图位置找最近的站台。
	var nearest := -1
	if train.stop_index >= 0 and train.stop_index < train.legacy_stops.size():
		nearest = line.stops.find(train.legacy_stops[train.stop_index])
	if nearest < 0 and train.legacy_geometry != null:
		var pos := train.legacy_geometry.sample(train.dist).origin
		var best := INF
		for i in line.stops.size():
			var diff := line.stops[i].pos.distance_squared_to(pos)
			if diff < best:
				best = diff
				nearest = i
	routing.version = -1
	train.legacy_active = false
	train.legacy_finishing = false
	train.legacy_geometry = null
	train.legacy_stops = []
	train.legacy_lap_remaining = 0
	train.line_version = line.version
	train.speed = 0.0
	train.state = Train.State.DWELL
	train.dwell_left = 0.0
	var offsets := line.geometry.stop_offsets
	if not offsets.is_empty():
		nearest = maxi(0, nearest)
		train.stop_index = nearest
		train.target_index = nearest
		train.dist = offsets[nearest]
		train.target_dist = train.dist
	if is_development():
		Schedule.ensure_full(line)


# ---------------------------------------------------------------------------
# 站点压力
# ---------------------------------------------------------------------------

func _update_stations(dt: float) -> void:
	for st in network.stations:
		if st.closed:
			continue
		# 乘客只在队尾加入，到达相同地标的清客只需检查新入队的人。
		if st.checked_waiting != st.waiting.size():
			for i in range(st.waiting.size() - 1, st.checked_waiting - 1, -1):
				var passenger := st.waiting[i]
				if passenger.arrived_at(st):
					st.remove_waiting(i)
					_deliver(passenger, st, -1)
					passengers_delivered.emit(st, 1)
			st.checked_waiting = st.waiting.size()
		st.peak_waiting = maxi(st.peak_waiting, st.waiting.size())
		ops.peak_queue = maxi(ops.peak_queue, st.peak_waiting)
		if st.waiting.size() > st.capacity:
			var was_overloading := st.overload_timer > 0.0
			st.overload_timer += dt
			if not was_overloading:
				overload_started.emit(st)
			if level.endless:
				# 无尽轴：计时环会顶满，但不会判负
				st.overload_timer = minf(st.overload_timer, level.overload_grace)
			elif st.overload_timer >= level.overload_grace and not is_over:
				is_over = true
				if story != null:
					story.fail(self, st.id)
				game_over.emit(st)
				return
		else:
			st.overload_timer = maxf(0.0, st.overload_timer - dt * 1.5)
