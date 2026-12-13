class_name HdScenery
extends RefCounted
## 沿正交相机的视线抬高原图的网格。每个顶点仍落在同一像素，遮光、景深使用真实高度。
const DEPTH := 4.0 / 3.0
const RISE_Z := sqrt(DEPTH * DEPTH - 1.0)
enum Surface { GROUND, LEAVES, ROOF, WALL, BRIDGE, RIDGE, STONE, FURNITURE, CANVAS, PILLAR, RAMPART }

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _coords := PackedVector2Array()
var _surface := PackedVector2Array()


static func on_land(tile: Vector2) -> Vector3:
	return Vector3(tile.x, 0, tile.y * DEPTH)


static func _lift(tile: Vector2, height: float) -> Vector3:
	return on_land(tile) + Vector3(0.0, height, height * RISE_Z)


## x、y、宽度和深度都以原图的地格计。UV 保存地图坐标，UV2 标记表面类型。
func strip(kind: Surface, rect: Rect2, north: float, south: float) -> void:
	var nw := rect.position
	var se := rect.end
	var a := _lift(nw, north)
	var b := _lift(Vector2(se.x, nw.y), north)
	var c := _lift(se, south)
	var d := _lift(Vector2(nw.x, se.y), south)
	var normal := (d - a).cross(b - a).normalized()
	for point: Vector3 in [a, b, c, a, c, d]:
		_points.append(point)
		_normals.append(normal)
		_surface.append(Vector2(kind, point.y))
		_coords.append(Vector2(point.x, (point.z - point.y * RISE_Z) / DEPTH))


func finish() -> ArrayMesh:
	if _points.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _coords
	arrays[Mesh.ARRAY_TEX_UV2] = _surface
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
