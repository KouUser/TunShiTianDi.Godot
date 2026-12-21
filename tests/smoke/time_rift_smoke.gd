extends "res://tests/smoke/hd2d_smoke.gd"
## 使用临时存档逐格行军，验证挑战和读写。默认控制结算，加 -- --auto-battle 用实战回合打完五仗。
const ROSTERS := [
	"", "袁术 纪灵 乐就 雷薄 张勋", "刘璋 刘循 黄权 刘巴 王累", "曹操 许褚 典韦 庞德 荀彧",
	"司马师 司马昭 典满 董衡 兵士", "司马懿 张郃 徐晃 夏侯威 夏侯霸",
]
const WON := BattleTypes.BattleOutcome.VICTORY
const SiegeOrders := preload("res://tests/smoke/siege_orders.gd")
var visited_rooms := {}
var door_count := 0


func _finish_transition() -> void:
	for i in 100:
		if app.visual_stages == null:
			return
		GameTransitions.update_visual_transition(app, 0.15)
	_expect(false, "transition timed out")


func _advance_text() -> void:
	for i in 16:
		if app.mode != ScreenMode.DIALOGUE:
			return
		app.tick_field_dialogue_input(0.2, app.CONFIRM_BUTTON, app.CONFIRM_BUTTON)
	_expect(false, "dialogue timed out")


func _picture(tag: String) -> void:
	_expect(not GameplaySettings.walk_through_walls(), "wall collision off at " + tag)
	app.clock = 1.5
	app.ui_scene.frozen = true
	app.render_frame()
	await _shot(tag)


func _pos() -> Vector2i:
	return TimeRiftMap.cell(app.state.x, app.state.y)


func _passable(p: Vector2i, cheat := false) -> bool:
	var target := TimeRiftMap.encoded(p)
	return app.navigation.can_enter(app.state, target.x, target.y, cheat)


func _check_sealed_return(stage: int, back := FieldInputRules.DOWN) -> void:
	var origin := _pos()
	var facing := app.state.direction
	var steps := app.state.steps
	for cheat in [false, true]:
		GameplaySettings.settings.walk_through_walls = cheat
		app.validation_field_buttons = back
		app.validation_dialogue_buttons = back
		app.walk_frame_accumulator = 1.0
		app.update()
		_expect(app.mode == ScreenMode.DIALOGUE and app.dialogue != null
			and app.dialogue.current == "一股强大的力量阻止你进入", "sealed entry %d" % stage)
		if not cheat:
			await _picture("sealed%d_%d" % [stage, back])
		app.validation_dialogue_buttons = back | app.CONFIRM_BUTTON
		app.update()
		app.validation_dialogue_buttons = back
		app.walk_frame_accumulator = 1.0
		app.update()
		_expect(app.mode == ScreenMode.WORLD and not app.moving and _pos() == origin
			and app.state.steps == steps and app.state.rift_stage == stage
			and app.state.returns.is_empty(), "held direction reopened dialogue or moved party")
		app.validation_field_buttons = 0
		app.validation_dialogue_buttons = 0
		app.update()
	app.validation_field_buttons = -1
	app.validation_dialogue_buttons = -1
	GameplaySettings.settings.walk_through_walls = false
	app.state.direction = facing


