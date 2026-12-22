# class_name BattleEngine extends RefCounted。
#
#   本类声明其引擎侧状态 formations/FormationLevel/EnemyFormationBreakImmune/
#   FormationFlatTerrain（BT1 头注指定默认值），并逐成员一行转发。
#   默认 false（标准战斗不触发增强 AI）。
#
#    slot < size()` 等价展开（负数→false，0..len-1→true，≥len→false）。
# 3. List.Sort 比较器（Initiative 降序，平手按 Side*5+Index 升序）：平手键全局
#    稳定性不敏感）。
#    CommandStrategyPoints / AdvanceRound 撤退扫描 / FormationCommandQueued
#    （BT1 侧）三处 RNG/结算顺序一致。覆盖已有键不移动位置，两边同。
# 5. HashSet<int>（TeamEffects 七集合）→ 无类型 Array + has/append/erase/clear
#    ArgumentOutOfRangeException/InvalidOperationException → push_error + return
#    （EncounterRules.BuildParty 先例），不改变正常路径语义。
#    int[] Clone → duplicate()；`Array.Empty<int>()` → []。
# 9. Math.Max/Min（int 重载）→ GDScript maxi/mini（battle_formations absi 先例）；
#    `(Round-1)&7`、`& 0x10F` 等掩码逐字。
# 12. switch → match（模式值 int 常量，多值分支 `0x1D, 0x1E:`）；`foreach` 展开。
#     （FormationState 等）零冲突。

extends RefCounted
class_name BattleEngine

const _UINT32_MASK: int = 0xFFFFFFFF
const _HALF_CHANCE_CONTROLS := [0x66, 0x67] # 叛离、缚杀

var allies: Array = []
var enemies: Array = []
var pending: Dictionary = {}
var random_state: int = 1
var effects: Array = []
var initial_enemy_ability: int = 0
var initial_enemy_food_ability: int = 0
var active_turns = null
# 每战只给入场时存活的持书人一次机会，独立于角色存档。
var revival_available := {}
var next_turn: int = 0
var forfeit_allied_actions: bool = false
var _allied_strategist_lost: bool = false
var round_allied_tactic_ids = null
var interaction_turn = null
var recruited_character_ids: Array = []

var formations: Array = []
var formation_level: int = 1
var enemy_formation_break_immune: bool = false
var formation_flat_terrain: bool = true
# 默认 false = legacy 逐将 AI；true → PlanEnemyRound 走 BattleEnemyAi 规划器。
var use_enhanced_enemy_ai: bool = false

var database = null  # RomDatabase
var outcome: int = 0
var round_number: int = 0
var zuo_ci_stage := 0
var unlimited_enemy_sp: bool:
	get: return zuo_ci_stage > 0
# 只记录已经出手的敌方行动，预览选招不写状态。
var last_enemy_control_round := -10
var last_enemy_heal_round := -10
var last_enemy_assassination_round := -10
var enemy_control_targets := {}
var allied_sp: int = 0
var enemy_sp: int = 0
var enemy_officer_sp = null


## 敌将的个人谋略只用于判定可用计策和阵法，施放不扣点。
func initialize_enemy_tactics() -> void:
	if unlimited_enemy_sp:
		# 幻影沿用我军装备后的属性，各自按敌将规则习得计策，费用判定始终按满点。
		enemy_sp = 255
		enemy_officer_sp = null
		for unit in enemies:
			unit.tactic_ids = SanguowaiTactics.enemy_tactics(unit.id, unit.level, unit.intelligence, unit.strength)
		return
	enemy_sp = 0
	enemy_officer_sp = []
	for i in range(enemies.size()):
		var officer = enemies[i]
		var points := SanguowaiTactics.enemy_strategy_points(officer.id, officer.level, officer.intelligence)
		enemy_officer_sp.append(points)
		enemy_sp += points


func enemy_points(slot: int) -> int:
	if enemy_officer_sp != null and slot >= 0 and slot < enemy_officer_sp.size():
		return enemy_officer_sp[slot]
	return enemy_sp


var allied_tactic_ids: Array = []
# -1 keeps standalone numeric fixtures compatible. A runtime battle
# supplies its living army strategist, including one outside the five.
var allied_strategist_id: int = -1
var allied_sp_spent: int = 0
var allied_starting_sp_spent: int = 0
var allied_strategy_capacity: int = 0
var allied_sp_restored: int = 0
var allied_strategy_spent: int:
	get:
		return maxi(0, allied_starting_sp_spent + allied_sp_spent - allied_sp_restored)
var allied_strategist_lost: bool:
	get:
		refresh_allied_strategist()
		return _allied_strategist_lost
var has_living_allied_strategist: bool:
	get:
		refresh_allied_strategist()
		return allied_strategist_id >= 0 and not _allied_strategist_lost
var water_nearby: bool = false
var wood_nearby: bool = true
var battle_terrain: int = BattleBackdrop.BackdropTerrain.NONE
var trap_allowed: bool = true
var chapter: int = 0
var fixed_battle_id: int = 0
var is_fixed_battle: bool = false
var previous_wave_loot: Array = [0, null]
var allow_retreat: bool = false
var last_tactic_id: int = 0
var pending_interaction = null  # BattleTypes.BattleInteraction
var command_strategy_points: int:
	get:
		# AE5E subtracts6213..6217 from the army's current61FB.
		# Reservations affect selection only; B969 charges actions.
		var available: int = allied_sp
		for entry_key in pending:
			var command = pending[entry_key]
			if command.kind == BattleTypes.BattleActionKind.TACTIC:
				var tactic = null if database == null else database.tactic(command.data_id)
				available -= 0 if tactic == null else tactic.sp_cost
			elif command.kind == BattleTypes.BattleActionKind.FORMATION:
				available -= FormationRules.cost(command.data_id)
		return maxi(0, available)


class TeamEffects extends RefCounted:
	var guard: bool = false
	var fire_protection: bool = false
	var water_protection: bool = false
	var infiltrate: bool = false
	var physical_immunity: int = 0
	var tactic_immunity: int = 0
	var reduced_tactic_damage: bool = false
	var feigned_retreat: bool = false
	var smoke_shield: bool = false
	var haste: Array = []  # HashSet<int> → Array（头注 5）
	var double_strike: Array = []
	var ambush: Array = []
	var defectors: Array = []
	var bound_officers: Array = []
	var taunted_officers: Array = []
	var tactic_reflections: Array = []

	# 结算整轮后才播放战报。清除时记下实际存在的状态，同一计影响多人只列一次。
	func cleanse(army: Array) -> PackedStringArray:
		var removed := PackedStringArray()
		if tactic_immunity > 0:
			removed.append("封策")
		if reduced_tactic_damage:
			removed.append("减策")
		if feigned_retreat:
			removed.append("伪退")
		if not defectors.is_empty():
			removed.append("叛离")
		if not bound_officers.is_empty():
			removed.append("缚杀")
		if not taunted_officers.is_empty():
			removed.append("嘲骂")
		tactic_immunity = 0
		reduced_tactic_damage = false
		feigned_retreat = false
		defectors.clear()
		bound_officers.clear()
		taunted_officers.clear()
		for unit in army:
			if unit.suspicion_turns > 0 and not removed.has("疑心"):
				removed.append("疑心")
			if unit.confusion_turns > 0 and not removed.has("离间"):
				removed.append("离间")
			unit.suspicion_turns = 0
			unit.confusion_turns = 0
		return removed

	func buff_names() -> PackedStringArray:
		var names := PackedStringArray()
		if guard:
			names.append("击柔")
		if fire_protection:
			names.append("防火")
		if water_protection:
			names.append("防水")
		if infiltrate:
			names.append("城内")
		if physical_immunity > 0:
			names.append("免击")
		if smoke_shield:
			names.append("烟盾")
		if not haste.is_empty():
			names.append("加速")
		if not double_strike.is_empty():
			names.append("倍击")
		if not ambush.is_empty():
			names.append("伏兵")
		if not tactic_reflections.is_empty():
			names.append("策返")
		return names

	func has_buffs() -> bool:
		return not buff_names().is_empty()

	func clear_buffs() -> void:
		guard = false
		fire_protection = false
		water_protection = false
		infiltrate = false
		physical_immunity = 0
		smoke_shield = false
		haste.clear()
		double_strike.clear()
		ambush.clear()
		tactic_reflections.clear()


class Turn extends RefCounted:
	var side: int = 0
	var index: int = 0
	var initiative: int = 0
	var resolved_target_side: int = 0
	var resolved_target_index: int = 0
	var confused_action: bool = false
	var tactic_command_present: bool = false
	var command = null  # BattleTypes.BattleCommand


func _init(allied_units, enemy_units, seed: int = 1) -> void:
	if allied_units == null or enemy_units == null:
		push_error("ArgumentNullException: units")
		return
	for u in allied_units:
		allies.append(u)
	for u in enemy_units:
		enemies.append(u)
	if allies.size() == 0 or allies.size() > 5 or enemies.size() == 0 or enemies.size() > 5:
		push_error("ArgumentException: An original battle has one to five deployed units per side.")
		return
	random_state = (1 if seed == 0 else seed) & _UINT32_MASK
	chapter = 1
	allow_retreat = true
	enemy_sp = 255
	allied_tactic_ids = []
	for unit in allies + enemies:
		if unit.is_alive and unit.accessory == OfficerLoot.QINGNANG_BOOK:
			revival_available[unit] = true
	for u in enemies:
		initial_enemy_ability += maxi(u.strength, u.intelligence)
		initial_enemy_food_ability += mini(u.strength, u.intelligence)
	# inner class 解析，移至构造器；时序等价：先于任何成员方法调用）。
	effects = [TeamEffects.new(), TeamEffects.new()]
	formations = BattleFormations.create_formation_states()
	update_outcome()


