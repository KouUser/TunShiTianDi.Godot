extends "res://tests/smoke/hd2d_smoke.gd"
## 用真实的对话、战斗和升级流程验证合并后的正文与按键边界。全程使用内存中的新游戏。

const A := 0x80
const FRAME := 1.0 / 60.0

var captures := false


func _run() -> void:
	output = OS.get_environment("DIALOGUE_OUTPUT")
	captures = DisplayServer.get_name() != "headless" and not output.is_empty()
	if captures:
		DirAccess.make_dir_recursive_absolute(output)
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	await process_frame
	if captures:
		app.ui_scene.frozen = true
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1152, 648)
		await process_frame
	for instant in [false, true]:
		GameplaySettings.settings.instant_dialogue = instant
		_reset()
		await _search(146, 562, [2, 4, 6], "chest")
		await _search(146, 562, [2, 3], "opened")
		await _search(243, 602, [2, 4, 0x24E], "sword")
		await _search(284, 173, [2, 7], "hidden")
		await _full_bag()
		_reset()
		_field_pages()
		await _field_levels()
		_reset()
		await _battle(false)
		_reset()
		await _battle(true)
		print("dialogue flow instant=", instant, " passed=", not failed)
	quit(1 if failed else 0)


func _reset() -> void:
	GameBattleSurrender.cancel_battle_surrender(app)
	app.battle = null
	app.battle_controller = null
	app.begin_new_game()
	app.state = GameState.new_game()
	app.state.legacy_search_migrated = true
	NativeSmokeDriver.validation_fixture_scene(app, 454, 18, 5, 0, false)


func _capture(tag: String) -> void:
	if captures and GameplaySettings.instant_dialogue():
		app.late_update()
		await _shot(tag)


func _read_field() -> void:
	for tick in 400:
		app.tick_field_dialogue_input(0.2, 0, 0)
		if app.mode != ScreenMode.DIALOGUE or (not app.dialogue.is_typing \
				and not app.dialogue.automatic_completion and app.field_dialogue_delay_frames <= 0):
			return
	_expect(false, "field dialogue timed out")


func _check_search(ids: Array, tag: String, skip := 0) -> void:
	_expect(app.search_dialogue_ids == ids, tag + " " + str(app.search_dialogue_ids))
	var context := GameSearch.search_text_context(app)
	var original := ""
	for id in ids.slice(skip):
		original += app.format_rom_text(app.database.dialogue(id), context)
	var panel: DialoguePanel = app.dialogue
	_expect(panel.current.replace("\n", "") == original.replace("\n", ""), tag + " " + panel.current)
	_expect(panel.is_last_page and panel.current.count("\n") <= 2, tag + " single page")


func _open_chest(tag: String) -> void:
	_check_search([2, 4], tag)
	var before := [app.state.random_seed, app.state.gold, app.state.food]
	for frame in 15:
		app.tick_field_dialogue_input(FRAME, A, 0)
	_expect(app.search_dialogue_ids == [2, 4] and not app.search_transaction.committed,
		"finding a chest requires a fresh A")
	_expect(before == [app.state.random_seed, app.state.gold, app.state.food], tag + " premature award")
	await _capture(tag + "_found")
	if tag == "sword" or tag == "full":
		for frame in 9:
			app.tick_field_dialogue_input(FRAME, A, 0)
	else:
		app.tick_field_dialogue_input(FRAME, A, A)
	GameSearch.update_search_delay(app, 0.2)
	_read_field()


func _search(x: int, y: int, ids: Array, tag: String) -> void:
	NativeSmokeDriver.validation_fixture_scene(app, x, y, 0, 0, false)
	GameSearch.search_at(app, x, y)
	_read_field()
	if ids.has(4):
		await _open_chest(tag)
	_check_search(ids, tag, 2 if ids.has(4) else 0)
	_expect(app.search_final_acknowledge, tag + " should wait for A")
	await _capture(tag)
	var before := [app.state.random_seed, app.state.gold, app.state.food]
	app.tick_field_dialogue_input(FRAME, A, A)
	_expect(app.search_transaction == null and app.mode == ScreenMode.WORLD, tag + " one A closes")
	_expect(before == [app.state.random_seed, app.state.gold, app.state.food], tag + " duplicate award")


