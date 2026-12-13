extends RefCounted
class_name UguiTextureUv

var x: float = 0.0
var y: float = 0.0
var width: float = 0.0
var height: float = 0.0

func clone() -> UguiTextureUv:
	var uv := UguiTextureUv.new()
	uv.x = x
	uv.y = y
	uv.width = width
	uv.height = height
	return uv

func _to_string() -> String:
	return "(x:%f, y:%f, w:%f, h:%f)" % [x, y, width, height]