func _check_site(place: int, direction: int, advance := false) -> bool:
	var road := _pos()
	var stage := app.state.rift_stage
	var unlocked := app.state.rift_gate_open
	_step(direction)
	_expect(app.state.place == place and app.state.rift_stage == stage and app.state.returns.size() == 1,
			"enter site %d" % place)
	_expect(app.world_actors.definitions.is_empty() and app.state.validate(), "empty site %d" % place)
	if failed:
		return false
	var arrival := _pos()
	await _picture("site%d" % place)
	var doors: Dictionary = TimeRiftMap.sites()[str(place)].doors
	for key: String in doors:
		var xy := key.split(",")
		var door := Vector2i(int(xy[0]), int(xy[1]))
		var outside := door + Vector2i.DOWN
		if not _walk(outside):
			return false
		if int(doors[key]) == 61 or int(doors[key]) == 73:
			await _picture("courtyard%d" % place)
		app.state.direction = 0
		_expect(app.try_field_interaction(), "A at door %s" % key)
		_finish_transition()
		var room := int(doors[key])
		_expect(app.state.place == TimeRiftMap.ROOMS and app.state.parent_place == place and
				TimeRiftMap.page_id(app.state.place, _pos()) == room and app.state.validate(), "room %s" % key)
		_expect(app.world_actors.definitions.is_empty() and app.world_actors.actors.is_empty(), "no NPCs")
		if failed:
			return false
		if not visited_rooms.has(room):
			visited_rooms[room] = true
			var entry := _pos()
			if room == 61 and not _walk(entry + Vector2i.UP * 23):
				return false
			var saved := _pos()
			_expect(app.saves.save(app.state, 3), "room save")
			_reload(3)
			_expect(_pos() == saved and app.state.parent_place == place and app.state.rift_gate_open == unlocked,
					"room save restored")
			var tampered := GameState.from_dict(app.state.to_dict())
			tampered.returns[0].place = 0
			_expect(not tampered.validate(), "reject a return outside the challenge")
			await _picture("room%d" % room)
			if not _walk(entry):
				return false
		_step(2)
		_expect(_pos() == outside and app.state.place == place and app.state.rift_stage == stage
				and app.state.returns.size() == 1 and app.state.rift_gate_open == unlocked, "room exit %s" % key)
		if failed:
			return false
		door_count += 1
	if not _walk(arrival):
		return false
	_expect(app.saves.save(app.state, 3), "save in site")
	_reload(3)
	_expect(app.state.place == place and _pos() == arrival and app.world_actors.definitions.is_empty(), "site restored")
	if advance:
		var locked := GameState.from_dict(app.state.to_dict())
		locked.rift_gate_open = false
		_expect(not locked.validate(), "reject entering a target city before victory")
	_step(2)
	_expect(app.state.place == TimeRiftMap.WORLD and app.state.returns.is_empty(), "back on overworld")
	if advance:
		_expect(app.state.rift_stage == stage + 1 and _pos() == TimeRiftMap.START[stage + 1]
				and not app.state.rift_gate_open, "advance on target city exit")
	else:
		_expect(app.state.rift_stage == stage and _pos() == road and app.state.rift_gate_open == unlocked,
				"return to original road")
	print("Site ", place, " visited ", doors.size(), " doors")
	return not failed


func _check_roads(stage: int) -> bool:
	if stage == 2:
		# 金雁桥四格都能走，过桥能抵达雒城。
		for y in range(148, 144, -1):
			if not _walk(Vector2i(54, y)):
				return false
			if y == 146:
				await _picture("bridge")
		if not _walk(Vector2i(71, 122)):
			return false
		_expect(not _passable(Vector2i(71, 123), true), "city entrance cannot be walked through")
		_expect(not _passable(Vector2i(65, 138), true), "no disconnected valley")
	else:
		if stage == 4:
			_check_luoyang_barrier()
		if not await _check_site(57 if stage == 3 else 59, 2):
			return false
		if stage == 3 and not _walk(Vector2i(191, 68)):
			return false
		var north := Vector2i(169, 43) if stage == 3 else Vector2i(279, 108)
		if not _walk(north + Vector2i.DOWN):
			return false
		for cell in [north, north + Vector2i.LEFT]:
			_expect(not _passable(cell, true), "north pass triggers before step %s" % cell)
	await _picture("north%d" % stage)
	var position := _pos()
	_expect(app.saves.save(app.state, 3), "save at north road")
	_reload(3)
	_expect(_pos() == position and app.state.rift_stage == stage, "north road save restored")
	if not await _check_site([0, 0, 54, 58, 60][stage], 2 if stage == 2 else 0):
		return false
	# 城楼上排原本可走，不能提前触发本关攻城。
	return _walk(TimeRiftMap.GATES[stage] + Vector2i.UP)


