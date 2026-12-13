extends RefCounted
class_name FrozenTextFrame

static var _zero_mask: Color = Color(0, 0, 0, 0)  # Clear 共享零（不可变约定，见 Clear）

var labels: Array[PixelDrawCommand] = []
var has_visible_cells: bool = false
# Texture coordinates start at the bottom; the original screen buffer starts at the top.
var owner_mask: Array[Color] = []
var canvas_width: int = PixelScreen.WIDTH



func _init() -> void:
	owner_mask = PixelScreen.new_color32_array(PixelScreen.WIDTH * PixelScreen.HEIGHT)


func clear(width: int = PixelScreen.WIDTH) -> void:
	labels.clear()
	has_visible_cells = false
	canvas_width = width
	var length := width * PixelScreen.HEIGHT
	if owner_mask.size() == length:
		# 原地改元素（唯一写点 CopyOwner L91），共享零实例与逐格零值语义等价；
		owner_mask.fill(_zero_mask)
	else:
		owner_mask = PixelScreen.new_color32_array(length)


func append(source: FrozenTextSnapshot) -> int:
	var previous_count := labels.size()
	if source == null:
		return previous_count
	@warning_ignore("integer_division")
	var padding := (canvas_width - source.canvas_width) / 2
	for original in source.labels:
		var label: PixelDrawCommand = original.clone()
		label.x += padding
		label.frozen_text_owner = labels.size() + 1
		labels.append(label)
	return previous_count


func copy_owner(source: FrozenTextSnapshot, offset: int, x: int, y: int) -> void:
	if source == null:
		return
	@warning_ignore("integer_division")
	var source_x := x - (canvas_width - source.canvas_width) / 2
	if source_x < 0 or source_x >= source.canvas_width:
		return
	var owner := int(source.owners[y * source.canvas_width + source_x])
	if owner == 0:
		return
	owner += offset
	owner_mask[mask_index(x, y)] = Color8(owner & 0xFF, (owner >> 8) & 0xFF, 0, 255)
	has_visible_cells = true


func owns_pixel(id: int, x: int, y: int) -> bool:
	if x < 0 or x >= canvas_width or y < 0 or y >= PixelScreen.HEIGHT:
		return false
	var encoded := owner_mask[mask_index(x, y)]
	return (encoded.r8 | encoded.g8 << 8) == id


func rasterize_for_capture(screen: PixelScreen) -> void:
	for label in labels:
		SongUiFont.rasterize_snapshot(screen, label, self)


func mask_index(x: int, y: int) -> int:
	return (PixelScreen.HEIGHT - 1 - y) * canvas_width + x


# The transition shader compares this label's ID with the surviving owner
# of each logical pixel. All glyph vertices within a label share the ID.
class FrozenTextMesh:
	var _owner_id: int = 0
	var vertices_dirty: bool = false

	var owner_id: int:
		get: return _owner_id
		set(value):
			if _owner_id == value:
				return
			_owner_id = value
			vertices_dirty = true

	func modify_mesh(vertices: Array) -> void:
		var vertex := UIVertex.new()
		for index in vertices.size():
			# PopulateUIVertex(ref vertex, index)：struct 拷出
			vertex.position = vertices[index].position
			vertex.color = vertices[index].color
			vertex.uv0 = vertices[index].uv0
			vertex.uv1 = vertices[index].uv1
			vertex.uv1.x = float(_owner_id)
			# SetUIVertex(vertex, index)：只回写 uv1（其余分量源语义不变）
			vertices[index].uv1 = vertex.uv1
