extends "res://ui/transit_panel.gd"
## 与关卡工坊共享字体、步进器和命中表。画笔输入由独立场景接收。
var _preview_ink := preload("res://view/terrain_ink.gd").new()
var _preview_rect := Rect2()
var _preview_id := ""


func map_bounds(size: Vector2) -> Rect2:
	var tall := size.y > size.x*0.94
	var extent := Vector2(1050,2070) if tall else Vector2(2400,1340)
	var k := minf(size.x/extent.x,size.y/extent.y)
	var area := Rect2(35,358,980,490) if tall else Rect2(72,213,1712,856)
	return Rect2((size-extent*k)*0.5 + area.position*k,area.size*k)


func draw(size: Vector2) -> void:
	begin(size)
	var tall := narrow()
	rail_layout(Vector2(2400,1340),Vector2(1050,2070))
	var end := 1015 if tall else 2328
	var start := 35 if tall else 72
	nav_back(Loc.t("地图编辑器","Map editor"),1050 if tall else 2400,"back",Loc.t("返回","Back"))
	var file_name: String = h._name if h._name!="" else Loc.t("新建地图","New map")
	if not tall:
		face(file_name,r(863,17,862,109),35,TEAL)
	tool_button("new",r(end-463,6 if tall else 21,207,96),"plus",Loc.t("新建","New"),false,31)
	tab_button("save",r(end-237,7 if tall else 21,237,97),Loc.t("保存","Save"),true,35,TEAL)
	if tall:
		face(file_name,r(start,144,505,81),39)
		tool_button("undo",r(568,136,135,112),"undo")
		tool_button("redo",r(718,136,135,112),"redo")
		tool_button("clear",r(871,136,144,112),"erase")
	else:
		tool_button("undo",r(72,1123,220,115),"undo",Loc.t("撤销","Undo"),false,32)
		tool_button("redo",r(307,1123,218,115),"redo",Loc.t("重做","Redo"),false,32)
		tool_button("clear",r(552,1123,214,115),"erase",Loc.t("清空","Clear"),false,32)
	var counts := Loc.t("%d 片水域    %d 处山地    %d 个禁建区","Water  %d     Ridges  %d     Protected  %d") % [h.rivers.size(),h.mountains.size(),h.reserves.size()]
	face(counts,r(39,255,969,70) if tall else r(846,1099,965,72),31,TEAL)
	var x := 35 if tall else 1852
	var width := end-x
	var y := 1036 if tall else 209
	var tools := [
		["water","bridge",Loc.t("水域","Water")],
		["hill","hill",Loc.t("山地","Hills")],
		["reserve","off",Loc.t("禁建区","No build")],
	]
	if not tall:
		h.draw_line(at(x-35,208),at(x-35,1270),FAINT,2)
		face(Loc.t("地形画笔","Terrain brush"),r(x,y-20,width,83),40)
		y+=85
	for i in 3:
		var box := r(x+i*331,y,318,132) if tall else r(x,y+118*i,width,106)
		var id: String = tools[i][0]
		hits[id] = box
		var chosen: bool = id == h.brush
		var tone: Color = [Color("#176B88"),Color("#356746"),RED][i]
		fill(box,tone if chosen else MINT if box.has_point(mouse) else WHITE,16,FAINT)
		if i == 2:
			var pin := box.position + Vector2(56,box.size.y*0.5)
			h.draw_arc(pin,23,0,TAU,36,WHITE if chosen else tone,5,true)
			h.draw_line(pin-Vector2(16,16),pin+Vector2(16,16),WHITE if chosen else tone,5,true)
		else:
			glyph(tools[i][1],box.position+Vector2(56,box.size.y*0.5),55,WHITE if chosen else tone)
		face(tools[i][2],box.grow_individual(-111,0,-21,0),36,WHITE if chosen else INK)
	y += 158 if tall else 370
	var pair: Array = CustomMapStore.REASONS[h.reason]
	var reason := r(x,y,width,124 if tall else 109)
	tab_button("reason",reason,Loc.t("禁建原因   ","Reason   ")+Loc.t(pair[0],pair[1])+"  ›",false,32)
	y += 156 if tall else 139
	face(Loc.t("笔宽","Size"),r(x+7,y,232 if tall else 117,116),32)
	flat_step("width_minus","width_plus",str(int(h.width)),r(x+(376 if tall else 126),y,604 if tall else width-126,133 if tall else 113),37)
	y += 183 if tall else 146
	rule(x,y,end)
	y += 37
	var span := (width-15)/2.0
	tab_button("import",r(x,y,span,139 if tall else 106),Loc.t("导入","Import"),false,32)
	tab_button("share",r(x+span+15,y,span,139 if tall else 106),Loc.t("分享码","Share code"),false,31)
	var publish := Loc.t("提交到地图大厅","Submit map") if Cloud.is_remote() else Loc.t("加入本机地图大厅","Add to local hall")
	tab_button("upload",r(x,y+(166 if tall else 125),width,137 if tall else 107),publish,true,32)
	var info: String = h._tip()
	var hint := r(35,862,980,151) if tall else r(846,1172,926,110)
	paragraph(h._toast if h._toast!="" else info,hint,32 if tall else 28,TEAL if h._toast!="" else MUTED)
	if h.dialog=="":
		focus_frame()
	finish_region()
	if h.dialog!="":
		_modal()


