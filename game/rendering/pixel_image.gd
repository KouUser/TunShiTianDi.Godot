class_name PixelImage
extends RefCounted
## 保存 Godot 纹理及可选的原始调色板编号。按需读取的像素使用左上原点。

var width := 0
var height := 0
var source_texture: Texture2D
var palette_indices: Variant
var pixels: PackedColorArray:
	get:
		if pixels.is_empty() and source_texture != null:
			var source := source_texture.get_image()
			if source == null:
				push_error("无法读取纹理 " + source_texture.resource_path)
				return pixels
			if source.is_compressed():
				source.decompress()
			pixels.resize(width * height)
			for y in height:
				for x in width:
					pixels[y * width + x] = source.get_pixel(x, y)
		return pixels


func _init(texture: Texture2D = null, indices = null) -> void:
	if texture == null:
		return
	source_texture = texture
	width = texture.get_width()
	height = texture.get_height()
	_set_indices(indices)


func _set_indices(indices) -> void:
	if indices == null:
		return
	if indices.size() != width * height:
		push_error("调色板与图像尺寸不符")
		return
	palette_indices = PackedByteArray(indices)


static func transparent_pixels(count: int) -> PackedColorArray:
	var result := PackedColorArray()
	result.resize(count)
	result.fill(Color(0, 0, 0, 0))
	return result


static func from_pixels(w: int, h: int, values, indices = null, texture: Texture2D = null) -> PixelImage:
	if values.size() != w * h or (indices != null and indices.size() != w * h):
		push_error("像素或调色板与图像尺寸不符")
		return null
	var result := PixelImage.new()
	result.width = w
	result.height = h
	result.pixels = PackedColorArray(values)
	result._set_indices(indices)
	result.source_texture = texture
	return result


## 解码后的角色姿势按原尺寸上传，像素和调色板编号都从左上角开始。
static func from_sprite_pixels(w: int, h: int, values: PackedColorArray, indices = null) -> PixelImage:
	var sprite := from_pixels(w, h, values, indices)
	if sprite == null:
		return null
	var image := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			image.set_pixel(x, y, values[y * w + x])
	sprite.source_texture = ImageTexture.create_from_image(image)
	return sprite
