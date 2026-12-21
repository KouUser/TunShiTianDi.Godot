extends RefCounted
class_name GameBattle
## 衔接野外遇敌、剧情战斗和结算。随机抽选的状态在未开战时也要写回。

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags


static func _deployed_members(state) -> Array:
	var stable_slots: Array = state.map_formation_slots
	if stable_slots.is_empty():
		return state.active_party()
	var members := []
	for id in stable_slots:
		members.append(state.member(int(id)))
	return members


static func build_allies(app) -> Array:
	var allies: Array = []
	for member in _deployed_members(app.state):
		allies.append(BattleLoadout.from_party(app.database, app.state, member))
	return allies


## 每行八场，按战斗编号而非玩家历练确定守军等级。最后一行为剧情战。
const SITE_LEVELS := [
	 3,  5,  7, 10,  3, 10, 11, 12,  # 00 黄巾、华雄
	13, 14, 15, 16, 16, 17, 18, 19,  # 08 董卓、袁术
	20, 21, 22, 23, 24, 25, 26, 27,  # 10 冀州
	27, 28, 29, 31, 33, 32, 30, 32,  # 18 荆南
	36, 38, 37, 39, 40, 41, 42, 47,  # 20 西川
	45, 46, 46, 47, 48, 48, 48, 49,  # 28 东吴
	49, 50, 50, 51, 51, 52, 53, 53,  # 30 孙权、张辽
	54, 55, 55, 56, 56, 57, 58, 58,  # 38 曹魏
	59, 59, 60, 60, 61, 62, 64, 65,  # 40 终战
	24, 24, 32, 34, 48, 50, 63, 43,  # 48 伏击、支线
]


## 驻军历练只影响参战单位。城防仍由地点自身等级决定。
const GARRISON_LEVELS := [
	 3,  5,  7, 10,  3, 10, 12, 13,
	13, 14, 17, 17, 16, 17, 21, 19,
	20, 21, 22, 23, 24, 25, 26, 27,
	27, 28, 29, 31, 33, 32, 34, 32,
	40, 38, 37, 39, 40, 41, 42, 47,
	48, 46, 46, 47, 48, 48, 48, 49,
	49, 50, 50, 51, 51, 52, 53, 62,
	54, 55, 55, 56, 56, 57, 58, 58,
	59, 59, 60, 60, 61, 62, 64, 65,
	24, 24, 32, 40, 48, 50, 63, 50,
]


## 各据点每支部队的常备增援人数。与驻军等级同序，缺编的城池补足守军，
## 不随玩家等级、出招方式或重试次数变化。连战沿用原有编制。
const SITE_REINFORCEMENTS := [
	    0,     0,     0,     0,     0,     0,   114,    15,
	  565,   395,     0,     0,   780,     0,     0,   905,
	  805,   920,  1050,    65,   145,     0,     0,   700,
	  690,   450,     0,  3040,  5000,  4550,     0,     0,
	    0,  3800,  7200,  4100,  6200,  5100, 11200,  8400,
	    0, 10200,  2200,  3100, 18400,  1300,     0, 19600,
	 8800, 29500, 19000, 24000, 21800, 13500,     0,     0,
	20100,   600, 12000, 15200, 26200,  6600,     0, 37200,
	30500,     0,     0,     0,     0, 17200,     0,     0,
	    0,     0,     0,     0,     0,     0,     0,     0,
]


static func trained_soldiers(source, base: int, battle_id: int, reserve_percent: int = 100) -> int:
	var start: int = SITE_LEVELS[battle_id]
	var level: int = GARRISON_LEVELS[battle_id]
	var gain := maxi(0, NostalgicOfficer.army_cap(source, level) - NostalgicOfficer.army_cap(source, start))
	var trained := base + gain
	var reserves := BattleLoadout.reinforcements(level, trained)
	return trained + maxi(1, reserves * reserve_percent / 100) + SITE_REINFORCEMENTS[battle_id]


## 依照原始守军表分配预备兵。缺少武将的队伍优先补员，招降不会改变其他守将兵力。
static func reserve_share(record) -> int:
	var militia := 0
	for id in record.general_ids:
		if id >= 1 and id <= 4:
			militia += 1
	# 两队兵士领满编制。更多兵士既要平分预备兵，又缺少带兵的武将。
	return 400 / (militia * militia) if militia >= 2 else 10 + 45 * militia


