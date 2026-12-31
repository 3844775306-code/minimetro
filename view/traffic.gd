extends RefCounted
## 与 tools/build_traffic.gd 共用逻辑像素。只缓存图形，位置、旋转、载客与遮挡仍逐帧计算。
const SHEET := preload("res://art/traffic.svg")
const RESOLUTION := 3.0
const VEHICLE := Vector2(112,64)
const STAMP := Vector2(56,56)
const RIDER := Vector2(28,28)


static func paint(node: CanvasItem, pos: Vector2, offset: Vector2, cell: Vector2,
		factor := 1.0, tint := Color.WHITE) -> void:
	var size := cell*factor
	node.draw_texture_rect_region(SHEET,Rect2(pos-size*0.5,size),
		Rect2(offset*RESOLUTION,cell*RESOLUTION),tint)


static func station(node: CanvasItem, shape: int, danger: bool, factor: float) -> void:
	paint(node,Vector2.ZERO,Vector2(56*shape,56 if danger else 0),STAMP,factor)


static func badge(node: CanvasItem, pos: Vector2, index: int, factor := 1.0, tint := Color.WHITE) -> void:
	paint(node,pos,Vector2(56*index,232),STAMP,factor,tint)


static func train(node: CanvasItem, index: int, tint := Color.WHITE) -> void:
	paint(node,Vector2.ZERO,Vector2(112*index,168),VEHICLE,1.0,tint)


static func seat(node: CanvasItem, pos: Vector2, shape: int, factor := 1.0) -> void:
	paint(node,pos,Vector2(28*shape,112),RIDER,factor)


static func waiting(node: CanvasItem, pos: Vector2, shape: int, night: bool, compact: bool) -> void:
	paint(node,pos,Vector2(28*shape+(336 if night else 0),140),RIDER,0.87 if compact else 1.0)
