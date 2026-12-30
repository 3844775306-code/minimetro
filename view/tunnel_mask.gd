extends RefCounted
## 每张地图只构建一次单通道遮挡图。水面优先于山体，与 TerrainSurvey 一致。
const MASK = preload("res://view/tunnel_mask.gdshader")


static func create(level: LevelData) -> ShaderMaterial:
	if level.mountain_zones.is_empty() or DisplayServer.get_name() == "headless":
		return null
	var material := ShaderMaterial.new()
	material.shader = MASK
	material.set_shader_parameter("world_size", level.world_size)
	material.set_shader_parameter("hills", ImageTexture.create_from_image(raster(level)))
	return material


static func raster(level: LevelData) -> Image:
	var img := Image.create_empty(int(level.world_size.x), int(level.world_size.y), false, Image.FORMAT_R8)
	for area in level.mountain_zones:
		_fill(img, area, Color.WHITE)
	for lake in level.rivers:
		_fill(img, lake, Color.BLACK)
	return img


## 只在每条边穿过的扫描行求交。半开区间避免多边形顶点被重复计算。
static func _fill(img: Image, points: PackedVector2Array, tint: Color) -> void:
	if points.size() < 3:
		return
	var rows := {}
	for i in points.size():
		var a := points[i-1]
		var b := points[i]
		if a.y > b.y:
			var swap := a
			a = b
			b = swap
		var lo := maxi(0, ceili(a.y - 0.5))
		var hi := mini(img.get_height(), ceili(b.y - 0.5))
		if hi <= lo:
			continue
		var slope := (b.x - a.x) / (b.y - a.y)
		for y in range(lo, hi):
			if not rows.has(y):
				rows[y] = []
			rows[y].append(clampi(ceili(a.x + (y + 0.5 - a.y) * slope - 0.5), 0, img.get_width()))
	for y in rows:
		var row: Array = rows[y]
		row.sort()
		for i in range(1, row.size(), 2):
			if row[i] > row[i-1]:
				img.fill_rect(Rect2i(row[i-1], y, row[i] - row[i-1], 1), tint)