static func start_fixed_battle(app, id: int) -> void:
	var record = null
	for candidate in app.database.data.battles:
		if candidate.id == id:
			record = candidate
			break
	if record == null:
		push_warning("Missing battle " + str(id))
		GameDialogue.pump_actions(app)
		return
	resolve_chapter(app)
	var enemies := build_garrison(app, record)
	if enemies.is_empty():
		push_warning("Empty scripted battle " + str(id))
		GameDialogue.pump_actions(app)
		return
	begin_battle(app, enemies, id)


static func build_garrison(app, record) -> Array:
	var id: int = record.id
	var enemies: Array = []
	var garrison_level: int = GARRISON_LEVELS[id]
	var reserve_percent := reserve_share(record)
	var troop_chapter: int = 7 if id == 0x4C else 1
	for id_in_army in record.general_ids:
		var source = app.database.character(int(id_in_army))
		var chapter: int = source.chapter if source != null else 0
		if int(id_in_army) > 4 and chapter >= 1 and chapter <= 8:
			troop_chapter = chapter
			break
	var seed_box: Array = [app.state.random_seed]
	for general in record.general_ids:
		if int(general) == 0:
			continue
		# 招降后的武将（含编成所）不能再替敌方守城，吕布叛变另用 0xC0 身份。
		if int(general) > 4 and app.state.owns_character(int(general)):
			continue
		# 冀州守军表包含袁术。只跳过已在南阳伏诛的这一席，保留袁绍为主将。
		if id == 0x1A and int(general) == 0x1B and app.state.flag(CampaignFlags.YUAN_SHU_EXECUTED):
			continue
		if is_lu_bu(int(general)) and not can_field_enemy_lu_bu(app, id, int(general)):
			continue
		if int(general) <= 4:
			enemies.append(EncounterRules.create_troop(app.database, int(general), troop_chapter, seed_box, garrison_level))
			BattleLoadout.reinforce_garrison(app.database, enemies.back(), id, troop_chapter)
		else:
			enemies.append(BattleLoadout.from_character(app.database, int(general), 1, true, garrison_level, id))
		var unit = enemies.back()
		unit.max_soldiers = trained_soldiers(app.database.character(unit.id), unit.max_soldiers, id, reserve_percent)
		unit.soldiers = unit.max_soldiers
	app.state.random_seed = seed_box[0]
	return enemies


static func resolve_chapter(app) -> void:
	app.state.chapter = EncounterRules.resolve_battle_chapter(
			app.state.chapter, app.state.x, app.state.y, app.state.place)


static func is_lu_bu(id: int) -> bool:
	return id == 0xB5 or id == 0xB6 or id == 0xB7 or id == 0xBC or id == 0xC0 or id == 0xC4


## 让 0xC0 出场（开场先移走友将再亮敌阵）。
static func can_field_enemy_lu_bu(app, encounter: int, id: int) -> bool:
	if encounter == 0x48 and id == 0xC0 and app.state.owns_character(0xBC):
		return true
	var status: int = encounter_general_state(app, id)
	return status > 0 and status < 0x99


static func encounter_general_state(app, id: int) -> int:
	# 旧档中重复出战可能把编成所武将的状态写回可遭遇，优先认实际名单。
	if app.state.owns_character(id) or (is_lu_bu(id) and app.state.owns_character(0xBC)):
		return 0
	return app.state.general_state(id, app.database.character(id))


