class_name Operations
extends RefCounted
## 运营记录只保留计数与最近八周的汇总，不引用网络、站点或列车。
## 票款归最后一程，换乘前的线路单独记录上车量。建设支出按购买额度入账。

const HISTORY := 8
const CONTRACT_BONUS := [18, 24, 30]
const FIELDS := [
	"generated", "boardings", "transfers", "wait_seconds", "journey_seconds",
	"happy", "trips", "week", "history", "last_sample", "last_contract", "last_bonus",
	"maintenance_paid", "grants", "spent", "lifetime_lines", "peak_queue",
]

var generated := 0
var boardings := 0
var transfers := 0
var wait_seconds := 0.0
var journey_seconds := 0.0
var happy := 0
var trips := 0
var peak_queue := 0
var lifetime_lines := {}
var week := {}
var history: Array = []
var last_sample := 0.0
var last_contract := -1
var last_bonus := 0
var maintenance_paid := 0
var grants := 0
var spent := 0


func _init() -> void:
	_begin(1)


func _begin(number: int) -> void:
	week = {"number": number, "rides": 0, "happy": 0, "boarded": 0,
		"fare": 0, "fleet": 0, "construction": 0, "maintenance": 0.0,
		"paid": 0, "bonus": 0, "lines": {}, "contract": (number - 1) % 3,
		"complete": false, "links": 0, "needed": 0}


func _row(rows: Dictionary, line_id: int) -> Dictionary:
	var key := str(line_id)
	if not rows.has(key):
		rows[key] = {"fare": 0, "rides": 0, "boarded": 0, "maintenance": 0.0}
	return rows[key]


func line_report(line_id: int) -> Dictionary:
	return week["lines"].get(str(line_id), {"fare": 0, "rides": 0, "boarded": 0, "maintenance": 0.0}).duplicate()


func board(p: Passenger, time: float, line_id: int) -> void:
	boardings += 1
	wait_seconds += maxf(0.0, time - p.queued_at)
	week["boarded"] += 1
	_row(week["lines"], line_id)["boarded"] += 1
	_row(lifetime_lines, line_id)["boarded"] += 1


func deliver(p: Passenger, time: float, line_id: int, fare: int) -> void:
	var duration := maxf(0.0, time - p.spawn_time)
	var pleased := duration <= 45.0 and p.transfers <= 2
	journey_seconds += duration
	trips += 1
	week["rides"] += 1
	week["fare"] += fare
	if pleased:
		happy += 1
		week["happy"] += 1
	for rows: Dictionary in [week["lines"], lifetime_lines]:
		var row := _row(rows, line_id)
		row["rides"] += 1
		row["fare"] += fare


func expense(item: String, price: int) -> void:
	spent += price
	if item in ["line", "bridge", "tunnel", "interchange", "track", "station"]:
		week["construction"] += price
	else:
		week["fleet"] += price


func satisfaction() -> int:
	return satisfaction_percent(happy, trips)


## 和达标判断一致，避免 69.6% 在报表上显示成 70% 但拿不到补贴。
static func satisfaction_percent(satisfied: int, riders: int) -> int:
	return floori(100.0 * satisfied / maxi(riders, 1))


func mean_wait() -> float:
	return wait_seconds / maxi(boardings, 1)


func mean_journey() -> float:
	return journey_seconds / maxi(trips, 1)


## 只向在役车队收费。按运行时间分摊，最后一刻撤线不能免掉已发生的费用。
static func weekly_cost(line: MetroLine) -> int:
	if line.stops.size() < 2:
		return 0
	var amount := 2
	for train in line.trains:
		amount += (6 if train.high_speed else 4) + train.carriages
	return amount