func queue_command(allied_index: int, command) -> void:
	if allied_index < 0 or allied_index >= allies.size():
		push_error("ArgumentOutOfRangeException: alliedIndex")
		return
	if command == null:
		push_error("ArgumentNullException: command")
		return
	pending[allied_index] = command


# AEFE's pre-battle departure can compact the real formation and
# bring its former sixth member into the five deployed slots. Keep
# the already loaded enemy army, RNG and TP rather than rebuilding
# this battle or merely marking Lu Bu's old projection as fled.
func replace_allies_before_opening(replacement) -> void:
	if replacement == null:
		push_error("ArgumentNullException: replacement")
		return
	if round_number != 0 or active_turns != null or pending_interaction != null or pending.size() != 0:
		push_error("InvalidOperationException: Allies may only be projected before the opening round.")
		return
	# Lu Bu may have been the last deployed officer. That legal
	# opening departure reaches the ordinary defeat checks, rather
	# than failing while projecting its now-empty allied column.
	if replacement.size() > 5:
		push_error("ArgumentException: An original battle deploys at most five allied units. (replacement)")
		return
	var projected: Array = []
	for unit in replacement:
		if unit == null:
			push_error("ArgumentException: An allied slot cannot be null. (replacement)")
			return
		projected.append(unit)
	if formation(0) != FormationRules.FormationId.SCATTER:
		var changed: bool = allies.size() != projected.size()
		var index: int = 0
		while not changed and index < allies.size():
			changed = allies[index].id != projected[index].id
			index += 1
		if changed:
			set_formation(0, FormationRules.FormationId.SCATTER, -1)
	allies.clear()
	for unit in projected:
		allies.append(unit)
	# The later ordinary command boundary owns any loss of61FB.
	refresh_allied_strategist(false)


func clear_queued_command(allied_index: int) -> void:
	if allied_index < 0 or allied_index >= allies.size():
		push_error("ArgumentOutOfRangeException: alliedIndex")
		return
	# AE75 releases the current officer's reservation on reselect/back.
	pending.erase(allied_index)


func auto_attack_round():
	for i in range(allies.size()):
		if allies[i].is_alive:
			queue_command(i, BattleTypes.BattleCommand.attack(select_target(enemies)))
	return advance_round()


## 敌方突袭开场专属——跳过我方指令，但敌方 AI/先手序与回合计数照常推进。
func advance_enemy_surprise_round():
	if round_number != 0 or active_turns != null or not pending.is_empty():
		push_error("InvalidOperationException: Enemy surprise is the opening round before allied commands.")
		return BattleTypes.BattleRoundResult.new()
	return advance_round(true)


func advance_round(skip_allied_actions: bool = false):
	refresh_allied_strategist()
	if pending_interaction != null:
		push_error("InvalidOperationException: Answer the pending battle interaction before advancing.")
		return BattleTypes.BattleRoundResult.new()
	var result = BattleTypes.BattleRoundResult.new()
	result.round_number = round_number
	result.outcome = outcome
	if outcome != BattleTypes.BattleOutcome.ONGOING:
		return result
	round_number += 1
	result.round_number = round_number
	start_formation_round()
	# Source menu9E60 requires a living C0 strategist. Once commands
	# have been selected, B969 executes them and charges61FE without
	# looking C0 up again; a casualty must not erase this round's queue.
	round_allied_tactic_ids = [] if allied_tactic_ids == null else allied_tactic_ids.duplicate()
	for u in allies:
		u.defending = false
	for u in enemies:
		u.defending = false
	var skip_allies: bool = skip_allied_actions
	for entry_key in pending:
		var command = pending[entry_key]
		if command.kind != BattleTypes.BattleActionKind.RETREAT:
			continue
		var declaration: String = rom_dialogue(0x2e, "刘备军撤退了")
		result.logs.append(declaration)
		var ev = BattleTypes.BattleEvent.new()
		ev.side = 0
		ev.actor_index = entry_key
		ev.kind = BattleTypes.BattleActionKind.RETREAT
		ev.data_id = 0x2e
		ev.text = declaration
		result.events.append(ev)
		var retreat_available: bool = allow_retreat and not FormationRules.blocks_retreat(formation(0))
		if zuo_ci_stage > 0 or (retreat_available and next(32) < BattleRules.retreat_threshold(is_fixed_battle, enemies[0].id)):
			outcome = BattleTypes.BattleOutcome.ESCAPED
			result.outcome = outcome
			pending.clear()
			return result
		var failure: String = rom_dialogue(0x2f, "但是，被阻击") if retreat_available else "此战无法撤退。"
		result.logs.append(failure)
		var failure_event = BattleTypes.BattleEvent.new()
		failure_event.side = 0
		failure_event.actor_index = entry_key
		failure_event.kind = BattleTypes.BattleActionKind.RETREAT
		failure_event.data_id = 0x2f
		failure_event.text = failure
		result.events.append(failure_event)
		skip_allies = true
		break
	var enemy_plan = plan_enemy_round() if use_enhanced_enemy_ai else null
	var turns: Array = []
	for side in range(2):
		var units = allies if side == 0 else enemies
		if side == 0 and skip_allies:
			continue
		for i in range(units.size()):
			if not units[i].is_alive:
				continue
			var command = null
			if side == 0:
				if not pending.has(i):
					command = BattleTypes.BattleCommand.attack(select_target(enemies))
				else:
					command = pending[i]
			else:
				command = enemy_command(i) if enemy_plan == null else enemy_plan[i]
			var turn = Turn.new()
			turn.side = side
			turn.index = i
			turn.command = command
			turn.initiative = initiative(units[i], side, i)
			turn.resolved_target_side = side ^ 1
			turn.resolved_target_index = command.target_index
			turns.append(turn)
	# ROM tie ordering favors the lower formation number; side 0 has 0..4.
	turns.sort_custom(_turn_before)
	active_turns = turns
	next_turn = 0
	forfeit_allied_actions = false
	return continue_round(result)


static func _turn_before(a, b) -> bool:
	if a.initiative != b.initiative:
		return a.initiative > b.initiative
	return a.side * 5 + a.index < b.side * 5 + b.index


func continue_round(result):
	while next_turn < active_turns.size():
		var t = active_turns[next_turn]
		next_turn += 1
		if outcome != BattleTypes.BattleOutcome.ONGOING:
			break
		if forfeit_allied_actions and t.side == 0:
			continue
		var actor = (allies if t.side == 0 else enemies)[t.index]
		if not actor.is_alive:
			continue
		if effects[t.side].defectors.has(t.index):
			var defector_target: int = select_target(units(t.side))
			t.command = BattleTypes.BattleCommand.attack(defector_target)
			attack(result, t, t.side, defector_target, false, false, false, true)
			refresh_allied_strategist()
			update_outcome()
			continue
		if effects[t.side].bound_officers.has(t.index):
			continue
		# A0CE checks622A before A11D's6228. Both bits may coexist;
		# a confused action must not first consume a suspicion roll.
		if actor.confusion_turns > 0:
			if next(8) >= 5:
				actor.confusion_turns = 0
				source_notice(result, t.side, 0x33f, status_expired(actor, 0x17))
				continue
			t.confused_action = true
			attack(result, t, t.side, next(4), false, false, false, true)
		elif actor.suspicion_turns > 0:
			if next(8) >= 5:
				actor.suspicion_turns = 0
				source_notice(result, t.side, 0x33f, status_expired(actor, 0x16))
			# The source's blocked branch reachesA29E without adding
			# a declaration or granting the6230 follow-up action.
			continue
		else:
			if t.side == 1 and use_enhanced_enemy_ai and t.command.kind == BattleTypes.BattleActionKind.TACTIC:
				t.command = BattleEnemyAi.recheck_target(self, t.index, t.command)
			resolve(result, t)
		refresh_allied_strategist()
		update_outcome()
		if pending_interaction != null:
			result.outcome = outcome
			return result
		resolve_ambush_follow_up(result, t)
		refresh_allied_strategist()
		update_outcome()
	if outcome == BattleTypes.BattleOutcome.ONGOING and zuo_ci_stage == ZuoCiTrial.STORM:
		ZuoCiTrial.cast_storm(self, result)
		update_outcome()
	# A1A6 branches straight to the outcome before A2B0 when an
	# army is gone. Only a completed ongoing round expires effects.
	if outcome == BattleTypes.BattleOutcome.ONGOING:
		# A2B3 scans6224/25 first, then6226/27. Physical protection
		# is encoded on its opponent, unlike the caster-side blockade.
		# No absent flag consumes a random value.
		for side in range(2):
			if effects[side].tactic_immunity == 0:
				continue
			effects[side].tactic_immunity -= 1
			if effects[side].tactic_immunity == 0 or (effects[side].tactic_immunity < 3 and next(8) >= 5):
				effects[side].tactic_immunity = 0
				immunity_expired(result, 0x340 + side)
		for side in range(1, -1, -1):
			if effects[side].physical_immunity == 0:
				continue
			effects[side].physical_immunity -= 1
			if effects[side].physical_immunity == 0 or (effects[side].physical_immunity < 3 and next(8) >= 5):
				effects[side].physical_immunity = 0
				immunity_expired(result, 0x343 - side)
		finish_formation_round(result)
		# 本轮行动全部结束后、下一轮选指令前恢复，避免复活者错过指令。
		recover_accessories(result)
	# Original A2FC-A30B: survive the first complete enemy-surprise
	# queue against Yuan Shao and he lets the army pass. Per-action
	# defeat above takes priority; no enemy casualty is required.
	if outcome == BattleTypes.BattleOutcome.ONGOING and is_fixed_battle and fixed_battle_id == 0x48:
		outcome = BattleTypes.BattleOutcome.VICTORY
	pending.clear()
	active_turns = null
	refresh_allied_strategist()
	result.outcome = outcome
	return result


