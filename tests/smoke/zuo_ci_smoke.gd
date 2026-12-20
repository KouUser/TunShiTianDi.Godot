extends "res://tests/smoke/campaign_progress_smoke.gd"

## Godot --headless --fixed-fps 60 --path . -s res://tests/smoke/zuo_ci_smoke.gd
const Z = preload("res://game/story/zuo_ci_trial.gd")
const Cmd := BattleTypes.BattleCommand
const Outcome := BattleTypes.BattleOutcome


func run() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	db = app.database
	store = RecordStore.new(SaveStore.new("user://zuo-ci-smoke"))
	fresh()
	test_portrait()
	test_cities()
	test_tiers()
	fresh()
	state.zuo_ci_route.assign([126, 113, 125])
	state.recruit(213, db)
	state.recruit(215, db)
	state.level = 45
	state.strategist_id = 213
	state.party[0].accessory = OfficerLoot.JADE_GUI
	state.party[1].accessory = OfficerLoot.SPEED_SHOES
	state.party[2].accessory = OfficerLoot.TIGER_TALLY
	state.party[3].accessory = OfficerLoot.MENGDE_BOOK
	state.party[4].accessory = OfficerLoot.QINGNANG_BOOK
	check(state.set_map_formation(FormationRules.FormationId.CRANE), "设置地图阵型")
	for unit in state.party:
		unit.maximum_soldiers = 12000
		unit.soldiers = 11000
	fill_bags()
	for i in 3:
		if not test_stage(i):
			break
	if failures == 0:
		for stage in [1, 2, 3]:
			test_playable_battle(stage)
			if failures:
				break
	Input.action_release("fc_confirm")
	print("ZUO CI checks=", checks, " FAILS=", failures)
	quit(1 if failures else 0)


func visit(id: int) -> void:
	for warp in db.data.warps:
		if warp.place == id:
			enter(id, warp.destination_x, warp.destination_y)
			return
	check(false, "缺少入口 %d" % id)


func test_cities() -> void:
	var old := state.to_dict()
	old.erase("zuoCiRoute")
	old.erase("zuoCiWins")
	state = GameState.from_dict(old)
	NativeSmokeDriver.validation_use_fixture_state(app, state)
	var cities := Z.cities(db)
	check(cities.size() == 25 and 113 in cities and 127 not in cities, "城池范围")
	visit(126)
	var route := state.zuo_ci_route.duplicate()
	check(route.size() == 3 and route[0] != route[1] and route[1] != route[2] and route[2] != route[0], "随机三城不重复")
	reload_record()
	check(route == state.zuo_ci_route, "老档首次进城后路线存盘")
	for id in cities:
		state.zuo_ci_route.assign([id, 0, 0])
		visit(id)
		var world = app.world_actors
		var actor = world.get_actor(id, Z.SLOT)
		check(actor != null and actor.visible, "城内出现 %d" % id)
		if actor == null:
			continue
		var cell := Vector2i(actor.x, actor.y)
		var block := db.block_at(actor.x, actor.y, app.navigation.category(id), state.map_variants, id)
		check(block in WorldVisualRules.TOWN_PATHS or block in [0x69, 0xAB], "仅在地面和街道出现")
		check(not NpcMotionRules.can_wander(actor) and not world.occupied(actor, state, actor.x, actor.y), "不重叠")
		check(not app.navigation.can_enter(state, actor.x, actor.y) and face(Z.SLOT), "阻挡且能对话")
		check(app.navigation.warp_at(actor.x, actor.y) == null and ChestMapRules.find_at(id, actor.x, actor.y) == null, "避开场景触发")
		for frame in 180:
			world.tick(1.0 / 60, state, app.campaign)
		check(not world.occupied(actor, state, actor.x, actor.y) and cell == Vector2i(actor.x, actor.y), "游走不重叠")
		enter(id, cell.x, cell.y)
		actor = world.get_actor(id, Z.SLOT)
		check(actor != null and cell != Vector2i(actor.x, actor.y), "队伍占位时换格")
	state.zuo_ci_route.assign([126, 125, 113])
	visit(103)
	check(app.world_actors.get_actor(103, Z.SLOT) == null, "不在别的城市重复出现")