func _full_bag() -> void:
	# 角色背包满时仍须能决定是否丢弃道具。装备由全队保管，不受此限制。
	for member in app.state.party:
		member.inventory.assign([0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x30, 0x31, 0x32])
	var chest = ChestMapRules.data().places[0x2C].slots[3]
	NativeSmokeDriver.validation_fixture_scene(app, chest.x, chest.y, 0x2C, 0, false)
	GameSearch.search_at(app, chest.x, chest.y)
	_read_field()
	await _open_chest("full")
	_expect(app.menu != null and app.search_transaction.pending, "full bag requires a choice")
	_check_search([2, 4, 6, 8], "full", 2)
	await _capture("full")


func _field_pages() -> void:
	var text := "甲\n乙\n丙\n丁\f戊\f己\f庚"
	var done := [0]
	GameDialogue.say(app, text, -1, func(): done[0] += 1, false, false, DialogueWaitRules.DialogueWait.FRESH_AB)
	GameDialogue.configure_reference_field_dialogue(app, FieldTextLayout.from_revised(text, false))
	_read_field()
	_expect(app.dialogue.current == "甲\n乙\n丙", "overflow must start on page one")
	app.tick_field_dialogue_input(FRAME, A, A)
	_read_field()
	_expect(app.dialogue.current == "丁", "a tap should advance one page")
	Input.action_press("fc_confirm")
	for frame in 100:
		GameLuoGate.sample_field_buttons(app)
		app.tick_field_dialogue_input(FRAME, app.held_dialogue_buttons, app.fresh_dialogue_buttons)
	Input.action_release("fc_confirm")
	GameLuoGate.sample_field_buttons(app)
	_expect(app.dialogue.current == "庚" and done[0] == 0, "hold should stop at last page")
	app.tick_field_dialogue_input(FRAME, 0, 0)
	app.tick_field_dialogue_input(FRAME, A, A)
	_expect(done[0] == 1, "last page confirmed once")
	app.return_to_world()


func _field_levels() -> void:
	app.state.experience = Progression.next_level_experience(2)
	var completed := [0]
	app.run_level_ups(func(): completed[0] += 1)
	for level in [2, 3]:
		_read_field()
		var panel: DialoguePanel = app.dialogue
		_expect(panel != null and panel.is_last_page and panel.current.count("\n") <= 2, "field report")
		if panel == null:
			return
		_expect(app.state.level == level and completed[0] == 0, "premature field level")
		await _capture("field_%d" % level)
		app.tick_field_dialogue_input(FRAME, A, A)
	_expect(completed[0] == 1 and app.level_up_sequence == null, "two levels need two presses")


func _tick_report(buttons: int, fresh := true) -> void:
	app.held_dialogue_buttons = buttons
	app.fresh_dialogue_buttons = buttons if fresh else 0
	if not GameLevelUp.update_original_level_ups(app, FRAME):
		GameBattleSurrender.update_battle_surrender(app, FRAME)


func _read_report() -> void:
	for tick in 1200:
		_tick_report(0)
		if app.battle_controller.source_message_wait and not app.battle_controller.source_message_wait_accepted:
			return
		if not app.source_aftermath_message and (app.level_up_sequence == null or not app.level_up_wait_accepted):
			return
	_expect(false, "battle report waited for an extra button")


