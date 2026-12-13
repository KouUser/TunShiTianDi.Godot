extends RefCounted
class_name UguiClippedQuad

var x: int = 0
var y: int = 0
var width: int = 0
var height: int = 0
var source_x: int = 0
var source_y: int = 0

func clone() -> UguiClippedQuad:
	var q := UguiClippedQuad.new()
	q.x = x
	q.y = y
	q.width = width
	q.height = height
	q.source_x = source_x
	q.source_y = source_y
	return q

func _to_string() -> String:
	return "(x:%d, y:%d, w:%d, h:%d, sx:%d, sy:%d)" % [x, y, width, height, source_x, source_y]
