extends RefCounted
## 只统计实际送达和已投入运营的线路。解谜只读取内置关卡的本地星级。
const GOALS := {
	"first": [[1, 10, 50], "第一班车", "First service", "单局送达 %d 人", "Deliver %d riders in one run"],
	"hundred": [[100, 500, 1000], "百人同行", "Full house", "单局送达 %d 人", "Deliver %d riders in one run"],
	"thousand": [[1000, 2500, 5000], "千人之城", "Metropolis", "单局送达 %d 人", "Deliver %d riders in one run"],
	"loop": [[6, 10, 16], "绕城一周", "Around town", "运营一条至少 %d 站的环线", "Run a loop with at least %d stops"],
	"served": [[30, 45, 60], "全城通车", "Wide reach", "同时为 %d 站提供列车服务", "Serve %d stops at the same time"],
	"engineer": [[2, 4, 6], "山水之间", "Civil engineer", "桥隧均在运营，合计至少 %d 处", "Use both bridges and tunnels, %d crossings in all"],
	"transfer": [[20, 100, 300], "接驳有方", "Connections", "送达 %d 位换乘乘客", "Deliver %d riders after a transfer"],
	"happy": [[60, 300, 800], "准点抵达", "On time", "让 %d 位乘客满意抵达", "Deliver %d satisfied riders"],
	"fares": [[500, 2000, 5000], "票务达人", "Fare collector", "发展模式赚取 %d 票款", "Earn %d in development fares"],
	"peak": [[24, 40, 60], "高峰时刻", "Rush hour", "30 秒内送达 %d 位乘客", "Deliver %d riders in 30 seconds"],
	"puzzles": [[3, 8, 12], "调度全通", "Puzzle master", "通关 %d 个不同的内置关卡", "Clear %d different built-in puzzles"],
	"stars": [[12, 24, 36], "满天星", "All stars", "收集 %d 颗内置解谜星星", "Collect %d built-in puzzle stars"],
}
const CITIES := {
	"paper": [[45, 150, 500], "初次通车", "Opening day", "送达 %d 人", "Deliver %d riders"],
	"london": [[12, 50, 140], "老城来客", "Old town", "在老城站点送达 %d 人", "Deliver %d riders to the old city"],
	"paris": [[20, 80, 200], "街区环线", "Boulevard", "用环线送达 %d 人", "Deliver %d riders on loops"],
	"newyork": [[18, 75, 180], "岛间接驳", "Crosstown", "送达 %d 位换乘乘客", "Deliver %d riders after a transfer"],
	"berlin": [[15, 60, 150], "多中心", "Many centers", "在升级的换乘中心送达 %d 人", "Deliver %d riders to upgraded hubs"],
	"tokyo": [[30, 120, 300], "通勤枢纽", "Rush hubs", "在多线换乘站送达 %d 人", "Deliver %d riders to multi-line stops"],
	"shanghai": [[35, 140, 350], "浦江两岸", "River link", "用跨江线路送达 %d 人", "Deliver %d riders on bridge lines"],
	"chongqing": [[28, 100, 280], "穿山而行", "Through the hills", "用穿山线路送达 %d 人", "Deliver %d riders on tunnel lines"],
	"hongkong": [[18, 60, 150], "维港往来", "Across the bay", "北岸与港岛间送达 %d 人", "Deliver %d between Kowloon and HK Island"],
	"wuhan": [[6, 20, 60], "三镇相连", "Three towns", "三镇各接收 %d 位来自其他镇的乘客", "Bring %d riders from other towns to each town"],
	"guangzhou": [[24, 90, 240], "珠江潮汐", "Pearl tide", "居住区与商务带之间送达 %d 人", "Deliver %d between homes and the business belt"],
	"beijing": [[10, 40, 100], "内外通勤", "Inbound & out", "进内城和出内城各送达 %d 人", "Deliver %d each into and out of the center"],
}
const COUNTERS := ["trips", "city", "transfer", "0", "1", "2", "peak"]
var enabled := false
var counters := {}
var last_sample := -1.0
var dirty := false


static func spec(key: String) -> Array:
	return GOALS[key] if key in GOALS else CITIES[key]


static func title(key: String) -> String:
	var row := spec(key)
	return Loc.t(row[1], row[2])


static func targets(key: String) -> Array:
	return spec(key)[0]


static func rank_for(key: String, value: int) -> int:
	var earned := 0
	for threshold in targets(key):
		if value < threshold:
			break
		earned += 1
	return earned


static func next_target(key: String, value: int) -> int:
	return targets(key)[mini(2, rank_for(key, value))]


static func star_name(earned: int) -> String:
	return Loc.t(["未获得", "一星", "二星", "三星"][earned], ["Unranked", "1 star", "2 stars", "3 stars"][earned])


static func total(best: Dictionary, goals: Dictionary) -> int:
	var sum := 0
	for key in goals:
		sum += rank_for(key, best.get(key, 0))
	return sum


