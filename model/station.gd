class_name Station
extends RefCounted
## 站点模型（纯数据，不依赖 Node）。
## 渲染、拾取、模拟都只读它；改结构走 MetroNetwork。

var id: int = 0
var shape: int = Shape.Kind.CIRCLE
var pos: Vector2 = Vector2.ZERO

## 基础容量 6，换乘中心再加 6，发展模式的每级候车厅再加 4。
var capacity: int = 6
## 发展模式的站区与设施等级。扩容不占用、也不替代可拖放的换乘中心。
var platforms := 1
var transfer_level := 0
var expansions := 0
var district := -1
## 临时封站由城市事件恢复，不是站区的永久属性。
var closed := false
var development := 0.0
var activity := 0
const CITY_FIELDS := ["platforms", "transfer_level", "expansions", "district", "development", "activity"]

## 等待上车的乘客（Arrival 顺序即上车优先级）。
var waiting: Array[Passenger] = []
## 已排除“当前位置就是目的地”的队首长度。只在运行时使用，读档后重新检查。
var checked_waiting := 0

## 派生缓存：经过本站的线路 id（由 MetroNetwork._rebuild_station_lines 维护）。
## 只存 id 不存对象：若直接持有 MetroLine，会与 MetroLine.stops 形成引用环，RefCounted 永远不释放。
var line_ids: Array[int] = []

## M2：>0 表示正在溢出倒计时。
var overload_timer: float = 0.0

## 有列车正在本站逐个上下客（视图据此画提示环）
var boarding := false
## 开局站和固定关卡默认已成熟，新建站逐步聚集出发客流。
var opened_at := -1000.0
var last_visit := -1.0
var last_full := -1.0
var peak_waiting := 0


func _init(p_id: int = 0, p_shape: int = Shape.Kind.CIRCLE, p_pos: Vector2 = Vector2.ZERO) -> void:
	id = p_id
	shape = p_shape
	pos = p_pos


func remove_waiting(index: int) -> void:
	waiting.remove_at(index)
	if index < checked_waiting:
		checked_waiting -= 1


func is_hub() -> bool:
	return capacity - 4 * expansions > 6


func transfer_factor() -> float:
	return (0.65 if is_hub() else 1.0) * pow(0.75, transfer_level)


func service_interval() -> float:
	var base := Train.DWELL_PER_PASSENGER_INTERCHANGE if is_hub() else Train.DWELL_PER_PASSENGER
	return base * pow(0.8, transfer_level)


func upgrade_price(item: String) -> int:
	var rank := -1
	var cost := 0
	match item:
		"platform":
			rank = platforms - 1
			cost = 20
		"transfer":
			rank = transfer_level
			cost = 14
		"capacity":
			rank = expansions
			cost = 12
	return cost + rank * 10 if rank in [0, 1] else 0


func display_name() -> String:
	return "站 %d" % (id + 1)