static func try_random_encounter(app, behavior: int) -> void:
	if CaoCaoTomb.contains(app.state.place):
		return
	if app.state.rift_stage > 0:
		TimeRiftBattle.try_patrol(app, behavior)
		return
	var category: int = app.navigation.category(app.state.place)
	if app.state.place != 0 and category != 2:
		return
	var chapter: int = EncounterRules.resolve_battle_chapter(
			app.state.chapter, app.state.x, app.state.y, app.state.place)
	var valley := chapter == 0 and LuofengBattle.contains(app.state)
	if not valley and (chapter < 1 or chapter > 8):
		return
	var general_state := func(id: int) -> int:
		return encounter_general_state(app, id)
	var ambush: int = EncounterRules.special_ambush(chapter, general_state)
	# 庞统、吕布的剧情伏击不受普通野战开关和战后保护限制。
	if GameplaySettings.skip_random_encounters() and ambush < 0:
		return
	if not EncounterRules.roll_step(app.state, behavior, category, ambush >= 0):
		return
	var seed_box: Array = [app.state.random_seed]
	if valley:
		var bandits := LuofengBattle.party(app.database, seed_box)
		app.state.random_seed = seed_box[0]
		begin_battle(app, bandits, LuofengBattle.BATTLE_ID)
		return
	app.state.chapter = chapter
	if ambush >= 0:
		start_fixed_battle(app, ambush)
		return
	var excluded: Array = []
	for member in app.state.party:
		excluded.append(member.id)
	var neighbors: Array = []
	for d in range(4):
		neighbors.append(app.database.behavior_at(app.state.x + WorldNavigation.DELTA_X[d],
				ViewportRules.offset_tile_y(app.state.y, WorldNavigation.DELTA_Y[d]),
				category, app.state.map_variants))
	var force_officer := OfficerLoot.has_imperial_seal(_deployed_members(app.state))
	var enemies: Array = EncounterRules.build_party(app.database, app.state.chapter,
			behavior, seed_box, general_state, excluded, neighbors, force_officer)
	app.state.random_seed = seed_box[0]
	if not enemies.is_empty():
		begin_battle(app, enemies, -1)


static func begin_battle(app, enemies: Array, id: int) -> void:
	GameFieldTalk.cancel_special_battle_for_story_battle(app)
	var skip: bool = TransitionRules.skip_encounter_for_continuation(app.chained_battle_source, id)
	app.chained_battle_source = -1
	var initialize_battle := func() -> void: GameBattle.initialize_battle(app, enemies, id)
	var opening := func() -> void: show_battle_opening(app)
	GameTransitions.start_encounter_transition(app, initialize_battle, opening, skip, id >= 0)


