extends RefCounted
## 给定站序，在合法的八向通道中分配整条线的桥隧。每层保留不同的进站方向，
## 为每组可供后续通行的桥隧余额，分别保留三种策略的最优前缀。
enum { SHORTEST, ECONOMY, FASTEST }
const NAMES := [["最短距离", "Shortest"], ["节省工程", "Save works"], ["最快通行", "Fastest"]]
const CACHE_LIMIT := 384

var net: MetroNetwork
var _cache := {}


class Leg:
	var survey: TerrainSurvey
	var key: String
	var lead: Vector2
	var tail: Vector2
	var seconds: float

	func _init(a: Station, b: Station, plan: TerrainSurvey, level: LevelData) -> void:
		survey = plan
		key = LineGeometry.segment_key(a.id, b.id)
		var raw := LineGeometry.octilinear_route([a, b], plan.flips, false, PackedInt32Array(), plan.detours)
		lead = raw[1] - raw[0]
		tail = raw[-1] - raw[-2]
		seconds = Routing.leg_seconds(plan.path, level, plan)[0]


class Prefix:
	var previous: Prefix
	var first: Leg
	var last: Leg
	var works := Vector2i.ZERO
	var length := 0.0
	var seconds := 0.0

	# 同一组前缀后面将加上相同代价。这里不逐段舍入，避免长线上反复舍入累积误差。
	func better(other: Prefix, policy: int) -> bool:
		var count := works.x + works.y
		var old_count := other.works.x + other.works.y
		if policy == FASTEST and absf(seconds - other.seconds) > 0.000001:
			return seconds < other.seconds
		if policy == SHORTEST and absf(length - other.length) > 0.0001:
			return length < other.length
		if count != old_count:
			return count < old_count
		if policy == ECONOMY and works.y != other.works.y:
			return works.y < other.works.y
		if absf(length - other.length) > 0.0001:
			return length < other.length
		return seconds < other.seconds

	func score(policy: int) -> Array:
		var meters := roundi(length * 10.0)
		var ms := roundi(seconds * 1000.0)
		var count := works.x + works.y
		if policy == ECONOMY:
			return [count, works.y, meters, ms]
		if policy == FASTEST:
			return [ms, count, meters]
		return [meters, count, ms]


func _init(network: MetroNetwork) -> void:
	net = network


static func title(policy: int) -> String:
	return Loc.t(NAMES[policy][0], NAMES[policy][1])


## 中间站圆角只取决于相邻两段的切向和长度。环线首站只有速度折减。
static func _join(incoming: Vector2, outgoing: Vector2, seam := false) -> Vector2:
	var angle := absf(incoming.angle_to(outgoing))
	if angle < 0.03:
		return Vector2.ZERO
	var delta := 0.0
	if not seam:
		var points := LineGeometry._round_corners(PackedVector2Array([-incoming, Vector2.ZERO, outgoing]))
		delta = -incoming.length() - outgoing.length()
		for i in points.size() - 1:
			delta += points[i].distance_to(points[i + 1])
	return Vector2(delta, delta / Train.MAX_SPEED + Routing.corner_seconds(LineGeometry._angle_to_factor(angle)))


func _choices(a: Station, b: Station, budget: Vector2i) -> Array[Leg]:
	var key := [a.id, a.pos, b.id, b.pos, budget]
	if _cache.has(key):
		return _cache[key]
	var result: Array[Leg] = []
	for survey in net.segment_choices(a, b, budget):
		result.append(Leg.new(a, b, survey, net.level))
	if a.id >= 0 and b.id >= 0:
		if _cache.size() >= CACHE_LIMIT:
			_cache.erase(_cache.keys()[0])
		_cache[key] = result
	return result


