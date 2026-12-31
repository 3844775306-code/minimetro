extends SceneTree
## 开发时从模型的 12 种几何图形生成印刷图集。运行时只读已导入的纹理。
## godot --headless --path . --script res://tools/build_traffic.gd -- --write
const FILE := "res://art/traffic.svg"
const DARK := "#0B2D3A"
const PAPER := "#F8F5EC"
const ALERT := "#D44431"


func _mark(kind: int, radius: float, color: String, border: String, width: float) -> String:
	var style := 'fill="%s" stroke="%s" stroke-width="%.2f" stroke-linejoin="round"' % [color,border,width]
	if kind == Shape.Kind.CIRCLE or kind == Shape.Kind.RING:
		return '<circle r="%.2f" %s/>' % [radius,style]
	var points := PackedStringArray()
	for point in Shape.polygon(kind,radius):
		points.append("%.3f,%.3f" % [point.x,point.y])
	return '<polygon points="%s" %s/>' % [" ".join(points),style]


func _stop(kind: int, stroke: String) -> String:
	var r := Shape.STATION_RADIUS
	var shadow := '<g transform="translate(2 3)" opacity=".13">'+_mark(kind,r,DARK,"none",0)+'</g>'
	var mark := _mark(kind,r,"white",stroke,3.3)
	if kind==Shape.Kind.RING:
		mark += _mark(kind,r*0.44,"white",stroke,2.6)
	return shadow+mark


func _rider(kind: int, onboard: bool, night: bool) -> String:
	if onboard:
		if kind==Shape.Kind.RING:
			return _mark(kind,4.5,"none",DARK,1.75)
		return _mark(kind,5.0 if kind==Shape.Kind.CIRCLE else 7.25,PAPER,DARK,1.4)
	var ink := "#FFFCF3" if night else DARK
	var base := _mark(Shape.Kind.CIRCLE,Shape.PASSENGER_RADIUS+3.2,"#122E3C" if night else PAPER,"none",0)
	if kind==Shape.Kind.RING:
		return base+_mark(kind,6.3,"none",ink,2.4)
	if kind==Shape.Kind.CIRCLE:
		return base+_mark(kind,Shape.PASSENGER_RADIUS,ink,"none",0)
	return base+_mark(kind,Shape.PASSENGER_RADIUS*1.15,ink,ink,2.0)


func _group(x: int, y: int, content: String) -> String:
	return '<g transform="translate(%d %d)">%s</g>' % [x,y,content]


func _capsule(w: float,h: float) -> String:
	return '<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" rx="%.2f" fill="white"/>' % [-w/2,-h/2,w,h,h/2]


func _body() -> String:
	var cab := '<path d="M27.5 -13.5 L37.5 0 L27.5 13.5 Z" fill="#F8F5EC" stroke="#263840" stroke-opacity=".32" stroke-width="1.2"/>'
	var cockpit := '<rect x="11.5" y="-12.5" width="14" height="25" rx="3" fill="#0B2D3A" opacity=".55"/><rect x="14.5" y="-7.5" width="8" height="15" rx="2" fill="white" opacity=".9"/><circle cx="28.5" r="3.2" fill="#FFFFDA"/>'
	var speed := '<path d="M-24.5 -10.5H24.5M-20.5 9.5H26.5" stroke="white" stroke-width="2" opacity=".6"/>'
	var express := cab.replace("37.5","44.5")+speed+cockpit
	var items := [_capsule(78,42),_capsule(69,33),cab+cockpit,express,_capsule(54,35),_capsule(46,27)]
	var data := ""
	for i in items.size():
		data += _group(56+112*i,200,items[i])+"\n"
	return data


func sheet() -> String:
	var body := '<svg xmlns="http://www.w3.org/2000/svg" width="2016" height="864" viewBox="0 0 672 288">'+"\n"
	for i in Shape.Kind.size():
		body += _group(28+56*i,28,_stop(i,DARK))+"\n"
		body += _group(28+56*i,84,_stop(i,ALERT))+"\n"
		body += _group(14+28*i,126,_rider(i,true,false))+"\n"
		body += _group(14+28*i,154,_rider(i,false,false))+"\n"
		body += _group(350+28*i,154,_rider(i,false,true))+"\n"
	body += _group(350,126,'<circle r="4.3" fill="#FFFDF8"/><circle r="3.1" fill="#0673BA"/>')+"\n"
	body += _group(378,126,'<path d="M-11 0 H11" stroke="white" stroke-width="2" opacity=".36"/>')+"\n"
	body += _body()
	body += _group(28,260,'<circle r="22" fill="white"/>')+"\n"
	body += _group(84,260,'<circle r="21" fill="none" stroke="white" stroke-width="2.25"/>')+"\n"
	body += _group(140,260,'<circle r="11.5" fill="#0B2D3A"/><path d="M-6 -5L-1 0L-6 5M1 -5L6 0L1 5" fill="none" stroke="white" stroke-width="3"/>')+"\n"
	body += _group(196,260,'<circle r="17" fill="#FFFDF8"/><circle r="15" fill="#A72029"/>')+"\n"
	body += _group(252,260,'<circle r="17" fill="#FFFDF8"/><circle r="15" fill="#183640"/>')+"\n"
	return body+"</svg>\n"


func _initialize() -> void:
	var data := sheet()
	if "--write" in OS.get_cmdline_user_args():
		var file := FileAccess.open(FILE,FileAccess.WRITE)
		if file==null:
			quit(1)
			return
		file.store_string(data)
		file.close()
	if FileAccess.get_file_as_string(FILE).replace("\r\n","\n")!=data:
		print("Refresh art/traffic.svg with --write")
		quit(1)
		return
	print("TRAFFIC SHEET OK")
	quit()
