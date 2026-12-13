# 视觉审查补拍：战斗过程逐帧 + 村庄 NPC 动画连发。
# 这是视觉验证探针（用传送布置场景），非通关流程。
extends SceneTree

const V := preload("res://tests/smoke/native_smoke_validation.gd")
const BattlePhase := preload("res://game/battle/battle_phase.gd")

var app = null
var out_dir := OS.get_user_data_dir().path_join("visrev/")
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

	# B. 村庄 NPC 连发：传送楼桑村，连拍 8 帧（每 20 tick 一帧）
	idx = 0
	V.validation_teleport(app, 386, 387, 0x7F, 2)
	for i in 40:
		await process_frame
	shot("village")
	for c in 7:
		for w in 20:
			await process_frame
		shot("village")
	# A. 战斗视觉：传送到张梁门旁触发攻城，逐段捕获战斗
	for member in app.state.party:
		member.weapon = 0x41
		member.armor = 0x59
	app.state.heal_party()
	V.validation_teleport(app, 295, 100, 0, 2)
	for i in 10:
		await process_frame
	app.move_direction(2)
	for i in 8:
		await process_frame
	# 等战斗指令界面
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
	shot("battle-menu")
	# 起总攻，捕获战斗进行帧
	V.validation_auto_battle(app)
	for i in 6:
		await process_frame
	shot("battle-total")
	for i in 30:
		await process_frame
	shot("battle-mid1")
	for i in 30:
		await process_frame
	shot("battle-mid2")
	for i in 40:
		await process_frame
	shot("battle-mid3")

	print("VISREV done")
	quit(0)
