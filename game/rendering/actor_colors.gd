class_name ActorColors
extends RefCounted
## 角色按目录 ID 选色，原帧表决定朝向、动画和遮挡。

const COSTUMES := "res://assets/resources/SanguowaiArt/actor_costumes.png"
const ACTIONS := "res://assets/resources/SanguowaiArt/actor_actions.png"
const WEAPON_POSES := "res://assets/resources/SanguowaiArt/officer_weapons.png"
const WEAPON_WALK := "res://assets/resources/SanguowaiArt/officer_walk.png"
const STRIP := Vector2i(96, 16)
const CELLS_PER_POSE := 9
const FALLEN_POSE := 3
const LIU_BEI_FIRST := 0xa6
const LIU_BEI := 0xa8
const LIU_BEI_WALK := "res://assets/resources/SanguowaiArt/walk_01.png"
# 三档银甲对应盔缨的暗红、朱红和高光。只替换不透明色，保留金边、披风和腰带。
const RED_ARMOR := {
	0x737373ff: Color("aa0007"),
	0xb0b0b0ff: Color("e10043"),
	0xb8b8b8ff: Color("fd65a0"),
}

static var _costumes: Image
static var _actions: Image
static var _variants: Dictionary[int, PixelImage] = {}
static var _weapons: Image
static var _weapon_walk: Image
static var _weapon_frames: Dictionary[int, PixelImage] = {}


## 每格保留原角色左右各 16 像素、上方 17 像素的出招区。朝右的我军复用镜像。
static func weapon_rect(id: int, pose: int) -> Rect2i:
	return Rect2i((id % 4 * 3 + pose) * 48, (id >> 2) * 32, 48, 32)


static func weapon_pose(id: int, pose: int, side: int) -> PixelImage:
	var key := id * 6 + pose * 2 + side
	if not _weapon_frames.has(key):
		if _weapons == null:
			_weapons = (load(WEAPON_POSES) as Texture2D).get_image()
		var frame := _weapons.get_region(weapon_rect(id, pose))
		if side == 0:
			frame.flip_x()
		_weapon_frames[key] = PixelImage.new(ImageTexture.create_from_image(frame))
	return _weapon_frames[key]


## 左列是通用行走，右列是另有地图造型的行走。空条沿用原 SpriteFrames 图集。
static func variant(id: int, field: bool) -> PixelImage:
	# 三个剧情阶段共用刘备的甲色，其他角色借用 walk_01 的地图造型不受影响。
	var red_armor := not field and id >= LIU_BEI_FIRST and id <= LIU_BEI
	if red_armor:
		id = LIU_BEI
	var key := id * 2 + int(field)
	if _variants.has(key):
		return _variants[key]
	if red_armor:
		var armor := (load(LIU_BEI_WALK) as Texture2D).get_image()
		_apply_red_armor(armor, 0, STRIP.y)
		_variants[key] = PixelImage.new(ImageTexture.create_from_image(armor))
		return _variants[key]
	if _costumes == null:
		_costumes = (load(COSTUMES) as Texture2D).get_image()
	if id < 0 or (id + 1) * STRIP.y > _costumes.get_height():
		return null
	var rect := Rect2i(Vector2i(int(field), id) * STRIP, STRIP)
	if _weapon_walk == null:
		_weapon_walk = (load(WEAPON_WALK) as Texture2D).get_image()
	var strip: Image = _weapon_walk.get_region(rect) if rect.end.y <= _weapon_walk.get_height() else null
	if strip == null or strip.is_invisible():
		strip = _costumes.get_region(rect)
	var sprite: PixelImage = null
	if not strip.is_invisible():
		sprite = PixelImage.new(ImageTexture.create_from_image(strip))
	_variants[key] = sprite
	return sprite


static func _apply_red_armor(sheet: Image, first_row: int, end_row: int) -> void:
	for y in range(first_row, end_row):
		for x in sheet.get_width():
			var rgba := sheet.get_pixel(x, y).to_rgba32()
			if RED_ARMOR.has(rgba):
				sheet.set_pixel(x, y, RED_ARMOR[rgba])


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
		_apply_red_armor(_actions, LIU_BEI_FIRST * 8, (LIU_BEI + 1) * 8)
	return _actions.get_pixel(tile.x + x, tile.y + y)
