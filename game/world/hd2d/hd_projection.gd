class_name HdProjection
extends RefCounted
## 光照和寻路继续用原图像素。只对上屏位置做投影，快照和实时帧各持有自己的镜头。
## 各分量依次为地面横向倍率、纵向倍率、透视强度、立面纵向倍率。
const FLAT := Vector4(1.0, 1.0, 0.0, 1.0)
const TOWN := Vector4(1.185, 1.025, 0.265, 1.24)
const WORLD := Vector4(1.112, 1.012, 0.18, 1.14)
const CAMP := Vector4(1.135, 1.016, 0.20, 1.16)
const HALL := Vector4(1.073, 1.008, 0.105, 1.09)
const CAVE := Vector4(1.052, 1.006, 0.08, 1.06)
const FOOT := Vector2(0, 7.5)

var lens := FLAT
var extent := Vector2.ZERO
var lift := 0.0
var center := Vector2.ZERO


static func camera_origin(point: Vector2, width: int, padding: Vector2i, detail: int) -> Vector2:
	var side: int = (width - GameDisplay.LOGICAL_WIDTH) / 2
	var anchor := Vector2(WorldVisualRules.CAMERA_ANCHOR_X + side, WorldVisualRules.CAMERA_ANCHOR_Y)
	return (point * detail).round() / detail - anchor - Vector2(padding)


func configure(place: int, category: int, dimensions: Vector2i) -> void:
	extent = Vector2(dimensions)
	match category:
		0: lens = WORLD
		2: lens = CAVE
		3: lens = HALL
		4: lens = FLAT if place in TerrainPage.TENT_ROOMS else CAMP
		5: lens = TOWN
		6: lens = CAMP
		_: lens = CAVE if place == 17 else FLAT
	# 地图和转场快照共用这一步。平视只取消投影，保留原有的照明、景深和粒子。
	if not GameplaySettings.hd2d_perspective():
		lens = FLAT
	# 抬高取景，让队长仍在中心。用整像素，避免步进过程中切换底图采样相位。
	lift = roundf(extent.y * lens.z * 0.25)
	center = extent * 0.5 - Vector2(0, extent.y * lens.z * 0.25)


func apply_to(material: ShaderMaterial) -> void:
	material.set_shader_parameter("lens", lens)
	material.set_shader_parameter("view_size", extent)


func depth_scale(y: float) -> float:
	return 1.0 / (1.0 - lens.z * (y / extent.y - 0.5))


func ground(point: Vector2) -> Vector2:
	return center + (point - extent * 0.5) * Vector2(lens.x, lens.y) * depth_scale(point.y)


func actor_scale(y: float) -> float:
	return depth_scale(y) * (1.0 + lens.z * 0.20)


## 以脚底而非精灵中心对齐地面。卧床者随床铺居中。
func pose(actor: FieldActor, point: Vector2, origin: Vector2, output_scale: float) -> void:
	var foot := FOOT if actor.casts_ground_shadow else Vector2.ZERO
	var base := point - origin + foot
	var factor := actor_scale(base.y)
	actor.scale = Vector2.ONE * factor
	# 先扣除镜头再取整。分别吸附父节点和人物，会让固定在屏幕中央的队长也抖动。
	var pos := ((ground(base) - foot * factor) * output_scale).round() / output_scale
	actor.position = origin + pos
	if actor.field_material != null:
		actor.set_instance_shader_parameter(&"base_pixel", base)
		actor.set_instance_shader_parameter(&"projected_pose", Vector3(pos.x, pos.y, factor))


## 将原图中心投到画布上，供对话窗与头像遮挡判定使用。
func actor_center(point: Vector2, bed: bool) -> Vector2:
	var foot := Vector2.ZERO if bed else FOOT
	var base := point + Vector2(0, lift) + foot
	return ground(base) - foot * actor_scale(base.y)
