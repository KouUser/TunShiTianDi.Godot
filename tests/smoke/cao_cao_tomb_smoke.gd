extends "res://tests/smoke/time_rift_smoke.gd"
## 成都问路、冀州寻陵，再按真实碰撞进出三层。两个城市分别从城门外起步。
const T := preload("res://game/story/cao_cao_tomb.gd")
const BOOK := OfficerLoot.MENGDE_BOOK
const F := CampaignContracts.CampaignFlags
const DIR := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]


func _passable(p: Vector2i, cheat := false) -> bool:
	var v := TimeRiftMap.encoded(p)
	var behavior := app.database.behavior_at(v.x, v.y, app.navigation.category(app.state.place),
			app.state.map_variants, app.state.place)
	if behavior >= 0x0e and not (app.state.place == 0 and v.x == 269 and v.y in [89, 91]):
		return false
	return super._passable(p, cheat)


func _visit_chengdu() -> bool:
	var state := app.state
	state.level = Progression.MAIN_STORY_LIMIT
	state.maximum_sp = 150
	state.story_phase = 7
	state.chapter = 7
	state.food = 50000
	state.returns.clear()
	state.place = 0
	state.x = 113
	state.y = 204
	for id in [24, 25, 26, 0x27]:
		state.set_flag(SiegeRules.ownership_flag(id), true)
	state.set_flag(F.story_bit(0x12), true)
	_expect(not T.open(state), "刚离队、尚未报丧时墓门未开")
	state.set_flag(F.place_changed(T.CHENGDU), true)
	state.recruit(213, app.database)
	state.recruit(215, app.database)
	state.strategist_id = 213
	NostalgicOfficer.restore_party_caps(state, app.database)
	state.restore_living_party_soldiers()
	app.recalculate_strategy_capacity()
	app.reset_world_visuals()
	_step(0)
	if state.place != T.CHENGDU:
		_expect(false, "成都城门")
		return false
	var npc = app.world_actors.definitions[5]
	var citizen := TimeRiftMap.cell(npc.x, npc.y)
	if not _walk(citizen + Vector2i.LEFT):
		return false
	state.direction = 1
	_expect(app.try_field_interaction() and app.dialogue != null, "成都百姓")
	if app.dialogue == null:
		return false
	var first: String = app.dialogue.current
	_expect("盗墓" in first and "曹操" in first and "摸金校尉" in first and "七十二疑冢" in first, "成都盗墓世家")
	await _picture("01_chengdu")
	for i in 12:
		if app.dialogue == null or app.dialogue.current != first:
			break
		app.tick_field_dialogue_input(0.2, app.CONFIRM_BUTTON, app.CONFIRM_BUTTON)
	if app.dialogue == null or app.dialogue.current == first:
		_expect(false, "成都线索第二页")
		return false
	var second: String = app.dialogue.current
	_expect(app.dialogue.is_last_page and "冀州城" in second and "从城门往北走八步" in second and "往东走十一步" in second
			and "往南走三步" in second and "河边松林尽头" in second and "封门石" in second, "松林墓道步数线索")
	_expect("按" not in first + second and "确认键" not in first + second, "线索不提示操作按键")
	await _picture("01_chengdu_clue")
	_end_conversation()
	return not failed


func _end_conversation() -> void:
	_advance_text()
	for i in 45:
		if app.mode == ScreenMode.WORLD:
			break
		app.validation_field_buttons = 0
		app.validation_dialogue_buttons = 0 if i % 2 == 0 else app.CONFIRM_BUTTON
		app.update()
		_finish_transition()
	app.validation_field_buttons = -1
	app.validation_dialogue_buttons = -1
	app.held_field_buttons = 0
	_expect(app.mode == ScreenMode.WORLD, "对话后可继续行走")


