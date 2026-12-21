@tool
class_name FieldActor
extends Sprite2D
## 游戏状态给出朝向和步态，动画帧、镜像和卧床姿势由角色节点负责。

@export var sprite_frames: SpriteFrames
@export var animation: StringName = &"down"
static var _sheets: Dictionary[String, SpriteFrames] = {}
var _key := ""
var _actor_id := -1
var _pose: AtlasTexture
var _outlined := false
var casts_ground_shadow := true
var field_material: ShaderMaterial
var _last_base := Vector2.INF
var _last_projection := Vector3.INF


## 镜头或角色移动时才上传投影坐标。云影仍由共用材质的时钟驱动。
func set_projection(base: Vector2, projected: Vector3) -> void:
	if base != _last_base:
		_last_base = base
		set_instance_shader_parameter(&"base_pixel", base)
	if projected != _last_projection:
		_last_projection = projected
		set_instance_shader_parameter(&"projected_pose", projected)


func _ready() -> void:
	if _pose == null and sprite_frames != null:
		_show_frame(sprite_frames.get_frame_texture(animation, 0))


func set_world_actor(entry, draw: WorldActorDraw) -> void:
	self_modulate.a = draw.opacity
	set_actor(entry, draw.direction, draw.animation, draw.flip_x, draw.bed, false, draw.under_quilt)


func set_actor(entry, direction: int, gait: int, mirror: Variant, bed := false,
		battle := false, under_quilt := false) -> void:
	var field: bool = not battle and not bed and not entry.field_walking.is_empty()
	var key: String = entry.field_walking if field else entry.walking
	var sheet := key + "/pillow" if under_quilt else key
	if sheet != _key or _actor_id != entry.id:
		var costume := ActorColors.variant(entry.id, field)
		var outfit := key if costume == null else key + "/" + str(entry.id)
		if not _sheets.has(outfit):
			var source := load("res://assets/characters/" + key + ".tres") as SpriteFrames
			_sheets[outfit] = ActorColors.dressed_frames(source, costume)
		var pose_key := outfit + "/pillow" if under_quilt else outfit
		if under_quilt and not _sheets.has(pose_key):
			_sheets[pose_key] = _pillow_pose(_sheets[outfit])
		sprite_frames = _sheets[pose_key]
		_key = sheet
		_actor_id = entry.id
	# 顺时针转九十度并上下翻转，保持原来的对角线转置姿势。
	rotation = PI * 0.5 if bed else 0.0
	flip_v = bed
	set_pose(2 if bed else direction, 0 if bed else gait, false if bed else mirror)
	# 卧床人物不在床前的地面上画站立脚影。
	casts_ground_shadow = not bed


# 二代床铺的被面从第 8 像素开始。转置前只露出头部，留白保持 16×16 的旋转中心。
static func _pillow_pose(source: SpriteFrames) -> SpriteFrames:
	var front := source.get_frame_texture(&"down", 0) as AtlasTexture
	var head := AtlasTexture.new()
	head.atlas = front.atlas
	head.region = Rect2(front.region.position, Vector2(16, 8))
	head.margin = Rect2(0, 0, 0, 8)
	var frames := SpriteFrames.new()
	frames.add_animation(&"down")
	frames.add_frame(&"down", head)
	return frames


func set_pose(direction: int, gait: int, mirror: Variant, mirror_repeated := true) -> void:
	var clip: StringName = &"up" if direction == 0 else &"down" if direction == 2 else &"side"
	var step := gait & 1
	_show_frame(sprite_frames.get_frame_texture(clip, step))
	var flip: bool = mirror if mirror != null else direction == 3
	if clip == &"side" or (mirror_repeated and step == 1 and sprite_frames.has_meta("mirror_" + clip)):
		flip = not flip
	flip_h = flip


# 行走帧直接选图集区域。卧床帧需保留被面处的透明留白和旋转中心。
func _show_frame(pose: AtlasTexture) -> void:
	# 停在原地切换描边时，图集帧不会改变。
	var outlined := Engine.is_editor_hint() or GameplaySettings.actor_outline()
	var ink := field_material if field_material != null else (ActorOutline.SNAP if outlined else null)
	if _pose == pose and _outlined == outlined and material == ink:
		return
	if material != ink:
		material = ink
		_last_base = Vector2.INF
		_last_projection = Vector3.INF
	_pose = pose
	_outlined = outlined
	offset = -pose.get_size() * 0.5
	var bordered := ActorOutline.frame(pose.atlas, Rect2i(pose.region)) if outlined else null
	region_enabled = bordered == null and pose.margin == Rect2()
	if bordered != null:
		texture = bordered
		offset -= Vector2.ONE
		# 只露出上半身时，翻转后留白在头部上方。
		if flip_v:
			offset.y += pose.margin.size.y
	elif region_enabled:
		texture = pose.atlas
		region_rect = pose.region
	else:
		texture = pose


func current_texture() -> Texture2D:
	return _pose