func _check_luoyang_barrier() -> void:
	var origin := _pos()
	_expect(origin == Vector2i(274, 122) and app.state.direction == 0, "spawn north of the southwest pass")
	_expect(not _passable(Vector2i(273, 123), true) and not _passable(Vector2i(274, 123), true), "cannot bypass pass")
	for row in [120, 121]:
		for col in range(293 if row == 120 else 292, 296):
			var rock := Vector2i(col, row)
			_expect(not _passable(rock) and not _passable(rock, true), "solid rock %s" % rock)
	# Both readers must rescue older saves east of the bottleneck without moving a party already at the gate.
	for point in [Vector2i(304, 115), Vector2i(294, 120), Vector2i(292, 121), Vector2i(287, 122)]:
		var data := app.state.to_dict()
		var old := TimeRiftMap.encoded(point)
		data["x"] = old.x
		data["y"] = old.y
		data["worldTrail"] = [{"x": 295, "y": old.y, "direction": 3}]
		for loaded in [GameState.from_dict(data), SaveStore._from_dict(data)]:
			var expected: Vector2i = point if point.x == 287 else origin
			_expect(loaded.validate() and TimeRiftMap.cell(loaded.x, loaded.y) == expected
				and loaded.world_trail.is_empty() and loaded.rift_stage == 4
				and loaded.rift_clears == app.state.rift_clears, "old Luoyang save %s" % point)


func _step(dir: int) -> void:
	if GameplaySettings.walk_through_walls():
		_expect(false, "wall collision off before movement")
		return
	if not app.move_direction(dir):
		_expect(false, "blocked step %s/%s" % [_pos(), dir])
		return
	app.advance_world_movement(8)
	_finish_transition()


func _walk(goal: Vector2i) -> bool:
	var start := _pos()
	var queue := [start]
	var previous := {start: -1}
	var i := 0
	while i < queue.size() and not previous.has(goal) and i < 3000:
		var p: Vector2i = queue[i]
		i += 1
		for d in 4:
			var neighbor := p + Vector2i(WorldNavigation.DELTA_X[d], WorldNavigation.DELTA_Y[d])
			if not previous.has(neighbor) and _passable(neighbor):
				previous[neighbor] = d
				queue.append(neighbor)
	if not previous.has(goal):
		_expect(false, "no route to %s from %s, reached %d" % [goal, start, queue.size()])
		return false
	var cursor := goal
	var path := []
	while cursor != start:
		var dir: int = previous[cursor]
		path.push_front(dir)
		cursor -= Vector2i(WorldNavigation.DELTA_X[dir], WorldNavigation.DELTA_Y[dir])
	print("walk ", start, " -> ", goal, " ", path.size(), " steps")
	for dir in path:
		_step(dir)
		if failed or app.mode != ScreenMode.WORLD:
			_expect(false, "interrupted route at %s mode %d" % [_pos(), app.mode])
			return false
	_expect(_pos() == goal, "wrong destination")
	return not failed


func _talk(accept: bool) -> bool:
	var npc = app.world_actors.definitions.get(TimeRift.SLOT)
	if npc == null:
		_expect(false, "no host at Luoyang")
		return false
	_expect(npc.general_id == TimeRift.LIN_KE_SI, "guest id")
	_expect(app.art.characters.field_entry(npc.general_id).walking == "walk_lin_ke_si", "guest walking sheet")
	var host := TimeRiftMap.cell(npc.x, npc.y)
	_expect(host == Vector2i(188, 377), "host by the trees in northeast Luoyang")
	_expect(not _passable(host), "host occupies a single solid tile")
	if not _walk(host + Vector2i.DOWN):
		return false
	if app.state.rift_clears == 0 and not accept:
		await _picture("corner")
	app.state.direction = 0
	_expect(app.try_field_interaction(), "host talk")
	_expect(app.dialogue.portrait and app.dialogue.speaker_name == "林克斯", "host silhouette and name")
	_advance_text()
	if app.mode != ScreenMode.MENU:
		_expect(false, "challenge confirmation")
		return false
	await _picture("host" if app.state.rift_clears == 0 else "replay")
	app.menu.entries[0 if accept else 1].selected.call()
	if not accept:
		_expect(app.mode == ScreenMode.DIALOGUE and app.menu == null and app.dialogue.speaker_name == "林克斯"
				and "回不了头" in app.dialogue.current, "host replies when challenge is declined")
		_advance_text()
		_expect(app.mode == ScreenMode.WORLD and app.state.place == TimeRift.LUOYANG, "decline returns to Luoyang")
	_finish_transition()
	_expect(app.state.rift_stage == int(accept), "accept/decline")
	return not failed


