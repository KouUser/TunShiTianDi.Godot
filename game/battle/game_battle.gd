extends RefCounted
class_name GameBattle

const M_DIALOGUE := "res://game/ui/game_dialogue.gd"
const M_TRANSITIONS := "res://game/rendering/game_transitions.gd"
const M_FIELD_TALK := "res://game/ui/game_field_talk.gd"
const M_FIELD_MARCH := "res://game/world/game_field_march.gd"
const M_LU_BU := "res://game/story/game_lu_bu_departure.gd"
const M_YUAN_SHANG := "res://game/story/game_yuan_shang17.gd"
const M_BATTLE_SURRENDER := "res://game/battle/game_battle_surrender.gd"
const M_SPECIAL_BATTLES := "res://game/battle/game_special_battles.gd"
const M_CONTROLLER := "res://game/battle/battle_controller.gd"

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags


static func build_allies(app) -> Array:
	var allies: Array = []
	var stable_slots: Array = app.state.map_formation_slots
	if stable_slots.size() > 0:
		for id in stable_slots:
			allies.append(BattleLoadout.from_party(app.database, app.state, app.state.member(int(id))))
	else:
		for member in app.state.active_party():
			allies.append(BattleLoadout.from_party(app.database, app.state, member))
	return allies


## ≤4 走 CreateTroop（ref 种子），>4 走 FromCharacter(enemy=true)。
## 每行八场，按战斗编号而非玩家历练确定守军等级。最后一行为剧情战。
const GARRISON_LEVELS := [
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


static func start_fixed_battle(app, id: int) -> void:
	var record = null
	for candidate in app.database.data.battles:
		if candidate.id == id:
			record = candidate
			break
	if record == null:
		push_warning("Missing battle " + str(id))
		load(M_DIALOGUE).pump_actions(app)
		return
	resolve_chapter(app)
	var enemies := build_garrison(app, record)
	if enemies.is_empty():
		push_warning("Empty scripted battle " + str(id))
		load(M_DIALOGUE).pump_actions(app)
		return
	begin_battle(app, enemies, id)


static func build_garrison(app, record) -> Array:
	var id: int = record.id
	var enemies: Array = []
	var garrison_level: int = GARRISON_LEVELS[id]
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
		if is_lu_bu(int(general)) and not can_field_enemy_lu_bu(app, id, int(general)):
			continue
		if int(general) <= 4:
			enemies.append(EncounterRules.create_troop(app.database, int(general), troop_chapter, seed_box, garrison_level))
		else:
			enemies.append(BattleLoadout.from_character(app.database, int(general), 1, true, garrison_level, id))
		# 驻军等级决定兵力与可用计策，配装仍按所在章节，不提前穿下一章的防具。
		BattleLoadout.reinforce_garrison(app.database, enemies.back(), id, troop_chapter, enemies.size() == 1)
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
	return 0 if is_lu_bu(id) and app.state.owns_character(0xBC) \
			else app.state.general_state(id, app.database.character(id))


static func try_random_encounter(app, behavior: int) -> void:
	var category: int = app.navigation.category(app.state.place)
	if app.state.place != 0 and category != 2:
		return
	var chapter: int = EncounterRules.resolve_battle_chapter(
			app.state.chapter, app.state.x, app.state.y, app.state.place)
	var general_state := func(id: int) -> int:
		return encounter_general_state(app, id)
	var ambush: int = EncounterRules.special_ambush(chapter, general_state)
	# The Pang Tong and Lu Bu story attacks share this roll in the source.
	var seed_box: Array = [app.state.random_seed]
	if GameplaySettings.skip_random_encounters() and ambush < 0:
		return
	if not EncounterRules.should_encounter_seed(behavior, seed_box,
			app.state.returns.size(), category):
		app.state.random_seed = seed_box[0]
		return
	app.state.chapter = chapter
	if app.state.chapter < 1 or app.state.chapter > 8:
		app.state.random_seed = seed_box[0]
		return
	if ambush >= 0:
		app.state.random_seed = seed_box[0]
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
	var enemies: Array = EncounterRules.build_party(app.database, app.state.chapter,
			behavior, seed_box, general_state, excluded, neighbors)
	app.state.random_seed = seed_box[0]
	begin_battle(app, enemies, -1)


static func begin_battle(app, enemies: Array, id: int) -> void:
	load(M_FIELD_TALK).cancel_special_battle_for_story_battle(app)
	var skip: bool = TransitionRules.skip_encounter_for_continuation(app.chained_battle_source, id)
	app.chained_battle_source = -1
	var initialize_battle := func() -> void: GameBattle.initialize_battle(app, enemies, id)
	var opening := func() -> void: show_battle_opening(app)
	load(M_TRANSITIONS).start_encounter_transition(app, initialize_battle, opening, skip, id >= 0)


## 读 FixedBattleId 的先后无关（GDScript 逐字段赋值同序），Terrain/FormationLevel
## 全部按源值。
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
		if enemies[index].id > 4:
			enemies[index].agility = BattleLoadout.initial_speed(
					app.database, app.state, enemies[index].id, 7 + index)
	var category: int = app.navigation.category(app.state.place)
	var terrain: int = app.database.behavior_at(app.state.x, app.state.y, category,
			app.state.map_variants, app.state.place,
			ChestMapRules.opened_mask(app.state, app.state.place))
	var seed: int = app.state.random_seed
	app.state.random_seed = seed + 1
	var battle := BattleEngine.new(build_allies(app), enemies, seed)
	battle.previous_wave_loot = BattleOfficerLoot.previous_wave_reward(app.battle, id)
	app.battle = battle
	battle.database = app.database
	battle.allied_sp = app.state.sp
	battle.enemy_sp = 255
	battle.chapter = app.state.chapter
	battle.allied_starting_sp_spent = app.state.spent_sp
	battle.allied_strategy_capacity = app.state.strategy_capacity
	battle.is_fixed_battle = id >= 0
	battle.fixed_battle_id = id
	battle.battle_terrain = BattleBackdrop.select(app.database, app.state, id, category, terrain)
	battle.water_nearby = BattleOpeningRules.water_nearby(
			app.database, app.state.x, app.state.y, category, app.state.map_variants)
	battle.wood_nearby = BattleOpeningRules.wood_nearby(
			app.database, app.state.x, app.state.y, category, app.state.map_variants)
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
	configure_enemy_battle(app, id, enemies)
	app.battle_menu_active = true
	app.menu = null
	app.dialogue = null
	app.mode = ScreenMode.BATTLE
	var controller_script = load(M_CONTROLLER)
	if controller_script == null:
		push_error("RT 跨批目标未落地: battle/original_battle_controller.gd（BT3B）。")
		return
	app.battle_controller = controller_script.new(app.database, app.art, battle,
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
		load(M_SPECIAL_BATTLES).hold_sima_opening_music(app)


static func configure_enemy_battle(app, fixed_id: int, enemies: Array) -> void:
	var battle = app.battle
	battle.initialize_enemy_tactics()
	battle.use_enhanced_enemy_ai = true
	# 奇袭仍由剧情控制先手，之后使用和普通战斗一致的选计、换阵逻辑。
	if fixed_id < 0 or BattleOpeningRules.forces_enemy_surprise(fixed_id) \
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
	var appearances: Array = BattleOpeningRules.appearance_indices(app.battle.enemies)
	var next_appearance := _show_next_appearance.bind(app, appearances, 0)
	var taunt: int = BattleOpeningRules.taunt_dialogue(app.battle_id)
	if app.battle_id >= 0:
		if taunt >= 0:
			if app.battle_id == 0x3D or app.battle_id == 0x4E:
				app.sima_script_active = true
				var sima_finished := func() -> void:
					if app.battle_id == 0x4E:
						load(M_SPECIAL_BATTLES).start_sima_retry_input(app, next_appearance)
					else:
						load(M_SPECIAL_BATTLES).reveal_sima_battle_army(app, next_appearance)
				load(M_SPECIAL_BATTLES).show_sima_text(app, taunt, app.battle.enemies[0].id, 1,
						1 if app.battle_id == 0x4E else 3, sima_finished)
				return
			var context := RomTextContext.new()
			context.actor_id = app.battle.enemies[0].id
			context.target_id = app.state.formation[0]
			context.speaker_id = app.battle.enemies[0].id
			context.secondary_id = app.state.formation[0]
			var reveal := func() -> void:
				var reveal_army := func() -> void:
					load(M_TRANSITIONS).start_battle_army_reveal(app, next_appearance)
				if not load(M_LU_BU).try_start_original_lu_bu_departure(app, reveal_army):
					reveal_army.call()
			show_reference_battle_text(app, taunt, context,
					BattleOpeningRules.taunt_speaker(app.battle_id, app.battle.enemies[0].id),
					1, DialogueWait.FRESH_FIELD_BUTTON, reveal)
		else:
			load(M_TRANSITIONS).start_battle_army_reveal(app, next_appearance)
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
	if outcome == BattleTypes.BattleOutcome.VICTORY:
		if app.battle_controller.presentation.victory_announced:
			return
		# A1CD branches before A34F/B026 and generic rewards. This is
		# Cao Pi's first army; Sima Yi's coup is a separate scripted loss.
		if app.battle_id == 0x3D:
			load(M_SPECIAL_BATTLES).start_sima_betrayal(app)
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
				load(M_DIALOGUE).prepend_actions(app, fixed_story)
				app.pump_actions()
				return
			if completed_id == 0x48:
				# A386 branches to A548 battle cleanup after Yuan Shao lets us pass.
				# Its presentation remains separate from generic loot.
				load(M_DIALOGUE).run_story_actions_then(app, fixed_story,
						func() -> void: finish_battle_presentation(app))
				return
			load(M_DIALOGUE).run_story_actions_then(app, fixed_story,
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
		load(M_SPECIAL_BATTLES).cancel_special_battle(app)
		app.speaker_id = -1
		app.talking_npc_local_x = null
		app.world_actors.enter_scene(app.state, app.campaign)  # A548/F8DC, without E495.
		load(M_TRANSITIONS).start_battle_return_transition(app, app.return_to_world)
		return
	load(M_YUAN_SHANG).cancel_yuan_shang_scene(app)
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
	load(M_BATTLE_SURRENDER).show_source_aftermath_message(app, victory, celebrate, false, 0x3B)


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
	if experience_multiplier != 1:
		experience = GameplaySettings.boosted_reward(experience, experience_multiplier,
				app.state.experience, Progression.MAXIMUM_EXPERIENCE)
	if gold_multiplier != 1:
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
			load(M_BATTLE_SURRENDER).begin_battle_surrender(app))
	var after_reward := func() -> void:
		show_loot_messages(app, messages, finish_rewards)
	load(M_BATTLE_SURRENDER).show_source_aftermath_message(app, reward, after_reward, false,
			0x3D if app.battle_id >= 0 else 0x3E)


static func show_loot_messages(app, messages: Array[String], completed: Callable) -> void:
	if messages.is_empty():
		completed.call()
		return
	var text: String = messages.pop_front()
	load(M_BATTLE_SURRENDER).show_source_aftermath_message(app, text, func():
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
		load(M_YUAN_SHANG).start_yuan_shang_battle_return(app)
		return
	# A scripted caller owns its own positioning/return (e.g. E8D9).
	# Ordinary 9B72/CF19 returns through CF1F exactly once.
	if app.story_queue.size() == 0 and not app.story_actions_completed.is_valid() and not app.ending_active:
		load(M_TRANSITIONS).start_battle_return_transition(app, app.pump_actions)
	else:
		app.pump_actions()


static func update_battle(app, confirm: bool, cancel: bool) -> void:
	if load(M_LU_BU).update_original_lu_bu_departure(app):
		return
	if app.battle_defeat_key_wait:
		if (app.fresh_dialogue_buttons & DialogueWaitRulesScript.FIELD_MASK) != 0:
			load(M_FIELD_MARCH).start_field_defeat_recovery(app)
		return
	if app.battle_controller != null:
		app.battle_controller.tick_with_source_buttons(app.frame_elapsed, app.read_direction(true),
				confirm, cancel,
				(app.held_dialogue_buttons & DialogueWaitRulesScript.AB_MASK) != 0,
				app.fresh_dialogue_buttons, app.held_dialogue_buttons)
