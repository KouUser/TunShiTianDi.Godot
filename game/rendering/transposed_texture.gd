## 沿主对角线转置贴图，让卧床和阵亡角色共用同一套 Sprite2D 区域坐标。
class_name TransposedTexture
extends RefCounted

static var _cache: Dictionary = {}  # Texture2D → Texture2D 转置替身


## 纹理的主对角转置替身（按源纹理缓存，幂等）。
static func variant(texture: Texture2D) -> Texture2D:
	if texture == null:
		return null
	if _cache.has(texture):
		return _cache[texture]
	var image := ActorOutline.source_pixels(texture)
	if image == null:
		return texture
	var transposed := Image.create_empty(image.get_height(), image.get_width(), false, Image.FORMAT_RGBA8)
	for y in transposed.get_height():
		for x in transposed.get_width():
			transposed.set_pixel(x, y, image.get_pixel(y, x))
	var result := ActorOutline.from_image(transposed)
	_cache[texture] = result
	return result