func sample(net: MetroNetwork, elapsed: float) -> void:
	var duration := elapsed - last_sample
	if duration < 0.9999:
		return
	last_sample = elapsed
	var links := {}
	for line in net.lines:
		if line.stops.size() < 2:
			continue
		var cost := float(weekly_cost(line)) * duration / maxf(net.level.week_seconds, 1.0)
		week["maintenance"] += cost
		_row(week["lines"], line.id)["maintenance"] += cost
		_row(lifetime_lines, line.id)["maintenance"] += cost
		if line.has_service():
			for station in line.stops:
				links[station.id] = true
	week["links"] = links.size()
	week["needed"] = ceili(net.stations.size() * 0.85)


## 运量、服务质量、覆盖率轮换，目标与奖金和票款分开记，避免刷榜。
func contract_target(period: Dictionary = week) -> int:
	match int(period["contract"]):
		0: return mini(45 + (int(period["number"]) - 1) * 10, 100)
		1: return 70
		_: return int(period["needed"])


func contract_value(period: Dictionary = week) -> int:
	match int(period["contract"]):
		0: return int(period["rides"])
		1: return satisfaction_percent(period["happy"], period["rides"])
		_: return int(period["links"])


func contract_text(period: Dictionary = week) -> String:
	var value := contract_value(period)
	var goal := contract_target(period)
	match int(period["contract"]):
		0:
			return Loc.t("本周送达 %d / %d 人", "Deliveries %d / %d") % [value, goal]
		1:
			return Loc.t("满意度 %d%% / %d%%，至少送达 30 人",
				"Satisfaction %d%% / %d%% · 30+ trips") % [value, goal]
		_:
			return Loc.t("运营站 %d / %d，至少送达 35 人",
				"Served stops %d / %d · 35+ trips") % [value, goal]


func contract_bonus() -> int:
	return CONTRACT_BONUS[int(week["contract"])]


func award_due() -> int:
	var required: int = [1, 30, 35][int(week["contract"])]
	if week["complete"] or week["rides"] < required or contract_target() <= 0:
		return 0
	if contract_value() < contract_target():
		return 0
	last_contract = int(week["contract"])
	last_bonus = contract_bonus()
	week["complete"] = true
	week["bonus"] = last_bonus
	grants += last_bonus
	return last_bonus


## 亏损由城市兜底，不让余额变负。汇总可在运营面板回看，不打断游戏。
func close_week(balance: int) -> int:
	var due := roundi(float(week["maintenance"]))
	var paid := mini(due, maxi(0, balance))
	week["paid"] = paid
	maintenance_paid += paid
	history.push_front(week)
	if history.size() > HISTORY:
		history.pop_back()
	_begin(int(week["number"]) + 1)
	return paid


## 0 是进行中的一周。只有两份已结算账本才比较环比增量，避免把半周当成整周。
func spending(index: int) -> Dictionary:
	if index < 0 or index > history.size():
		return {}
	var now: Dictionary = week if index == 0 else history[index-1]
	var prev: Dictionary = history[index] if index > 0 and index < history.size() else {}
	var largest := 0
	var category := ""
	for key in ["fleet","construction","paid"]:
		var cost := roundi(float(now.maintenance)) if key=="paid" and index==0 else int(now[key])
		var increase := cost - int(prev.get(key,0))
		if increase > largest:
			largest = increase
			category = key
	return {"key":category, "amount":largest, "compared":not prev.is_empty()}


func spend_label(index: int) -> String:
	var info := spending(index)
	if info.is_empty():
		return ""
	if info.key == "":
		return Loc.t("各项支出均未增加","No spending increases") if info.compared else Loc.t("尚无支出","No spending yet")
	var name: String = {"fleet":Loc.t("车辆","Fleet"), "construction":Loc.t("建设","Works"), "paid":Loc.t("维护","Upkeep")}[info.key]
	if info.compared:
		return Loc.t("增加最多   %s  +%d","Largest rise   %s  +%d") % [name,info.amount]
	return Loc.t("最大支出   %s  %d","Top cost   %s  %d") % [name,info.amount]


func to_dict() -> Dictionary:
	var result := {}
	for key in FIELDS:
		result[key] = get(key)
	return result.duplicate(true)


func restore(data: Dictionary) -> void:
	for key in FIELDS:
		if data.has(key):
			set(key, data[key])