func _visit_jizhou() -> bool:
	var state := app.state
	state.returns.clear()
	state.place = 0
	state.x = 269
	state.y = 92
	app.reset_world_visuals()
	_step(2)
	if state.place != T.JIZHOU:
		_expect(false, "冀州城门")
		return false
	var npc = app.world_actors.definitions[2]
	if not _walk(TimeRiftMap.cell(npc.x, npc.y) + Vector2i.LEFT):
		return false
	state.direction = 1
	_expect(app.try_field_interaction() and app.dialogue != null and "效忠" in app.dialogue.current, "冀州恢复原对白")
	_end_conversation()
	if not _walk(Vector2i(415, 191)):
		return false
	_step(2)
	_expect(state.place == 0 and Vector2i(state.x, state.y) == Vector2i(269, 93), "城门起步")
	# 逐步照着百姓的提示走，避免自动寻路掩盖步数或转向错误。
	var target := TimeRiftMap.cell(T.ENTRANCE.x, T.ENTRANCE.y)
	for i in 8:
		_step(0)
	for i in 11:
		_step(1)
	for i in 2:
		_step(2)
	_expect(_pos() == target + Vector2i.UP, "距松林尽头一步")
	_expect(not app.try_field_interaction(), "在旁边朝入口按 A 不进入")
	_step(2)
	_expect(state.place == 0 and _pos() == target, "走到墓址不自动进入")
	await _picture("02_site")
	state.set_flag(F.story_bit(0x12), false)
	_expect(not app.try_field_interaction(), "曹操在世时没有墓门")
	state.set_flag(F.story_bit(0x12), true)
	GameplaySettings.settings.skip_random_encounters = false
	# 逐格行走没有采样按键，先让引擎看到上次对话的确认键已经松开。
	Input.action_release("fc_confirm")
	app.update()
	Input.action_press("fc_confirm")
	for i in 12:
		app.update()
		if state.place == T.COURT or app.visual_stages != null:
			break
	Input.action_release("fc_confirm")
	# 过门可以当帧完成，按落点判断成功。
	app.update()
	_finish_transition()
	_expect(state.place == T.COURT and _pos() == T.AREA.position + T.EXIT + Vector2i.UP, "原地按 A 进入曹操陵")
	await _picture("03_court")
	return not failed


func _approach(local: Vector2i, dir: int) -> bool:
	if not _walk(T.AREA.position + local - DIR[dir]):
		return false
	app.state.direction = dir
	return true


func _stairs(local: Vector2i, dir: int, dest: int) -> bool:
	if not _approach(local, dir):
		return false
	_step(dir)
	_expect(app.state.place == dest, "楼梯 %s → %d" % [local, dest])
	return not failed


func _supplies(chest: Vector3i) -> bool:
	var pos := Vector2i(chest.x, chest.y)
	if not _approach(pos, 0):
		return false
	var cell := T.cell(pos)
	var slot = ChestMapRules.find_at(app.state.place, cell.x, cell.y)
	if slot == null or not app.try_field_interaction():
		_expect(false, "无法调查陪葬箱 " + str(chest))
		return false
	_advance_text()
	_expect(app.state.flag(ChestMapRules.flag_key(app.state.place, slot.slot)), "开箱 " + str(pos))
	_expect(not GameSearch.has_search_tile(app, cell.x, cell.y, true), "陪葬箱只发一次")
	return not failed


func _book() -> bool:
	for member in app.state.party:
		for item in [0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x30, 0x31, 0x32]:
			if member.inventory.size() < 8 and not member.inventory.has(item):
				member.add_item(item)
		_expect(member.inventory.size() == 8, "道具栏满八格")
	var chest: Vector3i = T.CHESTS[T.CRYPT][-1]
	if not _approach(Vector2i(chest.x, chest.y), 0):
		return false
	_expect(app.try_field_interaction(), "调查内室宝箱")
	for i in 24:
		if app.mode != ScreenMode.DIALOGUE or app.state.equipment_bag.has(BOOK):
			break
		app.tick_field_dialogue_input(0.2, app.CONFIRM_BUTTON, app.CONFIRM_BUTTON)
	_expect(app.state.equipment_bag.count(BOOK) == 1, "满背包获得孟德新书")
	if app.dialogue != null:
		print("chest ", app.dialogue.current)
		_expect("孟德新书" in app.dialogue.current, "显示扩展饰品名称")
	await _picture("06_book")
	_advance_text()
	_expect(app.saves.save(app.state, 1), "开箱后存档")
	_reload(1)
	_expect(app.state.place == T.CRYPT and not app.try_field_interaction(), "读档后宝箱保持打开")
	_expect(app.state.equipment_bag.count(BOOK) == 1, "读档未重复发书")
	return not failed


