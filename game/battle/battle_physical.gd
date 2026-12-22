class_name BattlePhysical
extends RefCounted

## 物理攻击、追击与城防。多段攻击逐次结算，按实际出手顺序消耗随机数。
enum Modifier { CRITICAL = 1, AMBUSH = 2, SINGLE_STRIKE = 4, BYPASS_IMMUNITY = 8 }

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


static func attack(battle: BattleContext, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn, target_side: int, target_index: int, modifiers: int = 0,
		declaration_dialogue_id: int = -1) -> void:
	if turn.side == 0 and battle.zuo_ci_stage == ZuoCiTrial.NO_ATTACK:
		battle.log_message(result, turn, ZuoCiTrial.ATTACK_BAN, true)
		return
	var actor = battle.units(turn.side)[turn.index]
	var targets = battle.units(target_side)
	turn.resolved_target_side = target_side
	turn.resolved_target_index = target_index
	# 免击先于目标顺延判定，战报仍使用原来的目标名。
	if (modifiers & Modifier.BYPASS_IMMUNITY) == 0 and battle.effects[turn.side ^ 1].physical_immunity > 0:
		var blocked_name: String = targets[target_index].name if target_index >= 0 and target_index < targets.size() else "目标"
		battle.log_message(result, turn, "免击计护住了" + blocked_name + "，攻击无效。", true)
		return
	target_index = battle.valid_target(targets, target_index)
	if target_index < 0:
		return
	var source_formation: int = battle.formation(turn.side)
	var counter: bool = target_side != turn.side and FormationRules.white_horse_counter(source_formation, battle.formation(target_side))
	var double_hit: bool = actor.strikes_twice or counter
	var strikes := 2 if double_hit and (modifiers & Modifier.SINGLE_STRIKE) == 0 else 1
	for strike in strikes:
		if not actor.is_alive:
			break
		if strike > 0:
			target_index = battle.valid_target(targets, target_index)
			if target_index < 0:
				break
		turn.resolved_target_index = target_index
		_resolve_strike(battle, result, turn, modifiers, declaration_dialogue_id, strike, source_formation)


static func _resolve_strike(battle: BattleContext, result: BattleTypes.BattleRoundResult,
		turn: BattleContext.Turn, modifiers: int, dialogue: int, strike: int, source_formation: int) -> void:
	var actor = battle.units(turn.side)[turn.index]
	var target_side := turn.resolved_target_side
	var target_index := turn.resolved_target_index
	var target = battle.units(target_side)[target_index]
	var force_critical := (modifiers & Modifier.CRITICAL) != 0
	var ambush := (modifiers & Modifier.AMBUSH) != 0
	var gate: int = battle.resolve_physical_gate(turn.side, target_side, target_index)
	# 双击的第二击即使换了目标、落空或被阵门挡住，也属于同一次出列。
	var event = BattleTypes.BattleEvent.new()
	event.kind = BattleTypes.BattleActionKind.ATTACK
	event.side = turn.side
	event.actor_index = turn.index
	event.continues_strike = strike > 0
	event.attack_declaration_dialogue_id = dialogue
	if target_side == turn.side:
		event.forced_attack_tactic = 0x17 if turn.confused_action else 0x66
	var recipient_side: int = turn.side if gate > 0 else target_side
	var recipient_index: int = turn.index if gate > 0 else target_index
	event.target_side = recipient_side
	event.target_index = recipient_index
	if gate < 0:
		event.physical_gate_blocked = true
		result.events.append(event)
		return
	if gate > 0:
		target = actor
	var recipient_formation: int = battle.formation(recipient_side)
	var miss := BattleRules.physical_miss_odds(battle.effects[recipient_side].smoke_shield, recipient_formation)
	if not force_critical and battle.next(miss.y) < miss.x:
		event.failed = true
		actor.critical_streak = 0
		event.physical_miss = true
		event.text = actor.name + " 的攻击未击中。"
		result.logs.append(event.text)
		result.events.append(event)
		return
	# 装备只影响命中后的奋战判定，不享受会心丹的必中效果。
	var odds := BattleRules.critical_odds(actor, source_formation)
	var critical: bool = force_critical or battle.next(odds.y) >= odds.y - odds.x
	var defense := battle.effects[recipient_side]
	var left_protection := defense.feigned_retreat or defense.taunted_officers.has(recipient_index)
	var siege := turn.side == 0 and recipient_side == 1 and battle.is_fixed_battle and gate == 0
	var castle_protected := siege and not left_protection
	var castle: int = FormationRules.castle_multiplier(source_formation, recipient_formation,
		turn.index, castle_factor(battle.fixed_battle_id)) if castle_protected else 256
	var guard: bool = battle.effects[recipient_side].guard and (not battle.is_fixed_battle or not left_protection)
	var formation_attack := FormationRules.attack_multiplier(source_formation, recipient_formation, turn.index, true)
	var amount: int = BattleRules.physical_damage(actor, target, battle.next(16), critical, castle,
		guard, battle.effects[turn.side].double_strike.has(turn.index), ambush,
		battle.effects[turn.side].infiltrate and siege,
		formation_attack,
		FormationRules.defense_multiplier(recipient_formation, source_formation, recipient_index, true),
		FormationRules.attack_terrain_multiplier(source_formation, recipient_formation, battle.formation_flat_terrain),
		FormationRules.defense_terrain_multiplier(recipient_formation, source_formation, battle.formation_flat_terrain),
		battle.battle_terrain)
	actor.critical_streak = actor.critical_streak + 1 if critical else 0
	if target.accessory == OfficerLoot.BROCADE_BRACER:
		amount = roundi(amount * 0.95)
	amount = mini(target.soldiers, amount)
	target.soldiers -= amount
	# 伤害结算也会清除零兵存活标记，即使可见损失为零。
	target.zero_soldier_alive = false
	battle.clear_damage_death_status(turn.side, recipient_index, target)
	event.amount = amount
	event.critical = critical
	event.has_target_life = true
	event.target_alive = target.is_alive
	event.text = actor.name + " 攻击 " + target.name + "，损失 " + str(amount) + " 兵" + ("！" if critical else "。")
	result.events.append(event)
	result.logs.append(event.text)
	if not target.is_alive:
		result.logs.append(target.name + " 部队溃散。")
