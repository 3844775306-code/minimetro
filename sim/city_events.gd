extends RefCounted
## 用城市周历排定事件，不抽取发客/地图随机数。关掉事件立即解除限速和临时客流。
const REPAIR_SPEED := 0.45
const CONTROL_SPEED := 0.55
const CALENDAR := [
	[35, 11, "match"], [72, 18, "opening"], [94, 12, "repair"], [123, 28, "holiday"],
]
const FIELDS := ["enabled", "slot", "active", "station_id", "line_id", "bridge", "ends_at", "business_id"]
const SIGHTS := [Shape.Kind.STAR, Shape.Kind.DIAMOND, Shape.Kind.SEMICIRCLE, Shape.Kind.CLOVER, Shape.Kind.RING]
var enabled := true
var slot := -1
var active := ""
var station_id := -1
var line_id := -1
var bridge := Vector2.ZERO
var ends_at := 0.0
var business_id := -1
var _track_version := -1
var _span := Vector2.ZERO


static func _index(time: float) -> int:
	var clock := fposmod(time, 168.0)
	for i in CALENDAR.size():
		var event: Array = CALENDAR[i]
		if clock >= event[0] and clock < event[0] + event[1]:
			return i
	return -1


static func title(kind: String) -> String:
	match kind:
		"match": return Loc.t("比赛散场", "Match crowds")
		"opening": return Loc.t("新商圈开业", "New business district")
		"closure": return Loc.t("车站封闭", "Station closure")
		"control": return Loc.t("临时交通管制", "Speed restriction")
		"repair": return Loc.t("桥梁检修", "Bridge works")
		"holiday": return Loc.t("假日旅游潮", "Holiday travel")
	return ""


func upcoming(time: float) -> String:
	if not enabled:
		return ""
	var clock := fposmod(time, 168.0)
	for event in CALENDAR:
		if event[0] > clock:
			return Loc.t("%s · %d 小时后", "%s · in %d h") % [title(event[2]), ceili(event[0] - clock)]
	return Loc.t("%s · %d 小时后", "%s · in %d h") % [title("match"), ceili(203.0 - clock)]


func headline(time: float) -> String:
	if not enabled or active == "":
		return ""
	var focus := ""
	if station_id >= 0:
		focus = Loc.t("  %d 号站", "  Stop %d") % (station_id + 1)
	elif line_id >= 0:
		focus = Loc.t("  %d 号线限速", "  Line %d slowed") % (line_id + 1)
	return Loc.t("%s%s   ·   剩 %d 小时", "%s%s   ·   %d h left") % [
		title(active), focus, maxi(0, ceili(ends_at - time))]


func configure(value: bool, net: MetroNetwork, time: float) -> void:
	enabled = value
	if not enabled:
		_clear()
	else:
		sync(net, time)


func _clear() -> void:
	active = ""
	slot = -1
	station_id = -1
	line_id = -1
	bridge = Vector2.ZERO
	_span = Vector2.ZERO
	_track_version = -1
	ends_at = 0.0


## 战役按分期触发事件，不叠加普通周历。读档时重建限速区间与封站状态。
func respond(net: MetroNetwork, time: float, kind: String, number: int, quick: bool) -> void:
	_clear()
	active = kind
	if active == "repair":
		_select_crossing(net, 0)
		if active.is_empty():
			active = "control"
	if active == "control":
		for line in net.lines:
			if line.has_service() or line_id < 0:
				line_id = line.id
			if line.has_service():
				break
		if line_id < 0:
			active = "closure"
	if active == "closure":
		station_id = number
	ends_at = time + (5.0 if quick else 22.0)
	sync(net, time)


func _sync_incident(net: MetroNetwork, time: float) -> void:
	if active == "":
		return
	var st := net.station_by_id(station_id) if active == "closure" else null
	if time >= ends_at:
		if st != null:
			st.closed = false
		_clear()
	elif st != null:
		st.closed = true
	elif active == "repair":
		_locate_crossing(net)
	elif active == "control" and net.line_by_id(line_id) == null:
		_clear()


