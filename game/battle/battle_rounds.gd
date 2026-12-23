class_name BattleRounds
extends RefCounted

## 回合调度。撤退先于排队，七星刀对话暂停并恢复同一条行动队列。
const PARTY_SPEED_ROLL := [0, 1, 2, 3, 4, 0, 1, 2, 0, 1, 2, 0, 0, 0, 0, 0]
const ENEMY_SPEED_ROLL := [0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 1, 2, 0, 0, 0]
const PARTY_SPEED_FACTORS := [256, 307, 204, 358, 153]
const ENEMY_SPEED_FACTORS := [256, 281, 230, 332, 179]


static func advance_round(battle: BattleEngine, skip_allied_actions: bool = false) -> BattleTypes.BattleRoundResult:
	battle.refresh_allied_strategist()
	if battle.pending_interaction != null:
		push_error("InvalidOperationException: Answer the pending battle interaction before advancing.")
		return BattleTypes.BattleRoundResult.new()
	var result = BattleTypes.BattleRoundResult.new()
	result.round_number = battle.round_number
	result.outcome = battle.outcome
	if battle.outcome != BattleTypes.BattleOutcome.ONGOING:
		return result
	battle.round_number += 1
	result.round_number = battle.round_number
	battle.start_formation_round()
	# 军师在行动中阵亡时，本轮已下达的计策仍然有效。
	battle.round_allied_tactic_ids = [] if battle.allied_tactic_ids == null else battle.allied_tactic_ids.duplicate()
	for u in battle.allies:
		u.defending = false
	for u in battle.enemies:
		u.defending = false
	var retreat_ordered := _attempt_retreat(battle, result)
	if battle.outcome == BattleTypes.BattleOutcome.ESCAPED:
		return result
	# 撤退受阻时我方丧失本轮行动，敌方仍照常排队。
	battle.active_turns = _build_queue(battle, skip_allied_actions or retreat_ordered)
	battle.next_turn = 0
	battle.forfeit_allied_actions = false
	return continue_round(battle, result)


static func _report_retreat(result: BattleTypes.BattleRoundResult, slot: int, dialogue: int,
		message: String) -> void:
	var event := BattleTypes.BattleEvent.new()
	event.side = 0
	event.actor_index = slot
	event.kind = BattleTypes.BattleActionKind.RETREAT
	event.data_id = dialogue
	event.text = message
	result.logs.append(message)
	result.events.append(event)


## 返回是否收到撤退指令。成功时同时设置战斗结果。
static func _attempt_retreat(battle: BattleEngine, result: BattleTypes.BattleRoundResult) -> bool:
	for slot in battle.pending:
		if battle.pending[slot].kind != BattleTypes.BattleActionKind.RETREAT:
			continue
		_report_retreat(result, slot, 0x2e, battle.rom_dialogue(0x2e, "刘备军撤退了"))
		var allowed := battle.allow_retreat and not FormationRules.blocks_retreat(battle.formation(0))
		# 左慈试炼必定能退出，不消耗随机数。
		if battle.zuo_ci_stage > 0 or (allowed and battle.next(32) < BattleRules.retreat_threshold(
				battle.is_fixed_battle, battle.enemies[0].id)):
			battle.outcome = BattleTypes.BattleOutcome.ESCAPED
			result.outcome = battle.outcome
			battle.pending.clear()
			return true
		var failure := battle.rom_dialogue(0x2f, "但是，被阻击") if allowed else "此战无法撤退。"
		_report_retreat(result, slot, 0x2f, failure)
		return true
	return false


static func _build_queue(battle: BattleEngine, skip_allies: bool) -> Array:
	var enemy_plan = battle.plan_enemy_round() if battle.use_enhanced_enemy_ai else null
	var turns: Array = []
	for side in range(2):
		var units := battle.units(side)
		if side == 0 and skip_allies:
			continue
		for i in range(units.size()):
			if not units[i].is_alive:
				continue
			var command = null
			if side == 0:
				if not battle.pending.has(i):
					command = BattleTypes.BattleCommand.attack(battle.select_target(battle.enemies))
				else:
					command = battle.pending[i]
			else:
				command = enemy_command(battle, i) if enemy_plan == null else enemy_plan[i]
			var turn = BattleContext.Turn.new()
			turn.side = side
			turn.index = i
			turn.command = command
			turn.initiative = initiative(battle, units[i], side, i)
			turn.resolved_target_side = side ^ 1
			turn.resolved_target_index = command.target_index
			turns.append(turn)
	# 同速时我军优先，同阵营按编队位置排序。
	turns.sort_custom(_turn_before)
	return turns


