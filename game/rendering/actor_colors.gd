class_name ActorColors
extends RefCounted
## 角色按目录 ID 选色。图集离线上色，运行时仍由原帧表决定朝向、动画和遮挡。

const COSTUMES := "res://assets/resources/SanguowaiArt/actor_costumes.png"
const ACTIONS := "res://assets/resources/SanguowaiArt/actor_actions.png"
const STRIP := Vector2i(96, 16)
const CELLS_PER_POSE := 9
const FALLEN_POSE := 3

static var _costumes: Image
static var _actions: Image
static var _variants: Dictionary[int, PixelImage] = {}


## 左列是通用行走，右列是另有地图造型的行走。空条沿用原 SpriteFrames 图集。
static func variant(id: int, field: bool) -> PixelImage:
	var key := id * 2 + int(field)
	if _variants.has(key):
		return _variants[key]
	if _costumes == null:
		_costumes = (load(COSTUMES) as Texture2D).get_image()
	if id < 0 or (id + 1) * STRIP.y > _costumes.get_height():
		return null
	var rect := Rect2i(Vector2i(int(field), id) * STRIP, STRIP)
	var strip := _costumes.get_region(rect)
	var sprite: PixelImage = null
	if not strip.is_invisible():
		sprite = PixelImage.new(ImageTexture.create_from_image(strip))
	_variants[key] = sprite
	return sprite


## 共享的 SpriteFrames 留在资源缓存。换装只替换副本中六帧的图集引用。
static func dressed_frames(source: SpriteFrames, costume: PixelImage) -> SpriteFrames:
	if costume == null:
		return source
	var frames := source.duplicate() as SpriteFrames
	for clip in source.get_animation_names():
		for i in source.get_frame_count(clip):
			var frame := source.get_frame_texture(clip, i).duplicate() as AtlasTexture
			frame.atlas = costume.source_texture
			frames.set_frame(clip, i, frame, source.get_frame_duration(clip, i))
	return frames


## 每人一行未翻转的 8×8 图块，依次为三组攻击动作和一组倒地动作。
## 同一动作可能有多个图块落在同一位置，按原顺序取色可保留弓弦等遮挡。
static func action_tile(id: int, pose: int, index: int) -> Vector2i:
	return Vector2i(pose * CELLS_PER_POSE + index, id) * 8


static func action_pixel(tile: Vector2i, x: int, y: int) -> Color:
	if _actions == null:
		_actions = (load(ACTIONS) as Texture2D).get_image()
	return _actions.get_pixel(tile.x + x, tile.y + y)
