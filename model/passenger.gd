class_name Passenger
extends RefCounted
## 普通乘客前往任一同类地标。定向通勤客认站号，只保留整数而不持有车站引用。

var target_shape: int = Shape.Kind.CIRCLE
var destination_id := -1
var spawn_time: float = 0.0
## 出发站位置（用于发展模式按里程计价的票价；手工测试乘客可为 ZERO）
var origin_pos: Vector2 = Vector2.ZERO
var queued_at := 0.0
var transfers := 0


func _init(p_target_shape: int = Shape.Kind.CIRCLE, p_spawn_time: float = 0.0,
		p_origin_pos: Vector2 = Vector2.ZERO) -> void:
	target_shape = p_target_shape
	spawn_time = p_spawn_time
	queued_at = p_spawn_time
	origin_pos = p_origin_pos


## 正形状编号与负目的站编号共享同一张反向寻路表，-1 保留给无目标。
func route_key() -> int:
	return -2 - destination_id if destination_id >= 0 else target_shape


func arrived_at(st: Station) -> bool:
	return destination_id == st.id if destination_id >= 0 else target_shape == st.shape