func test_tiers() -> void:
	for level in range(1, 100):
		var pool := Z.storm_tactics(level)
		check(pool.size() == (1 if level < 3 else (2 if level < 4 else 3)), "每系取一阶")
		for row in pool:
			check(row.category < 3 and SanguowaiTactics.unlocked(row, level) \
					and SanguowaiTactics.group_selectable(row.sanguowai_id), "本级可用的群伤计")


func test_portrait() -> void:
	check(db.character(Z.SPEAKER_ID) == null, "左慈仅作对白角色，不写入武将表")
	var small = app.art.character_portrait(Z.SPEAKER_ID)
	var large = app.art.characters.full_size_portrait(Z.SPEAKER_ID)
	check(small != null and small.width == 48 and large != null and large.width == 96, "左慈大小头像可用")
	check(app.art.character_portrait(Z.SAGE_SPRITE) == null, "共用老者行走图的 NPC 保留原样")
	for entry in app.art.characters.entries:
		if entry.portrait == BattleCharacterArt.ZUO_CI_PORTRAIT \
				or entry.full_size_portrait == BattleCharacterArt.ZUO_CI_PORTRAIT + "_native":
			check(false, "左慈与角色 %02X 重复使用头像" % entry.id)


func has_zuo_ci_face(panel) -> bool:
	return panel != null and panel.speaker == Z.SPEAKER_ID and panel.portrait \
			and panel.speaker_name == "左慈" and not panel.current.begins_with("左慈")


func challenge(accept := true) -> bool:
	if not face(Z.SLOT):
		check(false, "找不到左慈")
		return false
	tick(false, 4)
	for i in 450:
		tick(i % 6 < 3)
		if app.mode == ScreenMode.MENU:
			break
	tick(false)
	if app.mode != ScreenMode.MENU:
		check(false, "未出现挑战确认")
		return false
	check(has_zuo_ci_face(app.menu.dialogue_backdrop), "邀战确认时保留左慈头像和姓名")
	app.menu.entries[0 if accept else 1].selected.call()
	if not accept:
		check(app.mode == ScreenMode.DIALOGUE and app.menu == null and has_zuo_ci_face(app.dialogue)
				and "沉得住气" in app.dialogue.current, "拒绝后左慈答话，选择框已关闭")
		settle()
		return app.mode == ScreenMode.WORLD
	for i in 1600:
		tick(false)
		if app.mode == ScreenMode.BATTLE and app.battle_controller.presentation.phase == BattlePhase.FIRST_COMMAND:
			return true
	check(false, "未进入战斗指令")
	return false