static func _turn_before(a: BattleContext.Turn, b: BattleContext.Turn) -> bool:
	if a.initiative != b.initiative:
		return a.initiative > b.initiative
	return a.side * 5 + a.index < b.side * 5 + b.index


static func continue_round(battle: BattleEngine, result: BattleTypes.BattleRoundResult) -> BattleTypes.BattleRoundResult:
	while battle.next_turn < battle.active_turns.size():
		var turn = battle.active_turns[battle.next_turn]
		battle.next_turn += 1
		if battle.outcome != BattleTypes.BattleOutcome.ONGOING:
			break
		if battle.forfeit_allied_actions and turn.side == 0:
			continue
		var actor = battle.units(turn.side)[turn.index]
		if not actor.is_alive:
			continue
		if battle.effects[turn.side].defectors.has(turn.index):
			var defector_target: int = battle.select_target(battle.units(turn.side))
			turn.command = BattleTypes.BattleCommand.attack(defector_target)
			BattlePhysical.attack(battle, result, turn, turn.side, defector_target,
					BattlePhysical.Modifier.BYPASS_IMMUNITY)
			battle.refresh_allied_strategist()
			battle.update_outcome()
			continue
		if battle.effects[turn.side].bound_officers.has(turn.index):
			continue
		# 混乱与疑心可以并存，先判混乱，避免额外消耗一次随机数。
		if actor.confusion_turns > 0:
			if battle.next(8) >= 5:
				actor.confusion_turns = 0
				BattleEngine.source_notice(result, turn.side, 0x33f, battle.status_expired(actor, 0x17))
				continue
			turn.confused_action = true
			BattlePhysical.attack(battle, result, turn, turn.side, battle.next(4),
					BattlePhysical.Modifier.BYPASS_IMMUNITY)
		elif actor.suspicion_turns > 0:
			if battle.next(8) >= 5:
				actor.suspicion_turns = 0
				BattleEngine.source_notice(result, turn.side, 0x33f, battle.status_expired(actor, 0x16))
			# 疑心即使当场解除也不能追加伏兵攻击。
			continue
		else:
			if turn.side == 1 and battle.use_enhanced_enemy_ai and turn.command.kind == BattleTypes.BattleActionKind.TACTIC:
				turn.command = BattleEnemyAi.recheck_target(battle, turn.index, turn.command)
			resolve(battle, result, turn)
		battle.refresh_allied_strategist()
		battle.update_outcome()
		if battle.pending_interaction != null:
			result.outcome = battle.outcome
			return result
		resolve_ambush_follow_up(battle, result, turn)
		battle.refresh_allied_strategist()
		battle.update_outcome()
	return _finish_round(battle, result)


static func _finish_round(battle: BattleEngine, result: BattleTypes.BattleRoundResult) -> BattleTypes.BattleRoundResult:
	if battle.outcome == BattleTypes.BattleOutcome.ONGOING and battle.zuo_ci_stage == ZuoCiTrial.STORM:
		ZuoCiTrial.cast_storm(battle, result)
		battle.update_outcome()
	# 一方已经全灭时不再结算持续状态或恢复饰品。
	if battle.outcome == BattleTypes.BattleOutcome.ONGOING:
		_expire_immunities(battle, result)
		battle.finish_formation_round(result)
		# 本轮行动全部结束后、下一轮选指令前恢复，避免复活者错过指令。
		BattleItems.recover_accessories(battle, result)
	# 袁绍伏击战只需撑过首轮，先结算败北再判胜利。
	if battle.outcome == BattleTypes.BattleOutcome.ONGOING and battle.is_fixed_battle and battle.fixed_battle_id == 0x48:
		battle.outcome = BattleTypes.BattleOutcome.VICTORY
	battle.pending.clear()
	battle.active_turns = null
	battle.refresh_allied_strategist()
	result.outcome = battle.outcome
	return result


