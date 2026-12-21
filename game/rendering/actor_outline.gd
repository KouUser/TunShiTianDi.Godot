@tool
class_name ActorOutline
extends RefCounted
## 描边只看当前帧的透明通道。缓存跟随原纹理释放，翻转和缩放由 Sprite2D 处理。

const INK := Color("#443b40")
const SNAP := preload("res://game/rendering/actor_outline.tres")
const FRAMES := &"_actor_ink_frames"
const PIXELS := &"_actor_source_pixels"


## 运行时拼出的攻击、倒地和换装帧已有原图，不必再从显卡读回来。
static func from_image(image: Image) -> ImageTexture:
	var source := ImageTexture.create_from_image(image)
	source.set_meta(PIXELS, image)
	return source


## 静态行走图只取一次。部分手机无法回读纹理时，调用方仍然能用原图绘制。
static func source_pixels(source: Texture2D) -> Image:
	if source.has_meta(PIXELS):
		return source.get_meta(PIXELS)
	var image := source.get_image()
	if image == null or image.is_empty():
		return null
	if image.is_compressed() and image.decompress() != OK:
		return null
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	if not Engine.is_editor_hint():
		source.set_meta(PIXELS, image)
	return image


static func frame(source: Texture2D, rect: Rect2i) -> Texture2D:
	var frames: Dictionary = source.get_meta(FRAMES, {})
	if frames.has(rect):
		return frames[rect]
	var image := source_pixels(source)
	var texture := _outlined(image, rect) if image != null else null
	# 失败也按帧记录，避免每个渲染帧都尝试显存回读。
	if not Engine.is_editor_hint():
		frames[rect] = texture
		source.set_meta(FRAMES, frames)
	return texture


static func _outlined(image: Image, rect: Rect2i) -> Texture2D:
	# 先裁再扩边，避免行走图集紧邻的下一帧漏进黑边。
	var cut := image if rect == Rect2i(Vector2i.ZERO, image.get_size()) else image.get_region(rect)
	if cut.is_empty() or cut.is_invisible():
		return null
	var result := Image.create_empty(rect.size.x + 2, rect.size.y + 2, false, Image.FORMAT_RGBA8)
	var ink := Image.create_empty(rect.size.x, rect.size.y, false, Image.FORMAT_RGBA8)
	ink.fill(INK)
	var bounds := Rect2i(Vector2i.ZERO, rect.size)
	for y in 3:
		for x in 3:
			if x != 1 or y != 1:
				result.blit_rect_mask(ink, cut, bounds, Vector2i(x, y))
	result.blit_rect_mask(cut, cut, bounds, Vector2i.ONE)
	return ImageTexture.create_from_image(result)
