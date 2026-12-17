extends "res://tests/smoke/dialogue_flow_smoke.gd"

## Godot --headless --path . -s res://tests/smoke/luofeng_smoke.gd
const EGG := LuofengBattle.BATTLE_ID
const WIN := BattleTypes.BattleOutcome.VICTORY


func _run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	output = OS.get_environment("DIALOGUE_OUTPUT")
	captures = not output.is_empty() and DisplayServer.get_name() != "headless"
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	await process_frame
	if captures:
		DirAccess.make_dir_recursive_absolute(output)
		app.ui_scene.frozen = true
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1152, 648)
		await process_frame
	_reset()
	_check_location()
	_check_parties()
	for instant in [false, true]:
		GameplaySettings.settings.instant_dialogue = instant
		_reset()
		await _fight(instant)
		print("LUOFENG instant=", instant, " passed=", not failed)
	quit(1 if failed else 0)


func _check_location() -> void:
	var s := app.state
	s.place = 0
	var cells := 0
	for y in range(320, 352):
		for x in range(64, 112):
			s.x = x
			s.y = y
			if not LuofengBattle.contains(s):
				continue
			cells += 1
			_expect(EncounterRules.chapter_at_world_position(x, y) == 0, "outside zero chapter")
			_expect(app.navigation.can_enter(s, x, y) and app.database.behavior_at(x, y, 0) == 2,
					"blocked tile %d,%d" % [x, y])
	_expect(cells == 23, "expected 23 reachable tiles")
	s.x = 85
	s.y = 336
	s.place = 0x61
	_expect(not LuofengBattle.contains(s), "indoor overlap")
	s.place = 0
	s.returns.clear()
	s.encounter_steps = 10
	s.random_seed = _encounter_seed()
	GameplaySettings.settings.skip_random_encounters = true
	GameBattle.try_random_encounter(app, 2)
	_expect(app.mode == ScreenMode.WORLD and s.random_seed == _encounter_seed(), "disabled encounters")
	GameplaySettings.settings.skip_random_encounters = false
	GameMarch.activate_item(s, FieldResourceRules.SMOKE_ITEM)
	GameBattle.try_random_encounter(app, GameMarch.effective_encounter_behavior(s, 2))
	_expect(app.mode == ScreenMode.WORLD and s.encounter_steps == 10, "smoke")
	GameMarch.clear_effects(s)
	s.x = 80
	s.random_seed = _encounter_seed()
	GameBattle.try_random_encounter(app, 2)
	_expect(app.mode == ScreenMode.WORLD and s.encounter_steps == 10, "encounter outside valley")


func _encounter_seed() -> int:
	for seed in range(1, 4096):
		if EncounterRules.should_encounter_seed(2, [seed]):
			return seed
	return 0


func _check_parties() -> void:
	var sizes := {}
	for seed in range(1, 65):
		var enemies := LuofengBattle.party(app.database, [seed])
		sizes[enemies.size()] = true
		for u in enemies:
			_expect(u.name == "山贼" and u.soldiers == 65535 and u.max_soldiers == 65535, "troops")
			_expect(u.strength == 7 and u.intelligence == 7 and u.agility == 7, "base stats")
			_expect(u.attack == 255 and app.database.item(u.weapon).attack == 255 and u.loot_weapon_id == u.weapon, "weapon")
			_expect(u.defense == 0 and not (u.armor or u.helmet or u.shield or u.accessory), "armor")
	_expect(sizes.size() == 4 and sizes.has_all([2, 3, 4, 5]), "formation sizes")