func sync(net: MetroNetwork, time: float) -> void:
	if net.level.campaign:
		_sync_incident(net, time)
		return
	if not enabled or net.level.mission_id != "":
		return
	var index := _index(time)
	var week := floori(time / 168.0)
	var next := week * CALENDAR.size() + index if index >= 0 else -1
	if next != slot:
		_clear()
		if index < 0 or net.stations.is_empty():
			return
		slot = next
		var row: Array = CALENDAR[index]
		active = row[2]
		ends_at = week * 168.0 + row[0] + row[1]
		match active:
			"repair": _select_crossing(net, week)
			"opening", "match":
				station_id = _venue(net, week)
				if active == "opening":
					business_id = station_id
	if active == "repair":
		_locate_crossing(net)


func _venue(net: MetroNetwork, week: int) -> int:
	var best := -INF
	var venue := -1
	for st in net.stations:
		var score := 2.0 * mini(3, st.line_ids.size()) + float(posmod(st.id + week, 7)) / 10.0
		if active == "match":
			if st.shape == Shape.Kind.OCTAGON:
				score += 10.0
		else:
			if st.shape == Shape.Kind.TRIANGLE:
				score += 1.5
			score += minf(2.0, maxf(0.0, st.opened_at) / 100.0)
		if score > best:
			best = score
			venue = st.id
	return venue


func _select_crossing(net: MetroNetwork, week: int) -> void:
	var spans := []
	for line in net.lines:
		for span in net.line_survey(line).water:
			spans.append([line.id, line.geometry.sample((span.x + span.y) * 0.5).origin])
	if spans.is_empty():
		active = ""
		return
	var selected: Array = spans[week % spans.size()]
	line_id = selected[0]
	bridge = selected[1]


## 施工只作用于这一座桥。改线拆掉它或绕开时不会把检修转移给另一条河。
func _locate_crossing(net: MetroNetwork) -> void:
	var line := net.line_by_id(line_id)
	if line == null:
		active = ""
		return
	if _track_version == line.version:
		return
	_track_version = line.version
	for span in net.line_survey(line).water:
		var pos := line.geometry.sample((span.x + span.y) * 0.5).origin
		if pos.distance_to(bridge) < 12.0:
			_span = span
			return
	active = ""


func repair_line() -> int:
	return line_id if enabled and active == "repair" else -1


func repair_span() -> Vector2:
	return _span if repair_line() >= 0 else Vector2.ZERO


func speed_factor(train: Train, loop_length := 0.0) -> float:
	if active == "control" and train.line_id == line_id:
		return CONTROL_SPEED
	if not enabled or active != "repair" or train.line_id != line_id or train.legacy_active:
		return 1.0
	# 逆行穿过环线接缝时，列车在到站前记录的是负里程。
	var distance := fposmod(train.dist, loop_length) if loop_length > 0.001 else train.dist
	return REPAIR_SPEED if distance >= _span.x and distance <= _span.y else 1.0


func demand_factor(time: float) -> float:
	if not enabled:
		return 1.0
	match _index(time):
		0: return 1.32
		1: return 1.18
		3: return 1.24
	return 1.0


func origin_factor(st: Station) -> float:
	if not enabled:
		return 1.0
	if active == "match" and station_id == st.id:
		return 8.0
	if active == "holiday" and st.shape in SIGHTS:
		return 2.3
	if business_id == st.id:
		return 1.8 if active == "opening" else 1.18
	return 1.0


func destination(net: MetroNetwork, origin: Station, rng: RandomNumberGenerator) -> Station:
	if not enabled:
		return null
	if active == "opening" and origin.id != station_id and rng.randf() < 0.28:
		return net.station_by_id(station_id)
	if active == "holiday" and rng.randf() < 0.45:
		var sights: Array[Station] = []
		for st in net.stations:
			if st != origin and st.shape in SIGHTS:
				sights.append(st)
		if not sights.is_empty():
			return sights[rng.randi_range(0, sights.size() - 1)]
	return null
