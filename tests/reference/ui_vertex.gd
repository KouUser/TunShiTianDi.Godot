extends RefCounted
class_name UIVertex

var position: Vector2 = Vector2.ZERO
var color: Color = Color8(255, 255, 255, 255)
var uv0: Vector2 = Vector2.ZERO
var uv1: Vector2 = Vector2.ZERO

func clone() -> UIVertex:
	var v := UIVertex.new()
	v.position = position
	v.color = color
	v.uv0 = uv0
	v.uv1 = uv1
	return v
