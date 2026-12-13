# 遇敌转场 + 战斗攻击特效逐帧捕获。
extends SceneTree

const V := preload("res://tests/smoke/native_smoke_validation.gd")
const BattlePhase := preload("res://game/battle/battle_phase.gd")

var app = null
var out_dir := OS.get_user_data_dir().path_join("fxrev/")
var idx: int = 0

func shot(prefix: String) -> void:
	var img = root.get_texture().get_image()
	img.save_png(out_dir + prefix + "_%03d.png" % idx)
	idx += 1

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	for i in 40:
		await process_frame
	app.begin_new_game()
	var rounds := 0
	while rounds < 300 and not (int(app.mode) == 1 and app.visual_stages == null):
		rounds += 1
		if V.validation_is_dialogue(app):
			V.validation_confirm(app)
		else:
			Input.action_press("fc_confirm")
			for h in 8:
				await process_frame
			Input.action_release("fc_confirm")
		await process_frame
	for i in 30:
		await process_frame

	# 装备+传送到张梁门旁，走北门触发攻城——逐帧捕获遇敌转场
	for member in app.state.party:
		member.weapon = 0x41
		member.armor = 0x59
	app.state.heal_party()
	V.validation_teleport(app, 295, 100, 0, 2)
	for i in 10:
		await process_frame
	app.move_direction(2)
	# 踏步后立刻逐帧连拍 40 帧——覆盖整个遇敌转场
	idx = 0
	for i in 40:
		await process_frame
		shot("enc")

	# 进入战斗指令界面后起总攻，密集捕获攻击动画帧
	var wait := 0
	while wait < 1800:
		wait += 1
		if V.validation_has_battle(app) and not V.validation_is_transition(app) \
				and V.validation_battle_phase(app) == BattlePhase.FIRST_COMMAND:
			break
		if V.validation_is_dialogue(app):
			V.validation_confirm(app)
		await process_frame
	idx = 0
	V.validation_auto_battle(app)
	for i in 90:
		await process_frame
		shot("atk")
	print("FXREV done")
	quit(0)
