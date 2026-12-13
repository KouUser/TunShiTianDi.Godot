extends RefCounted
class_name PixelTextOutline

const OFFSETS: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var steps: int = 1
var effect_distance: Vector2 = Vector2.ZERO
var effect_color: Color = Color8(0, 0, 0, 255)
var vertices_dirty: bool = false


func set_scale(raster_density: float, display_scale: float) -> void:
	var display_steps := maxi(1, ceili(display_scale))
	if steps != display_steps:
		steps = display_steps
		vertices_dirty = true
	effect_distance = Vector2.ONE * raster_density


func modify_mesh(vertices: Array) -> void:
	if vertices.is_empty():
		return
	var glyph_vertices := vertices.size()
	# GDScript 无对应物（自动扩容），仅保留语义注记。
	for step in range(1, steps + 1):
		# Sweep outward in steps of at most one display pixel. Shifting
		# only to the outer edge separates thin strokes from their outline.
		var distance := effect_distance * (float(step) / float(steps))
		for offset in OFFSETS:
			var end := vertices.size()
			apply_shadow_zero_alloc(vertices, effect_color, end - glyph_vertices, end,
				offset.x * distance.x, offset.y * distance.y)


static func apply_shadow_zero_alloc(vertices: Array, color: Color, start: int, end: int,
	x: float, y: float) -> void:
	for i in range(start, end):
		var vt: UIVertex = vertices[i].clone()
		vertices.append(vt.clone())
		var v := vt.position
		v.x += x
		v.y += y
		vt.position = v
		vt.color = color
		vertices[i] = vt  # 原位置被改为"平移 + 描边色"