static func initialize_battle(app, enemies: Array, id: int) -> void:
	# 9D3C/B851 command entry refreshes usable TP after B582, which
	# deliberately leaves the old current/spent counters untouched.
	app.recalculate_strategy_capacity()
	app.battle_id = id
	app.battle_defeat_key_wait = false
	app.battle_rewards_issued = false
	# E08B/E711 initializes named enemy physical7..11 as well. Always
	# start from raw ROM agility; retries/chains must not grow twice.
	# Generic1..4 troops keep their independently sampled chapter stat.
	for index in range(enemies.size()):
		if enemies[index].id > 4 and not TimeRiftBattle.handles(id):
			enemies[index].agility = BattleLoadout.initial_speed(
					app.database, app.state, enemies[index].id, 7 + index)
	var category: int = app.navigation.category(app.state.place)
	var terrain: int = app.database.behavior_at(app.state.x, app.state.y, category,
			app.state.map_variants, app.state.place,
			ChestMapRules.opened_mask(app.state, app.state.place))
	var seed: int = app.state.random_seed
	app.state.random_seed = seed + 1
	# 幻影和我军分别从同一套出战栏建兵，不套用驻军配装或敌方速度表。
	if id == ZuoCiTrial.BATTLE_ID:
		enemies = build_allies(app)
		# 幻影保留常规战损。故意只带残兵时，不能把整支镜像压到一次群攻就能清场。
		for mirror in enemies:
			if mirror.is_alive:
				mirror.soldiers = maxi(mirror.soldiers, ceili(mirror.max_soldiers * 0.6))
	var battle := BattleEngine.new(build_allies(app), enemies, seed)
	battle.previous_wave_loot = BattleOfficerLoot.previous_wave_reward(app.battle, id)
	app.battle = battle
	battle.database = app.database
	battle.allied_sp = app.state.sp
	# 第零章只在山坳里出现，不把它写回大地图或带入之后的洞窟。
	battle.chapter = LuofengBattle.SHU if id == LuofengBattle.BATTLE_ID else app.state.chapter
	battle.allied_starting_sp_spent = app.state.spent_sp
	battle.allied_strategy_capacity = app.state.strategy_capacity
	battle.is_fixed_battle = id >= 0 or TimeRiftBattle.is_guard(id) or id == CaoCaoTomb.BATTLE_ID
	battle.fixed_battle_id = id
	if TimeRiftBattle.handles(id):
		battle.battle_terrain = BattleBackdrop.BackdropTerrain.CAVE if category == 2 else BattleBackdrop.BackdropTerrain.CITY
	else:
		battle.battle_terrain = BattleBackdrop.select(app.database, app.state, id, category, terrain)
	var terrain_place: int = app.state.place if TimeRiftBattle.handles(id) or id == CaoCaoTomb.BATTLE_ID else -1
	battle.water_nearby = BattleOpeningRules.water_nearby(
			app.database, app.state.x, app.state.y, category, app.state.map_variants, terrain_place)
	battle.wood_nearby = BattleOpeningRules.wood_nearby(
			app.database, app.state.x, app.state.y, category, app.state.map_variants, terrain_place)
	battle.trap_allowed = terrain != 6 and terrain != 7 and terrain != 0x0B
	battle.formation_flat_terrain = category == 0 and terrain <= 2
	battle.formation_level = app.state.level
	var strategist = GameFieldTactics.field_strategist(app)
	battle.allied_strategist_id = -1 if strategist == null else app.state.strategist_id
	if strategist == null:
		battle.allied_sp = 0
	battle.allied_tactic_ids = [] if strategist == null \
			else SanguowaiTactics.player_tactics(strategist.id, app.state.level)
	battle.set_initial_formation(0, app.state.map_formation_id)
	if id == ZuoCiTrial.BATTLE_ID:
		battle.zuo_ci_stage = app.state.zuo_ci_wins + 1
		battle.set_initial_formation(1, battle.formation(0), battle.formation_gate(0))
	configure_enemy_battle(app, id, enemies)
	app.battle_menu_active = true
	app.menu = null
	app.dialogue = null
	app.mode = ScreenMode.BATTLE
	app.battle_controller = BattleController.new(app.database, app.art, battle,
			func(result) -> void: commit_battle_state(app, result),
			func(outcome) -> void: complete_battle(app, outcome),
			func() -> bool:
				return app.state.party.size() < 7 \
						or app.state.reserve.size() < RosterRules.RESERVE_CAPACITY)
	var controller = app.battle_controller
	controller.text_speed_raw = app.text_speed_raw
	controller.instant_text = GameplaySettings.instant_dialogue()
	controller.cursor_moved = func() -> void:
		app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.MENU_MOVE))
	controller.confirmed = func() -> void:
		app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.CONFIRM))
	controller.text_glyph_revealed = func() -> void:
		app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.TEXT_GLYPH))
	controller.source_wait_accepted = func() -> void:
		app.audio_player.effect(DialogueWaitRulesScript.CONFIRMATION_EFFECT)
	controller.action_started = func(action) -> void: play_battle_action_sound(app, action)
	controller.on_impact_applied = func(action) -> void: play_battle_impact_sound(app, action)
	controller.tactic_sound = app.audio_player.play_tactic
	controller.presentation.backdrop = battle.battle_terrain
	controller.presentation.phase = BattlePhase.FIELD
	controller.presentation.hide_army = id >= 0
	# 0x3D 司马懿兵变 / 0x4E 反计：开场音乐由特殊仗分部持留。
	if id == 0x3D or id == 0x4E:
		GameSpecialBattles.hold_sima_opening_music(app)


static func configure_enemy_battle(app, fixed_id: int, enemies: Array) -> void:
	var battle = app.battle
	battle.initialize_enemy_tactics()
	battle.use_enhanced_enemy_ai = true
	# 奇袭仍由剧情控制先手，之后使用和普通战斗一致的选计、换阵逻辑。
	if (fixed_id < 0 and fixed_id != CaoCaoTomb.BATTLE_ID and not TimeRiftBattle.is_guard(fixed_id)) \
			or BattleOpeningRules.forces_enemy_surprise(fixed_id) \
			or enemies.size() != PartyDeploymentRules.BATTLE_SLOTS:
		return
	var opening := BattleEnemyAi.opening_formation(battle, enemy_opening_formation(fixed_id))
	if opening != FormationRules.FormationId.SCATTER:
		var gate: int = int((app.state.random_seed & 0xFFFFFFFF) % 5) \
				if opening == FormationRules.FormationId.BAGUA else -1
		battle.set_initial_formation(1, opening, gate)


