# game/rendering/transposed_texture.gd
# transpose 采样（BlitCore: dest(xx,yy) ← src(yy,xx)）＝纹理主对角转置：
# 预生成转置纹理替身（T'[a,b] = T[b,a]），让 Sprite2D 用普通 region 直贴，
# 避免旋转+镜像的组合歧义。世界卧床角色（WorldScene）与战斗阵亡精灵
# （BattleScene）共用。
class_name TransposedTexture
extends RefCounted

static var _cache: Dictionary = {}  # Texture2D → Texture2D 转置替身


## 纹理的主对角转置替身（按源纹理缓存，幂等）。
static func variant(texture: Texture2D) -> Texture2D:
	if texture == null:
		return null
	if _cache.has(texture):
		return _cache[texture]
	var image := texture.get_image()
	if image == null:
		return texture
	var transposed := Image.create_empty(image.get_height(), image.get_width(), false, Image.FORMAT_RGBA8)
	for y in transposed.get_height():
		for x in transposed.get_width():
			transposed.set_pixel(x, y, image.get_pixel(y, x))
	var result := ImageTexture.create_from_image(transposed)
	_cache[texture] = result
	return result