func test_stage(wins: int) -> bool:
	var city := state.zuo_ci_route[wins]
	visit(city)
	if wins == 0:
		check(challenge(false), "可以拒绝")
		if not challenge():
			return false
		app.battle.queue_command(0, Cmd.retreat())
		app.battle_controller.start_round(false)
		wait_return()
		check(state.zuo_ci_wins == 0 and face(Z.SLOT), "撤退后可再战")
		if not challenge():
			return false
		test_enemy_actions(app.battle)
		GameBattle.complete_battle(app, Outcome.DEFEAT)
		wait_return()
		check(state.zuo_ci_wins == 0 and face(Z.SLOT), "失败后可再战")
	if not challenge():
		return false
	var battle: BattleEngine = app.battle
	var controller = app.battle_controller
	print("STAGE ", battle.zuo_ci_stage, " SP=", battle.allied_sp)
	check(battle.zuo_ci_stage == wins + 1 and battle.allies.size() == 5, "进入对应试炼")
	check(battle.unlimited_enemy_sp and battle.allied_sp > 0, "只有镜像的谋略无限")
	check(battle.formation(0) == FormationRules.FormationId.CRANE and battle.formation(0) == battle.formation(1), "阵型镜像")
	for i in battle.allies.size():
		var ally = battle.allies[i]
		var enemy = battle.enemies[i]
		check(ally != enemy and not is_same(ally.inventory, enemy.inventory) and not is_same(ally.tactic_ids, enemy.tactic_ids), "独立副本")
		for key in ["id", "level", "strength", "intelligence", "agility", "soldiers", "max_soldiers",
				"weapon", "armor", "shield", "helmet", "accessory", "attack", "defense", "inventory"]:
			check(ally.get(key) == enemy.get(key), "镜像属性 " + key)
		check(enemy.tactic_ids == SanguowaiTactics.enemy_tactics(ally.id, ally.level, ally.intelligence, ally.strength),
				"按本将装备后属性习得敌方计策 " + enemy.name)
		for form in FormationRules.MENU_ORDER:
			check(battle.knows_formation(1, form, i) == SanguowaiTactics.enemy_knows_formation(
					enemy.id, enemy.level, form, enemy.intelligence), "独立布阵 " + enemy.name)
	if wins < 2:
		for command in ([2] if wins == 0 else [0, 1]):
			controller.begin_commands()
			controller.selection = command
			controller.tick(1.0 / 60, -1, true, false, true)
			check(not controller.auto_attack and battle.pending.is_empty() and controller.presentation.phase == BattlePhase.MESSAGE, "指令受限")
		controller.begin_commands()
	if wins == 0:
		var tactic = db.tactic(5)
		battle.water_nearby = false
		check(battle.tactic_cast_error(0, tactic, 255) == Z.TACTIC_BAN and battle.tactic_cast_error(1, tactic, 255) == "", "只禁止我方计策")
		check(Z.item_error(1, OfficerLoot.FIRE_BOOK) == Z.TACTIC_BAN, "无法用兵书绕过")
	elif wins == 1:
		check(not battle.allied_tactic_ids.has(0x6C) and battle.enemies.all(
				func(unit): return not unit.tactic_ids.has(0x6C)), "镜像战双方均无心乱计")
		var result = battle.auto_attack_round()
		check(result.events.any(func(e): return e.text == Z.ATTACK_BAN), "普攻结算拦截")
		check(Z.item_error(2, OfficerLoot.CRITICAL_STONE) == Z.ATTACK_BAN, "无法靠会心攻击")
		check(result.events.any(func(e): return e.side == 1 and e.kind == BattleTypes.BattleActionKind.ATTACK), "幻影仍能攻击")
	else:
		for i in battle.allies.size():
			battle.queue_command(i, Cmd.defend())
			# 隔离镜像先手击溃，验证五个存活目标均受天雷。
			battle.enemies[i].suspicion_turns = 1
		controller.start_round(false)
		var storm: Array = controller.current_result.events.filter(func(e): return e.actor_index == -1 and e.kind == BattleTypes.BattleActionKind.TACTIC)
		check(storm.size() == 5 and storm[0].group_event_count == 5, "一回合一次全体伤害")
		for event in storm:
			check(event.target_side == 0 and event.amount > 0 and event.data_id == storm[0].data_id, "仅我方全体承受同一计策")
		var rendered := false
		for frame in 6000:
			controller.tick(1.0 / 60, -1, false, false, false)
			if controller.presentation.group_cast != null and controller.presentation.action.actor_index == -1:
				if not rendered:
					app.render_frame()
					rendered = true
			if controller.presentation.phase == BattlePhase.FIRST_COMMAND:
				break
		check(rendered and controller.presentation.phase == BattlePhase.FIRST_COMMAND, "场外计策播放结束回到下令")
	var before: int = state.party[0].soldiers
	battle.allies[0].soldiers = 1
	GameBattle.commit_battle_state(app, null)
	check(state.party[0].soldiers == before, "幻境战损不回写")
	# 只跳过打赢所需的剩余回合，走正常战斗结束回调。
	battle.outcome = Outcome.VICTORY
	controller.finish_outcome()
	wait_return()
	check(state.zuo_ci_wins == wins + 1 and not face(Z.SLOT), "胜后离开")
	check(count_item(OfficerLoot.DUNJIA_BOOK) == (1 if wins == 2 else 0), "最终胜利必得且仅得一册")
	reload_record()
	check(state.zuo_ci_wins == wins + 1 and not face(Z.SLOT), "存档不会重刷")
	check(count_item(OfficerLoot.DUNJIA_BOOK) == (1 if wins == 2 else 0), "读档保留奖励")
	return true