func _challenge() -> bool:
	var cell := T.cell(T.THRONE)
	_expect(not app.navigation.can_enter(app.state, cell.x, cell.y), "曹操挡位")
	if not app.try_field_interaction() or app.dialogue == null:
		_expect(false, "曹操开战台词")
		return false
	_expect(app.dialogue.speaker_name == "曹操之魂" and "扰孤" in app.dialogue.current, "魂魄身份")
	await _picture("07_spirit")
	_advance_text()
	_finish_transition()
	if app.battle == null:
		_expect(false, "曹操战未开始")
		return false
	_expect(app.battle.is_fixed_battle and app.battle_id == T.BATTLE_ID, "独立关底战")
	_expect(app.battle.enemies.size() == 5, "曹魏五人")
	var cao = app.battle.enemies[0]
	_expect(cao.weapon == T.YITIAN_SWORD and cao.defense > 10, "曹操之魂配装")
	for i in app.battle.enemies.size():
		var unit = app.battle.enemies[i]
		print(unit.name, " level=", unit.level, " hp=", unit.max_soldiers)
		_expect(unit.id == T.GUARDS[i] and unit.is_spirit and unit.level == app.state.level + 10, unit.name)
		_expect(app.art.character_portrait(unit.id) != null and not unit.can_reappear_in_field, "彩色头像与魂魄")
	for i in 240:
		if app.battle_controller.is_command:
			break
		app.battle_controller.tick(0.1, -1, i % 2 == 0, false, false)
	_expect(app.battle_controller.is_command, "战斗指令")
	await _picture("08_battle")
	return not failed


func _win_and_recruit(full: bool) -> bool:
	var victories := app.state.defeated_battles.duplicate()
	var auto := OS.get_cmdline_user_args().has("--auto-battle")
	if full or auto:
		app.state.recruit(176, app.database)
		app.state.campaign_cleared = true
		app.state.level = 99
	if full:
		app.state.recruit(204, app.database)
	for member in app.state.party:
		app.state.equip_signature_weapon(member)
		if member.id in [168, 169, 170, 215]:
			member.weapon = 0x200 + member.id
		member.armor = 0x12a
		member.helmet = 0x130
		member.shield = 0x137
		member.accessory = {168: OfficerLoot.DUNJIA_BOOK, 169: OfficerLoot.QINGNANG_BOOK,
			170: OfficerLoot.BENHU_TALLY, 213: OfficerLoot.WHITE_FEATHER_FAN,
			215: OfficerLoot.QINGLING_BOOK}.get(member.id, 0)
	NostalgicOfficer.restore_party_caps(app.state, app.database)
	app.state.restore_living_party_soldiers()
	app.recalculate_strategy_capacity()
	app.state.set_map_formation(FormationRules.FormationId.FISH)
	# 选用已验证能取胜的固定种子，复现战斗结算，不用单局衡量难度。
	app.state.random_seed = 0x4648
	# 与时空错乱共用实战指令。传 --auto-battle 时以通关六人队和七人队从满兵打至胜败。
	if not await _challenge() or not _win():
		return false
	_finish_transition()
	await _picture("10_reserve" if full else "09_join")
	_advance_text()
	_expect(app.state.owns_character(T.CAO) and app.state.is_in_reserve(T.CAO) == full, "入队或编成所")
	_expect(app.state.flag(F.CAO_CAO_JOINED) and app.state.defeated_battles == victories, "不占主线战役")
	for post in T.POSTS:
		var cell := T.cell(post)
		_expect(app.navigation.can_enter(app.state, cell.x, cell.y), "胜利后守将不再挡路")
	_expect(app.saves.save(app.state, 2), "获得曹操后存档")
	_reload(2)
	_expect(not app.try_field_interaction() and app.state.owns_character(T.CAO), "重读不重复招募")
	return not failed


func _gallery() -> bool:
	for y in range(T.MAIN_GATE.y + 1, 54):
		_expect(_passable(T.AREA.position + Vector2i(T.MAIN_GATE.x, y)), "主墓道畅通 %d" % y)
	if not _walk(T.AREA.position + Vector2i(T.MAIN_GATE.x, 26)):
		return false
	await _picture("04_crossing")
	if not _walk(T.AREA.position + Vector2i(22, 11)):
		return false
	await _picture("04_colonnade")
	for gate in [T.WEST_GATE, T.EAST_GATE]:
		var room := T.WEST_ROOM if gate == T.WEST_GATE else T.EAST_ROOM
		if not _stairs(gate, 0, T.GALLERY) or _pos() != T.AREA.position + room:
			return false
		if not _supplies(T.CHESTS[T.GALLERY][0 if gate == T.WEST_GATE else 1]):
			return false
		await _picture("04_side_%d" % room.x)
		if not _stairs(room, 2, T.GALLERY) or _pos() != T.AREA.position + gate:
			return false
	if not _walk(T.AREA.position + T.MAIN_GATE + Vector2i(0, 3)):
		return false
	await _picture("04_blue")
	return _stairs(T.MAIN_GATE, 0, T.CRYPT)


