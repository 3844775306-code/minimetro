class_name UiFonts
extends RefCounted
## 三端共享字形。界面用可变字重，完整的中文常规体负责玩家输入的站名。
## 等宽只作用于数字，不会把英文说明和单位排成等宽文本。

const BODY := 400
const MEDIUM := 500
const ACTION := 600
const TITLE := 700
const LATIN: FontFile = preload("res://art/fonts/RailweftLatin.ttf")
const HAN: FontFile = preload("res://art/fonts/RailweftHan.ttf")
const FULL: FontFile = preload("res://art/fonts/NotoSansSC-Regular.otf")

static var _faces := {}


static func get_font(weight := BODY, figures := false, tracking := 0, leading := 0) -> Font:
	var key := Vector4i(weight, int(figures), tracking, leading)
	if _faces.has(key):
		return _faces[key]
	var server := TextServerManager.get_primary_interface()
	var axes := {server.name_to_tag("wght"): weight}
	var han := FontVariation.new()
	han.base_font = HAN
	han.variation_opentype = axes
	han.fallbacks = [FULL]
	han.spacing_glyph = maxi(0, tracking)
	han.spacing_bottom = leading
	var face := FontVariation.new()
	face.base_font = LATIN
	face.variation_opentype = axes
	face.fallbacks = [han]
	face.spacing_glyph = tracking
	face.spacing_bottom = leading
	if figures:
		face.opentype_features = {server.name_to_tag("tnum"): 1}
	_faces[key] = face
	return face
