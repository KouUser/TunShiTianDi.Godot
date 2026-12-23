class_name BattleTacticResolution
extends RefCounted

## 结算已施放的计策。目标变化、反弹和免疫判定必须先于伤害。
static func use_tactic(battle: BattleContext, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn) -> void:
	var actor = battle.units(turn.side)[turn.index]
	var lost_strategist := battle.allied_strategist_lost
	if turn.side == 0 and lost_strategist and (battle.round_allied_tactic_ids == null or battle.round_allied_tactic_ids.size() == 0):
		battle.log_message(result, turn, battle.rom_dialogue(0x1d5, "未任命军师。"), true, 0x1d5)
		return
	var tactic = null if battle.database == null else battle.database.tactic(turn.command.data_id)
	if tactic == null or tactic.id == 0:
		battle.log_message(result, turn, "没有可使用的计策。", true)
		return
	var available_tactics = battle.round_allied_tactic_ids if (turn.side == 0 and battle.active_turns != null) else battle.tactic_ids_for(turn.side, turn.index)
	if available_tactics.find(tactic.id) < 0:
		battle.log_message(result, turn, actor.name + " 尚未习得 " + tactic.name + "。", true)
		return
	var available: int = battle.allied_sp if turn.side == 0 else battle.enemy_points(turn.index)
	var error := BattleCasting.tactic_cast_error(battle, turn.side, tactic, available)
	if not error.is_empty():
		battle.log_message(result, turn, error, true)
		return
	if turn.side == 0 and (turn.command.target_index >= 0 or tactic.id == SanguowaiTactics.DOUBLE_STRIKE):
		error = BattleCasting.tactic_target_error(battle, tactic, turn.command.target_index)
		if not error.is_empty():
			battle.log_message(result, turn, error, true)
			return
	if turn.side == 0:
		battle.allied_sp -= tactic.sp_cost
		battle.allied_sp_spent += tactic.sp_cost
	else:
		if BattleEnemyAi.is_control(tactic.id):
			battle.last_enemy_control_round = battle.round_number
			battle.enemy_control_targets[turn.command.target_index] = battle.round_number
		if tactic.id == 0x1A:
			battle.last_enemy_assassination_round = battle.round_number
		elif tactic.category == 3:
			battle.last_enemy_heal_round = battle.round_number
	resolve_tactic_effect(battle, result, turn, actor, tactic)


static func resolve_tactic_effect(battle: BattleContext, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn, actor, tactic) -> void:
	battle.last_tactic_id = tactic.id
	turn.tactic_command_present = true
	# 选取阵营由光标和范围决定，恢复类属性只参与命中判定。
	var friendly: bool = tactic.cursor_attribute == 1 or tactic.scope_attribute == 1
	var target_side: int = turn.side if friendly else turn.side ^ 1
	var targets = battle.units(target_side)
	var group_cast: bool = SanguowaiTactics.group_selectable(tactic.sanguowai_id) and turn.command.target_index == BattleTypes.BattleCommand.ALL_TARGETS
	var all: bool = tactic.scope_attribute != 0 or group_cast
	turn.resolved_target_side = target_side
	turn.resolved_target_index = battle.first_living(targets) if (tactic.cursor_attribute == 0 or group_cast) else turn.command.target_index
	# 群体计策结算完最后一名目标后不再触发伏兵追击。
	if (tactic.cursor_attribute == 0 or group_cast) and all:
		battle.effects[turn.side].ambush.erase(turn.index)
	if tactic.id == FormationRules.BREAK_TACTIC_ID or tactic.id == FormationRules.IDENTIFY_TACTIC_ID:
		battle.apply_formation_tactic(result, turn, tactic, actor)
		return
	if tactic.sanguowai_id in [0x1F, 0x2A, 0x32] and tactic.cursor_attribute == 0:
		apply_sanguowai_side_tactic(battle, result, turn, tactic, actor)
		return
	if (tactic.id >= 0x10 and tactic.id <= 0x15) or tactic.id in [SanguowaiTactics.DISPEL, 0x1d, 0x1e]:
		side_tactic(battle, result, turn, tactic)
		return
	# 单体计策不顺延目标，出手前目标已离场也要扣费。
	var first: int = 0 if all else turn.command.target_index
	var revive: bool = tactic.sanguowai_id == 0x34
	if not all and (first < 0 or first >= targets.size() or targets[first].has_fled or targets[first].is_alive == revive):
		var reason := "目标已离场。"
		if first >= 0 and first < targets.size() and not targets[first].has_fled:
			reason = targets[first].name + ("已经复活。" if revive else "已经败退。")
		battle.log_message(result, turn, reason, true)
		return
	var end: int = targets.size() if all else first + 1
	var group_divisor := SanguowaiTactics.group_divisor(battle.living_unit_count(target_side)) if group_cast else 1
	if first < 0:
		return
	var first_event: int = result.events.size()
	for loop_index in range(first, end):
		if not actor.is_alive:
			break
		if targets[loop_index].has_fled or targets[loop_index].is_alive == revive:
			continue
		_resolve_target(battle, result, turn, actor, tactic, target_side, loop_index, group_cast, group_divisor)
	if group_cast and result.events.size() > first_event:
		# 保留逐目标的日志和结算顺序，演出按同一次施计播放。
		result.events[first_event].group_event_count = result.events.size() - first_event