## 当剩余路段用尽所有候选中的最大开销也不会超支时，更多余量不再影响可选路径。
## 此时无需为每种工程计数逐对比较。环线额外记住首段以计算闭合处的速度。
func _advance(previous: Array, choices: Array[Leg], budget: Vector2i, loop: bool,
		minimum: Vector2i, maximum: Vector2i) -> Array:
	var all := []
	for leg in choices:
		var groups := {}
		var joins := {}
		for state: Prefix in previous:
			var cost := state.works + leg.survey.cost()
			if cost.x + minimum.x > budget.x or cost.y + minimum.y > budget.y:
				continue
			var next := Prefix.new()
			next.previous = state
			next.first = state.first if state.first != null else leg
			next.last = leg
			next.works = cost
			if not joins.has(state.last):
				joins[state.last] = _join(state.last.tail, leg.lead) if state.last != null else Vector2.ZERO
			var turn: Vector2 = joins[state.last]
			next.length = state.length + leg.survey.path.total_length + turn.x
			next.seconds = state.seconds + leg.seconds + turn.y
			var key := (cost + maximum - budget).max(Vector2i.ZERO)
			var group: Variant = [key, next.first] if loop else key
			if not groups.has(group):
				groups[group] = [next, next, next]
				continue
			var winners: Array = groups[group]
			for policy in NAMES.size():
				if next.better(winners[policy], policy):
					winners[policy] = next
		for winners: Array in groups.values():
			for policy in NAMES.size():
				if winners.find(winners[policy]) == policy:
					all.append(winners[policy])
	return all


## changed 之外（例如已手工指定过途经点的旧区间）按原走向计入预算，不代改。
## 三种准则可以收敛到同一条路径。无解返回空，调用方沿用现有缺口诊断。
func compare(stops: Array[Station], loop: bool, flips: Dictionary, detours: Dictionary,
		budget: Vector2i, changed: Array) -> Array[TerrainSurvey]:
	if stops.size() < 2 or budget.x < 0 or budget.y < 0:
		return []
	var segments := []
	var required := Vector2i.ZERO
	var maximum := Vector2i.ZERO
	for i in range(stops.size() if loop else stops.size() - 1):
		var a := stops[i]
		var b := stops[(i + 1) % stops.size()]
		var choices: Array[Leg] = []
		if changed.has(i):
			choices = _choices(a, b, budget)
		else:
			var original := net.route_survey([a, b], false, flips, detours)
			if original.allowed(budget):
				choices.append(Leg.new(a, b, original, net.level))
		if choices.is_empty():
			return []
		var low := choices[0].survey.cost()
		var high := low
		for leg in choices:
			low = low.min(leg.survey.cost())
			high = high.max(leg.survey.cost())
		required += low
		maximum += high
		if required.x > budget.x or required.y > budget.y:
			return []
		segments.append([choices, low, high])
	var states := [Prefix.new()]
	for segment in segments:
		required -= segment[1]
		maximum -= segment[2]
		states = _advance(states, segment[0], budget, loop, required, maximum)
		if states.is_empty():
			return []
	if loop:
		for state: Prefix in states:
			state.seconds += _join(state.last.tail, state.first.lead, true).y
	var results: Array[TerrainSurvey] = []
	var verified := {}
	for policy in NAMES.size():
		var scores := {}
		for state: Prefix in states:
			scores[state] = state.score(policy)
		states.sort_custom(func(a, b): return scores[a] < scores[b])
		for state: Prefix in states:
			if not verified.has(state):
				verified[state] = _verify(stops, loop, state, budget)
			if verified[state] != null:
				results.append(verified[state])
				break
		if results.size() <= policy:
			return []
	return results


func _verify(stops: Array[Station], loop: bool, state: Prefix, budget: Vector2i) -> TerrainSurvey:
	var turns := {}
	var bends := {}
	while state.last != null:
		var leg := state.last
		if leg.survey.flips.has(leg.key):
			turns[leg.key] = true
		if leg.survey.detours.has(leg.key):
			bends[leg.key] = leg.survey.detours[leg.key]
		state = state.previous
	var survey := net.route_survey(stops, loop, turns, bends)
	survey.rerouted = not bends.is_empty()
	return survey if survey.allowed(budget) else null