func _check_music(fc2_track: String) -> void:
	# 冒烟已暂停自动帧，手动走一次正式选曲和播放，覆盖战斗转场及洛阳直接换将。
	app.late_update()
	var audio := app.audio_player
	if fc2_track.is_empty():
		_expect(not GameAudio.RIFT_TRACKS.has(audio.current_music) and audio.current_music >= 0,
			"battle music stopped on return")
		return
	var stream := audio.looping.stream
	_expect(stream != null and stream.resource_path.ends_with("/FC2/music_%s.ogg" % fc2_track)
		and audio.looping.playing, "FC2 battle music " + fc2_track)


func _check_starting_soldiers(unit: BattleTypes.BattleUnit, percent := 100) -> void:
	var scale := NostalgicOfficer.party_scale(99)
	var expected := roundi(NostalgicOfficer.troops_at_level(0, 99) * scale / 2.0)
	if unit.id > 4:
		var base := NostalgicOfficer.army_cap(app.database.character(unit.id), 99)
		expected = floori(base * percent / 100.0)
	expected += BattleLoadout.reinforcements(99, expected) / 10
	_expect(is_equal_approx(unit.troop_scale, scale), "%s 战损与恢复倍率" % unit.name)
	_expect(unit.level == 99 and unit.soldiers == expected and unit.max_soldiers == expected,
		"%s expected %d soldiers, got %d/%d at level %d" % [
			unit.name, expected, unit.soldiers, unit.max_soldiers, unit.level])


func _check_army(wave: int) -> void:
	_check_music(["", "06", "06", "05", "05", "06"][wave])
	var names := PackedStringArray()
	var types := ["", "剑刀剑剑剑", "剑剑剑剑剑", "剑刀枪刀剑", "枪剑枪剑", "剑枪斧剑弓"]
	var actual := ""
	var leader_percent := [100, 110, 110, 120, 120, 130]
	for unit in app.battle.enemies:
		_check_starting_soldiers(unit, leader_percent[wave] if names.is_empty() else 100)
		names.append(unit.name)
		if unit.id > 5:
			actual += WeaponRules.item_label(unit.weapon)
			_expect(unit.can_equip(unit.weapon), "FC2 weapon " + unit.name)
	_expect(actual == types[wave], "FC2 army %d weapons %s" % [wave, actual])
	print("wave ", wave, " ", names)
	_expect(" ".join(names) == ROSTERS[wave], "army %d" % wave)
	_expect(app.battle.is_fixed_battle, "fixed battle rules")
	for i in 140:
		if app.battle_controller.presentation.phase != BattlePhase.MESSAGE:
			break
		app.battle_controller.tick(0.1, -1, i % 2 == 0, false, false)
	_expect(app.battle_controller.is_command, "opening command menu")
	await _picture("battle%d" % wave)


func _rest() -> void:
	var owner = app.state.member(215)
	for member in app.state.party:
		if not app.state.is_alive(member):
			var index: int = owner.inventory.find(0x30)
			_expect(index >= 0, "revival medicine")
			if index < 0:
				return
			GameMenus._apply_field_medicine(app, owner, index, 0x30, member)
			_advance_text()
			app.return_to_world()
	app.state.strategist_id = 213
	app.recalculate_strategy_capacity()
	var tent: int = owner.inventory.find(SupplementalItems.CAMPING_TENT)
	_expect(tent >= 0, "camping supplies")
	if tent >= 0:
		GameMenus.use_camping_tent(app, owner, tent)
		_finish_transition()
		_advance_text()
		_expect(app.state.spent_sp == 0 and app.mode == ScreenMode.WORLD, "rest in field")
	app.state.set_map_formation(FormationRules.FormationId.FISH)