## 策返只改变当前目标，后续目标仍从原阵营依次选取。
static func _resolve_target(battle: BattleContext, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn, actor, tactic, target_side: int, loop_index: int,
		group_cast: bool, group_divisor: int) -> void:
	var resolved_side: int = target_side
	var resolved_index: int = loop_index
	if target_side != turn.side and battle.effects[target_side].tactic_reflections.has(loop_index):
		battle.effects[target_side].tactic_reflections.erase(loop_index)
		BattleContext.source_notice(result, target_side, -1, "%s的策返计生效！\n%s被反弹给%s。" % [
			battle.units(target_side)[loop_index].name, tactic.name, actor.name])
		if group_cast:
			result.events.back().target_index = loop_index
		resolved_side = turn.side
		resolved_index = turn.index
	var target = battle.units(resolved_side)[resolved_index]
	turn.resolved_target_side = resolved_side
	turn.resolved_target_index = resolved_index
	if BattleCasting.tactic_immune(battle, target, tactic.id):
		battle.log_message(result, turn, tactic.name + " 未能奏效。", true)
		return
	if tactic.category < 3:
		if not battle.tactic_succeeds(turn, actor.intelligence, target.intelligence, tactic.id):
			battle.log_message(result, turn, tactic.name + " 未能奏效。", true)
			return
		var amount: int = SanguowaiTactics.elemental_damage(tactic, actor.intelligence, battle.next(16), group_divisor,
			battle.effects[turn.side].reduced_tactic_damage)
		apply_tactic_damage(battle, result, turn, tactic, actor, target, resolved_side, resolved_index, amount)
	elif tactic.category == 3:
		var heal := SanguowaiTactics.battle_healing(tactic, actor, group_divisor)
		heal = mini(target.max_soldiers - target.soldiers, heal)
		target.soldiers += heal
		if target.soldiers > 0:
			target.zero_soldier_alive = false
		var healed := "%s恢复%d兵。" % [target.name, heal] if heal > 0 else "%s兵力已满。" % target.name
		battle.record_effect(result, turn, target_side, loop_index, tactic.id, -heal, healed)
	elif tactic.id == SanguowaiTactics.DOUBLE_STRIKE:
		# 吞一的友方增益不进行智力对抗，也不占用会心判定。
		var boosted: Array = battle.effects[resolved_side].double_strike
		if not boosted.has(resolved_index):
			boosted.append(resolved_index)
		battle.record_effect(result, turn, resolved_side, resolved_index, tactic.id, 0,
			"%s的物理伤害翻倍，可与奋战叠加。" % target.name)
	elif tactic.id >= SanguowaiTactics.ID_OFFSET:
		apply_sanguowai_target_tactic(battle, result, turn, tactic, actor, target, resolved_side, resolved_index)
	elif battle.tactic_succeeds(turn, actor.intelligence, target.intelligence, tactic.id):
		if tactic.id == 0x16:
			target.suspicion_turns = 1
			battle.record_effect(result, turn, resolved_side, resolved_index, tactic.id, 0,
				target.name + "心生疑虑，暂时无法行动。")
		elif tactic.id == 0x17:
			target.confusion_turns = 1
			battle.record_effect(result, turn, resolved_side, resolved_index, tactic.id, 0,
				target.name + "陷入混乱，清醒前会攻击同袍。")
		elif tactic.id == 0x1a:
			if battle.next(2) != 0 or battle.next(256) >= actor.intelligence:
				battle.log_message(result, turn, "暗杀计未能奏效。", true)
			else:
				var old: int = target.soldiers
				target.soldiers = 0
				target.zero_soldier_alive = false
				battle.record_effect(result, turn, resolved_side, resolved_index, tactic.id, old, target.name + "遭到暗杀，部队败退。")
		elif tactic.id == 0x1c:
			# 伏兵先做一次全力攻击，回合调度器再结算追击。
			if not battle.effects[turn.side].ambush.has(turn.index):
				battle.effects[turn.side].ambush.append(turn.index)
			battle.log_message(result, turn, actor.name + " 使用 " + tactic.name + "。")
			BattlePhysical.attack(battle, result, turn, resolved_side, resolved_index,
					BattlePhysical.Modifier.BYPASS_IMMUNITY)
	else:
		battle.log_message(result, turn, tactic.name + " 未能奏效。", true)


