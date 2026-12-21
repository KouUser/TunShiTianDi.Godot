## 窗口模式，检查真实战斗底栏的文字与选人切换。可附加 -- --touch-controls。
extends "res://tests/smoke/officer_battle_smoke.gd"

const T := preload("res://game/data/sanguowai_tactics.gd")
var ctrl: BattleController


func _run() -> void:
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(2160, 1080) if GameDisplay.touch_enabled else Vector2i(1280, 720)
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.begin_new_game()
	app.start_village_preview()
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	output = "user://tactic-feedback/" + ("touch-" if GameDisplay.touch_enabled else "pc-")
	for i in 8:
		await process_frame
	app.set_process(false)
	app.state.level = 50
	app.state.maximum_sp = 197
	for id in [213, 215]:
		app.state.recruit(id, app.database)
	app.state.strategist_id = 213
	NostalgicOfficer.restore_party_caps(app.state, app.database)
	app.state.heal_party()
	app.return_to_world()
	var enemies := []
	for id in [0x88, 0x71, 0x0D, 0x65, 0xCB]:
		enemies.append(BattleLoadout.from_character(app.database, id, 1, true, 50))
	GameBattle.initialize_battle(app, enemies, -1)
	ctrl = app.battle_controller
	ctrl.instant_text = true
	ctrl.begin_commands()
	ctrl.open_tactics()
	var labels := await _frame("main")
	_check(labels.has("策略点") and labels.has(str(app.battle.command_strategy_points)), "可用策略点")
	_check("可选单人或全体" in "".join(labels), "快捷计策显示范围")
	ctrl.choice_selection = ctrl.choice_ids.find(ctrl.SPECIAL_TACTIC_CHOICE)
	ctrl.tick(1.0 / 60, -1, true, false, false)
	var tags := {T.DISPEL: "dispel", 0x16: "suspicion", 0x17: "confusion", 0x67: "bind", 0x66: "defection"}
	for id: int in tags:
		ctrl.choice_selection = ctrl.choice_ids.find(id)
		_check(ctrl.choice_selection >= 0, "军师习得 " + str(id))
		if ctrl.choice_selection < 0:
			continue
		labels = await _frame(tags[id])
		_check(labels.has("消耗") and labels.has(str(app.database.tactic(id).sp_cost)), "消耗随光标切换")
		_check(labels.has(BattleTacticText.EFFECTS[id]), "可见计策说明 " + str(id))
		_check("命中率" not in "".join(labels), "不显示命中率")
		if id != T.DISPEL:
			ctrl.tick(1.0 / 60, -1, true, false, false)
			labels = await _frame(tags[id] + "-target")
			_check(labels.has(BattleTacticText.EFFECTS[id]), "选人时保持原说明 " + str(id))
			ctrl.tick(1.0 / 60, -1, false, true, false)
	ctrl.tick(1.0 / 60, -1, false, true, false)
	ctrl.choice_selection = 3
	ctrl.tick(1.0 / 60, -1, true, false, false)
	_check("单人，左右切换" in "".join(await _frame("single")), "选单人")
	ctrl.tick(1.0 / 60, 1, false, false, false)
	var amount := T.battle_healing(app.database.tactic(ctrl.data_id), app.battle.allies[0], 4)
	var group := "".join(await _frame("group"))
	_check("全体，左右切换" in group and "每人最多恢复%d兵" % amount in group, "选全体后按人数分摊")
	ctrl.tick(1.0 / 60, -1, false, true, false)
	ctrl.begin_commands()
	var battle := app.battle as BattleEngine
	battle.effects[0].defectors.append(1)
	battle.allies[2].suspicion_turns = 1
	battle.effects[1].guard = true
	battle.effects[1].smoke_shield = true
	battle.random_state = 1
	var response := await _result(T.DISPEL, 0, "cleared")
	_check("解策计" in response and "我军解除了叛离、疑心" in response
		and "驱散了敌军的击柔、烟盾" in response, "实际显示双向解策结果")
	response = await _result(T.DISPEL, 0, "empty")
	_check("双方均无可解除" in response, "无状态时说明解策无效的原因")
	battle.allies[2].confusion_turns = 1
	battle.effects[1].double_strike.append(1)
	battle.random_state = 15
	response = await _result(T.DISPEL, 0, "partial")
	_check("部分成功" in response and "我军解除了离间" in response
		and "未能驱散敌军的倍击" in response, "部分成功分列解除和驱散")
	battle.enemies[0].accessory = OfficerLoot.JADE_GUI
	battle.random_state = 2
	response = await _result(0x66, 0, "turned")
	_check("叛离计" in response and "倒戈" in response and "同袍" in response, "倒戈说明")
	battle.enemies[1].accessory = OfficerLoot.DUNJIA_BOOK
	response = await _result(0x66, 1, "failed")
	_check("叛离计" in response and "未能奏效" in response and battle.enemies[1].name in response,
		"施计失败显示实际目标")
	print("TACTIC FEEDBACK fails=", failures, " output=", ProjectSettings.globalize_path(output))
	quit(1 if failures else 0)


func _result(id: int, target: int, tag: String) -> String:
	var turn := BattleEngine.Turn.new()
	turn.index = app.battle.allies.find_custom(func(unit): return unit.id == app.state.strategist_id)
	turn.command = BattleTypes.BattleCommand.tactic(id, target)
	var result := BattleTypes.BattleRoundResult.new()
	app.battle.use_tactic(result, turn)
	ctrl.begin_result(result)
	var shown := "".join(await _frame(tag))
	for frame in 600:
		if ctrl.is_command:
			break
		ctrl.tick(1.0 / 60, -1, false, false, false)
	_check(ctrl.is_command, tag + " 自动播完后返回指令")
	return shown