func _win() -> bool:
	# 可选地让双方由战斗引擎打到分出胜负，常规回归只验证胜利回调，不依赖随机胜率。
	if not OS.get_cmdline_user_args().has("--auto-battle"):
		GameBattle.complete_battle(app, WON)
		return true
	var engine = app.battle
	print("SP ", engine.allied_sp, " attack ", engine.allies.map(func(unit): return unit.attack))
	for i in 300:
		SiegeOrders.issue_orders(engine)
		# 洛阳两战之间不能扎营，刘备在战斗中用随身的智复丹补给。
		if app.state.rift_stage == 4 and engine.allied_sp < 140 and engine.has_living_allied_strategist:
			for index in engine.pending:
				if engine.allies[index].inventory.has(SupplementalItems.TACTICS_PILL):
					engine.queue_command(index, BattleTypes.BattleCommand.item(SupplementalItems.TACTICS_PILL, -1))
					break
		var result = engine.advance_round()
		GameBattle.commit_battle_state(app, result)
		if app.battle.outcome == BattleTypes.BattleOutcome.ONGOING:
			if i in [49, 299]:
				print("auto ", app.battle.formation(1), " hp ", app.battle.enemies.map(func(u): return u.soldiers), " logs ", result.logs)
			continue
		print("battle ", engine.enemies[0].name, " rounds ", i + 1, " result ", engine.outcome,
			" hp ", engine.allies.map(func(u): return u.soldiers), " sp ", engine.allied_sp)
		var won: bool = app.battle.outcome == WON
		var chained: bool = won and app.battle_id == TimeRiftBattle.GUARD and app.state.rift_stage == 4
		app.battle_controller.finish_outcome()
		if chained:
			_expect(app.battle != engine and app.battle.allied_sp == engine.allied_sp, "洛阳连战保留 SP")
			for unit in engine.allies:
				var member = app.state.member(unit.id)
				_expect(member.soldiers == unit.soldiers and member.inventory == unit.inventory
					and member.item_counts == unit.item_counts, "洛阳连战保留兵力和道具 " + unit.name)
		_expect(won, "lost auto-battle")
		return won
	_expect(false, "battle timed out")
	return false


func _reload(slot: int) -> void:
	app.load_record(slot)
	_finish_transition()
	_expect(app.mode == ScreenMode.WORLD, "load %d" % slot)


func _setup_game(output_env: String, fallback: String) -> void:
	output = OS.get_environment(output_env)
	if output.is_empty():
		output = fallback
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	var sandbox := output.path_join("test-save-%d" % OS.get_process_id())
	GameplaySettings.settings_path = output.path_join("test-settings.json")
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.begin_new_game()
	app.start_village_preview()
	app.saves = SaveStore.new(sandbox)
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	GameplaySettings.settings.walk_through_walls = false
	GameplaySettings.settings.instant_dialogue = true
	GameplaySettings.settings.skip_random_encounters = true
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1152, 648))
	await _settle()
	app.set_process(false)
	app.held_field_buttons = 0