static func enemy_opening_formation(fixed_id: int) -> int:
	match fixed_id:
		0x14:
			return FormationRules.FormationId.CRANE      # Shen Pei's field army.
		0x1A:
			return FormationRules.FormationId.FISH       # Yuan Shao at Bohai.
		0x27:
			return FormationRules.FormationId.SQUARE     # Liu Zhang's garrison.
		0x2E:
			return FormationRules.FormationId.ARROW      # Cheng Pu and Zhang Zhao.
		0x36:
			return FormationRules.FormationId.LINE       # Sun Quan's main army.
		0x37:
			return FormationRules.FormationId.WHITE_HORSE # Zhang Liao's vanguard.
		0x47:
			return FormationRules.FormationId.BAGUA      # Sima Yi's final army.
		_:
			return FormationRules.FormationId.SCATTER


## 每条对白完成后再绑定下一位出场者。回调只保存参数，避免递归闭包持有自身。
static func _show_next_appearance(app, appearances: Array, index: int) -> void:
	if index < appearances.size():
		var enemy = app.battle.enemies[int(appearances[index])]
		var context := RomTextContext.new()
		context.actor_id = enemy.id
		show_reference_battle_text(app, 0x30, context, -1, 1,
				DialogueWait.AUTOMATIC, _show_next_appearance.bind(app, appearances, index + 1))
	elif BattleOpeningRules.forces_enemy_surprise(app.battle_id):
		var surprise_context := RomTextContext.new()
		surprise_context.actor_id = app.battle.enemies[0].id
		app.battle_controller.show_enemy_surprise_opening(
				app.format_rom_text(app.database.dialogue(0x067), surprise_context))
	else:
		app.battle_controller.begin_commands()


static func show_battle_opening(app) -> void:
	if app.battle_id == LuofengBattle.BATTLE_ID:
		LuofengBattle.opening(app)
		return
	if TimeRiftBattle.handles(app.battle_id):
		TimeRiftBattle.opening(app)
		return
	var appearances: Array = BattleOpeningRules.appearance_indices(app.battle.enemies)
	var next_appearance := _show_next_appearance.bind(app, appearances, 0)
	var taunt: int = BattleOpeningRules.taunt_dialogue(app.battle_id)
	if app.battle_id >= 0:
		if taunt >= 0:
			if app.battle_id == 0x3D or app.battle_id == 0x4E:
				app.sima_script_active = true
				var sima_finished := func() -> void:
					if app.battle_id == 0x4E:
						GameSpecialBattles.start_sima_retry_input(app, next_appearance)
					else:
						GameSpecialBattles.reveal_sima_battle_army(app, next_appearance)
				GameSpecialBattles.show_sima_text(app, taunt, app.battle.enemies[0].id, 1,
						1 if app.battle_id == 0x4E else 3, sima_finished)
				return
			var actor: int = app.battle.enemies[0].id
			# 按实际参战名单选台词和头像，不改变主将及战后结算对象。
			if app.battle_id == 0x1A and app.battle.enemies.any(func(enemy): return enemy.id == 0x1B):
				taunt = 0x26E
				actor = 0x1B
			var context := RomTextContext.new()
			context.actor_id = actor
			context.target_id = app.state.formation[0]
			context.speaker_id = actor
			context.secondary_id = app.state.formation[0]
			var reveal := func() -> void:
				var reveal_army := func() -> void:
					GameTransitions.start_battle_army_reveal(app, next_appearance)
				if not GameLuBuDeparture.try_start_original_lu_bu_departure(app, reveal_army):
					reveal_army.call()
			show_reference_battle_text(app, taunt, context,
					BattleOpeningRules.taunt_speaker(app.battle_id, actor),
					1, DialogueWait.FRESH_FIELD_BUTTON, reveal)
		else:
			GameTransitions.start_battle_army_reveal(app, next_appearance)
	else:
		next_appearance.call()


static func play_battle_action_sound(app, action) -> void:
	if action.physical_gate_blocked:
		return
	if action.kind == BattleTypes.BattleActionKind.ATTACK:
		app.audio_player.effect(SoundRules.attack(action.side, action.critical))
	elif action.kind == BattleTypes.BattleActionKind.ITEM and action.data_id == 0x30 \
			and not action.failed:
		app.audio_player.effect(SoundRules.effect(
				SoundRules.SoundCue.REVIVE))


static func play_battle_impact_sound(app, action) -> void:
	var soldiers: Array = app.battle_controller.presentation.allied_soldiers \
			if action.target_side == 0 else app.battle_controller.presentation.enemy_soldiers
	if action.target_index < 0 or action.target_index >= soldiers.size():
		return
	var cue := battle_impact_cue(action, int(soldiers[action.target_index]))
	if cue >= 0:
		app.audio_player.effect(cue)


