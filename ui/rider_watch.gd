extends RefCounted
## 仅持有玩家主动关注的乘客。到达后清空引用，查询不占用运营寻路表。
const Journeys := preload("res://sim/journey_book.gd")
var rider: Passenger
var where := {}
var label := ""
var target := -1
var _version := -1
var _next := 0.0


func set_rider(passenger: Passenger) -> void:
	rider = passenger
	where = {}
	label = ""
	target = -1
	_next = 0.0
	_version = -1


func refresh(sim: Simulation) -> void:
	if rider == null:
		return
	if _version == sim.network.version and sim.elapsed < _next and not where.is_empty() and where.group.has(rider):
		return
	var book := Journeys.new(sim)
	where = book.locate(rider)
	_version = sim.network.version
	_next = sim.elapsed + 0.75
	if where.is_empty():
		set_rider(null)
		return
	var trip := book.inspect(where)
	target = trip.get("destination", rider.destination_id)
	var endpoint := "#%02d" % (target + 1) if target >= 0 else Shape.landmark_name(rider.target_shape)
	var position := Loc.t("候车 #%02d", "Waiting #%02d") % (where.station.id + 1) if where.station != null \
		else Loc.t("%d 线 · %d 号车", "L%d · Train %d") % [where.line.id + 1, where.train.id + 1]
	var estimate := Loc.t("待重算", "Pending") if trip.is_empty() else Loc.t("约 %.1f 秒", "~ %.1f s") % trip.eta
	label = Loc.t("%s  →  %s    ·    %s    ·    已换乘 %d 次", "%s  →  %s    ·    %s    ·    %d transfers") % [
		position, endpoint, estimate, rider.transfers]


func point(counts: bool) -> Vector2:
	if rider == null or where.is_empty():
		return Vector2.INF
	var index: int = where.group.find(rider)
	if index < 0:
		return Vector2.INF
	if where.train != null:
		return TrainView.rider_position(where.train, where.line, index)
	if counts or index >= PassengerLayer._visible_count(where.station):
		return where.station.pos
	return where.station.pos + PassengerLayer._slot_offset(index)