## 封策按我方到敌方结算，免击顺序相反。先后顺序决定双方使用哪一次随机结果。
static func _expire_immunities(battle: BattleEngine, result: BattleTypes.BattleRoundResult) -> void:
	for side in range(2):
		var effects := battle.effects[side]
		if effects.tactic_immunity != 0:
			effects.tactic_immunity = _remaining_protection(battle, effects.tactic_immunity)
			if effects.tactic_immunity == 0:
				battle.immunity_expired(result, 0x340 + side)
	for side in range(1, -1, -1):
		var effects := battle.effects[side]
		if effects.physical_immunity != 0:
			effects.physical_immunity = _remaining_protection(battle, effects.physical_immunity)
			if effects.physical_immunity == 0:
				battle.immunity_expired(result, 0x343 - side)


static func _remaining_protection(battle: BattleEngine, duration: int) -> int:
	var remaining := duration - 1
	if remaining != 0 and remaining < 3 and battle.next(8) >= 5:
		return 0
	return remaining


## 七星刀问答只返回新战报，继续使用暂停时的行动顺序。
static func answer_interaction(battle: BattleEngine, yes: bool, can_recruit: bool = true) -> BattleTypes.BattleRoundResult:
	if battle.pending_interaction == null or battle.active_turns == null:
		push_error("InvalidOperationException: No battle interaction is pending.")
		return BattleTypes.BattleRoundResult.new()
	var result = BattleTypes.BattleRoundResult.new()
	result.round_number = battle.round_number
	result.outcome = battle.outcome
	var interaction = battle.pending_interaction
	if not yes:
		battle.log_message(result, battle.interaction_turn, battle.rom_dialogue(0x12c, "这样的话，这个也吃了吧！"), false, 0x12c)
		battle.pending_interaction = null
		battle.forfeit_allied_actions = true
		for unit in battle.allies:
			unit.defending = false
	elif interaction.stage == BattleTypes.BattleInteractionStage.SEVEN_STAR_GIFT:
		battle.pending_interaction = BattleItems.seven_star_interaction(battle, battle.interaction_turn, interaction.target_index, BattleTypes.BattleInteractionStage.SEVEN_STAR_JOIN)
		return result
	else:
		if can_recruit:
			var target = battle.enemies[interaction.target_index]
			target.soldiers = 0
			target.zero_soldier_alive = false
			target.has_fled = true
			battle.allies[battle.interaction_turn.index].consume_item(0x19)
			if not battle.recruited_character_ids.has(target.id):
				battle.recruited_character_ids.append(target.id)
			battle.record_effect(result, battle.interaction_turn, 1, interaction.target_index, 0x19, 0, target.name + " 加入我军。", true)
		else:
			battle.log_message(result, battle.interaction_turn, "队伍已满，吕布暂时无法加入。")
		battle.pending_interaction = null
		battle.update_outcome()
	return continue_round(battle, result)


static func resolve_ambush_follow_up(battle: BattleEngine,
		result: BattleTypes.BattleRoundResult, turn: BattleContext.Turn) -> void:
	if turn.command.kind == BattleTypes.BattleActionKind.FORMATION:
		return
	var actor = battle.units(turn.side)[turn.index]
	if battle.outcome != BattleTypes.BattleOutcome.ONGOING or not actor.is_alive or not battle.effects[turn.side].ambush.has(turn.index):
		return
	# 伏兵即使本次到期，也照常追击一次。
	if battle.next(4) == 0:
		battle.effects[turn.side].ambush.erase(turn.index)
	# 追击沿用实际目标，包括友军。双击武器也只追加一次。
	var modifiers := BattlePhysical.Modifier.AMBUSH | BattlePhysical.Modifier.SINGLE_STRIKE
	if turn.confused_action or turn.tactic_command_present:
		modifiers |= BattlePhysical.Modifier.BYPASS_IMMUNITY
	BattlePhysical.attack(battle, result, turn, turn.resolved_target_side,
			turn.resolved_target_index, modifiers, 0x33e)