# ── Resume the same initiative queue after one original
# Seven-Star Blade Yes/No choice. The caller checks army capacity
# before answering the second question. Return contains new logs only.
func answer_interaction(yes: bool, can_recruit: bool = true):
	if pending_interaction == null or active_turns == null:
		push_error("InvalidOperationException: No battle interaction is pending.")
		return BattleTypes.BattleRoundResult.new()
	var result = BattleTypes.BattleRoundResult.new()
	result.round_number = round_number
	result.outcome = outcome
	var interaction = pending_interaction
	if not yes:
		log_message(result, interaction_turn, rom_dialogue(0x12c, "这样的话，这个也吃了吧！"), false, 0x12c)
		pending_interaction = null
		forfeit_allied_actions = true
		for unit in allies:
			unit.defending = false
	elif interaction.stage == BattleTypes.BattleInteractionStage.SEVEN_STAR_GIFT:
		pending_interaction = seven_star_interaction(interaction_turn, interaction.target_index, BattleTypes.BattleInteractionStage.SEVEN_STAR_JOIN)
		return result
	else:
		if can_recruit:
			var target = enemies[interaction.target_index]
			target.soldiers = 0
			target.zero_soldier_alive = false
			target.has_fled = true
			allies[interaction_turn.index].consume_item(0x19)
			if not recruited_character_ids.has(target.id):
				recruited_character_ids.append(target.id)
			record_effect(result, interaction_turn, 1, interaction.target_index, 0x19, 0, target.name + " 加入我军。", true)
		else:
			log_message(result, interaction_turn, "队伍已满，吕布暂时无法加入。")
		pending_interaction = null
		update_outcome()
	return continue_round(result)


func seven_star_interaction(turn, target: int, stage: int):
	var dialogue: int = 0x129 if stage == BattleTypes.BattleInteractionStage.SEVEN_STAR_GIFT else 0x12a
	var interaction = BattleTypes.BattleInteraction.new()
	interaction.stage = stage
	interaction.actor_index = turn.index
	interaction.target_index = target
	interaction.speaker_id = 0xbc
	interaction.dialogue_id = dialogue
	interaction.prompt = rom_dialogue(dialogue, "能把七星刀给我吗？" if stage == BattleTypes.BattleInteractionStage.SEVEN_STAR_GIFT else "让我加入吧。")
	return interaction


func rom_dialogue(id: int, fallback: String) -> String:
	var dialogue = null if database == null else database.dialogue(id)
	return fallback if dialogue == null else dialogue.text


func status_expired(actor, tactic_id: int) -> String:
	var tactic = null if database == null else database.tactic(tactic_id)
	var tactic_name = null if tactic == null else tactic.name
	return rom_dialogue(0x33f, "<F5>被施加的\n<F8:65D5>过期了") \
		.replace("<F5>", actor.name) \
		.replace("<F8:65D5>", tactic_name if tactic_name != null else ("疑心计" if tactic_id == 0x16 else "离间计"))


func immunity_expired(result, dialogue_id: int) -> void:
	var text: String = rom_dialogue(dialogue_id, "军队失去了计谋的效果").replace("<F5>", enemies[0].name)
	# A2CD callsABF2 before D124: the body returns to template15,
	# independently of the side whose encoded flag was cleared.
	source_notice(result, 1, dialogue_id, text)


static func source_notice(result, side: int, dialogue_id: int, text: String) -> void:
	result.logs.append(text)
	var ev = BattleTypes.BattleEvent.new()
	ev.kind = BattleTypes.BattleActionKind.NOTICE
	ev.side = side
	ev.actor_index = -1
	ev.target_index = -1
	ev.source_dialogue_id = dialogue_id
	ev.source_hold_frames = 0x4b
	ev.text = text
	result.events.append(ev)


func resolve_ambush_follow_up(result, turn) -> void:
	if turn.command.kind == BattleTypes.BattleActionKind.FORMATION:
		return
	var actor = units(turn.side)[turn.index]
	if outcome != BattleTypes.BattleOutcome.ONGOING or not actor.is_alive or not effects[turn.side].ambush.has(turn.index):
		return
	# A254-A294 repeats once after a completed command. Expiration
	# clears the next action's bit but still performs this attack.
	if next(4) == 0:
		effects[turn.side].ambush.erase(turn.index)
	# Keep the actual absolute target of the preceding command,
	# including a friendly target; the source does not choose anew.
	# A281 preserves the double-weapon marker, so this extra attack
	# is one hit even when the preceding normal attack had two.
	attack(result, turn, turn.resolved_target_side, turn.resolved_target_index, false, true, true,
		turn.confused_action or turn.tactic_command_present, 0x33e)


func resolve(result, turn) -> void:
	var actor = units(turn.side)[turn.index]
	match turn.command.kind:
		BattleTypes.BattleActionKind.ATTACK:
			attack(result, turn, turn.side ^ 1, turn.command.target_index, false)
		# A144-A14F sets80 only when this actor actually reaches its
		# defend action, after confusion/suspicion handling.
		BattleTypes.BattleActionKind.DEFEND:
			actor.defending = true
			log_message(result, turn, actor.name + " 严阵防守。")
		BattleTypes.BattleActionKind.TACTIC:
			use_tactic(result, turn)
		BattleTypes.BattleActionKind.ITEM:
			use_item(result, turn)
		BattleTypes.BattleActionKind.FORMATION:
			apply_formation(result, turn)
		BattleTypes.BattleActionKind.RETREAT:
			if not allow_retreat or FormationRules.blocks_retreat(formation(turn.side)):
				log_message(result, turn, "此战无法撤退。")
			elif next(4) == 0:
				if turn.side == 0:
					outcome = BattleTypes.BattleOutcome.ESCAPED
				else:
					actor.has_fled = true
				log_message(result, turn, actor.name + " 成功撤退。")
			else:
				log_message(result, turn, actor.name + " 撤退失败。")


