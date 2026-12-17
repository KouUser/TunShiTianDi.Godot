@tool
class_name FieldActor
extends Sprite2D
## 游戏状态给出朝向和步态，动画帧、镜像和卧床姿势由角色节点负责。

const ACTOR_INK := preload("res://game/rendering/actor_outline.tres")

@export var sprite_frames: SpriteFrames
@export var animation: StringName = &"down"
static var _sheets: Dictionary[String, SpriteFrames] = {}
var _key := ""
var _actor_id := -1
var _pose: AtlasTexture
var casts_ground_shadow := true
var field_material: ShaderMaterial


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


static func outline_material() -> ShaderMaterial:
	return ACTOR_INK if Engine.is_editor_hint() or GameplaySettings.actor_outline() else null


# 行走帧直接选图集区域。卧床帧需保留被面处的透明留白和旋转中心。
func _show_frame(pose: AtlasTexture) -> void:
	# 停在原地切换描边时，图集帧不会改变。
	var ink := field_material if field_material != null else outline_material()
	if _pose == pose and material == ink:
		return
	material = ink
	_pose = pose
	region_enabled = pose.margin == Rect2()
	if region_enabled:
		texture = pose.atlas
		region_rect = pose.region
	else:
		texture = pose
	if ink != null:
		# 卧床帧只画上半身。翻转后透明留白移到上方，描边中心也要跟着移动。
		var center := offset + pose.region.size * 0.5
		if flip_v:
			center.y += pose.margin.size.y
		set_instance_shader_parameter(&"quad_center", center)


func current_texture() -> Texture2D:
	return _pose