static func resolve(battle: BattleEngine, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn) -> void:
	var actor = battle.units(turn.side)[turn.index]
	match turn.command.kind:
		BattleTypes.BattleActionKind.ATTACK:
			BattlePhysical.attack(battle, result, turn, turn.side ^ 1, turn.command.target_index)
		# 防守从实际行动开始生效。
		BattleTypes.BattleActionKind.DEFEND:
			actor.defending = true
			battle.log_message(result, turn, actor.name + " 严阵防守。")
		BattleTypes.BattleActionKind.TACTIC:
			BattleTacticResolution.use_tactic(battle, result, turn)
		BattleTypes.BattleActionKind.ITEM:
			BattleItems.use_item(battle, result, turn)
		BattleTypes.BattleActionKind.FORMATION:
			battle.apply_formation(result, turn)
		BattleTypes.BattleActionKind.RETREAT:
			if not battle.allow_retreat or FormationRules.blocks_retreat(battle.formation(turn.side)):
				battle.log_message(result, turn, "此战无法撤退。")
			elif battle.next(4) == 0:
				if turn.side == 0:
					battle.outcome = BattleTypes.BattleOutcome.ESCAPED
				else:
					actor.has_fled = true
				battle.log_message(result, turn, actor.name + " 成功撤退。")
			else:
				battle.log_message(result, turn, actor.name + " 撤退失败。")


static func initiative(battle: BattleEngine, unit, side: int, index: int) -> int:
	# 我方与左慈幻影共用速度表。每名行动者只抽取一次速度修正。
	var use_party_speed := side == 0 or battle.zuo_ci_stage > 0
	var selector := PARTY_SPEED_ROLL if use_party_speed else ENEMY_SPEED_ROLL
	var factors := PARTY_SPEED_FACTORS if use_party_speed else ENEMY_SPEED_FACTORS
	var agility: int = unit.agility
	if battle.formation(side) != FormationRules.FormationId.SCATTER:
		agility = FormationRules.speed(battle.formation(side), index, agility, battle.formation_flat_terrain)
	if battle.effects[side].haste.has(index):
		agility = mini(255, agility * 2)
	return mini(255, BattleRules.multiply_q8(agility, factors[selector[battle.next(16)]]))


static func enemy_command(battle: BattleEngine, index: int) -> BattleTypes.BattleCommand:
	var actor = battle.enemies[index]
	# 逐将选招先按智力和轮次判定施计，再按兵力选择类别。
	if battle.database != null and actor.tactic_ids != null and actor.tactic_ids.size() > 0 and battle.enemy_points(index) > 0:
		@warning_ignore("integer_division")
		var threshold: int = maxi(0, mini(6, actor.intelligence / 40))
		var intellectual: bool = actor.intelligence >= actor.strength
		var probability = [5, 10, 16, 20, 24, 28, 31] if intellectual else [1, 2, 4, 8, 16, 20, 24]
		var round_modifier = [10, -5, -10, 5, -10, -20, 0, -15] if intellectual else [10, -3, -7, 8, -10, -15, 5, -12]
		var chance: int = maxi(0, probability[threshold] + round_modifier[(battle.round_number - 1) & 7])
		if battle.next(32) < chance:
			@warning_ignore("integer_division")
			var ratio: int = mini(11, maxi(0, actor.soldiers * 16 / maxi(1, actor.max_soldiers)))
			var ratio_thresholds = [0, 10, 14, 16, 2, 10, 14, 16, 2, 10, 14, 16, 4, 10, 14, 16, 4, 10, 14, 16, 5, 10, 13, 16, 5, 10, 13, 16, 6, 8, 10, 16, 6, 8, 10, 16, 6, 0, 8, 16, 6, 0, 8, 16, 4, 0, 8, 16]
			var choice: int = battle.next(16)
			var slot: int = 0
			while slot < 4 and choice >= ratio_thresholds[ratio * 4 + slot]:
				slot += 1
			var category: int = [0, 2, 3, 4][slot & 3]
			if category == 0 and battle.water_nearby:
				category = 1
			if category == 4 and battle.next(2) != 0:
				category = 5
			for tactic_id in actor.tactic_ids:
				var t = battle.database.tactic(tactic_id)
				if t == null or t.category != category or (tactic_id == 0x12 and not battle.water_nearby) or t.sp_cost > battle.enemy_points(index):
					continue
				var target: int = battle.select_target(battle.allies)
				if t.cursor_attribute == 1 or t.recovery_attribute >= 128:
					target = index
					if battle.next(2) != 0:
						var candidate: int = battle.next(4)
						if candidate < battle.enemies.size() and battle.enemies[candidate].is_alive:
							target = candidate
				return BattleTypes.BattleCommand.tactic(tactic_id, target)
	return BattleTypes.BattleCommand.attack(battle.select_target(battle.allies))