func attack(result, turn, target_side: int, target_index: int, force_critical: bool, ambush: bool = false,
		single_strike: bool = false, ignore_physical_immunity: bool = false,
		declaration_dialogue_id: int = -1) -> void:
	if turn.side == 0 and zuo_ci_stage == ZuoCiTrial.NO_ATTACK:
		log_message(result, turn, ZuoCiTrial.ATTACK_BAN, true)
		return
	var actor = units(turn.side)[turn.index]
	var targets = units(target_side)
	turn.resolved_target_side = target_side
	turn.resolved_target_index = target_index
	# AC17 tests the acting-side encoded immunity before AC2E can
	# move an already-dead target to its next slot.
	if not ignore_physical_immunity and effects[turn.side ^ 1].physical_immunity > 0:
		var blocked_name: String = targets[target_index].name if target_index >= 0 and target_index < targets.size() else "目标"
		log_message(result, turn, "免击计护住了" + blocked_name + "，攻击无效。", true)
		return
	target_index = valid_target(targets, target_index)
	if target_index < 0:
		return
	var target = targets[target_index]
	turn.resolved_target_side = target_side
	turn.resolved_target_index = target_index
	var source_formation: int = formation(turn.side)
	var counter: bool = target_side != turn.side and FormationRules.white_horse_counter(source_formation, formation(target_side))
	var attacks: int = 2 if (not single_strike and (actor.strikes_twice or counter)) else 1
	var n: int = 0
	while n < attacks and actor.is_alive:
		n += 1
		target_index = valid_target(targets, target_index)
		if target_index < 0:
			break
		target = targets[target_index]
		turn.resolved_target_side = target_side
		turn.resolved_target_index = target_index
		var gate: int = resolve_physical_gate(turn.side, target_side, target_index)
		# 双击的第二击即使换了目标、落空或被阵门挡住，也属于同一次出列。
		var ev = BattleTypes.BattleEvent.new()
		ev.kind = BattleTypes.BattleActionKind.ATTACK
		ev.side = turn.side
		ev.actor_index = turn.index
		ev.continues_strike = n > 1
		ev.attack_declaration_dialogue_id = declaration_dialogue_id
		if target_side == turn.side:
			ev.forced_attack_tactic = 0x17 if turn.confused_action else 0x66
		var recipient_side: int = turn.side if gate > 0 else target_side
		var recipient_index: int = turn.index if gate > 0 else target_index
		ev.target_side = recipient_side
		ev.target_index = recipient_index
		if gate < 0:
			ev.physical_gate_blocked = true
			result.events.append(ev)
			continue
		if gate > 0:
			target = actor
		var recipient_formation: int = formation(recipient_side)
		var miss := BattleRules.physical_miss_odds(effects[recipient_side].smoke_shield, recipient_formation)
		if not force_critical and next(miss.y) < miss.x:
			ev.failed = true
			actor.critical_streak = 0
			ev.physical_miss = true
			ev.text = actor.name + " 的攻击未击中。"
			result.logs.append(ev.text)
			result.events.append(ev)
			continue
		# 装备只影响命中后的奋战判定，不享受会心丹的必中效果。
		var odds := BattleRules.critical_odds(actor, source_formation)
		var critical: bool = force_critical or next(odds.y) >= odds.y - odds.x
		var left_protection: bool = effects[recipient_side].feigned_retreat or effects[recipient_side].taunted_officers.has(recipient_index)
		var castle_protected: bool = turn.side == 0 and recipient_side == 1 and is_fixed_battle and gate == 0 and not left_protection
		var castle: int = FormationRules.castle_multiplier(source_formation, recipient_formation,
			turn.index, castle_factor(fixed_battle_id)) if castle_protected else 256
		var guard: bool = effects[recipient_side].guard and (not is_fixed_battle or not left_protection)
		var formation_attack := FormationRules.attack_multiplier(source_formation, recipient_formation, turn.index, true)
		var amount: int = BattleRules.physical_damage(actor, target, next(16), critical, castle,
			guard, effects[turn.side].double_strike.has(turn.index), ambush,
			effects[turn.side].infiltrate and turn.side == 0 and recipient_side == 1 and is_fixed_battle and gate == 0,
			formation_attack,
			FormationRules.defense_multiplier(recipient_formation, source_formation, recipient_index, true),
			FormationRules.attack_terrain_multiplier(source_formation, recipient_formation, formation_flat_terrain),
			FormationRules.defense_terrain_multiplier(recipient_formation, source_formation, formation_flat_terrain),
			battle_terrain)
		actor.critical_streak = actor.critical_streak + 1 if critical else 0
		if target.accessory == OfficerLoot.BROCADE_BRACER:
			amount = roundi(amount * 0.95)
		amount = mini(target.soldiers, amount)
		target.soldiers -= amount
		# SourceAD0F/AA5D: a completed damage action clears609C at
		# current0 even when the clamped visible loss is already0.
		target.zero_soldier_alive = false
		clear_damage_death_status(turn.side, recipient_index, target)
		ev.amount = amount
		ev.critical = critical
		ev.has_target_life = true
		ev.target_alive = target.is_alive
		ev.text = actor.name + " 攻击 " + target.name + "，损失 " + str(amount) + " 兵" + ("！" if critical else "。")
		result.events.append(ev)
		result.logs.append(ev.text)
		if not target.is_alive:
			result.logs.append(target.name + " 部队溃散。")


## 下令和结算共用条件。先检查再扣点，防止禁退、封策和地形不符仍消耗策略值。
func tactic_cast_error(side: int, tactic, points: int) -> String:
	if side == 0 and zuo_ci_stage == ZuoCiTrial.NO_TACTICS:
		return ZuoCiTrial.TACTIC_BAN
	if side == 0 and zuo_ci_stage == ZuoCiTrial.NO_ATTACK and tactic.id == 0x1C:
		return ZuoCiTrial.ATTACK_BAN
	var error = tactic_formation_error(side, tactic.id)
	if error != null:
		return error
	if effects[side].tactic_immunity > 0 and tactic.id != SanguowaiTactics.DISPEL:
		return "计策被封，请先解策。"
	if tactic.id == SanguowaiTactics.GUARD:
		if effects[side].guard:
			return "全军已有击柔计保护。"
		if side == 0 and _buff_queued(tactic.id):
			return "本回合已安排击柔计。"
	if tactic.id == SanguowaiTactics.ESCAPE and not allow_retreat:
		return "此战无法撤退。"
	if tactic.id in [0x69, 0x6A] and not is_fixed_battle:
		return "仅可用于攻城战。"
	if tactic.category == 0 and water_nearby:
		return "水边不能使用火计。"
	if tactic.category == 1 and not water_nearby:
		return "附近无水，无法施计。"
	if wood_stone_blocked(tactic.sanguowai_id, side):
		return "此处无法使用木石计。"
	if tactic.id == SanguowaiTactics.TRAP and not trap_allowed:
		return "这里无法布设陷井。"
	if points < tactic.sp_cost:
		return "策略点不足。"
	return ""


## FC2 的 $3C:B797 按 $BC3A 战役表拦截缚杀。本作战役编号不同，按实际守将身份判定。
## 首位取开战编队，不因主将败退而令下一位副将获得免疫。
func enemy_bind_immune(unit) -> bool:
	if zuo_ci_stage > 0:
		return false
	if unit.id <= 4 or unit.id == 0xB4:  # 兵士和海贼
		return false
	if is_fixed_battle and (unit == enemies[0] or fixed_battle_id in [
			0x3D, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x4B, 0x4D, 0x4E, 0x4F]):
		return true
	if SanguowaiTactics.assassination_immune(unit.id) or OfficerStatus.is_lu_bu(unit.id):
		return true
	for drop in OfficerLoot.BOSS_DROPS.values():
		if drop[0] == unit.id:
			return true
	# 黄巾兄弟、黄忠魏延、太史慈陆逊、周仓、庞统和马超的剧情身份。
	return OfficerLoot.SIGNATURE_ALIASES.get(unit.id, unit.id) in [
		0x0D, 0x0E, 0x41, 0x42, 0x5D, 0x69, 0x99, 0x9B, 0xB0]


func _innate_immunity_reason(target, tactic_id: int) -> String:
	if tactic_id == 0x1A and SanguowaiTactics.assassination_immune(target.id):
		return "此将免疫暗杀"
	if tactic_id == 0x67 and target in enemies and enemy_bind_immune(target):
		return "主将或特殊武将免疫缚杀"
	return ""


func _tactic_immune(target, tactic_id: int) -> bool:
	return SanguowaiTactics.dunjia_blocks(target, tactic_id) or not _innate_immunity_reason(target, tactic_id).is_empty()


## 下令时防止多人重复占用计谋值。行动时只看已经生效的状态。
func _buff_queued(id: int, target: int = -1) -> bool:
	if active_turns != null:
		return false
	for command in pending.values():
		if command.kind == BattleTypes.BattleActionKind.TACTIC and command.data_id == id \
				and (target < 0 or command.target_index == target):
			return true
	return false


func tactic_target_error(tactic, index: int) -> String:
	if tactic.id == SanguowaiTactics.DOUBLE_STRIKE:
		if index < 0 or index >= allies.size():
			return "请选择一名我方武将。"
		if effects[0].double_strike.has(index):
			return "该武将已有倍击计。"
		if _buff_queued(tactic.id, index):
			return "本回合已为该武将安排倍击计。"
	if tactic.id == SanguowaiTactics.REFLECT and effects[0].tactic_reflections.has(index):
		return "该武将已有策返保护"
	if tactic.cursor_attribute != 128 or index < 0 or index >= enemies.size():
		return ""
	# 天书在出手后判定。即使武将本身也能免疫，选人时仍可下令。
	if SanguowaiTactics.dunjia_blocks(enemies[index], tactic.id):
		return ""
	return _innate_immunity_reason(enemies[index], tactic.id)


## 解策计在这里仅估算驱散对方增益的概率。己方解控不参与智力对抗。
func tactic_probability(side: int, actor, target, tactic) -> float:
	if _tactic_immune(target, tactic.id):
		return 0.0
	if tactic.category == 3 or tactic.recovery_attribute >= 128 or tactic.id == SanguowaiTactics.REFLECT:
		return 1.0
	var chance := mini(16, tactic_threshold(side, actor.intelligence, target.intelligence, tactic.id)) / 16.0
	if tactic.id == 0x1A:
		return chance * 0.5 * mini(actor.intelligence, 256) / 256.0
	if tactic.id in _HALF_CHANCE_CONTROLS:
		return chance * 0.5
	return chance


func use_tactic(result, turn) -> void:
	var actor = units(turn.side)[turn.index]
	refresh_allied_strategist()
	if turn.side == 0 and _allied_strategist_lost and (round_allied_tactic_ids == null or round_allied_tactic_ids.size() == 0):
		log_message(result, turn, rom_dialogue(0x1d5, "未任命军师。"), true, 0x1d5)
		return
	var tactic = null if database == null else database.tactic(turn.command.data_id)
	if tactic == null or tactic.id == 0:
		log_message(result, turn, "没有可使用的计策。", true)
		return
	var available_tactics = round_allied_tactic_ids if (turn.side == 0 and active_turns != null) else tactic_ids_for(turn.side, turn.index)
	if available_tactics.find(tactic.id) < 0:
		log_message(result, turn, actor.name + " 尚未习得 " + tactic.name + "。", true)
		return
	var available: int = allied_sp if turn.side == 0 else enemy_points(turn.index)
	var error := tactic_cast_error(turn.side, tactic, available)
	if not error.is_empty():
		log_message(result, turn, error, true)
		return
	if turn.side == 0 and (turn.command.target_index >= 0 or tactic.id == SanguowaiTactics.DOUBLE_STRIKE):
		error = tactic_target_error(tactic, turn.command.target_index)
		if not error.is_empty():
			log_message(result, turn, error, true)
			return
	if turn.side == 0:
		allied_sp -= tactic.sp_cost
		allied_sp_spent += tactic.sp_cost
	else:
		if BattleEnemyAi.is_control(tactic.id):
			last_enemy_control_round = round_number
			enemy_control_targets[turn.command.target_index] = round_number
		if tactic.id == 0x1A:
			last_enemy_assassination_round = round_number
		elif tactic.category == 3:
			last_enemy_heal_round = round_number
	resolve_tactic_effect(result, turn, actor, tactic)