func _battle(hold: bool) -> void:
	if hold:
		for id in [0xAB, 0xAC, 0xAD, 0xAE]:
			app.state.recruit(id, app.database)
		_expect(app.state.formation.size() == 7, "seven-member test")
	var enemy = BattleLoadout.from_character(app.database, 0x40, 2, true, 2)
	GameBattle.initialize_battle(app, [enemy], OfficerLoot.HAN_XUAN_SIEGE)
	app.mode = ScreenMode.BATTLE
	var ctrl = app.battle_controller
	var view = ctrl.presentation
	view.hide_army = false
	var context := RomTextContext.new()
	context.secondary_id = 0xA8
	var done := [0]
	GameBattle.show_reference_battle_text(app, 0x2B9, context, 0x71, 1,
		DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON, func(): done[0] += 1)
	var speech: String = app.format_rom_text(app.database.dialogue(0x2B9), context)
	for i in 200:
		ctrl.tick_with_source_buttons(0.1, -1, false, false, false, 0, 0)
	_expect(done[0] == 0 and ctrl.has_more_message_pages, "speech must pause after three rows")
	var first: String = view.message
	_expect(first.count("\n") == 2, first)
	if not hold:
		await _capture("speech")
	for frame in 300:
		ctrl.tick_with_source_buttons(FRAME, -1, not hold and frame == 0, false, hold,
				A if not hold and frame == 0 else 0, A if hold or frame == 0 else 0)
	_expect(not ctrl.has_more_message_pages and done[0] == 0, "speech final confirmation")
	_expect((first + view.message).replace("\n", "") == speech.replace("\f", "").replace("\n", ""), view.message)
	ctrl.tick_with_source_buttons(FRAME, -1, true, false, false, A, A)
	_expect(done[0] == 1, "speech confirmation")
	enemy.soldiers = 0
	app.battle.outcome = BattleTypes.BattleOutcome.VICTORY
	GameBattle.show_battle_rewards(app)
	app.state.experience = Progression.next_level_experience(2)
	var comparison := GameState.new_game()
	if hold:
		for id in [0xAB, 0xAC, 0xAD, 0xAE]:
			comparison.recruit(id, app.database)
	comparison.experience = app.state.experience
	comparison.random_seed = app.state.random_seed
	var sequence := LevelUpSequence.new(app.database, comparison)
	var expected := PackedStringArray()
	var levels := PackedInt32Array()
	var row_count := 0
	while true:
		var step = sequence.next()
		if step.kind == LevelUpSequence.LevelUpStepKind.COMPLETE:
			break
		if step.kind == LevelUpSequence.LevelUpStepKind.MESSAGE:
			if step.dialogue_id == 0x02A or row_count == 3:
				expected.append("")
				levels.append(comparison.level)
				row_count = 0
			row_count += 1
			expected[-1] += GameLevelUp._message_text(app, step)
	_read_report()
	_expect(view.message.begins_with("获得经验 ") and view.message.contains("\n获得金钱 ") \
			and view.message.contains("\n获得兵粮 ") and ctrl.has_more_message_pages, view.message)
	if not hold:
		await _capture("reward")
	_tick_report(A)
	_read_report()
	_expect(view.message == "击败韩玄军！\n获得虎符！", view.message)
	if not hold:
		await _capture("loot")
	for i in expected.size():
		var previous: String = view.message
		if hold and i > 0:
			for frame in 1200:
				_tick_report(A, false)
				if previous != view.message:
					break
			_expect(previous != view.message, "holding A must turn the page")
		else:
			_tick_report(A)
			_read_report()
		_expect(view.summary_level == levels[i], "level counter on page %d" % i)
		_expect(view.message.count("\n") <= 2, "three-row level window")
		_expect(view.message.replace("\n", "") == expected[i].replace("\n", ""), view.message)
		if not hold:
			await _capture("level_page_%d" % (i + 1))
		else:
			for frame in 1200:
				if not app.source_aftermath_message or view.revealed_characters == view.message.length():
					break
				_tick_report(A, false)
	if hold:
		for frame in 50:
			_tick_report(A, false)
	print("level pages=", expected.size(), " hold=", hold)
	_expect(app.surrender_phase == GameBattleSurrender.SurrenderPhase.FINAL_FIELD_WAIT, "final wait")
	_expect(app.state.random_seed == comparison.random_seed and app.state.maximum_sp == comparison.maximum_sp,
		"level-up random seed and SP")
	for member in comparison.party:
		_expect(app.state.member(member.id).maximum_soldiers == member.maximum_soldiers, "soldier growth")