static func detail(key: String, value := 0) -> String:
	var row := spec(key)
	var target := next_target(key, value)
	if key == "first" and target == 1:
		return Loc.t("单局送达 1 人", "Deliver 1 rider in a run")
	return Loc.t(row[3], row[4]) % target


static func puzzle_totals(stars: Dictionary) -> Dictionary:
	var cleared := 0
	var total := 0
	for id in DispatchPuzzles.IDS:
		var count := clampi(int(stars.get(id, 0)), 0, 3)
		total += count
		cleared += int(count > 0)
	return {"puzzles": cleared, "stars": total}


static func valid(row: Variant) -> bool:
	if not row is Dictionary:
		return false
	for key in row:
		if key not in COUNTERS or not row[key] is int or row[key] < 0 or row[key] > 2000000000:
			return false
	return true


func _add(key: String) -> void:
	counters[key] = int(counters.get(key, 0)) + 1


func deliver(sim, rider: Passenger, station: Station, line_id: int) -> void:
	if not enabled or line_id < 0:
		return
	_add("trips")
	if rider.transfers > 0:
		_add("transfer")
	var id: String = sim.city.id
	var qualified := false
	match id:
		"paper": qualified = true
		"london": qualified = sim.city.area(station.pos) == 1
		"newyork": qualified = rider.transfers > 0
		"berlin": qualified = station.is_hub()
		"tokyo": qualified = station.line_ids.size() >= 2
		"paris", "shanghai", "chongqing":
			var line: MetroLine = sim.network.line_by_id(line_id)
			if line != null:
				match id:
					"paris": qualified = line.is_loop
					"shanghai": qualified = not sim.network.line_survey(line).water.is_empty()
					"chongqing": qualified = not sim.network.line_survey(line).tunnels.is_empty()
		"hongkong", "guangzhou", "wuhan", "beijing":
			var from: int = sim.city.area(rider.origin_pos)
			var to: int = sim.city.area(station.pos)
			if from == to or rider.origin_pos == Vector2.ZERO:
				return
			if id in ["wuhan", "beijing"]:
				_add(str(to))
			else:
				qualified = id == "guangzhou" or (from != 2 and to != 2)
	if qualified:
		_add("city")


func city_score(id: String) -> int:
	if id in ["wuhan", "beijing"]:
		var low := mini(counters.get("0", 0), counters.get("1", 0))
		return mini(low, counters.get("2", 0)) if id == "wuhan" else low
	return counters.get("city", 0)


## 进度页给出下一颗星还需的实际送达人数。每名乘客只能补一个目的地的缺口。
## 判星仍使用 city_score 的最小值，避免客流大的方向抵扣其他方向的任务。
func city_progress(id: String) -> Dictionary:
	var score := city_score(id)
	var goal := next_target(id, score)
	var parts := [[Loc.t("本局进度", "This run"), score]]
	if id == "wuhan":
		parts = [[Loc.t("汉口", "Hankou"), counters.get("0", 0)],
			[Loc.t("汉阳", "Hanyang"), counters.get("1", 0)],
			[Loc.t("武昌", "Wuchang"), counters.get("2", 0)]]
	elif id == "beijing":
		parts = [[Loc.t("进城", "In"), counters.get("1", 0)],
			[Loc.t("出城", "Out"), counters.get("0", 0)]]
	var remaining := 0
	for part in parts:
		remaining += maxi(0, goal - int(part[1]))
	return {"parts": parts, "remaining": remaining, "goal": goal}


func measure(sim) -> Dictionary:
	if not enabled:
		return {}
	last_sample = sim.elapsed
	var trips: int = counters.get("trips", 0)
	var values := {"first": trips, "hundred": trips, "thousand": trips, "transfer": counters.get("transfer", 0),
		"happy": sim.ops.happy, "peak": counters.get("peak", 0), "fares": sim.coins_earned if sim.is_development() else 0}
	var served := {}
	var loop := 0
	var bridges := 0
	var tunnels := 0
	for line in sim.network.lines:
		if not line.has_service():
			continue
		for st in line.stops:
			served[st.id] = true
		if line.is_loop:
			loop = maxi(loop, line.stops.size())
		var survey: TerrainSurvey = sim.network.line_survey(line)
		bridges += survey.water.size()
		tunnels += survey.tunnels.size()
	values["served"] = served.size()
	values["loop"] = loop
	values["engineer"] = bridges + tunnels if mini(bridges, tunnels) > 0 else mini(1, bridges + tunnels)
	if sim.city.id in CITIES:
		values[sim.city.id] = city_score(sim.city.id)
	return values


## 保留单局最好值。跨局相加的只有内置解谜星级。
static func merge(best: Dictionary, values: Dictionary) -> Array[String]:
	var unlocked: Array[String] = []
	for key in values:
		if key not in GOALS and key not in CITIES:
			continue
		var before: int = best.get(key, 0)
		var now := mini(targets(key)[2], values[key])
		if now > before:
			best[key] = now
			if rank_for(key, now) > rank_for(key, before):
				unlocked.append(key)
	return unlocked