func resolve_tactic_effect(result, turn, actor, tactic) -> void:
	last_tactic_id = tactic.id
	turn.tactic_command_present = true
	# B90F establishes its absolute target before B978's blockade.
	# Recovery attributes control hit checks, not target-side choice.
	var friendly: bool = tactic.cursor_attribute == 1 or tactic.scope_attribute == 1
	var target_side: int = turn.side if friendly else turn.side ^ 1
	var targets = units(target_side)
	var group_cast: bool = SanguowaiTactics.group_selectable(tactic.sanguowai_id) and turn.command.target_index == BattleTypes.BattleCommand.ALL_TARGETS
	var all: bool = tactic.scope_attribute != 0 or group_cast
	turn.resolved_target_side = target_side
	turn.resolved_target_index = first_living(targets) if (tactic.cursor_attribute == 0 or group_cast) else turn.command.target_index
	# A23C-A251 clears this caster's6230 bit when a group tactic
	# finishes its target cycle; it cannot also grant a follow-up.
	if (tactic.cursor_attribute == 0 or group_cast) and all:
		effects[turn.side].ambush.erase(turn.index)
	if tactic.id == FormationRules.BREAK_TACTIC_ID or tactic.id == FormationRules.IDENTIFY_TACTIC_ID:
		apply_formation_tactic(result, turn, tactic, actor)
		return
	if (tactic.sanguowai_id == 0x1F or tactic.sanguowai_id == 0x2A or tactic.sanguowai_id == 0x32) and tactic.cursor_attribute == 0:
		apply_sanguowai_side_tactic(result, turn, tactic, actor)
		return
	if (tactic.id >= 0x10 and tactic.id <= 0x15) or tactic.id == SanguowaiTactics.DISPEL or tactic.id == 0x1d or tactic.id == 0x1e:
		side_tactic(result, turn, tactic)
		return
	# B90F does not retarget a single-target spell. B98F rejects a
	# target that died before this action, after the TP charge.
	var first: int = 0 if all else turn.command.target_index
	var revive: bool = tactic.sanguowai_id == 0x34
	if not all and (first < 0 or first >= targets.size() or targets[first].has_fled or targets[first].is_alive == revive):
		var reason := "目标已离场。"
		if first >= 0 and first < targets.size() and not targets[first].has_fled:
			reason = targets[first].name + ("已经复活。" if revive else "已经败退。")
		log_message(result, turn, reason, true)
		return
	var end: int = targets.size() if all else first + 1
	var group_divisor := SanguowaiTactics.group_divisor(living_unit_count(target_side)) if group_cast else 1
	if first < 0:
		return
	var first_event: int = result.events.size()
	for loop_index in range(first, end):
		if not actor.is_alive:
			break
		if targets[loop_index].has_fled or targets[loop_index].is_alive == revive:
			continue
		var resolved_side: int = target_side
		var resolved_index: int = loop_index
		if target_side != turn.side and effects[target_side].tactic_reflections.has(loop_index):
			effects[target_side].tactic_reflections.erase(loop_index)
			source_notice(result, target_side, -1, "%s的策返计生效！\n%s被反弹给%s。" % [
				targets[loop_index].name, tactic.name, actor.name])
			if group_cast:
				result.events.back().target_index = loop_index
			resolved_side = turn.side
			resolved_index = turn.index
		var target = units(resolved_side)[resolved_index]
		turn.resolved_target_side = resolved_side
		turn.resolved_target_index = resolved_index
		if _tactic_immune(target, tactic.id):
			log_message(result, turn, tactic.name + " 未能奏效。", true)
			continue
		if tactic.category < 3:
			if not tactic_succeeds(turn, actor.intelligence, target.intelligence, tactic.id):
				log_message(result, turn, tactic.name + " 未能奏效。", true)
				continue
			var amount: int = SanguowaiTactics.elemental_damage(tactic, actor.intelligence, next(16), group_divisor,
				effects[turn.side].reduced_tactic_damage)
			apply_tactic_damage(result, turn, tactic, actor, target, resolved_side, resolved_index, amount)
		elif tactic.category == 3:
			var heal := SanguowaiTactics.battle_healing(tactic, actor, group_divisor)
			heal = mini(target.max_soldiers - target.soldiers, heal)
			target.soldiers += heal
			if target.soldiers > 0:
				target.zero_soldier_alive = false
			var healed := "%s恢复%d兵。" % [target.name, heal] if heal > 0 else "%s兵力已满。" % target.name
			record_effect(result, turn, target_side, loop_index, tactic.id, -heal, healed)
		elif tactic.id == SanguowaiTactics.DOUBLE_STRIKE:
			# 吞一的友方增益不进行智力对抗，也不占用会心判定。
			var boosted: Array = effects[resolved_side].double_strike
			if not boosted.has(resolved_index):
				boosted.append(resolved_index)
			record_effect(result, turn, resolved_side, resolved_index, tactic.id, 0,
				"%s的物理伤害翻倍，可与奋战叠加。" % target.name)
		elif tactic.id >= SanguowaiTactics.ID_OFFSET:
			apply_sanguowai_target_tactic(result, turn, tactic, actor, target, resolved_side, resolved_index)
		elif tactic_succeeds(turn, actor.intelligence, target.intelligence, tactic.id):
			if tactic.id == 0x16:
				target.suspicion_turns = 1
				record_effect(result, turn, resolved_side, resolved_index, tactic.id, 0,
					target.name + "心生疑虑，暂时无法行动。")
			elif tactic.id == 0x17:
				target.confusion_turns = 1
				record_effect(result, turn, resolved_side, resolved_index, tactic.id, 0,
					target.name + "陷入混乱，清醒前会攻击同袍。")
			elif tactic.id == 0x1a:
				if next(2) != 0 or next(256) >= actor.intelligence:
					log_message(result, turn, "暗杀计未能奏效。", true)
				else:
					var old: int = target.soldiers
					target.soldiers = 0
					target.zero_soldier_alive = false
					record_effect(result, turn, resolved_side, resolved_index, tactic.id, old, target.name + "遭到暗杀，部队败退。")
			elif tactic.id == 0x1c:
				# BB00 sets the caster's6230 bit. BA68 starts an
				# ordinary full-power attack now; A254 owns the
				# additional0.7 attack and later expiration rolls.
				if not effects[turn.side].ambush.has(turn.index):
					effects[turn.side].ambush.append(turn.index)
				log_message(result, turn, actor.name + " 使用 " + tactic.name + "。")
				attack(result, turn, resolved_side, resolved_index, false, false, false, true)
		else:
			log_message(result, turn, tactic.name + " 未能奏效。", true)
	if group_cast and result.events.size() > first_event:
		# 保留逐目标的日志和结算顺序，演出按同一次施计播放。
		result.events[first_event].group_event_count = result.events.size() - first_event


func apply_sanguowai_side_tactic(result, turn, tactic, actor) -> void:
	var opponent_side: int = turn.side ^ 1
	var opponents = units(opponent_side)
	var target: int = first_living(opponents)
	var feigned_retreat: bool = tactic.sanguowai_id == 0x2A
	if tactic.recovery_attribute < 128 and (target < 0 or (feigned_retreat and not is_fixed_battle) or \
			not tactic_succeeds(turn, actor.intelligence, opponents[target].intelligence, tactic.id)):
		log_message(result, turn, tactic.name + " 未能奏效。", true)
		return
	var effect: String
	var opponents_name := BattleTacticText.army(opponent_side)
	match tactic.sanguowai_id:
		0x1F:
			effects[opponent_side].reduced_tactic_damage = true
			effect = opponents_name + "的伤害计策威力减半。"
		0x2A:
			effects[opponent_side].feigned_retreat = true
			effect = opponents_name + "全军出城，失去城防和击柔保护。"
		0x32:
			effects[turn.side].smoke_shield = true
			effect = BattleTacticText.army(turn.side) + "有烟幕掩护，更容易闪避普攻。"
		_:
			log_message(result, turn, "此计策无法在战斗中施放。", true)
			return
	record_effect(result, turn, turn.side, -1, tactic.id, 0, effect)