static func battle_impact_cue(action, remaining_soldiers: int) -> int:
	if action == null or remaining_soldiers != 0:
		return -1
	# Original AD3C queues FX 05 after true zero-current death. A valid
	# hit on a live 0 unit has clamped Amount 0; misses, healing,
	# recruitment and the independent instant-death path do not
	# become new zero-amount sound cases here.
	var direct_damage: bool = action.kind == BattleTypes.BattleActionKind.ATTACK \
			or action.kind == BattleTypes.BattleActionKind.TACTIC \
			and (action.data_id >= 1 and action.data_id <= 0x0A \
					or SanguowaiTactics.is_wood(action.data_id - SanguowaiTactics.ID_OFFSET))
	var zero_death: bool = action.amount == 0 and direct_damage and not action.failed \
			and not action.target_left_battle and action.has_target_life and not action.target_alive
	if action.amount <= 0 and not zero_death:
		return -1
	return SoundRules.unit_defeated(action.target_side)


static func commit_battle_state(app, result) -> void:
	var battle = app.battle
	# 幻境内正常消耗，退出时不把战损、道具、军师或阵型变化写回主线。
	if battle.zuo_ci_stage > 0:
		return
	for unit in battle.allies:
		var member = app.state.member(unit.id)
		if member == null:
			continue
		member.soldiers = maxi(0, unit.soldiers)
		member.copy_items_from(unit)
		member.zero_soldier_alive = member.soldiers == 0 and unit.is_alive
	app.state.spent_sp = battle.allied_strategy_spent
	if battle.allied_strategist_lost:
		app.state.strategist_id = -1
	app.state.keep_battle_formation(battle.formation(0), battle.allies)
	for id in battle.recruited_character_ids:
		if app.state.owns_character(int(id)):
			continue
		var recruited = app.database.character(int(id))
		if recruited == null or recruited.npc_template:
			push_error("InvalidOperationException: A battle recruitment has no source officer identity.")
			return
		# SevenStar also enters 9C00 while 73=1. Like the ordinary
		# post-battle capture caller, it preserves the field trail
		# and deployed actor caches instead of invoking E495.
		var recruited_result: Array = app.state.recruit(int(id), app.database)
		if bool(recruited_result[0]) and int(id) == 0xBC:
			app.state.set_flag(0x63C0C0, true)  # Seven-Star Sword $8AD0 marks the Nanyang identity too.
	GameProgression.recalculate_strategy_capacity(app)
	# 战损、复活和招降在下一次下令时生效，回合中途的问答不改变已排好的指令。
	if battle.active_turns == null:
		battle.allied_strategy_capacity = app.state.strategy_capacity
		battle.allied_sp = app.state.sp