func _explore() -> bool:
	if not await _visit_chengdu() or not await _visit_jizhou() or not _approach(T.ALTAR, 0):
		return false
	_expect(app.try_field_interaction() and app.dialogue != null and "回廊正北" in app.dialogue.current, "祭台")
	await _picture("03_altar")
	_advance_text()
	for chest in T.CHESTS[T.COURT]:
		if not _supplies(chest):
			return false
	if not _walk(T.AREA.position + Vector2i(56, 38)):
		return false
	await _picture("03_pillars")
	var canvas := app.world_scene.hd_field.canvas
	for material: ShaderMaterial in [canvas.surface_material, canvas.actor_material, canvas.contact_material]:
		_expect(material.get_shader_parameter("card_rows") == 2, "石像与立柱完整显示上下两格")
	if not _walk(T.AREA.position + Vector2i(40, 17)):
		return false
	await _picture("03_bronze")
	if not _stairs(Vector2i(14, 55), 2, T.GALLERY):
		return false
	await _picture("04_gallery")
	if not await _gallery():
		return false
	await _picture("05_crypt")
	if not _supplies(T.CHESTS[T.CRYPT][0]):
		return false
	await _picture("05_east")
	if not _walk(T.AREA.position + Vector2i(32, 38)):
		return false
	await _picture("05_hall")
	# 沿阶边走过两尊石像，确保台阶和一格宽的侧道都没有被石像挡住。
	for side in [-1, 1]:
		var lane := T.AREA.position + Vector2i(T.THRONE.x + side * 8, 28)
		for row in 2:
			var p := lane + Vector2i(0, row)
			_expect(_passable(p) and _passable(p - Vector2i(side, 0)), "内室台阶和侧道畅通")
			_expect(not _passable(p + Vector2i(side, 0)), "内室石像阻挡与位置一致")
		if not _walk(lane + Vector2i(0, 2)) or not _walk(lane + Vector2i.UP):
			return false
	if not _walk(T.AREA.position + Vector2i(32, 34)):
		return false
	await _picture("05_platform")
	for i in range(1, T.GUARDS.size()):
		if not _approach(T.POSTS[i], 0):
			return false
		var title: String = app.database.character(T.GUARDS[i]).name + "之魂"
		_expect(app.try_field_interaction() and app.dialogue != null and app.dialogue.speaker_name == title, title)
		await _picture(["", "05_dianwei", "05_xiahou", "05_guojia", "05_xunyou"][i])
		_advance_text()
	if not await _book():
		return false
	# 宝箱和曹操之间只隔一格，同一位置向上开箱，转身向下应能单独与曹操交谈。
	_expect(_pos() == T.AREA.position + T.THRONE + Vector2i.UP, "宝箱正前方留出一格")
	app.state.direction = 2
	_expect(app.saves.save(app.state, 3), "开战前存档")
	if not await _challenge():
		return false
	GameBattle.complete_battle(app, BattleTypes.BattleOutcome.ESCAPED)
	_finish_transition()
	_expect(not app.state.owns_character(T.CAO) and not app.state.flag(F.CAO_CAO_JOINED), "逃跑不给曹操")
	if not _approach(T.THRONE, 0) or not await _win_and_recruit(false):
		return false
	if not _stairs(Vector2i(43, 8), 2, T.GALLERY) or _pos() != T.AREA.position + T.MAIN_GATE:
		return false
	if not _stairs(Vector2i(22, 55), 2, T.COURT):
		return false
	if not _stairs(T.EXIT, 2, 0):
		return false
	_expect(Vector2i(app.state.x, app.state.y) == T.ENTRANCE and app.state.returns.is_empty()
			and app.state.direction == 0, "出陵回到松林并朝向来路")
	_expect("城东松林" in T.clue(app.state), "入队后百姓提到松林")
	_step(0)
	_expect(_pos() == TimeRiftMap.cell(T.ENTRANCE.x, T.ENTRANCE.y) + Vector2i.UP, "可向北离开林尾")
	_reload(3)
	if not await _win_and_recruit(true):
		return false
	_expect(WorldTransitionRules.try_retreat_cave(app.state, app.database) and app.state.place == 0
			and Vector2i(app.state.x, app.state.y) == T.ENTRANCE and app.state.direction == 0, "缩地计回到松林")
	return not failed


func _run() -> void:
	await _setup_game("TOMB_OUT", "user://CaoCaoTombSmoke")
	var passed := await _explore()
	print("CAO_CAO_TOMB ", "OK" if passed else "FAIL")
	quit(int(not passed))