func apply_sanguowai_target_tactic(result, turn, tactic, actor,
		target, target_side: int, target_index: int) -> void:
	var source_id: int = tactic.sanguowai_id
	if source_id == 0x34:
		var restored := SanguowaiTactics.revival_soldiers(target.max_soldiers)
		target.soldiers += restored
		target.zero_soldier_alive = target.soldiers == 0
		record_effect(result, turn, target_side, target_index, tactic.id, -restored,
			target.name + " 重新站起，恢复 " + str(restored) + " 兵。")
		return
	var additional_check: bool = tactic.id in _HALF_CHANCE_CONTROLS
	if tactic.id != SanguowaiTactics.REFLECT and ((additional_check and next(2) != 0) or \
			not tactic_succeeds(turn, actor.intelligence, target.intelligence, tactic.id)):
		log_message(result, turn, tactic.name + " 未能奏效。", true)
		return
	var message: String = ""
	match source_id:
		0x26:
			if not effects[target_side].defectors.has(target_index):
				effects[target_side].defectors.append(target_index)
			message = target.name + "倒戈，解策前会一直攻击同袍。"
		0x27:
			if not effects[target_side].bound_officers.has(target_index):
				effects[target_side].bound_officers.append(target_index)
			message = target.name + "被缚，解策前无法行动。"
		0x29:
			if not effects[target_side].taunted_officers.has(target_index):
				effects[target_side].taunted_officers.append(target_index)
			message = target.name + "出城迎战，失去城防和击柔保护。"
		0x2E:
			if not effects[target_side].tactic_reflections.has(target_index):
				effects[target_side].tactic_reflections.append(target_index)
			message = target.name + "可反弹下一次对其施放的敌计。"
		0x2F:
			var trap_damage: int = SanguowaiTactics.trap_damage(target.soldiers, effects[turn.side].reduced_tactic_damage)
			apply_tactic_damage(result, turn, tactic, actor, target, target_side, target_index, trap_damage)
			return
		_:
			log_message(result, turn, "此计策无法在战斗中施放。", true)
			return
	record_effect(result, turn, target_side, target_index, tactic.id, 0, message)


func siege_stone(source: int, side: int) -> bool:
	return source in [0x0D, 0x0E, 0x0F] and side == 0 and is_fixed_battle \
			and battle_terrain == BattleBackdrop.BackdropTerrain.CITY


func wood_stone_blocked(source: int, side: int) -> bool:
	return SanguowaiTactics.is_wood(source) and not wood_nearby and not siege_stone(source, side)


func adjusted_tactic_damage(tactic, actor, target, target_side: int, damage: int) -> int:
	var forest_fire: bool = tactic.category == 0 and battle_terrain == BattleBackdrop.BackdropTerrain.FOREST
	# 火水木石随施计者历练成长，按目标部队规模限制增幅。陷井仍取现有兵力比例。
	if tactic.category < 3 and tactic.power >= 600:
		var growth := clampi(actor.level - 30, 0, 69)
		damage = roundi(damage * (1.0 + minf(growth / 7.0, maxi(0, target.max_soldiers - 4000) / 9500.0)))
	var amount := BattleLoadout.tactic_damage(damage, actor, target, 130 if forest_fire else 100, formation(target_side))
	return BattleRules.temper_burst(amount, target.max_soldiers) if tactic.id != SanguowaiTactics.TRAP else amount


func apply_tactic_damage(result, turn, tactic, actor,
		target, target_side: int, target_index: int, damage: int) -> void:
	var amount: int = mini(target.soldiers, adjusted_tactic_damage(tactic, actor, target, target_side, damage))
	target.soldiers -= amount
	target.zero_soldier_alive = false
	clear_damage_death_status(turn.side, target_index, target)
	record_effect(result, turn, target_side, target_index, tactic.id, amount,
		"%s损失%d兵%s" % [target.name, amount, "。" if target.is_alive else "，部队败退。"])


func _resolve_dispel(result, turn, tactic, actor, target: int) -> void:
	# 己方解控永远先结算。只有对方确有增益才进行原本的智力对抗。
	var other: int = turn.side ^ 1
	var removed: PackedStringArray = effects[turn.side].cleanse(units(turn.side))
	var buffs: PackedStringArray = effects[other].buff_names()
	var resisted: bool = not buffs.is_empty() and tactic.recovery_attribute < 128 and target >= 0 \
			and not tactic_succeeds(turn, actor.intelligence, units(other)[target].intelligence, tactic.id)
	if not resisted:
		effects[other].clear_buffs()
	var failed := removed.is_empty() and (buffs.is_empty() or resisted)
	var outcome_text := "成功"
	if removed.is_empty() and buffs.is_empty():
		log_message(result, turn, "%s使用解策计。\n双方均无可解除的效果。" % actor.name, true)
		return
	if resisted:
		outcome_text = "失败" if failed else "部分成功"
	var lines := PackedStringArray(["%s使用解策计，%s。" % [actor.name, outcome_text]])
	if not removed.is_empty():
		lines.append("%s解除了%s。" % [BattleTacticText.army(turn.side), "、".join(removed)])
	if not buffs.is_empty():
		lines.append("%s%s的%s。" % ["未能驱散" if resisted else "驱散了",
			BattleTacticText.army(other), "、".join(buffs)])
	log_message(result, turn, "\n".join(lines), failed)


func side_tactic(result, turn, tactic) -> void:
	# Zero-cursor/zero-scope commands use B90F's first living
	# opponent, independently of the player's previous target.
	var target: int = first_living(units(turn.side ^ 1))
	turn.resolved_target_side = turn.side ^ 1
	turn.resolved_target_index = target
	var own = effects[turn.side]
	var opponent = effects[turn.side ^ 1]
	var actor = units(turn.side)[turn.index]
	if tactic.id == SanguowaiTactics.DISPEL:
		_resolve_dispel(result, turn, tactic, actor, target)
		return
	var check_hit: bool = tactic.recovery_attribute < 128 and target >= 0
	if check_hit and not tactic_succeeds(turn, actor.intelligence, units(turn.side ^ 1)[target].intelligence, tactic.id):
		log_message(result, turn, tactic.name + " 未能奏效。", true)
		return
	var army := BattleTacticText.army(turn.side)
	var effect: String
	match tactic.id:
		SanguowaiTactics.GUARD:
			own.guard = true
			turn.resolved_target_side = turn.side
			turn.resolved_target_index = -1
			record_effect(result, turn, turn.side, -1, tactic.id, 0, army + "受到的物理伤害减半。")
			return
		0x11:
			own.fire_protection = true
			effect = army + "布下防火屏障。"
		0x12:
			own.water_protection = true
			effect = army + "布下防水屏障。"
		0x13:
			opponent.tactic_immunity = 4
			effect = BattleTacticText.army(turn.side ^ 1) + "暂时无法施计或布阵，可用解策计解除。"
		0x14:
			own.physical_immunity = 4
			effect = army + "暂时免受对方普攻。"
		0x15:
			own.infiltrate = true
			effect = army + "已潜入城内。"
		0x1D, 0x1E:
			effect = army + "成功突围撤退。"
			if turn.side == 0:
				outcome = BattleTypes.BattleOutcome.ESCAPED
			else:
				for u in enemies:
					u.has_fled = true
	log_message(result, turn, "%s使用%s。\n%s" % [actor.name, tactic.name, effect])


func use_item(result, turn) -> void:
	var actor = units(turn.side)[turn.index]
	var id: int = turn.command.data_id
	if turn.side == 0 and zuo_ci_stage > 0:
		var reason := ZuoCiTrial.item_error(zuo_ci_stage, id)
		if not reason.is_empty():
			log_message(result, turn, reason, true)
			return
	if not actor.inventory.has(id):
		log_message(result, turn, "未持有该道具。", id == 0x30)
		return
	if id == SupplementalItems.CAMPING_TENT:
		log_message(result, turn, "此道具只能在野外使用。", true)
		return
	if id == SupplementalItems.TACTICS_PILL:
		restore_strategy_with_item(result, turn, actor)
		return
	if OfficerLoot.is_book(id):
		use_loot_book(result, turn, actor, id)
		return
	if id == 0x19:
		var enemy_index: int = turn.command.target_index
		# Original $8A15-$8AF5. Rejection leaves the blade in inventory;
		# C99F returns carry clear for Yes, hence two Yes choices join.
		if turn.side != 0 or enemy_index < 0 or enemy_index >= enemies.size() or enemies[enemy_index].id != 0xbc or not enemies[enemy_index].is_alive:
			log_message(result, turn, "七星刀在这里没有效果。")
			return
		if next(256) >= 128:
			log_message(result, turn, rom_dialogue(0x115, "什么？那是……"), false, 0x115)
			return
		interaction_turn = turn
		pending_interaction = seven_star_interaction(turn, enemy_index, BattleTypes.BattleInteractionStage.SEVEN_STAR_GIFT)
		return
	if (id >= 0x35 and id <= 0x38) or id == OfficerLoot.CRITICAL_STONE:
		if id != OfficerLoot.CRITICAL_STONE or next(3) == 0:
			actor.consume_item(id)
		attack(result, turn, turn.side ^ 1, turn.command.target_index, true)
		return
	var targets = units(turn.side)
	var index: int = turn.command.target_index
	if index < 0 or index >= targets.size():
		log_message(result, turn, "目标不存在。", id == 0x30)
		return
	var target = targets[index]
	var healing: int = 0
	turn.resolved_target_side = turn.side
	turn.resolved_target_index = index
	if id != 0x30 and ItemDetails.healing_amount(id) > 0 and target.is_alive:
		healing = ItemDetails.healing_amount(id)
	elif id == 0x30:
		if target.is_alive or target.has_fled:
			log_message(result, turn, "该武将无法招魂。", true)
			return
		healing = ItemDetails.healing_amount(id)
	else:
		log_message(result, turn, "此道具在战斗中没有效果。")
		return
	if ((id >= 0x31 and id <= 0x34) or OfficerLoot.is_healing_stone(id)) and formation(turn.side) == FormationRules.FormationId.SILENCE and \
			formation(turn.side ^ 1) != FormationRules.FormationId.SILENCE:
		@warning_ignore("integer_division")
		healing = (healing * 5 + 3) / 4
	healing = mini(target.max_soldiers - target.soldiers, healing)
	target.soldiers += healing
	# Revival writes80 even for a zero maximum. Ordinary healing of
	# a living0 keeps its flag only if no positive soldiers result.
	if id == 0x30:
		target.zero_soldier_alive = target.soldiers == 0
	elif target.soldiers > 0:
		target.zero_soldier_alive = false
	if not OfficerLoot.is_healing_stone(id) or next(4) == 0:
		actor.consume_item(id)
	var message: String = target.name + "复活了。" if id == 0x30 else target.name + " 恢复 " + str(healing) + " 兵。"
	record_effect(result, turn, turn.side, index, id, -healing, message)


