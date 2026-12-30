extends RefCounted
## 地图编辑器：河道描边、自定义地图序列化、分享码往返、CityMap 转换。

static func run(h: TestHarness) -> void:
	_test_editor_band(h)
	_test_map_share(h)
	_test_terrain_brushes(h)


static func _test_editor_band(h: TestHarness) -> void:
	h.section("map_editor/band")
	var points := PackedVector2Array([
		Vector2(300, 500), Vector2(700, 480), Vector2(1100, 620), Vector2(1600, 560),
	])
	var band := CityMaps.editor_band(points, 100.0)
	h.check(band.size() >= 3, "编辑器河道有有效多边形")
	var area := 0.0
	for i in band.size():
		var p := band[i]
		var q := band[(i + 1) % band.size()]
		area += p.x * q.y - q.x * p.y
	h.check(absf(area) > 1000.0, "河道多边形有面积")


static func _test_map_share(h: TestHarness) -> void:
	h.section("map_editor/share")
	var points := PackedVector2Array([
		Vector2(400, 300), Vector2(800, 500), Vector2(1400, 420), Vector2(1900, 700),
	])
	var band := CityMaps.editor_band(points, 120.0)
	var map := CustomMapStore.new_map([band], 120.0, "测试地图")
	h.check(String(map["id"]).begins_with("custom_"), "自定义地图 id 前缀")
	h.eq(CustomMapStore.to_city_map(map).rivers.size(), 1, "转换为 CityMap 后保留 1 条河")

	var code := CustomMapStore.share_code(map)
	h.check(code.length() > 20, "分享码非空")
	var decoded := CustomMapStore.decode_share(code)
	h.eq(String(decoded.get("name_zh", "")), "测试地图", "分享码保留地图名")
	var city := CustomMapStore.to_city_map(decoded)
	h.eq(city.rivers.size(), 1, "分享码导入后保留河道")
	h.check(city.is_custom, "自定义地图标记为 custom（每日挑战只在官方地图里随机）")
	h.eq(CustomMapStore.decode_share("not-a-code").size(), 0, "非法分享码被拒绝")


static func _test_terrain_brushes(h: TestHarness) -> void:
	h.section("map_editor/terrain")
	var editor := preload("res://map_editor/map_editor.gd").new()
	editor._run_action("hill")
	editor.current_center = PackedVector2Array([Vector2(380, 450), Vector2(540, 740)])
	editor._finish_stroke()
	var dry := editor._map_data()
	h.check(CustomMapStore._valid_map(dry), "纯山地可保存")
	h.eq(CustomMapStore.to_city_map(dry).start_tunnels, 2, "自制山地开局配隧道")
	editor._run_action("reason")
	editor.current_center = PackedVector2Array([Vector2(1300, 390)])
	editor._finish_stroke()
	editor._run_action("water")
	editor.current_center = PackedVector2Array([Vector2(885, 15), Vector2(930, 1170)])
	editor._finish_stroke()
	var spec := editor._map_data()
	var map := CustomMapStore.decode_share(CustomMapStore.share_code(spec))
	h.check(not map.is_empty(), "三层地形分享码可读")
	var city := CustomMapStore.to_city_map(map)
	h.eq(city.rivers.size(), 1, "分享码保留水域")
	h.eq(city.mountains.size(), 1, "分享码保留山地")
	h.eq(city.restricted_zones.size(), 1, "分享码保留禁建区")
	h.eq(city.restrictions, [CustomMapStore.REASONS.heritage], "分享码保留禁建原因")
	var payload := {"id": city.id, "rivers": CustomMapStore.pack_layers(map)}
	var decoded := CustomMapStore.unpack_layers(JSON.parse_string(JSON.stringify(payload)))
	h.eq(decoded.get("mountains"), map.mountains, "大厅格式保留山体轮廓")
	h.eq(decoded.get("reasons"), map.reasons, "大厅格式保留建造限制")
	payload.rivers[-1].terrain_version = 99
	h.check(CustomMapStore.unpack_layers(payload).is_empty(), "未知地形版本不降级成纯水域")
	var malformed := map.duplicate(true)
	malformed.reasons = []
	h.check(CustomMapStore.decode_share(CustomMapStore.share_code(malformed)).is_empty(), "拒绝缺失禁建原因的分享码")
	editor._run_action("undo")
	h.check(editor.rivers.is_empty() and editor.reasons == ["heritage"], "撤销只移除最后一笔")
	editor._run_action("clear")
	h.check(editor.mountains.is_empty() and editor.reserves.is_empty(), "所有图层均可清空")
	editor._run_action("undo")
	h.check(editor.mountains.size() == 1 and editor.reserves.size() == 1, "清空后可恢复全部图层")
	editor._apply_map(map)
	h.eq(editor.reasons, ["heritage"], "编辑器读回保护区属性")
	var level := LevelData.new()
	city.configure(level)
	level.development_mode = true
	var net := MetroNetwork.new(level)
	net.add_station(Vector2(605, 277), 0)
	var sim := Simulation.new(net, level, RandomNumberGenerator.new())
	var data := NetworkCheckpoint.capture(sim, RunConfig.development(), city, 44, 1.0)
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(data))
	h.check(NetworkCheckpoint.valid(snapshot), "包含三层自制地形的进度可读")
	var saved := NetworkCheckpoint.saved_city(snapshot)
	h.eq(saved.mountains, city.mountains, "存档恢复自制地图的山脉")
	h.eq(saved.restrictions, city.restrictions, "存档恢复自制地图的禁建原因")
	editor.free()