static func apply_sanguowai_side_tactic(battle: BattleContext,
		result: BattleTypes.BattleRoundResult, turn: BattleContext.Turn, tactic, actor) -> void:
	var opponent_side: int = turn.side ^ 1
	var opponents = battle.units(opponent_side)
	var target: int = battle.first_living(opponents)
	var feigned_retreat: bool = tactic.sanguowai_id == 0x2A
	if tactic.recovery_attribute < 128 and (target < 0 or (feigned_retreat and not battle.is_fixed_battle) or \
			not battle.tactic_succeeds(turn, actor.intelligence, opponents[target].intelligence, tactic.id)):
		battle.log_message(result, turn, tactic.name + " 未能奏效。", true)
		return
	var effect: String
	var opponents_name := BattleTacticText.army(opponent_side)
	match tactic.sanguowai_id:
		0x1F:
			battle.effects[opponent_side].reduced_tactic_damage = true
			effect = opponents_name + "的伤害计策威力减半。"
		0x2A:
			battle.effects[opponent_side].feigned_retreat = true
			effect = opponents_name + "全军出城，失去城防和击柔保护。"
		0x32:
			battle.effects[turn.side].smoke_shield = true
			effect = BattleTacticText.army(turn.side) + "有烟幕掩护，更容易闪避普攻。"
		_:
			battle.log_message(result, turn, "此计策无法在战斗中施放。", true)
			return
	battle.record_effect(result, turn, turn.side, -1, tactic.id, 0, effect)


static func apply_sanguowai_target_tactic(battle: BattleContext,
		result: BattleTypes.BattleRoundResult, turn: BattleContext.Turn, tactic, actor, target,
		target_side: int, target_index: int) -> void:
	var source_id: int = tactic.sanguowai_id
	if source_id == 0x34:
		var restored := SanguowaiTactics.revival_soldiers(target.max_soldiers)
		target.soldiers += restored
		target.zero_soldier_alive = target.soldiers == 0
		battle.record_effect(result, turn, target_side, target_index, tactic.id, -restored,
			target.name + " 重新站起，恢复 " + str(restored) + " 兵。")
		return
	var additional_check: bool = tactic.id in BattleCasting.HALF_CHANCE_CONTROLS
	if tactic.id != SanguowaiTactics.REFLECT and ((additional_check and battle.next(2) != 0) or \
			not battle.tactic_succeeds(turn, actor.intelligence, target.intelligence, tactic.id)):
		battle.log_message(result, turn, tactic.name + " 未能奏效。", true)
		return
	var message: String = ""
	match source_id:
		0x26:
			if not battle.effects[target_side].defectors.has(target_index):
				battle.effects[target_side].defectors.append(target_index)
			message = target.name + "倒戈，解策前会一直攻击同袍。"
		0x27:
			if not battle.effects[target_side].bound_officers.has(target_index):
				battle.effects[target_side].bound_officers.append(target_index)
			message = target.name + "被缚，解策前无法行动。"
		0x29:
			if not battle.effects[target_side].taunted_officers.has(target_index):
				battle.effects[target_side].taunted_officers.append(target_index)
			message = target.name + "出城迎战，失去城防和击柔保护。"
		0x2E:
			if not battle.effects[target_side].tactic_reflections.has(target_index):
				battle.effects[target_side].tactic_reflections.append(target_index)
			message = target.name + "可反弹下一次对其施放的敌计。"
		0x2F:
			var trap_damage: int = SanguowaiTactics.trap_damage(target.soldiers, battle.effects[turn.side].reduced_tactic_damage)
			apply_tactic_damage(battle, result, turn, tactic, actor, target, target_side, target_index, trap_damage)
			return
		_:
			battle.log_message(result, turn, "此计策无法在战斗中施放。", true)
			return
	battle.record_effect(result, turn, target_side, target_index, tactic.id, 0, message)


