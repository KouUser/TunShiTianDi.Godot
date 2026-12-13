extends RefCounted
class_name UguiQuadClip

static func texture_uv(quad: UguiClippedQuad, texture_width: int, texture_height: int, flip_x: bool) -> UguiTextureUv:
	if texture_width <= 0 or texture_height <= 0:
		push_error("UguiQuadClip.TextureUv: textureWidth must be positive")
		return UguiTextureUv.new()
	var width := float(quad.width) / float(texture_width)
	var uv := UguiTextureUv.new()
	uv.x = float(quad.source_x) / float(texture_width) + (width if flip_x else 0.0)
	uv.y = 1.0 - float(quad.source_y + quad.height) / float(texture_height)
	uv.width = -width if flip_x else width
	uv.height = float(quad.height) / float(texture_height)
	return uv

static func try_clip(canvas_width: int, canvas_height: int, x: int, y: int, width: int, height: int,
	textured: bool, source_x: int, source_y: int, texture_width: int, texture_height: int, flip_x: bool) -> Array:
	var result := UguiClippedQuad.new()
	if canvas_width <= 0 or canvas_height <= 0 or width <= 0 or height <= 0:
		return [false, result]
	var left := maxi(0, x)
	var top := maxi(0, y)
	var right := mini(canvas_width, x + width)
	var bottom := mini(canvas_height, y + height)
	if textured:
		if texture_width <= 0 or texture_height <= 0:
			return [false, result]
		top = maxi(top, y - source_y)
		bottom = mini(bottom, y + texture_height - source_y)
		if flip_x:
			left = maxi(left, x + source_x + width - texture_width)
			right = mini(right, x + source_x + width)
		else:
			left = maxi(left, x - source_x)
			right = mini(right, x + texture_width - source_x)
	if right <= left or bottom <= top:
		return [false, result]
	result.x = left
	result.y = top
	result.width = right - left
	result.height = bottom - top
	if textured:
		result.source_x = source_x + width - (right - x) if flip_x else source_x + left - x
		result.source_y = source_y + top - y
	return [true, result]

## result=swapped(0 值) 拷贝 → 此处同样返回零矩形（可见性取内层结果）。
static func try_clip_transposed(canvas_width: int, canvas_height: int, x: int, y: int, width: int, height: int,
	source_x: int, source_y: int, texture_width: int, texture_height: int, flip_x: bool) -> Array:
	var swapped: Array = try_clip(canvas_height, canvas_width, y, x, height, width, true,
		source_x, source_y, texture_width, texture_height, flip_x)
	var from: UguiClippedQuad = swapped[1]
	var result := UguiClippedQuad.new()
	result.x = from.y
	result.y = from.x
	result.width = from.height
	result.height = from.width
	result.source_x = from.source_x
	result.source_y = from.source_y
	return [swapped[0], result]

static func transposed_texture_uv(quad: UguiClippedQuad, texture_width: int, texture_height: int, flip_x: bool) -> UguiTextureUv:
	var swapped := quad.clone()
	var width := swapped.width
	swapped.width = swapped.height
	swapped.height = width
	return texture_uv(swapped, texture_width, texture_height, flip_x)