static func complete_battle(app, outcome: int) -> void:
	# 统一在结算时重置，涵盖撤退和单独结算的隐藏战。
	app.state.encounter_steps = 0
	if TimeRiftBattle.handles(app.battle_id):
		TimeRiftBattle.finish(app, outcome)
		return
	if app.battle_id == ZuoCiTrial.BATTLE_ID:
		ZuoCiTrial.finish(app, outcome)
		return
	if outcome == BattleTypes.BattleOutcome.VICTORY:
		if app.battle_id == CaoCaoTomb.BATTLE_ID:
			CaoCaoTomb.victory(app)
			return
		if app.battle_controller.presentation.victory_announced:
			return
		# A1CD branches before A34F/B026 and generic rewards. This is
		# Cao Pi's first army; Sima Yi's coup is a separate scripted loss.
		if app.battle_id == 0x3D:
			GameSpecialBattles.start_sima_betrayal(app)
			return
		if app.battle_id >= 0 and not app.state.defeated_battles.has(app.battle_id):
			app.state.defeated_battles.append(app.battle_id)
		# B0B1-B0B8 returns before B0C4 for the scripted 48 release.
		if app.battle_id >= 0 and app.battle_id != 0x48:
			for enemy in app.battle.enemies:
				var defeated_character = app.database.character(enemy.id)
				if defeated_character != null and defeated_character.recruit_enabled != 0:
					# B0E3 writes the exact 90 byte. A legacy permission
					# alias alone cannot replace an earlier explicit
					# 6300 state when subsequent encounters/deployment
					# read GeneralState.
					app.state.set_flag(0x630000 + (enemy.id << 8) + 0x90, true)
					app.state.set_flag(CampaignFlags.general_available(enemy.id), true)
		var completed_id: int = app.battle_id
		# 连战首波和放行剧情有独立的演出。普通战斗获胜后，剧情等待期间也停下战斗曲。
		if completed_id not in [0x46, 0x4D, 0x48]:
			app.battle_controller.presentation.victory_announced = true
			app.audio_player.stop_music()
		if completed_id >= 0:
			# A379 calls B026 and completes its fixed victory message
			# and inline callbacks before A380 selects the next route.
			app.speaker_id = FixedVictoryRules.speaker_id(completed_id, app.battle.enemies[0].id)
			var fixed_story: Array = app.campaign.on_battle_won(completed_id, app.state)
			if completed_id == 0x46 or completed_id == 0x4D:
				# A38D/A398 jump to 9B85: the first army grants no
				# generic 003B/003D, victory music, celebration or EXP.
				# Keep this army visible until its story returns and
				# the existing StartBattle action initializes the next.
				app.chained_battle_source = completed_id
				GameDialogue.prepend_actions(app, fixed_story)
				app.pump_actions()
				return
			if completed_id == 0x48:
				# A386 branches to A548 battle cleanup after Yuan Shao lets us pass.
				# Its presentation remains separate from generic loot.
				GameDialogue.run_story_actions_then(app, fixed_story,
						func() -> void: finish_battle_presentation(app))
				return
			GameDialogue.run_story_actions_then(app, fixed_story,
					func() -> void: show_ordinary_battle_victory(app))
			return
		show_ordinary_battle_victory(app)
		return
	if outcome == BattleTypes.BattleOutcome.ESCAPED:
		GameMarch.recalculate_food_budget(app.state)
		# 9FFA -> BAEC resets the source task stack and jumps F14A.
		# A successful retreat never returns to the scripted caller.
		app.story_queue.clear()
		app.story_actions_completed = Callable()
		app.battle = null
		app.battle_controller = null
		app.battle_menu_active = false
		GameSpecialBattles.cancel_special_battle(app)
		app.speaker_id = -1
		app.talking_npc_local_x = null
		app.world_actors.enter_scene(app.state, app.campaign)  # A548/F8DC, without E495.
		GameTransitions.start_battle_return_transition(app, app.return_to_world)
		return
	GameYuanShang17.cancel_yuan_shang_scene(app)
	app.audio_player.jingle(SoundRules.DEFEAT_MUSIC)
	var defeat_context := RomTextContext.new()
	defeat_context.target_id = app.battle.enemies[0].id
	show_reference_battle_text(app, 0x3C, defeat_context, -1, 1, DialogueWait.AUTOMATIC,
			func() -> void:
				app.battle_controller.play_defeat_celebration(func() -> void:
					app.battle_defeat_key_wait = true))


static func show_ordinary_battle_victory(app) -> void:
	app.audio_player.jingle(SoundRules.VICTORY_MUSIC)
	var victory_context := RomTextContext.new()
	victory_context.target_id = app.battle.enemies[0].id
	var victory: String = app.format_rom_text(app.database.dialogue(0x3B), victory_context)
	var celebrate := func() -> void:
		app.battle_controller.play_victory_celebration(func() -> void: show_battle_rewards(app))
	GameBattleSurrender.show_source_aftermath_message(app, victory, celebrate, false, 0x3B)