func restore_strategy_with_item(result, turn, actor) -> void:
	if turn.side != 0 or not has_living_allied_strategist:
		log_message(result, turn, "没有可用的军师。", true)
		return
	var restored: int = mini(SupplementalItems.STRATEGY_RESTORE_LIMIT, allied_strategy_spent)
	if restored == 0:
		log_message(result, turn, "计谋值已满。", true)
		return
	var previous_sp: int = allied_sp
	allied_sp_restored += restored
	allied_sp = maxi(0, allied_strategy_capacity - allied_strategy_spent)
	actor.consume_item(SupplementalItems.TACTICS_PILL)
	var recovered: int = allied_sp - previous_sp
	var message: String = "计谋值恢复 " + str(recovered) + " 点。" if recovered > 0 else "已补回 " + str(restored) + " 点，当前可用 0 点。"
	record_effect(result, turn, turn.side, -1, SupplementalItems.TACTICS_PILL, 0, message)


func enemy_command(index: int):
	var actor = enemies[index]
	# CPU $A6F7-$A958: intelligence threshold, round modifier,
	# remaining-HP ratio and category thresholds, then six-slot lookup.
	if database != null and actor.tactic_ids != null and actor.tactic_ids.size() > 0 and enemy_points(index) > 0:
		@warning_ignore("integer_division")
		var threshold: int = maxi(0, mini(6, actor.intelligence / 40))
		var intellectual: bool = actor.intelligence >= actor.strength
		var probability = [5, 10, 16, 20, 24, 28, 31] if intellectual else [1, 2, 4, 8, 16, 20, 24]
		var round_modifier = [10, -5, -10, 5, -10, -20, 0, -15] if intellectual else [10, -3, -7, 8, -10, -15, 5, -12]
		var chance: int = maxi(0, probability[threshold] + round_modifier[(round_number - 1) & 7])
		if next(32) < chance:
			@warning_ignore("integer_division")
			var ratio: int = mini(11, maxi(0, actor.soldiers * 16 / maxi(1, actor.max_soldiers)))
			var ratio_thresholds = [0, 10, 14, 16, 2, 10, 14, 16, 2, 10, 14, 16, 4, 10, 14, 16, 4, 10, 14, 16, 5, 10, 13, 16, 5, 10, 13, 16, 6, 8, 10, 16, 6, 8, 10, 16, 6, 0, 8, 16, 6, 0, 8, 16, 4, 0, 8, 16]
			var choice: int = next(16)
			var slot: int = 0
			while slot < 4 and choice >= ratio_thresholds[ratio * 4 + slot]:
				slot += 1
			var category: int = [0, 2, 3, 4][slot & 3]
			if category == 0 and water_nearby:
				category = 1
			if category == 4 and next(2) != 0:
				category = 5
			for tactic_id in actor.tactic_ids:
				var t = database.tactic(tactic_id)
				if t == null or t.category != category or (tactic_id == 0x12 and not water_nearby) or t.sp_cost > enemy_points(index):
					continue
				var target: int = select_target(allies)
				if t.cursor_attribute == 1 or t.recovery_attribute >= 128:
					target = index
					if next(2) != 0:
						var candidate: int = next(4)
						if candidate < enemies.size() and enemies[candidate].is_alive:
							target = candidate
				return BattleTypes.BattleCommand.tactic(tactic_id, target)
	return BattleTypes.BattleCommand.attack(select_target(allies))


func tactic_ids_for(side: int, actor_index: int) -> Array:
	if side == 0:
		refresh_allied_strategist()
		return [] if _allied_strategist_lost else ([] if allied_tactic_ids == null else allied_tactic_ids)
	if actor_index >= 0 and actor_index < enemies.size():
		return [] if enemies[actor_index].tactic_ids == null else enemies[actor_index].tactic_ids
	return []


func available_tactic_ids(side: int, actor_index: int) -> Array:
	return tactic_ids_for(side, actor_index)


func refresh_allied_strategist(apply_loss: bool = true) -> void:
	if not _allied_strategist_lost and allied_strategist_id >= 0:
		for unit in allies:
			if unit.id == allied_strategist_id and not unit.is_alive:
				_allied_strategist_lost = true
				break
	if apply_loss and _allied_strategist_lost and active_turns == null:
		# Original AD23 clears C0 to00. DEBC then finds no army
		# strategist; resurrection restores80, never C0. Lost TP is
		# unavailable rather than spent: source61FE is not changed.
		# Source9D3C/B851 does this at the next command boundary,
		# after previously selected B969 actions finish normally.
		allied_sp = 0
		allied_tactic_ids = []


func initiative(unit, side: int, index: int) -> int:
	# CPU $A95B: original ally/enemy Q8 tables indexed through a
	# 16-entry selector. Exact factors; native RNG sequence differs.
	var use_party_speed := side == 0 or zuo_ci_stage > 0
	var selector = [0, 1, 2, 3, 4, 0, 1, 2, 0, 1, 2, 0, 0, 0, 0, 0] if use_party_speed else [0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 1, 2, 0, 0, 0]
	var factors = [256, 307, 204, 358, 153] if use_party_speed else [256, 281, 230, 332, 179]
	var agility: int = unit.agility
	if formation(side) != FormationRules.FormationId.SCATTER:
		agility = FormationRules.speed(formation(side), index, agility, formation_flat_terrain)
	if effects[side].haste.has(index):
		agility = mini(255, agility * 2)
	return mini(255, BattleRules.multiply_q8(agility, factors[selector[next(16)]]))


const TARGET_WEIGHTS: Array = [
	[0], [0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 0, 0, 0],
	[0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 0, 1, 0, 0, 0],
	[0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 0, 1, 2, 0, 0],
	[0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 1, 2, 0, 1, 0]
]


func select_target(targets) -> int:
	var live: Array = []
	for i in range(targets.size()):
		if targets[i].is_alive:
			live.append(i)
	if live.size() == 0:
		return -1
	var weights = TARGET_WEIGHTS[live.size() - 1]
	return live[weights[next(weights.size())]]


func valid_target(targets, requested: int) -> int:
	# AC3F/AD97 increments the same side's absolute five-slot target
	# until a live flag is found. It does not roll a replacement.
	if requested < 0 or requested >= 5:
		return select_target(targets)
	for offset in range(5):
		var index: int = (requested + offset) % 5
		if index < targets.size() and targets[index].is_alive:
			return index
	return -1


func first_living(targets) -> int:
	for index in range(targets.size()):
		if targets[index].is_alive:
			return index
	return -1


func next(maximum: int) -> int:
	random_state ^= (random_state << 13) & _UINT32_MASK
	random_state ^= random_state >> 17
	random_state ^= (random_state << 5) & _UINT32_MASK
	return int(random_state % maxi(1, maximum))


func units(side: int) -> Array:
	return allies if side == 0 else enemies


func can_command_officer(side: int, index: int) -> bool:
	var unit = units(side)[index]
	return unit.is_alive and not effects[side].defectors.has(index) and not effects[side].bound_officers.has(index)


func pending_revival(unit) -> bool:
	return revival_available.has(unit) and not unit.is_alive and not unit.has_fled \
		and unit.accessory == OfficerLoot.QINGNANG_BOOK


func recover_accessories(result) -> void:
	for side in 2:
		var army := units(side)
		for index in army.size():
			var unit = army[index]
			var amount := 0
			if pending_revival(unit):
				revival_available.erase(unit)
				amount = mini(unit.max_soldiers, ItemDetails.healing_amount(0x30))
				unit.suspicion_turns = 0
				unit.confusion_turns = 0
			elif unit.accessory == OfficerLoot.QINGLING_BOOK and unit.is_alive:
				amount = mini(unit.max_soldiers - unit.soldiers, maxi(1, unit.max_soldiers / 20))
			if amount <= 0:
				continue
			unit.soldiers += amount
			unit.zero_soldier_alive = false
			var effect := "青囊书复活" if unit.accessory == OfficerLoot.QINGNANG_BOOK else "太平清领道"
			source_notice(result, side, -1, "%s·%s，恢复%d兵。" % [unit.name, effect, amount])
			var event = result.events.back()
			event.target_side = side
			event.target_index = index
			event.amount = -amount
			event.has_target_life = true
			event.target_alive = true


func has_combatant(side: int) -> bool:
	for index in range(units(side).size()):
		if can_command_officer(side, index) or pending_revival(units(side)[index]):
			return true
	return false


func update_outcome() -> void:
	if not has_combatant(0):
		outcome = BattleTypes.BattleOutcome.DEFEAT
	elif not has_combatant(1):
		outcome = BattleTypes.BattleOutcome.VICTORY


