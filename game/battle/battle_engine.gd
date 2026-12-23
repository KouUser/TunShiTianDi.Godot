class_name BattleEngine
extends BattleContext

## 战斗对外入口，控制器和剧情可以继续使用原有指令与事件接口。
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


# [item:int, owner:BattleUnit|null]。
func roll_officer_loot() -> Array:
	return BattleOfficerLoot.roll_officer_loot(self)


func use_loot_book(result, turn, actor, id: int) -> void:
	BattleOfficerLoot.use_loot_book(self, result, turn, actor, id)


## 敌方每个出战位置对应一条指令。
func plan_enemy_round():
	return BattleEnemyAi.plan_enemy_round(self)


func advance_round(skip_allied_actions: bool = false) -> BattleTypes.BattleRoundResult:
	return BattleRounds.advance_round(self, skip_allied_actions)


func continue_round(result: BattleTypes.BattleRoundResult) -> BattleTypes.BattleRoundResult:
	return BattleRounds.continue_round(self, result)


func answer_interaction(yes: bool, can_recruit: bool = true) -> BattleTypes.BattleRoundResult:
	return BattleRounds.answer_interaction(self, yes, can_recruit)


func seven_star_interaction(turn: Turn, target: int, stage: int) -> BattleTypes.BattleInteraction:
	return BattleItems.seven_star_interaction(self, turn, target, stage)


func resolve(result: BattleTypes.BattleRoundResult, turn: Turn) -> void:
	BattleRounds.resolve(self, result, turn)


func initiative(unit, side: int, index: int) -> int:
	return BattleRounds.initiative(self, unit, side, index)


func attack(result: BattleTypes.BattleRoundResult, turn: Turn, target_side: int,
		target_index: int, force_critical: bool, ambush: bool = false, single_strike: bool = false,
		ignore_physical_immunity: bool = false, declaration_dialogue_id: int = -1) -> void:
	var modifiers := 0
	if force_critical:
		modifiers |= BattlePhysical.Modifier.CRITICAL
	if ambush:
		modifiers |= BattlePhysical.Modifier.AMBUSH
	if single_strike:
		modifiers |= BattlePhysical.Modifier.SINGLE_STRIKE
	if ignore_physical_immunity:
		modifiers |= BattlePhysical.Modifier.BYPASS_IMMUNITY
	BattlePhysical.attack(self, result, turn, target_side, target_index, modifiers, declaration_dialogue_id)


static func castle_factor(battle_id: int) -> int:
	return BattlePhysical.castle_factor(battle_id)


func tactic_cast_error(side: int, tactic, points: int) -> String:
	return BattleCasting.tactic_cast_error(self, side, tactic, points)


func enemy_bind_immune(unit) -> bool:
	return BattleCasting.enemy_bind_immune(self, unit)


func tactic_target_error(tactic, index: int) -> String:
	return BattleCasting.tactic_target_error(self, tactic, index)


func tactic_probability(side: int, actor, target, tactic) -> float:
	return BattleCasting.tactic_probability(self, side, actor, target, tactic)


func use_tactic(result: BattleTypes.BattleRoundResult, turn: Turn) -> void:
	BattleTacticResolution.use_tactic(self, result, turn)


func wood_stone_blocked(source: int, side: int) -> bool:
	return BattleCasting.wood_stone_blocked(self, source, side)


func resolve_tactic_effect(result: BattleTypes.BattleRoundResult, turn: Turn, actor, tactic) -> void:
	BattleTacticResolution.resolve_tactic_effect(self, result, turn, actor, tactic)


func adjusted_tactic_damage(tactic, actor, target, target_side: int, damage: int) -> int:
	return BattleTacticResolution.adjusted_tactic_damage(self, tactic, actor, target, target_side, damage)


func apply_tactic_damage(result: BattleTypes.BattleRoundResult, turn: Turn, tactic, actor,
		target, target_side: int, target_index: int, damage: int) -> void:
	BattleTacticResolution.apply_tactic_damage(self, result, turn, tactic, actor, target, target_side, target_index, damage)


func use_item(result: BattleTypes.BattleRoundResult, turn: Turn) -> void:
	BattleItems.use_item(self, result, turn)


func recover_accessories(result: BattleTypes.BattleRoundResult) -> void:
	BattleItems.recover_accessories(self, result)


func experience_reward() -> int:
	return BattleRewards.experience_reward(self)


func gold_reward() -> int:
	return BattleRewards.gold_reward(self)


func food_reward() -> int:
	return BattleRewards.food_reward(self)
