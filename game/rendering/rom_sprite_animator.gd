extends Sprite2D
class_name RomSpriteAnimator

var general_id: int = 0
var direction: int = 0
var animation_frame: int = 0
var atlas_frame: int = 0
var atlas: Texture2D = null
var frames: Dictionary = {}
var sprite_renderer: Sprite2D = null

var renderer: Sprite2D:
	get:
		return sprite_renderer

func _init() -> void:
	centered = false
	offset = Vector2.ZERO
	modulate = Color.WHITE

func configure(walking_atlas: Texture2D, shared_frames: Dictionary, material = null) -> void:
	if walking_atlas == null or shared_frames == null:
		push_error("ROM sprite atlas/cache")
		return
	atlas = walking_atlas
	frames = shared_frames
	sprite_renderer = self
	# 默认态覆盖；material 形参保留仅为调用面逐行对照。

func set_pose(id: int, facing: int, original_gait_frame: int, sorting_order: int, mirror_override = null) -> void:
	if atlas == null or frames == null or sprite_renderer == null:
		push_error("Configure the ROM sprite before setting its pose.")
		return
	general_id = clampi(id, 0, 239)
	direction = facing & 3
	animation_frame = original_gait_frame & 1
	# Source strips: down0/1, up2/3, side4/5. Left mirrors side pixels.
	atlas_frame = (2 if direction == 0 else 0 if direction == 2 else 4) + animation_frame
	var key: int = general_id * 6 + atlas_frame
	var sprite: AtlasTexture = frames.get(key, null)
	if sprite == null:
		var x := (general_id & 15) * 96 + atlas_frame * 16
		var top := (general_id >> 4) * 16
		# 覆盖同一批像素行（顶向下坐标）。
		sprite = AtlasTexture.new()
		sprite.atlas = atlas
		sprite.region = Rect2(x, top, 16, 16)
		sprite.resource_name = "ROM General " + _hex2(general_id) + " Frame " + str(atlas_frame)
		frames[key] = sprite
	if sprite_renderer.texture != sprite:
		sprite_renderer.texture = sprite
	var mirror: bool = bool(mirror_override) if mirror_override != null else direction == 3
	sprite_renderer.flip_h = mirror
	# SpriteRenderer mirrors around its top-left pivot. The visual is
	# a child of the logical actor anchor, so compensate one tile and
	# preserve the original fixed16px destination rectangle.
	position = Vector2(16 if mirror else 0, 0)
	sprite_renderer.z_index = sorting_order

static func _hex2(value: int) -> String:
	var digits := "0123456789ABCDEF"
	var v: int = value & 0xFF
	return digits[v >> 4] + digits[v & 15]
