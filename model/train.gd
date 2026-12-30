class_name Train
extends RefCounted
## 列车：在所属线路的弧长域上往返；车厢挂在单列车上（每节 +6 容量）。
## 只存 line_id 不存 line 引用 —— 否则 MetroLine.trains 与 Train.line 会成环。
##
## 运动学：带加速度/减速度的速度模型。进站前按剩余距离刹车，出站逐渐加速；
## 弯道按转角比例限速；无人上下车时保持速度直接驶过车站。

## 最高速度 / 加速度 / 减速度都比初版下调 40%，让行驶更慢、更易看清。
const MAX_SPEED := 126.0
const ACCEL := 90.0
const DECEL := 144.0
## 基础上下客间隔。车站的站台数量和换乘通道等级决定实际停靠时长。
const DWELL_PER_PASSENGER := 0.5
const DWELL_PER_PASSENGER_INTERCHANGE := 0.3
const BASE_CAPACITY := 6
const CARRIAGE_CAPACITY := 6

enum State { MOVING, DWELL }

var id: int = 0
var line_id: int = 0
## 新干线：最高速度是一般列车的 2 倍
var high_speed := false
## 仅用于自制关卡的参考方案，记部署点，不记录乘客或列车运行态。
var deployment := Vector2.ZERO
## 从库存临时调出，高峰结束后正常靠站清客再回库。
var peak_extra := false
## 交路以两个站号固定，增删其他站点不影响折返点。负值表示跑全线。
const FULL := Vector2i(-1, -1)
var section := FULL
## 潮汐临客从指定端点出发，峰期结束仍完成这趟单程再回库。
var duty := 0
## 满足上下客条件后，因发车间隔等待的起始时刻。
var ready_since := -1.0
## 最近一次全网估算时的载客数，和下一次刷新时刻一起保存。
var forecast_riders := 0

## 当前弧长位置与速度（速度不会突变，按 ACCEL/DECEL 变化）。
var dist: float = 0.0
var speed: float = 0.0
## 行进方向：+1 表示弧长增大方向。
var dir: int = 1
var state: int = State.DWELL
var dwell_left: float = 0.0
## 到站后的上下客队列，由 Simulation 按设施等级分批执行。
var stop_actions: Array[Dictionary] = []
var action_timer: float = 0.0
var action_interval: float = DWELL_PER_PASSENGER

## 当前所在站（DWELL）或目标站（MOVING）在下行线的站序。
var stop_index: int = 0
var target_index: int = 0
var target_dist: float = 0.0

## 挂在这列车上的车厢数（每节 +6 容量）。
var carriages: int = 0
var capacity: int = BASE_CAPACITY
var riders: Array[Passenger] = []

## 用于线路被编辑后重映射（几何版本号）。
var line_version: int = -1

## 编辑线路后"沿原线路行驶完"的旧几何与旧站序；完成后为 null。
var legacy_geometry: LineGeometry = null
var legacy_stops: Array[Station] = []
var legacy_active := false
var legacy_finishing := false
var legacy_lap_remaining := 0
## 旧线里"和改后线路不一样"的那一段（旧几何弧长范围），只有这段要收尾/画浅色
var legacy_range_start := 0.0
var legacy_range_end := 0.0

## 拖到别处时的"回库"过程：先停靠最近站放客，再移动到目标位置
var relocating := false
var relocate_line_id := 0
var relocate_pos := Vector2.ZERO
var relocate_docked := false


func refresh_capacity() -> void:
	capacity = BASE_CAPACITY + CARRIAGE_CAPACITY * carriages


## 本列车的最高速度（新干线 = 一般车 ×2）。
func speed_limit() -> float:
	return MAX_SPEED * (2.0 if high_speed else 1.0)


func is_full() -> bool:
	return riders.size() >= capacity


func seat_count() -> int:
	return riders.size()


## 改线后尚未回到新线路的列车仍沿原轨道显示和拾取。
func visible_track(line: MetroLine) -> LineGeometry:
	if legacy_active and legacy_geometry != null:
		return legacy_geometry.track()
	if line_version != line.version and line.edit_legacy_geometry != null \
			and line.edit_legacy_geometry.is_drawable():
		return line.edit_legacy_geometry.track()
	return line.geometry.track()


## 由实际落点沿线路找最近站。编辑器内预览、正常投车和跨线调度使用同一算法。
func place_on_line(line: MetroLine, pos: Vector2) -> void:
	var total := line.geometry.total_length
	var d := clampf(line.geometry.track().nearest_distance(pos), 0.0, total)
	for i in line.stops.size():
		if line.stops[i].pos.distance_squared_to(pos) <= 1.0:
			d = line.geometry.stop_offsets[i]
			break
	dist = d
	speed = 0.0
	state = Train.State.MOVING
	dwell_left = 0.0
	var offsets := line.geometry.stop_offsets
	var nearest := 0
	var best_diff := INF
	var loop_dir := 1
	for i in offsets.size():
		var diff := 0.0
		if line.is_loop:
			var forward := fposmod(offsets[i] - d, total) if total > 0.001 else 0.0
			var backward := fposmod(d - offsets[i], total) if total > 0.001 else 0.0
			diff = minf(forward, backward)
			if diff < best_diff:
				loop_dir = 1 if forward <= backward else -1
		else:
			diff = absf(offsets[i] - d)
		if diff < best_diff:
			best_diff = diff
			nearest = i
	if line.is_loop and line.stops.size() >= 3:
		# 环线也允许双向：按最近站台决定先往哪边开，后续保持该方向
		if best_diff <= 1.0:
			loop_dir = 1
			nearest = (nearest + 1) % line.stops.size()
		dir = loop_dir
		target_index = nearest
		var target := offsets[nearest]
		if dir > 0 and target <= d:
			target += total
		elif dir < 0 and target >= d:
			target -= total
		target_dist = target
		return
	var station_offset := offsets[nearest]
	if absf(station_offset - d) < 1.0:
		# 正好落在站上：朝向下一站（末站则朝前一站）
		if nearest < line.stops.size() - 1:
			dir = 1
			target_index = nearest + 1
			target_dist = offsets[nearest + 1]
		else:
			dir = -1
			target_index = nearest - 1
			target_dist = offsets[nearest - 1]
	else:
		dir = 1 if station_offset > d else -1
		target_index = nearest
		target_dist = station_offset
