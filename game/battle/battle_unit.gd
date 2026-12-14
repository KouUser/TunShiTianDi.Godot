class_name BattleUnitView
extends Node2D
## 将领的行走、受击和兵力显示共用同一个节点。队形改变只移动角色，不移动读数列。

@export var name_color := Color8(255, 251, 248)
@export var number_color := Color8(255, 251, 248)
@export var allied_color := Color8(252, 95, 172)
@export var enemy_color := Color8(96, 160, 255)
@onready var body: FieldActor = $Body
@onready var readout: HudSection = $Readout
@onready var bar: TextureProgressBar = $Health


func _ready() -> void:
	if get_tree().current_scene == self:
		scale = Vector2.ONE * 4
		position = get_viewport_rect().size * 0.5 - Vector2(220, 60)
		return
	bar.material = bar.material.duplicate()
	reset()


func reset() -> void:
	body.hide()
	readout.hide()
	bar.hide()


func pose(entry, point: Vector2i, direction: int, gait: int, tint: Color, order: int) -> void:
	body.set_actor(entry, direction, gait, null, false, true)
	body.position = point + Vector2i(8, 8)
	body.modulate = tint
	body.z_index = order
	body.show()


func show_strength(officer: String, troops: int, total: int, enemy: bool,
		name_box: Rect2, points: int, count_box: Rect2, count_points: int,
		gauge: Rect2i, ratio: float, order: int) -> void:
	readout.scale = Vector2.ONE / ratio
	readout.begin(ratio)
	var align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT if enemy else HORIZONTAL_ALIGNMENT_RIGHT
	readout.bind_label(officer, UiSkin.FONT, points, name_box, align, VERTICAL_ALIGNMENT_CENTER, name_color, order)
	readout.bind_label(str(maxi(troops, 0)), UiSkin.FONT, count_points, count_box, align, VERTICAL_ALIGNMENT_CENTER, number_color, order, true)
	readout.finish()
	var filled := UiSkin.soldier_bar_fill(troops, total, UiSkin.BATTLE_HP_WIDTH)
	if filled == 0 or gauge.size.x <= 0:
		return
	var length := clampi(roundi(gauge.size.x * filled / float(UiSkin.BATTLE_HP_WIDTH)), 1, gauge.size.x)
	# 图片水平镜像，双方分别由内向外增长。取源图时排除上方的透明边缘。
	var atlas := bar.texture_progress as AtlasTexture
	var width := floori(atlas.atlas.get_width() * 0.5)
	var height := atlas.atlas.get_height() - 3
	var region := Rect2(0 if enemy else atlas.atlas.get_width() - width, 3, width, height)
	if atlas.region != region:
		atlas.region = region
	bar.size = region.size
	bar.position = Vector2(gauge.end.x, gauge.position.y)
	bar.scale = Vector2(-float(gauge.size.x) / width, float(gauge.size.y) / height)
	bar.fill_mode = TextureProgressBar.FILL_LEFT_TO_RIGHT if enemy else TextureProgressBar.FILL_RIGHT_TO_LEFT
	bar.max_value = gauge.size.x
	bar.value = length
	bar.material.set_shader_parameter("ink", enemy_color if enemy else allied_color)
	bar.z_index = order
	bar.show()
