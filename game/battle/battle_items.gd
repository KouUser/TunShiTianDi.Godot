class_name BattleItems
extends RefCounted

## 道具消耗、谋略恢复和回合结束时的饰品效果。
static func use_item(battle: BattleEngine, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn) -> void:
	var actor = battle.units(turn.side)[turn.index]
	var id: int = turn.command.data_id
	if turn.side == 0 and battle.zuo_ci_stage > 0:
		var reason := ZuoCiTrial.item_error(battle.zuo_ci_stage, id)
		if not reason.is_empty():
			battle.log_message(result, turn, reason, true)
			return
	if not actor.inventory.has(id):
		battle.log_message(result, turn, "未持有该道具。", id == 0x30)
		return
	if id == SupplementalItems.CAMPING_TENT:
		battle.log_message(result, turn, "此道具只能在野外使用。", true)
		return
	if id == SupplementalItems.TACTICS_PILL:
		restore_strategy_with_item(battle, result, turn, actor)
		return
	if OfficerLoot.is_book(id):
		battle.use_loot_book(result, turn, actor, id)
		return
	if id == 0x19:
		var enemy_index: int = turn.command.target_index
		# 拒绝赠刀会保留道具，连续两次答应才能招募。
		if turn.side != 0 or enemy_index < 0 or enemy_index >= battle.enemies.size() or battle.enemies[enemy_index].id != 0xbc or not battle.enemies[enemy_index].is_alive:
			battle.log_message(result, turn, "七星刀在这里没有效果。")
			return
		if battle.next(256) >= 128:
			battle.log_message(result, turn, battle.rom_dialogue(0x115, "什么？那是……"), false, 0x115)
			return
		battle.interaction_turn = turn
		battle.pending_interaction = seven_star_interaction(battle, turn, enemy_index, BattleTypes.BattleInteractionStage.SEVEN_STAR_GIFT)
		return
	if (id >= 0x35 and id <= 0x38) or id == OfficerLoot.CRITICAL_STONE:
		if id != OfficerLoot.CRITICAL_STONE or battle.next(3) == 0:
			actor.consume_item(id)
		BattlePhysical.attack(battle, result, turn, turn.side ^ 1, turn.command.target_index,
				BattlePhysical.Modifier.CRITICAL)
		return
	var targets = battle.units(turn.side)
	var index: int = turn.command.target_index
	if index < 0 or index >= targets.size():
		battle.log_message(result, turn, "目标不存在。", id == 0x30)
		return
	var target = targets[index]
	var healing: int = 0
	turn.resolved_target_side = turn.side
	turn.resolved_target_index = index
	if id != 0x30 and ItemDetails.healing_amount(id) > 0 and target.is_alive:
		healing = ItemDetails.healing_amount(id)
	elif id == 0x30:
		if target.is_alive or target.has_fled:
			battle.log_message(result, turn, "该武将无法招魂。", true)
			return
		healing = ItemDetails.healing_amount(id)
	else:
		battle.log_message(result, turn, "此道具在战斗中没有效果。")
		return
	if ((id >= 0x31 and id <= 0x34) or OfficerLoot.is_healing_stone(id)) and battle.formation(turn.side) == FormationRules.FormationId.SILENCE and \
			battle.formation(turn.side ^ 1) != FormationRules.FormationId.SILENCE:
		@warning_ignore("integer_division")
		healing = (healing * 5 + 3) / 4
	healing = mini(target.max_soldiers - target.soldiers, healing)
	target.soldiers += healing
	# 即使兵力上限为零，复活仍会恢复存活标记。
	if id == 0x30:
		target.zero_soldier_alive = target.soldiers == 0
	elif target.soldiers > 0:
		target.zero_soldier_alive = false
	if not OfficerLoot.is_healing_stone(id) or battle.next(4) == 0:
		actor.consume_item(id)
	var message: String = target.name + "复活了。" if id == 0x30 else target.name + " 恢复 " + str(healing) + " 兵。"
	battle.record_effect(result, turn, turn.side, index, id, -healing, message)


static func restore_strategy_with_item(battle: BattleEngine,
		result: BattleTypes.BattleRoundResult, turn: BattleContext.Turn, actor) -> void:
	if turn.side != 0 or not battle.has_living_allied_strategist:
		battle.log_message(result, turn, "没有可用的军师。", true)
		return
	var restored: int = mini(SupplementalItems.STRATEGY_RESTORE_LIMIT, battle.allied_strategy_spent)
	if restored == 0:
		battle.log_message(result, turn, "计谋值已满。", true)
		return
	var previous_sp: int = battle.allied_sp
	battle.allied_sp_restored += restored
	battle.allied_sp = maxi(0, battle.allied_strategy_capacity - battle.allied_strategy_spent)
	actor.consume_item(SupplementalItems.TACTICS_PILL)
	var recovered: int = battle.allied_sp - previous_sp
	var message: String = "计谋值恢复 " + str(recovered) + " 点。" if recovered > 0 else "已补回 " + str(restored) + " 点，当前可用 0 点。"
	battle.record_effect(result, turn, turn.side, -1, SupplementalItems.TACTICS_PILL, 0, message)


static func recover_accessories(battle: BattleEngine, result: BattleTypes.BattleRoundResult) -> void:
	for side in 2:
		var army := battle.units(side)
		for index in army.size():
			var unit = army[index]
			var amount := 0
			if battle.pending_revival(unit):
				battle.revival_available.erase(unit)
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
			BattleEngine.source_notice(result, side, -1, "%s·%s，恢复%d兵。" % [unit.name, effect, amount])
			var event = result.events.back()
			event.target_side = side
			event.target_index = index
			event.amount = -amount
			event.has_target_life = true
			event.target_alive = true


static func seven_star_interaction(battle: BattleEngine, turn: BattleContext.Turn, target: int,
		stage: int) -> BattleTypes.BattleInteraction:
	var dialogue: int = 0x129 if stage == BattleTypes.BattleInteractionStage.SEVEN_STAR_GIFT else 0x12a
	var interaction = BattleTypes.BattleInteraction.new()
	interaction.stage = stage
	interaction.actor_index = turn.index
	interaction.target_index = target
	interaction.speaker_id = 0xbc
	interaction.dialogue_id = dialogue
	interaction.prompt = battle.rom_dialogue(dialogue, "能把七星刀给我吗？" if stage == BattleTypes.BattleInteractionStage.SEVEN_STAR_GIFT else "让我加入吧。")
	return interaction
