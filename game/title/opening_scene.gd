class_name OpeningScene
extends Node2D

@export_range(0, 225) var preview_frame := 130
var active := false
var _app
var _heroes: Array[FieldActor]


func _ready() -> void:
	if get_tree().current_scene == self:
		var size := GameDisplay.render_size()
		var rect := GameDisplay.frame_rect(size.x, size.y)
		present(rect.position, rect.size.y / 240.0)
	else:
		hide()


func setup(app) -> void:
	_app = app


func set_native_active(value: bool) -> void:
	active = value
	visible = value


func present(origin: Vector2, ratio: float, oath := false) -> void:
	position = origin
	var frame_no: int = _app.new_game_opening_frame if _app != null else preview_frame
	var phase := OpeningRules.phase_at(frame_no)
	$Oath.visible = oath or phase == OpeningRules.OpeningPhase.OATH
	$Oath.scale = Vector2.ONE * ratio
	if _heroes.is_empty():
		_heroes = [$LiuBei, $GuanYu, $ZhangFei]
		var leader := _heroes[0]
		var armor := ActorColors.variant(ActorColors.LIU_BEI, false)
		leader.sprite_frames = ActorColors.dressed_frames(leader.sprite_frames, armor)
	for slot in _heroes.size():
		var actor := _heroes[slot]
		actor.visible = not oath and phase == OpeningRules.OpeningPhase.HEROES
		if actor.visible:
			var pose := OpeningRules.get_pose(frame_no, slot)
			actor.set_pose(pose[3], pose[4], pose[5], false)
			actor.position = Vector2(pose[1] + 8, pose[2] + 8) * ratio
			actor.scale = Vector2.ONE * GameDisplay.art_scale(ratio)