func test_enemy_actions(battle: BattleEngine) -> void:
	var ids := battle.enemies.map(func(unit): return unit.id)
	var leader := ids.find(168)
	var fighter := ids.find(170)
	var adviser := ids.find(213)
	var start_sp := battle.enemy_points(leader)
	var ours := battle.allied_sp
	check(battle.tactic_ids_for(1, fighter).is_empty() and not battle.tactic_ids_for(1, adviser).is_empty(),
			"张飞不能借用诸葛亮的计策")
	var turn := BattleEngine.Turn.new()
	turn.side = 1
	turn.index = leader
	for i in 40:
		battle.start_formation_round()
		var form := FormationRules.FormationId.FISH if i % 2 == 0 else FormationRules.FormationId.CRANE
		turn.command = Cmd.change_formation(form)
		battle.apply_formation(BattleTypes.BattleRoundResult.new(), turn)
		check(battle.formation(1) == form, "持续换阵")
	check(battle.enemy_points(leader) == start_sp, "多轮换阵不消耗镜像谋略")
	battle.enemies[adviser].soldiers = 0
	battle.refresh_allied_strategist()
	check(battle.allied_sp == ours and battle.knows_formation(1, FormationRules.FormationId.FISH, leader),
			"镜像军师阵亡不影响我方和其余镜像的布阵能力")
	battle.allies[adviser].soldiers = 0
	battle.refresh_allied_strategist()
	check(battle.allied_sp == 0 and battle.allied_tactic_ids.is_empty(), "我方军师阵亡仍按原规则失去计策")
	battle.water_nearby = false
	turn.command = Cmd.tactic(4, fighter)
	for i in 48:
		battle.allies[fighter].soldiers = battle.allies[fighter].max_soldiers
		battle.last_tactic_id = 0
		battle.use_tactic(BattleTypes.BattleRoundResult.new(), turn)
		check(battle.last_tactic_id == 4, "双方军师均阵亡后镜像刘备仍可施大热计")
	check(battle.enemy_points(leader) == start_sp, "连续施计不消耗镜像谋略")
	battle.effects[1].tactic_immunity = 1
	battle.last_tactic_id = 0
	battle.use_tactic(BattleTypes.BattleRoundResult.new(), turn)
	check(battle.last_tactic_id == 0, "镜像仍受封策限制")


func wait_return() -> void:
	var saw_face := false
	for i in 1200:
		if app.mode == ScreenMode.WORLD and app.battle == null:
			break
		tick(i % 6 < 3)
		if app.mode == ScreenMode.DIALOGUE and app.battle == null:
			saw_face = has_zuo_ci_face(app.dialogue)
	tick(false)
	check(saw_face, "试炼结束显示左慈头像和姓名")
	check(app.mode == ScreenMode.WORLD and app.battle == null, "战后返回")