func log_message(result, turn, message: String, failed: bool = false, source_dialogue_id: int = -1) -> void:
	result.logs.append(message)
	var ev = BattleTypes.BattleEvent.new()
	ev.side = turn.side
	ev.actor_index = turn.index
	ev.kind = turn.command.kind
	ev.data_id = turn.command.data_id
	ev.failed = failed
	if failed and ev.kind == BattleTypes.BattleActionKind.TACTIC:
		ev.target_index = -1
		if turn.tactic_command_present and database.tactic(ev.data_id).cursor_attribute != 0:
			ev.target_side = turn.resolved_target_side
			ev.target_index = turn.resolved_target_index
	ev.source_dialogue_id = source_dialogue_id
	ev.text = message
	result.events.append(ev)


func record_effect(result, turn, target_side: int, target_index: int, id: int, amount: int, message: String, target_left_battle: bool = false) -> void:
	var targets = units(target_side)
	var has_target: bool = target_index >= 0 and target_index < targets.size()
	var ev = BattleTypes.BattleEvent.new()
	if turn.command.kind == BattleTypes.BattleActionKind.TACTIC and turn.index >= 0:
		ev.tactic_result = message
		message = "%s使用%s。\n%s" % [units(turn.side)[turn.index].name, database.tactic(id).name, message]
	result.logs.append(message)
	ev.side = turn.side
	ev.actor_index = turn.index
	ev.target_side = target_side
	ev.target_index = target_index
	ev.kind = turn.command.kind
	ev.data_id = id
	ev.amount = amount
	ev.target_left_battle = target_left_battle
	ev.has_target_life = has_target
	ev.target_alive = has_target and targets[target_index].is_alive
	ev.text = message
	result.events.append(ev)


func clear_damage_death_status(acting_side: int, target_index: int, target) -> void:
	# AD0F entersAD4A only when acting7A==1. It clears6228/622A,
	# not6229/622B or the positive622C/2E/30 bits. The raw masks repeat
	# for absolute targets5..9, so a confused enemy killing its own
	# side still clears the corresponding allied status-bit position.
	if acting_side != 1 or target.is_alive or target_index < 0 or target_index >= allies.size():
		return
	allies[target_index].suspicion_turns = 0
	allies[target_index].confusion_turns = 0


## 城防仅抵挡攻方物理攻击。256 表示无城防，不改变守军出手伤害。
# 以主线推进顺序确定城防档位，档内按当地驻军等级调整。伏击及非城池事件不设城防。
const CASTLE_TIERS := [
	# 首战编号、基准守关等级、基础减伤百分比
	[0, 3, 5], [6, 11, 9], [14, 18, 13], [20, 24, 16],
	[27, 30, 20], [32, 36, 24], [40, 45, 29], [55, 53, 34],
]


static func castle_factor(battle_id: int) -> int:
	if battle_id < 0 or battle_id >= GameBattle.SITE_LEVELS.size() or battle_id in [4, 72, 73, 74, 75, 76, 79]:
		return 256
	var stage := 54 if battle_id == 77 else battle_id
	var level: int = GameBattle.SITE_LEVELS[battle_id]
	for i in range(CASTLE_TIERS.size() - 1, -1, -1):
		var tier: Array = CASTLE_TIERS[i]
		if stage >= tier[0]:
			var reduction: int = tier[2] + maxi(0, level - tier[1]) / 2
			return roundi(256.0 * (100 - reduction) / 100)
	return 256


func experience_reward() -> int:
	# 落凤坡按同历练的蜀地杂兵折算，不能按每队 65535 兵计经验。
	var luofeng := fixed_battle_id == LuofengBattle.BATTLE_ID
	if use_enhanced_enemy_ai or luofeng:
		var soldiers := 0
		var enemy_level := 1
		for unit in enemies:
			enemy_level = maxi(enemy_level, unit.level)
			if luofeng:
				var slot: int = unit.level - EncounterRules.TROOP_STARTING_LEVELS[LuofengBattle.SHU]
				soldiers += EncounterRules.TROOP_COUNTS[LuofengBattle.SHU][slot]
			else:
				soldiers += unit.max_soldiers
		var reward := Progression.battle_experience(chapter, is_fixed_battle and not luofeng, soldiers, enemy_level, formation_level)
		return reward * 10 if luofeng else reward
	var rank = [214, 5, 8, 10, 15, 17, 20, 25, 30]
	var sum: int = 0
	for u in enemies:
		sum += BattleRules.multiply_q8(u.max_soldiers & 65535, rank[clampi(chapter, 0, 8)])
	return BattleRules.multiply_q8(sum & 65535, 3 << 8) if is_fixed_battle else sum


func gold_reward() -> int:
	var rank = [43616, 20, 40, 61, 122, 204, 409, 716, 1024]
	# 以普通蜀地兵士的基础武力计算赏金，彩蛋山贼的武智都是 7。
	var luofeng := fixed_battle_id == LuofengBattle.BATTLE_ID
	var ability: int = enemies.size() * EncounterRules.REBEL_STATS[LuofengBattle.SHU][0] if luofeng else initial_enemy_ability
	var value: int = BattleRules.multiply_q8(ability, rank[clampi(chapter, 0, 8)])
	var base := BattleRules.multiply_q8(value & 65535, (4 if is_fixed_battle else 2) << 8)
	if luofeng:
		return (base * 2 / 3) * 5
	# 前两章保留购买第一轮装备的收入。中后期减少野外刷钱，攻城赏金不变。
	return base * 2 / 3 if use_enhanced_enemy_ai and not is_fixed_battle and chapter >= 3 else base


func food_reward() -> int:
	var rank = [43616, 20, 40, 61, 122, 204, 409, 716, 1024]
	var value: int = BattleRules.multiply_q8(initial_enemy_food_ability, rank[maxi(0, mini(8, chapter))])
	# $9AD5 multiplies food by five within the common reward helper;
	# $9A6C applies a second factor of five for a fixed battle.
	value = BattleRules.multiply_q8(value & 65535, 5 << 8)
	return BattleRules.multiply_q8(value & 65535, 5 << 8) if is_fixed_battle else value


func formation(side: int) -> int:
	return BattleFormations.formation(self, side)


func formation_turns(side: int) -> int:
	return BattleFormations.formation_turns(self, side)


func formation_gate(side: int) -> int:
	return BattleFormations.formation_gate(self, side)


func formation_gate_candidates(observer_side: int) -> int:
	return BattleFormations.formation_gate_candidates(self, observer_side)


func formation_gate_known(observer_side: int) -> bool:
	return BattleFormations.formation_gate_known(self, observer_side)


func living_unit_count(side: int) -> int:
	return BattleFormations._living_unit_count(self, side)


func knows_formation(side: int, formation, actor_index: int = -1) -> bool:
	return BattleFormations.knows_formation(self, side, formation, actor_index)


func formation_command_queued(actor_index: int) -> bool:
	return BattleFormations._formation_command_queued(self, actor_index)


func can_form(side: int, formation, actor_index: int = -1) -> bool:
	return BattleFormations.can_form(self, side, formation, actor_index)


func formation_error(side: int, actor_index: int, formation, gate: int = -1):
	return BattleFormations.formation_error(self, side, actor_index, formation, gate)


func set_initial_formation(side: int, formation, gate: int = -1) -> bool:
	return BattleFormations.set_initial_formation(self, side, formation, gate)


func confirm_active_bagua_gate(gate: int) -> bool:
	return BattleFormations.confirm_active_bagua_gate(self, gate)


func set_formation(side, formation, gate) -> void:
	BattleFormations._set_formation(self, side, formation, gate)


func start_formation_round() -> void:
	BattleFormations._start_formation_round(self)


func apply_formation(result, turn) -> void:
	BattleFormations._apply_formation(self, result, turn)


func finish_formation_round(result) -> void:
	BattleFormations._finish_formation_round(self, result)


func record_formation_change(result, side: int, actor_index: int, message: String) -> void:
	BattleFormations._record_formation_change(self, result, side, actor_index, message)


func tactic_formation_error(side: int, tactic_id: int):
	return BattleFormations.tactic_formation_error(self, side, tactic_id)


func tactic_threshold(side: int, intelligence: int, target_intelligence: int, tactic_id: int) -> int:
	return BattleFormations.tactic_threshold(self, side, intelligence, target_intelligence, tactic_id)


func tactic_power_multiplier(side: int, tactic_id: int) -> int:
	return BattleFormations.tactic_power_multiplier(self, side, tactic_id)


func tactic_succeeds(turn, intelligence: int, target_intelligence: int, tactic_id: int) -> bool:
	return BattleFormations._tactic_succeeds(self, turn, intelligence, target_intelligence, tactic_id)


func apply_formation_tactic(result, turn, tactic, actor) -> void:
	BattleFormations._apply_formation_tactic(self, result, turn, tactic, actor)


func resolve_physical_gate(attacking_side: int, target_side: int, slot: int) -> int:
	return BattleFormations._resolve_physical_gate(self, attacking_side, target_side, slot)


# [item:int, owner:BattleUnit|null]。
func roll_officer_loot() -> Array:
	return BattleOfficerLoot.roll_officer_loot(self)


func use_loot_book(result, turn, actor, id: int) -> void:
	BattleOfficerLoot.use_loot_book(self, result, turn, actor, id)


# 返回 enemies.size() 长的 BattleCommand 计划（真身恒返非 null 数组）；
func plan_enemy_round():
	return BattleEnemyAi.plan_enemy_round(self)