## 每战只结算一次，显示资源和装备后再进入升级、受降。
static func show_battle_rewards(app) -> void:
	if app.battle_rewards_issued or app.battle == null:
		return
	var experience: int = app.battle.experience_reward()
	var gold: int = app.battle.gold_reward()
	var food: int = app.battle.food_reward()
	var gold_cap: int = 0xFFFFFF
	var experience_multiplier: int = GameplaySettings.experience_multiplier()
	var gold_multiplier: int = GameplaySettings.gold_multiplier()
	var luofeng: bool = app.battle_id == LuofengBattle.BATTLE_ID
	if experience_multiplier != 1 or luofeng:
		experience = GameplaySettings.boosted_reward(experience, experience_multiplier,
				app.state.experience, Progression.MAXIMUM_EXPERIENCE)
	if gold_multiplier != 1 or luofeng:
		gold = GameplaySettings.boosted_reward(gold, gold_multiplier,
				app.state.gold & gold_cap, gold_cap)
	var reward := "获得经验 %d\n获得金钱 %d\n获得兵粮 %d" % [experience, gold, food]
	# Original 003D/E grant these counters when the reward message opens.
	# B582 applies levels afterward.
	app.battle_rewards_issued = true
	app.state.experience = Progression.clamp_experience(app.state.experience + experience)
	app.state.gold = (app.state.gold + gold) & gold_cap
	app.state.food = (app.state.food + food) & 0xFFFFFF
	# 本场所得和到账后的全军总量一起显示，即使没有升级、战利品或受降。
	GameBattleSurrender.refresh_surrender_summary(app)
	var messages: Array[String] = []
	for loot in BattleOfficerLoot.roll_rewards(app.battle):
		var loot_id: int = loot[0]
		var loot_owner = loot[1]
		var loot_message: String
		var item = app.database.item(loot_id)
		loot_message = ("击败" + loot_owner.name + "军！\n获得" + item.name + "！") \
				if app.state.give_item(loot_id) \
				else "发现" + item.name + "！\n全军行囊已满，\n无法带走。"
		messages.append(loot_message)
	var finish_rewards := func() -> void:
		app.run_level_ups(func() -> void:
			GameBattleSurrender.begin_battle_surrender(app))
	if app.database.revised_dialogues.has(0x3D):
		# 三项收入各占一行，击败提示和对应掉落从下一页开始，避免跨页拆散。
		for message in messages:
			reward += "\f" + message
		GameBattleSurrender.show_source_aftermath_message(app, reward, finish_rewards, false,
				0x3D if app.battle_id >= 0 else 0x3E)
		return
	var after_reward := func() -> void:
		show_loot_messages(app, messages, finish_rewards)
	GameBattleSurrender.show_source_aftermath_message(app, reward, after_reward, false,
			0x3D if app.battle_id >= 0 else 0x3E)


static func show_loot_messages(app, messages: Array[String], completed: Callable) -> void:
	if messages.is_empty():
		completed.call()
		return
	var text: String = messages.pop_front()
	GameBattleSurrender.show_source_aftermath_message(app, text, func():
		show_loot_messages(app, messages, completed))


static func show_reference_battle_text(app, id: int, context, speaker: int, side: int,
		wait: int, completed: Callable) -> bool:
	var text: String = app.format_rom_text(app.database.dialogue(id), context)
	var layout = app.database.reference_field_layout(id, text)
	if layout != null:
		app.battle_controller.show_reference_message(id, layout, speaker, side, wait, completed)
		return true
	if wait == DialogueWait.FRESH_FIELD_BUTTON:
		app.battle_controller.show_field_wait_message(text, speaker, completed)
	else:
		app.battle_controller.show_scripted_message(text, speaker, side,
				wait != DialogueWait.AUTOMATIC,
				wait == DialogueWait.HELD_AB_WITH_DELAY, completed)
	return false


static func finish_battle_presentation(app) -> void:
	GameMarch.recalculate_food_budget(app.state)
	app.battle = null
	app.battle_controller = null
	app.battle_menu_active = false
	app.world_actors.enter_scene(app.state, app.campaign)  # A548 leaves the three party positions intact.
	if app.yuan_shang_return_requested:
		GameYuanShang17.start_yuan_shang_battle_return(app)
		return
	# A scripted caller owns its own positioning/return (e.g. E8D9).
	# Ordinary 9B72/CF19 returns through CF1F exactly once.
	if app.story_queue.size() == 0 and not app.story_actions_completed.is_valid() and not app.ending_active:
		GameTransitions.start_battle_return_transition(app, app.pump_actions)
	else:
		app.pump_actions()


static func update_battle(app, confirm: bool, cancel: bool) -> void:
	if GameLuBuDeparture.update_original_lu_bu_departure(app):
		return
	if app.battle_defeat_key_wait:
		if (app.fresh_dialogue_buttons & DialogueWaitRulesScript.FIELD_MASK) != 0:
			GameFieldMarch.start_field_defeat_recovery(app)
		return
	if app.battle_controller != null:
		app.battle_controller.tick_with_source_buttons(app.frame_elapsed, app.read_direction(true),
				confirm, cancel,
				(app.held_dialogue_buttons & DialogueWaitRulesScript.AB_MASK) != 0,
				app.fresh_dialogue_buttons, app.held_dialogue_buttons)