## 模拟各取一套能胜出的阵容。固定战斗种子以复现出手顺序，伤害与胜负都由引擎计算。
func test_playable_battle(stage: int) -> void:
	state = GameState.new_game(true)
	state.zuo_ci_route.assign([126, 113, 125])
	state.zuo_ci_wins = stage - 1
	state.level = 8 if stage == 1 else 45
	state.maximum_sp = 12 if stage == 1 else 197
	state.chapter = 1 if stage == 1 else 6
	state.story_phase = state.chapter
	state.random_seed = 664418830 if stage == 1 else 879065212
	state.food = 50000
	if stage > 1:
		state.recruit(213, db)
		state.recruit(215, db)
		state.strategist_id = 213
		state.party[0].accessory = OfficerLoot.JADE_GUI
		state.party[1].accessory = OfficerLoot.BROCADE_BRACER
		state.party[3].accessory = OfficerLoot.SPEED_SHOES
		state.party[4].accessory = OfficerLoot.TIGER_TALLY
	var weapons := {168: 0x138, 169: 0x123, 170: 0x26A, 213: 0x2D5, 215: OfficerLoot.CRITICAL_SPEAR}
	for u in state.party:
		u.maximum_soldiers = NostalgicOfficer.army_cap(db.character(u.id), state.level)
		u.soldiers = u.maximum_soldiers
		if stage > 1:
			u.weapon = weapons[u.id]
			u.armor = 0x128
			u.helmet = 0x12E
			u.shield = 0x134
			check(u.can_equip(u.weapon), "符合武将装备类型")
		if stage == 2:
			u.weapon = 0  # 禁普攻时卸武器，降低镜像攻击。
		for _n in 12:
			u.add_item(0x35)
	NativeSmokeDriver.validation_use_fixture_state(app, state)
	visit(state.zuo_ci_route[stage - 1])
	if not challenge():
		return
	var battle: BattleEngine = app.battle
	var controller: BattleController = app.battle_controller
	if stage == 1:
		check(battle.allied_sp == 0 and battle.allied_tactic_ids.is_empty() \
				and battle.enemies[0].tactic_ids.has(1), "我方不任军师，镜像刘备仍会炼火计")
	for _round_id in 15:
		var targets := []
		for k in battle.enemies.size():
			if battle.can_command_officer(1, k):
				targets.append(k)
		if targets.is_empty():
			break
		if stage == 2:
			# 镜像能用解策解开全军束缚。先控高智将，赵云首轮开击柔保护军师。
			targets.sort_custom(func(a, b): return battle.enemies[a].intelligence > battle.enemies[b].intelligence)
		var weakest: int = targets[0]
		for k in targets:
			if battle.enemies[k].soldiers < battle.enemies[weakest].soldiers:
				weakest = k
		for i in battle.allies.size():
			if not controller.can_receive_command(i):
				continue
			var cmd = Cmd.defend()
			if stage == 2:
				if battle.round_number == 0 and battle.allies[i].id == 215:
					cmd = Cmd.tactic(SanguowaiTactics.GUARD, -1)
				elif battle.tactic_cast_error(0, db.tactic(0x67), battle.command_strategy_points).is_empty():
					cmd = Cmd.tactic(0x67, targets[i % targets.size()])
			elif stage == 3 and battle.round_number == 0 and i in [0, 4]:
				cmd = Cmd.tactic(SanguowaiTactics.GUARD, -1) if i == 0 else Cmd.tactic(0x1B, 2)
			elif stage == 3 and i == 4 and battle.effects[1].guard \
					and battle.tactic_cast_error(0, db.tactic(0x19), battle.command_strategy_points).is_empty():
				cmd = Cmd.tactic(0x19, -1)
			elif battle.allies[i].inventory.has(0x35):
				cmd = Cmd.item(0x35, weakest)
			else:
				cmd = Cmd.attack(weakest)
			battle.queue_command(i, cmd)
		controller.start_round(false)
		for frame in 5000:
			if app.battle == null or controller.presentation.phase == BattlePhase.FIRST_COMMAND:
				break
			controller.tick(1.0 / 60, -1, false, false, false)
		if app.battle == null or battle.outcome != Outcome.ONGOING:
			break
	print("Real battle ",stage," rounds=", battle.round_number, " outcome=", battle.outcome)
	check(battle.outcome == Outcome.VICTORY, "合法指令通关第 %d 阵" % stage)
	wait_return()
	check(state.zuo_ci_wins == stage, "回合结算写入胜场")
	check(count_item(OfficerLoot.DUNJIA_BOOK) == int(stage == 3), "实战结算奖励")