func _modal() -> void:
	hits.clear()
	mask_screen()
	var preview: bool = h.dialog=="preview"
	var height := 1182 if preview else 702
	modal_layout(Vector2(1110,height),58)
	fill(r(0,0,1110,height),PAPER,29)
	var title := Loc.t("放弃未保存的地图？","Discard this draft?")
	var text := Loc.t("离开后无法撤销，之前保存的版本仍在本机。","This cannot be undone. Your previous save stays on this device.")
	var action := Loc.t("放弃修改","Discard")
	var danger := true
	if h.dialog=="upload":
		title = Loc.t("提交地图？","Submit this map?")
		text = Loc.t("审核通过后，地图和署名将在地图大厅公开。","Once approved, your map and name will be public in the map hall.") if Cloud.is_remote() else Loc.t("仅将副本加入本机地图大厅，其他玩家不可见。","A copy will appear in your offline map hall. Other players cannot see it.")
		action = Loc.t("提交","Submit") if Cloud.is_remote() else Loc.t("加入本机大厅","Add locally")
		danger = false
	elif preview:
		title = Loc.t("预览地图","Map preview")
		var item: Dictionary = h.pending
		var box := r(65,211,980,490)
		if box != _preview_rect or _preview_id != item.id:
			var world := LevelData.new()
			CustomMapStore.to_city_map(item).configure(world)
			_preview_ink.build(world,DrawUtil.rounded_rect(box,20,7),box.position,box.size/world.world_size)
			_preview_rect = box
			_preview_id = item.id
		fill(box,MINT)
		_preview_ink.draw(h)
		face(Loc.t(str(item.get("name_zh","地图")),str(item.get("name_en","Map"))),r(65,715,980,82),38)
		text = Loc.t("导入为新草稿。撤销可恢复当前地图，已保存的版本不变。","Import as a new draft. Undo restores this map. Saved versions stay intact.")
		action = Loc.t("载入副本","Open copy")
		danger = false
	elif h.dialog in ["import", "share"]:
		var paste: bool = h.dialog=="import"
		title = Loc.t("粘贴地图分享码","Paste map code") if paste else Loc.t("地图分享码","Map code")
		text = Loc.t("只接受地图编辑器导出的分享码。","Use a code from the map editor.") if paste else Loc.t("可以在地图编辑器中导入此码。","Paste this code into the map editor to open a copy.")
		if h.error!="":
			text = h.error
		var rect := _space * r(63,217,977,127)
		h.field.position = rect.position
		h.field.size = rect.size
		h.field.add_theme_font_size_override("font_size",maxi(20,roundi(35*_space.get_scale().x)))
		action = Loc.t("预览","Preview") if paste else Loc.t("复制","Copy")
		danger = false
	face(title,r(66,55,979,124),49)
	rule(61,191,1040)
	var text_y := 823 if preview else 363 if h.dialog in ["import","share"] else 262
	paragraph(text,r(69,text_y,974,height-text_y-212),33,RED if h.error!="" else MUTED)
	tab_button("cancel",r(61,height-176,435,113),Loc.t("返回","Back"),false,35)
	if h.dialog in ["leave","upload"]:
		direct_only["confirm"] = true
	tab_button("confirm",r(520,height-176,521,113),action,true,35,RED if danger else TEAL)
	focus_frame()
	finish_region()
