extends RefCounted
class_name PixelRawImage

var _transposed: bool = false
var source_uv_bounds: Vector4 = Vector4.ZERO
var has_source_uv_bounds: bool = false

func set_vertices_dirty() -> void:
	pass

func set_source_uv_bounds(value: Vector4) -> void:
	if has_source_uv_bounds and source_uv_bounds == value:
		return
	source_uv_bounds = value
	has_source_uv_bounds = true
	set_vertices_dirty()

var transposed: bool:
	get: return _transposed
	set(value):
		if _transposed == value:
			return
		_transposed = value
		set_vertices_dirty()

## 原 OnPopulateMesh 的转置分支（纯几何）：把 uv 四边形内每个点的 (x,y) 相对
## uv 矩形归一化后交换轴。uv.width/height 为 0 时原样返回（对应原 L30 提前 return）。
static func transpose_uvs(uv: Rect2, uvs: PackedVector2Array) -> PackedVector2Array:
	if uv.size.x == 0.0 or uv.size.y == 0.0:
		return uvs
	var result := uvs.duplicate()
	for index in result.size():
		var point := result[index]
		var x := (point.x - uv.position.x) / uv.size.x
		var y := (point.y - uv.position.y) / uv.size.y
		result[index] = Vector2(uv.position.x + (1.0 - y) * uv.size.x,
			uv.position.y + (1.0 - x) * uv.size.y)
	return result

## 原 OnPopulateMesh 的 uv1 流分支：给所有顶点盖 sampling bounds（Godot 无第二
## UV 流 → 渲染层若需采样边界，直接读本字段）。
func applies_source_uv_bounds() -> bool:
	return has_source_uv_bounds