func _run() -> void:
	await _setup_game("RIFT_OUT", "user://TimeRiftSmoke")
	app.state.level = 99
	app.state.maximum_sp = 200
	app.state.chapter = 8
	app.state.food = 85000
	app.state.gold = 76543
	app.state.experience = 999999
	app.state.story_phase = 8
	app.state.map_variants[2] = 1
	app.state.recruit(213, app.database)
	app.state.recruit(215, app.database)
	app.state.strategist_id = 213
	for member in app.state.party:
		app.state.equip_signature_weapon(member)
		if member.id in [168, 169, 170, 215]:
			member.weapon = 0x200 + member.id
		member.armor = 0x12a
		member.helmet = 0x130
		member.shield = 0x137
		member.accessory = {168: OfficerLoot.DUNJIA_BOOK, 169: OfficerLoot.QINGNANG_BOOK,
			170: OfficerLoot.BENHU_TALLY, 213: OfficerLoot.WHITE_FEATHER_FAN, 215: OfficerLoot.QINGLING_BOOK}[member.id]
	for i in 6:
		_expect(app.state.member(168).add_item(SupplementalItems.TACTICS_PILL), "strategy supply")
	for item in [0x30, 0x30, 0x30, 0x30, 0x70, 0x70, 0x70]:
		_expect(app.state.member(215).add_item(item), "supplies")
	NostalgicOfficer.restore_party_caps(app.state, app.database)
	app.state.restore_living_party_soldiers()
	app.state.set_map_formation(FormationRules.FormationId.FISH)
	app.recalculate_strategy_capacity()
	TimeRift.home(app.state)
	app.reset_world_visuals()
	_expect(not app.world_actors.definitions.has(TimeRift.SLOT), "no host before ending")
	_expect(app.saves.save(app.state, 1), "save before ending")
	GameEnding.begin_original_ending(app)
	app.ending_stage_index = app.ending_data.stages.size() - 1
	app.ending_stage_frame = 239
	GameEnding.update_ending(app, 0.05)
	if app.menu == null or not app.menu is RecordPanel:
		_expect(false, "missing clear-save menu")
		quit(1)
		return
	_expect(app.menu.selection == 1, "empty slot preferred")
	await _picture("clear_save")
	app.menu.entries[1].selected.call()
	_expect(app.saves.exists(2), "clear save written")
	await _picture("clear_saved")
	app.menu.entries[0].selected.call()
	GameRecords.enter_original_records(app)
	GameRecords.show_load(app)
	await _picture("load_clear")
	app.menu.entries[1].selected.call()
	_finish_transition()
	_expect(app.state.campaign_cleared and app.state.place == 81, "loaded clear save")
	await _picture("luoyang_home")
	if not await _talk(false) or not await _talk(true):
		quit(1)
		return
	await _picture("entrance")
	await _check_sealed_return(1)
	_expect(not _passable(TimeRiftMap.ENTRANCE, true) and not _passable(TimeRiftMap.ENTRANCE + Vector2i.LEFT), "blocked return")
	_expect(not WorldTransitionRules.try_apply(app.state, app.database, 0x0f), "no FC1 exit")
	_expect(WorldTransitionRules.find_cave_retreat(app.state, app.database) == null, "no retreat")
	for chest: Vector3i in TimeRiftMap.CHESTS:
		var cell := TimeRiftMap.encoded(Vector2i(chest.x, chest.y))
		_expect(app.is_unopened_visible_chest(cell.x, cell.y, 2, 0), "chest %s" % cell)
	_expect(not _passable(TimeRiftMap.EXIT) and not _passable(TimeRiftMap.YUAN_SHU, true), "no boss bypass")
	if not _walk(Vector2i(141, 340)):
		quit(1)
		return
	_expect(app.state.encounter_steps == 0, "关闭随机遇敌时山洞不累计步数")
	GameplaySettings.settings.skip_random_encounters = false
	for i in 5:
		GameBattle.try_random_encounter(app, 3)
		_expect(app.visual_stages == null and app.state.encounter_steps == i + 1, "袁术洞前五步保护")
	for i in 512:
		GameBattle.try_random_encounter(app, 3)
		if app.visual_stages != null:
			break
	_finish_transition()
	if app.battle_id != TimeRiftBattle.PATROL:
		_expect(false, "patrol did not start")
		quit(1)
		return
	for unit in app.battle.enemies:
		_expect(unit.name in ["盗贼", "黄巾贼"], "patrol")
		_check_starting_soldiers(unit)
	_check_music("03")
	await _picture("patrol")
	var result = app.battle.auto_attack_round()
	GameBattle.commit_battle_state(app, result)
	_expect(app.battle.round_number > 0, "real patrol round")
	GameBattle.complete_battle(app, BattleTypes.BattleOutcome.ESCAPED)
	_finish_transition()
	_expect(app.state.encounter_steps == 0, "袁术洞撤退重置遇敌步数")
	_check_music("")
	GameplaySettings.settings.skip_random_encounters = true
	_expect(not app.state.rift_gate_open and app.state.rift_stage == 1, "escape")
	var main_battles = app.state.defeated_battles.duplicate()
	for stage in range(1, 5):
		var gate: Vector2i = TimeRiftMap.GATES[stage]
		var target := TimeRiftMap.YUAN_SHU + Vector2i.LEFT if stage == 1 else gate + Vector2i.DOWN
		_expect(app.state.rift_stage == stage, "stage %d" % stage)
		if stage > 1:
			if OS.get_cmdline_user_args().has("--auto-battle"):
				_rest()
			await _picture("approach%d" % stage)
			if not await _check_roads(stage):
				quit(1)
				return
		if not _walk(target):
			quit(1)
			return
		_expect(not _passable(gate, true), "locked gate")
		app.state.direction = 1 if stage == 1 else 0
		app.state.random_seed = 0x4632 + stage
		await _picture("gate%d" % stage)
		if stage == 1:
			_expect(app.try_field_interaction(), "talk to Yuan Shu")
			_finish_transition()
		else:
			_step(0)
		if app.battle == null:
			_expect(false, "battle at gate")
			quit(1)
			return
		await _check_army(stage)
		if stage == 4:
			var hp: int = app.battle.allies[0].soldiers
			var sp: int = app.battle.allied_sp
			if not OS.get_cmdline_user_args().has("--auto-battle"):
				hp -= 35
				sp -= 7
				app.battle.allies[0].soldiers = hp
				app.battle.allied_sp_spent += 7
				GameBattle.commit_battle_state(app, BattleTypes.BattleRoundResult.new())
			if not _win():
				quit(1)
				return
			_expect(app.battle_id == TimeRiftBattle.FINAL and app.mode == ScreenMode.BATTLE, "direct second wave")
			if OS.get_cmdline_user_args().has("--auto-battle"):
				hp = app.state.member(app.battle.allies[0].id).soldiers
				sp = app.state.sp
			_expect(app.battle.allies[0].soldiers == hp and sp >= 0 and app.battle.allied_sp == sp, "carry HP and SP")
			await _check_army(5)
		if not _win():
			quit(1)
			return
		_finish_transition()
		_advance_text()
		_check_music("")
		if stage == 4:
			await _picture("victory")
			break
		_expect(app.state.rift_gate_open, "unlocked")
		if stage == 1:
			_expect(app.saves.save(app.state, 3), "save in cave")
			_reload(3)
			_expect(app.state.rift_gate_open and not app.world_actors.definitions.has(TimeRift.SLOT), "cleared gate reload")
			if not _walk(gate + Vector2i.LEFT):
				quit(1)
				return
			await _picture("exit")
			_step(1)
		elif not await _check_site(55 if stage == 2 else 56, 0, true):
			quit(1)
			return
	_expect(door_count == 46 and visited_rooms.size() == 14, "all rooms and entrances")
	print("Rift: ", door_count, " entrances, ", visited_rooms.size(), " interiors")
	_expect(app.mode == ScreenMode.MENU and app.state.rift_clears == 1, "return to save prompt")
	_expect(app.state.place == TimeRift.LUOYANG and app.state.rift_stage == 0 and app.state.campaign_cleared, "home")
	_expect(main_battles == app.state.defeated_battles, "no campaign battle effects")
	app.menu.entries[0].selected.call()
	app.menu.entries[2].selected.call()
	app.menu.entries[0].selected.call()
	app.menu.entries[0].selected.call()
	_reload(3)
	_expect(app.state.rift_clears == 1, "saved challenge count")
	# 再走一次胜利收尾，拒绝存档应留下当前战果，但不能写入先前存档。
	TimeRift.return_home(app, true)
	_finish_transition()
	_advance_text()
	app.menu.entries[1].selected.call()
	_expect(app.mode == ScreenMode.DIALOGUE and app.menu == null and app.dialogue.speaker_name == "林克斯"
			and "先不存" in app.dialogue.current, "host acknowledges skipped save")
	_advance_text()
	_expect(app.mode == ScreenMode.WORLD and app.state.rift_clears == 2, "keep unsaved victory")
	_reload(3)
	_expect(app.state.rift_clears == 1, "decline did not overwrite save")
	if await _talk(true):
		_expect(app.world_actors.definitions.has(TimeRift.SLOT) and not app.state.rift_gate_open, "new boss")
		TimeRiftBattle.challenge(app)
		_finish_transition()
		GameBattle.complete_battle(app, BattleTypes.BattleOutcome.DEFEAT)
		_finish_transition()
		_advance_text()
		_check_music("")
		_expect(app.state.place == 81 and app.state.rift_clears == 1 and app.state.campaign_cleared, "defeat recovery")
	for i in 5:
		if app.state.place != TimeRift.LUOYANG:
			break
		_step(2)
	_expect(app.state.place == 0 and app.state.campaign_cleared, "leave Luoyang after challenge")
	_reload(1)
	_expect(not app.state.campaign_cleared and not app.world_actors.definitions.has(TimeRift.SLOT), "old progress intact")
	print("TIME_RIFT ", "FAIL" if failed else "OK")
	quit(int(failed))