static func adjusted_tactic_damage(battle: BattleContext, tactic, actor, target,
		target_side: int, damage: int) -> int:
	var forest_fire: bool = tactic.category == 0 and battle.battle_terrain == BattleBackdrop.BackdropTerrain.FOREST
	# 火水木石随施计者历练成长，按目标部队规模限制增幅。陷井仍取现有兵力比例。
	if tactic.category < 3 and tactic.power >= 600:
		var growth := clampi(actor.level - 30, 0, 69)
		damage = roundi(damage * (1.0 + minf(growth / 7.0, maxi(0, target.max_soldiers - 4000) / 9500.0)))
	var amount := BattleLoadout.tactic_damage(damage, actor, target, 130 if forest_fire else 100, battle.formation(target_side))
	return BattleRules.temper_burst(amount, target.max_soldiers) if tactic.id != SanguowaiTactics.TRAP else amount


static func apply_tactic_damage(battle: BattleContext, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn, tactic, actor, target, target_side: int, target_index: int,
		damage: int) -> void:
	var amount: int = mini(target.soldiers, adjusted_tactic_damage(battle, tactic, actor, target, target_side, damage))
	target.soldiers -= amount
	target.zero_soldier_alive = false
	battle.clear_damage_death_status(turn.side, target_index, target)
	battle.record_effect(result, turn, target_side, target_index, tactic.id, amount,
		"%s损失%d兵%s" % [target.name, amount, "。" if target.is_alive else "，部队败退。"])


static func _resolve_dispel(battle: BattleContext, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn, tactic, actor, target: int) -> void:
	# 己方解控永远先结算。只有对方确有增益才进行原本的智力对抗。
	var other: int = turn.side ^ 1
	var removed: PackedStringArray = battle.effects[turn.side].cleanse(battle.units(turn.side))
	var buffs: PackedStringArray = battle.effects[other].buff_names()
	var resisted: bool = not buffs.is_empty() and tactic.recovery_attribute < 128 and target >= 0 \
			and not battle.tactic_succeeds(turn, actor.intelligence, battle.units(other)[target].intelligence, tactic.id)
	if not resisted:
		battle.effects[other].clear_buffs()
	var failed := removed.is_empty() and (buffs.is_empty() or resisted)
	var outcome_text := "成功"
	if removed.is_empty() and buffs.is_empty():
		battle.log_message(result, turn, "%s使用解策计。\n双方均无可解除的效果。" % actor.name, true)
		return
	if resisted:
		outcome_text = "失败" if failed else "部分成功"
	var lines := PackedStringArray(["%s使用解策计，%s。" % [actor.name, outcome_text]])
	if not removed.is_empty():
		lines.append("%s解除了%s。" % [BattleTacticText.army(turn.side), "、".join(removed)])
	if not buffs.is_empty():
		lines.append("%s%s的%s。" % ["未能驱散" if resisted else "驱散了",
			BattleTacticText.army(other), "、".join(buffs)])
	battle.log_message(result, turn, "\n".join(lines), failed)


static func side_tactic(battle: BattleContext, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn, tactic) -> void:
	# Zero-cursor/zero-scope commands use B90F's first living
	# opponent, independently of the player's previous target.
	var target: int = battle.first_living(battle.units(turn.side ^ 1))
	turn.resolved_target_side = turn.side ^ 1
	turn.resolved_target_index = target
	var own = battle.effects[turn.side]
	var opponent = battle.effects[turn.side ^ 1]
	var actor = battle.units(turn.side)[turn.index]
	if tactic.id == SanguowaiTactics.DISPEL:
		_resolve_dispel(battle, result, turn, tactic, actor, target)
		return
	var check_hit: bool = tactic.recovery_attribute < 128 and target >= 0
	if check_hit and not battle.tactic_succeeds(turn, actor.intelligence, battle.units(turn.side ^ 1)[target].intelligence, tactic.id):
		battle.log_message(result, turn, tactic.name + " 未能奏效。", true)
		return
	var army := BattleTacticText.army(turn.side)
	var effect: String
	match tactic.id:
		SanguowaiTactics.GUARD:
			own.guard = true
			turn.resolved_target_side = turn.side
			turn.resolved_target_index = -1
			battle.record_effect(result, turn, turn.side, -1, tactic.id, 0, army + "受到的物理伤害减半。")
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
				battle.outcome = BattleTypes.BattleOutcome.ESCAPED
			else:
				for u in battle.enemies:
					u.has_fled = true
	battle.log_message(result, turn, "%s使用%s。\n%s" % [actor.name, tactic.name, effect])