func _fight(instant: bool) -> void:
	var s := app.state
	s.returns.clear()
	s.chapter = 5
	s.food = 500000
	s.level = 42
	s.experience = Progression.next_level_experience(s.level - 1)
	s.recruit(0xD7, app.database)
	s.recruit(0x41, app.database)
	var weapons := [0x138, 0x123, 0x141, 0x141, 0x147]
	for i in s.party.size():
		var officer = s.party[i]
		officer.maximum_soldiers = NostalgicOfficer.army_cap(app.database.character(officer.id), s.level)
		officer.soldiers = officer.maximum_soldiers
		officer.weapon = weapons[i]
		officer.armor = 0x61
		officer.helmet = 0x6A
		officer.shield = 0x137
	s.party[0].accessory = OfficerLoot.FAQIU_SEAL
	s.party[1].accessory = OfficerLoot.IMPERIAL_SEAL
	s.encounter_steps = 10
	s.random_seed = _encounter_seed()
	NativeSmokeDriver.validation_fixture_scene(app, 85, 336, 0, 1, true)
	await _capture("valley")
	_expect(app.move_direction(1), "step into valley")
	app.advance_world_movement(8)
	for i in 64:
		if app.visual_stages == null:
			break
		GameTransitions.update_visual_transition(app, 0.2)
	_expect(app.mode == ScreenMode.BATTLE and app.battle_id == EGG, "no encounter at %d,%d mode=%d" % [s.x, s.y, app.mode])
	if app.battle == null:
		return
	var fight: BattleEngine = app.battle
	var ctrl: BattleController = app.battle_controller
	var view = ctrl.presentation
	_expect(not fight.is_fixed_battle and fight.allow_retreat and s.chapter == 5, "campaign changed")
	_expect(view.phase == BattlePhase.MESSAGE and view.message in LuofengBattle.LINES, "opening: " + view.message)
	_expect((view.revealed_characters == view.message.length()) == instant, "dialogue speed")
	var seen := {}
	for i in 64:
		for tick in 50:
			if view.revealed_characters >= view.message.length():
				break
			ctrl.tick_with_source_buttons(0.1, -1, false, false, false, 0, 0)
		_expect(view.revealed_characters == view.message.length(), "opening never completed")
		var line := LuofengBattle.LINES.find(view.message)
		_expect(line >= 0 and not ctrl.has_more_message_pages and not view.message.contains("\n"), "single line")
		if not seen.has(line):
			await _capture("intro_%d" % (line + 1))
		seen[line] = true
		ctrl.tick_with_source_buttons(FRAME, -1, true, false, false, A, A)
		_expect(view.phase == BattlePhase.FIRST_COMMAND, "A did not start commands")
		if seen.size() == 3:
			break
		GameBattle.show_battle_opening(app)
	_expect(seen.size() == 3, "not all three lines triggered")
	await _capture("bandits")
	_check_rewards(fight, instant)


func _check_rewards(fight: BattleEngine, instant: bool) -> void:
	var ordinary := []
	for enemy in fight.enemies:
		var soldier = EncounterRules.create_troop(app.database, 4, 6, [1], enemy.level)
		# 固定历练对应原版兵力表中的同一档，不能用另一支随机兵的兵数做对照。
		soldier.max_soldiers = [700, 850, 900, 1000][enemy.level - 32]
		soldier.soldiers = soldier.max_soldiers
		soldier.strength = EncounterRules.REBEL_STATS[6][0]
		soldier.intelligence = EncounterRules.REBEL_STATS[6][1]
		ordinary.append(soldier)
	var baseline := BattleEngine.new(fight.allies, ordinary)
	baseline.chapter = 6
	baseline.formation_level = fight.formation_level
	baseline.use_enhanced_enemy_ai = true
	_expect(fight.experience_reward() == baseline.experience_reward() * 10, "experience")
	_expect(fight.gold_reward() == baseline.gold_reward() * 5, "gold")
	var s := app.state
	var bag: Array = s.equipment_bag.duplicate()
	var xp: int = s.experience
	var gold: int = s.gold
	var multiplier := 2 if instant else 1
	GameplaySettings.settings.experience_multiplier = multiplier
	GameplaySettings.settings.gold_multiplier = multiplier
	var victories: Array = s.defeated_battles.duplicate()
	app.battle_controller.begin_total_attack()
	for frame in 30000:
		if app.mode == ScreenMode.WORLD:
			break
		app.validation_dialogue_buttons = A if frame % 4 < 2 else 0
		app.update()
	app.validation_dialogue_buttons = -1
	_expect(fight.outcome == WIN and app.mode == ScreenMode.WORLD, "auto attack or return failed")
	_expect(s.x == 86 and s.y == 336 and s.chapter == 5 and s.defeated_battles == victories, "progress changed")
	var seed := fight.random_state
	_expect(BattleOfficerLoot.roll_rewards(fight).is_empty() and fight.roll_officer_loot() == [0, null]
			and fight.random_state == seed, "loot rolled with seal")
	_expect(s.experience == xp + fight.experience_reward() * multiplier
			and s.gold == gold + fight.gold_reward() * multiplier and s.equipment_bag == bag,
			"reward mismatch")
	print("size=", fight.enemies.size(), " xp=", s.experience - xp, " gold=", s.gold - gold)
