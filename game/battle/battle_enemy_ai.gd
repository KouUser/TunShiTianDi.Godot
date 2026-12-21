#
# - 全部成员转 static func，首参 engine = BattleEngine 实例；engine 形参不写
#   CanCommandOfficer/EnemyPoints/FirstLiving/Formation/FormationTurns/
#   FormationGateKnown/FormationGateCandidates/FormationError/TacticFormationError/
#   battle_engine.gd 转发 `BattleEnemyAi.PlanEnemyRound(self)` 零改动。
#
#    的逐字段原位改写（ConsiderEnemyOption），调用侧看到的更新与 ref 等价；
#    的赋值拷贝站点）。
# 2. HashSet<(int tacticId, int target)>（ValueTuple 值相等）→ Dictionary，
#    一样仅取成员、顺序无关）；Contains → has()。
# 3. HashSet<int> ReservedSideTactics/ReservedControls → Array + has 前置
#    顺序无关）。
#    三处调用逐一核对：ChooseEnemyAction/ScoreOpponentTactic 弃 expected（[0]），
#    ReserveEnemyAction 取 projected（[1]）。expected 赋值点逐字（含 Bagua 分支
#    expected = amount * landed 在 return 前、早退分支保持 0）。
#    uint 算术（int64 求和 ≡ int32+uint 回绕后的 mod 2^32；key*0x7FEB352D、
#    移位、%5 全在 32 位非负域，无 int32 符号歧义）。engine.randomState 恒
#    32 位非负（battle_engine 头注 1）。两处均只读不 Next()，不消耗 RNG
#    （源注释"without advancing combat RNG"）。
# 6. int 乘法域：`raw * attacks * AttackMultiplier / 256.0`（EstimateEnemyAttack）
#    int→float 自动转换（ScoreFormation vulnerability/Mathf.Minf(1.1, weapon) 等
#    逐点核对，无整除混入：`/256.0 /16.0 /25.0 /19.0 /22.0 /18.0 /8.0 /512.0
#    /40.0 /3.0` 全为浮点除）。
# 8. enum：BattleActionKind/FormationId 走 BattleTypes./FormationRules. 限定
#    `for candidate = Scatter; candidate <= Bagua; candidate++` → range(0, 9+1)。
# 9. switch → match（多值分支 `0x23, 0x26, 0x27, 0x29, 0x2A`；default → `_`）；
#    `??` → null 三目；`Array.Empty<int>()` → []；`t?.Length ?? 0` → 三目 size()；
#    （target/score/…）全部更名（attackScore/sideScore/targetScore/groupScore/
#    score2 等），语义不变。
# 10. 三元/布尔：`&& || !` → and/or not；`? :` → 三目（数值分支保持 float 常量
#    5.0/0.5 等，Score 成员 float）。
# 11. List.Sort 比较器（plan.Formation 冻结 + 平手按索引升序，全序）→
#    一致）；实际每个下标必被写（未入 order → Defend），无 null 残留。

extends RefCounted
class_name BattleEnemyAi

const _UINT32_MASK: int = 0xFFFFFFFF


class EnemyRoundPlan extends RefCounted:
	var player_sp: int = 0
	var player_hp: Array = []
	var enemy_hp: Array = []
	var reserved_side_tactics: Array = []  # HashSet<int>（头注 3）
	var reserved_target_tactics: Dictionary = {}  # HashSet<(int,int)>（头注 2）
	var reserved_controls: Array = []
	var formation_queued: bool = false
	var focus: int = -1
	var volley_planned := false
	var healing_planned := false
	var protection_planned := false
	var formation: int = 0  # FormationId

	func _init(battle) -> void:
		player_sp = battle.allied_sp
		formation = battle.formation(1)
		for i in range(battle.allies.size()):
			player_hp.append(float(battle.allies[i].soldiers))
		for i in range(battle.enemies.size()):
			enemy_hp.append(float(battle.enemies[i].soldiers))


class EnemyOption extends RefCounted:
	var kind: int = 0  # BattleActionKind
	var target: int = 0
	var id: int = 0
	var score: float = 0.0

	func _init(kind_: int = 0, target_: int = 0, id_: int = 0, score_: float = 0.0) -> void:
		kind = kind_
		target = target_
		id = id_
		score = score_


# HashSet<(int,int)> 键（头注 2）。
static func _target_key(id: int, target: int) -> String:
	return str(id) + ":" + str(target)


static func _add_unique(items: Array, item) -> void:
	if not items.has(item):
		items.append(item)


static func plan_enemy_round(engine):
	var commands: Array = []
	commands.resize(engine.enemies.size())
	var plan = EnemyRoundPlan.new(engine)
	var order: Array = []
	for i in range(engine.enemies.size()):
		var unit = engine.enemies[i]
		if engine.can_command_officer(1, i) and unit.suspicion_turns == 0 and unit.confusion_turns == 0:
			order.append(i)
		else:
			commands[i] = BattleTypes.BattleCommand.defend()
	order.sort_custom(_compare_order_by_formation.bind(plan.formation, engine.enemies, engine.formation_flat_terrain))
	# Forecast commitments from our own preceding choices. Player
	# commands, final initiative rolls and unrevealed gates are unknown.
	for index in order:
		var chosen = choose_enemy_action(engine, index, plan)
		if chosen.kind == BattleTypes.BattleActionKind.FORMATION:
			commands[index] = BattleTypes.BattleCommand.change_formation(chosen.id, chosen.target)
		else:
			commands[index] = BattleTypes.BattleCommand.new(chosen.kind, chosen.target, chosen.id)
		reserve_enemy_action(engine, index, chosen, plan)
	return commands


static func _compare_order_by_formation(a: int, b: int, formation: int, enemies: Array, flat: bool) -> bool:
	var speed_a: int = FormationRules.speed(formation, a, enemies[a].agility, flat)
	var speed_b: int = FormationRules.speed(formation, b, enemies[b].agility, flat)
	if speed_a != speed_b:
		return speed_a > speed_b
	return a < b


## 先手友军可能已击溃目标、完成招魂或补满兵力。仅在原目标失效时重选，
## 不预读我方指令，也不躲避本回合刚布下的策返。
static func recheck_target(engine, index: int, command):
	var tactic = engine.database.tactic(command.data_id)
	if tactic == null or tactic.cursor_attribute == 0 or command.target_index < 0:
		return command
	var units = engine.enemies if tactic.cursor_attribute == 1 else engine.allies
	var target = units[command.target_index]
	if tactic.id == SanguowaiTactics.REVIVAL:
		if not target.is_alive and not target.has_fled:
			return command
	elif target.is_alive and (tactic.category != 3 or target.soldiers < target.max_soldiers):
		return command
	var plan := EnemyRoundPlan.new(engine)
	# 保留原计策的分工，找不到合适的目标时改用普攻或防御。
	var replacement := choose_enemy_action(engine, index, plan, tactic.id)
	return BattleTypes.BattleCommand.new(replacement.kind, replacement.target, replacement.id)


static func choose_enemy_action(engine, index: int, plan, retry_id := -1) -> EnemyOption:
	var actor = engine.enemies[index]
	var own_health: float = actor.soldiers / float(maxi(1, actor.max_soldiers))
	var best = EnemyOption.new(BattleTypes.BattleActionKind.DEFEND, 0, 0, 5.0 if own_health < 0.25 else 0.5)
	for target in range(engine.allies.size()):
		if not engine.allies[target].is_alive:
			continue
		var attack_score: float = estimate_enemy_attack(engine, index, target, plan, false)[0]
		consider_enemy_option(engine, best, index, BattleTypes.BattleActionKind.ATTACK, target, 0, attack_score)
	if engine.database != null:
		for tactic_id in (actor.tactic_ids if actor.tactic_ids != null else []):
			if retry_id >= 0 and tactic_id != retry_id:
				continue
			var tactic = engine.database.tactic(tactic_id)
			if tactic == null or not engine.tactic_cast_error(1, tactic, engine.enemy_points(index)).is_empty() \
					or FormationRules.blocks_tactic(plan.formation, engine.formation(0), tactic_id):
				continue
			# 前三章敌军可能先解锁高一阶水火计，限制同轮连续轰击，给玩家留出救援行动。
			if engine.chapter <= 3 and plan.volley_planned and tactic.category < 3:
				continue
			# 只用原有招式权重比较收益，不再为敌军预扣或节省谋略点。
			var cost: float = tactic.sp_cost * 0.26
			var role: float = 1.25 if actor.intelligence >= actor.strength else 1.0
			if tactic.cursor_attribute == 0:
				var side_score = score_side_tactic(engine, index, tactic, plan)
				if side_score > 0:
					consider_enemy_option(engine, best, index, BattleTypes.BattleActionKind.TACTIC, 0, tactic_id, side_score * role - cost)
				continue
			var friendly: bool = tactic.cursor_attribute == 1
			var count: int = engine.enemies.size() if friendly else engine.allies.size()
			for target2 in range(count):
				var target_score = score_friendly_tactic(engine, index, target2, tactic, plan) if friendly \
					else score_opponent_tactic(engine, index, target2, tactic, plan)
				if target_score > 0:
					consider_enemy_option(engine, best, index, BattleTypes.BattleActionKind.TACTIC, target2, tactic_id, target_score * role - cost)
			if SanguowaiTactics.group_selectable(tactic.sanguowai_id) and alive_count(engine.enemies if friendly else engine.allies) > 1:
				var group_score = score_group_healing(engine, actor, tactic, plan) if friendly \
					else score_damage_tactic(engine, index, BattleTypes.BattleCommand.ALL_TARGETS, tactic, plan)
				consider_enemy_option(engine, best, index, BattleTypes.BattleActionKind.TACTIC, BattleTypes.BattleCommand.ALL_TARGETS, tactic_id, group_score * role - cost)
	if retry_id < 0 and not plan.formation_queued:
		consider_enemy_formation(engine, best, index, plan)
	return best


static func consider_enemy_option(engine, best: EnemyOption, actor: int, kind: int, target: int, id: int, score: float) -> void:
	if score <= 0:
		return
	# Stable, small tactical variation without advancing combat RNG.
	var key: int = (engine.random_state ^ ((engine.round_number * 173 + actor * 241 + kind * 67 + id * 1021 + target * 659) & _UINT32_MASK)) & _UINT32_MASK
	key ^= key >> 16
	key = (key * 0x7FEB352D) & _UINT32_MASK
	var jittered: float = score + (key & 15) * 0.07
	# 强制奇袭时玩家没有指令回合。允许敌人在相近的选择间变招，避免一件
	# 饰品改变血量排序后，每次重试都把同一个人打倒。沿用本场种子。
	if engine.round_number == 1 and BattleOpeningRules.forces_enemy_surprise(engine.fixed_battle_id):
		jittered *= 0.74 + 0.52 * float((key >> 16) & 255) / 255.0
	if jittered > best.score:
		best.kind = kind
		best.target = target
		best.id = id
		best.score = jittered


static func alive_count(units: Array) -> int:
	var count: int = 0
	for unit in units:
		if unit.is_alive:
			count += 1
	return count


## 守军预先布阵优先保留关卡特色。没有指定阵型或遇到克制时，按双方队伍选阵。
static func opening_formation(engine, preferred: int) -> int:
	var opponent: int = engine.formation(0)
	var best: int = FormationRules.FormationId.SCATTER
	var best_score := -INF
	for candidate in FormationRules.MENU_ORDER:
		if candidate == FormationRules.FormationId.SCATTER or FormationRules.white_horse_counter(opponent, candidate):
			continue
		if not engine.knows_formation(1, candidate):
			continue
		if candidate == preferred:
			return candidate
		var score := score_formation(engine, candidate)
		if score > best_score:
			best = candidate
			best_score = score
	return best


static func consider_enemy_formation(engine, best: EnemyOption, actor: int, plan: EnemyRoundPlan) -> void:
	var current: int = engine.formation(1)
	var opponent: int = engine.formation(0)
	if engine.enemies[actor].intelligence < SanguowaiTactics.ENEMY_FORMATION_INT[1]:
		return
	var recover := current == FormationRules.FormationId.SCATTER or FormationRules.white_horse_counter(opponent, current)
	var standing: float = score_formation(engine, current)
	var minimum_improvement: float = 4.0 if recover else 11.0
	for candidate in range(FormationRules.FormationId.SCATTER, FormationRules.FormationId.BAGUA + 1):
		if FormationRules.white_horse_counter(opponent, candidate):
			continue
		var cost: int = FormationRules.cost(candidate)
		if engine.formation_error(1, actor, candidate) != null:
			continue
		var improvement: float = score_formation(engine, candidate) - standing
		if recover and candidate != FormationRules.FormationId.SCATTER:
			# 重整会影响全队数回合，不能只与单次普攻的伤害比。
			improvement += 28.0
		if improvement < minimum_improvement:
			continue
		# Avoid switching into a stance that would cancel our own
		# already planned elemental or support commands.
		var incompatible: bool = false
		for side_id in plan.reserved_side_tactics:
			if FormationRules.blocks_tactic(candidate, opponent, side_id):
				incompatible = true
				break
		if incompatible:
			continue
		for reserved_id in plan.reserved_target_tactics.values():
			if FormationRules.blocks_tactic(candidate, opponent, reserved_id):
				incompatible = true
				break
		if incompatible:
			continue
		var gate: int = ((engine.random_state ^ ((engine.round_number * 29 + actor * 43) & _UINT32_MASK)) & _UINT32_MASK) % 5 if candidate == FormationRules.FormationId.BAGUA else -1
		var score: float = 4 + improvement - cost * 0.15
		consider_enemy_option(engine, best, actor, BattleTypes.BattleActionKind.FORMATION, gate, candidate, score)


static func score_formation(engine, id: int) -> float:
	var opposition: int = engine.formation(0)
	var physical: float = player_physical_pressure(engine)
	var tactics: float = player_tactic_pressure(engine)
	var score: float = 0.0
	for index in range(engine.enemies.size()):
		var unit = engine.enemies[index]
		if not engine.can_command_officer(1, index):
			continue
		var weapon: float = unit.attack / 100.0 * unit.soldiers / maxi(1, unit.max_soldiers)
		var attack_weight: float = (0.45 + minf(1.1, weapon)) * (1 if unit.strength >= unit.intelligence else 0.35)
		var vulnerability: float = 1.25 if unit.soldiers < unit.max_soldiers * 0.45 else 1.0
		score += (FormationRules.attack_multiplier(id, opposition, index, engine.formation_flat_terrain) / 256.0 - 1) * attack_weight * 11
		score += (1 - FormationRules.defense_multiplier(id, opposition, index, engine.formation_flat_terrain) / 256.0) * physical * vulnerability * 12
		score += (FormationRules.speed(id, index, unit.agility, engine.formation_flat_terrain) - unit.agility) * 0.09
	# 计策易伤与附近有没有水无关，按白马、背水各自多承受的伤害估算。
	var extra_damage := FormationRules.incoming_tactic_multiplier(id) / 256.0 - 1.0
	if extra_damage > 0.0 and player_knows_damage(engine):
		score -= tactics * 27 * extra_damage
	match id:
		FormationRules.FormationId.WHITE_HORSE:
			if opposition == FormationRules.FormationId.SQUARE:
				score += 32
		FormationRules.FormationId.FISH:
			score += tactics * 28
		FormationRules.FormationId.ARROW:
			score += 7 * enemy_tactic_pressure(engine)
		FormationRules.FormationId.BACKWATER:
			if alive_count(engine.allies) <= 3:
				score += 14
		FormationRules.FormationId.SILENCE:
			if opposition != FormationRules.FormationId.SILENCE:
				score += 10 * physical - 11 * enemy_tactic_pressure(engine)
		# Unidentified Bagua stops four of five ordinary attack
		# destinations and can redirect one. Its leverage falls as
		# the player actually learns which gates are live.
		FormationRules.FormationId.BAGUA:
			score += (24 if (id == engine.formation(1) and engine.formation_gate_known(0)) else 59) * physical + 23 * tactics
	if id == engine.formation(1) and engine.formation_turns(1) == 1:
		score *= 0.65
	return score


static func estimate_enemy_attack(engine, actor_index: int, target_index: int, plan: EnemyRoundPlan, ambush: bool) -> Array:
	var expected: float = 0.0
	if plan.player_hp[target_index] <= 0 and not engine.allies[target_index].zero_soldier_alive:
		return [0.0, 0.0]
	if not ambush and engine.effects[0].physical_immunity > 0:
		return [0.0, expected]
	var actor = engine.enemies[actor_index]
	var target = engine.allies[target_index]
	var protected_guard: bool = engine.effects[0].guard and not engine.effects[0].feigned_retreat \
		and not engine.effects[0].taunted_officers.has(target_index)
	var odds := BattleRules.critical_odds(actor, plan.formation)
	var opposing: int = engine.formation(0)
	var raw: int = BattleRules.physical_damage(actor, target, 7, odds.x == odds.y, 256, protected_guard,
		engine.effects[1].double_strike.has(actor_index), false, false, 256, 256, 256, 256,
		engine.battle_terrain)
	var attacks: int = 2 if (actor.strikes_twice or plan.formation == FormationRules.FormationId.WHITE_HORSE and opposing == FormationRules.FormationId.SQUARE) else 1
	var amount: float = raw * attacks * FormationRules.attack_multiplier(plan.formation, opposing, actor_index, engine.formation_flat_terrain) / 256.0 \
		* FormationRules.defense_multiplier(opposing, plan.formation, target_index, engine.formation_flat_terrain) / 256
	if ambush:
		amount *= 1.5
	if target.accessory == OfficerLoot.BROCADE_BRACER:
		amount *= 0.95
	var miss := BattleRules.physical_miss_odds(engine.effects[0].smoke_shield, opposing)
	var chance := 1.0 - float(miss.x) / miss.y
	var priority := target_priority(engine, target_index, plan)
	if opposing == FormationRules.FormationId.BAGUA:
		var mask: int = engine.formation_gate_candidates(1)
		var candidate_gates: int = 0
		for gate in range(5):
			if (mask & (1 << gate)) != 0:
				candidate_gates += 1
		if candidate_gates == 0:
			return [0.0, expected]
		var landed: float = chance / candidate_gates if (mask & (1 << target_index)) != 0 else 0.0
		var reflected: float = chance / candidate_gates if (mask & (1 << ((target_index + 4) % 5))) != 0 else 0.0
		expected = amount * landed
		return [damage_value(target, plan.player_hp[target_index], amount, landed) * priority - damage_value(actor, plan.enemy_hp[actor_index], amount, reflected) * 0.9, expected]
	expected = amount * chance
	return [damage_value(target, plan.player_hp[target_index], amount, chance) * priority, expected]


static func damage_value(target, remaining: float, damage: float, chance: float) -> float:
	if chance <= 0 or damage <= 0:
		return 0.0
	if remaining <= 0:
		return (13 * chance) if target.zero_soldier_alive else (0.1 * chance)
	var value: float = minf(remaining, damage) * 83 / maxi(1, target.max_soldiers)
	# Removing an action is worth more than merely lowering a number.
	if damage >= remaining:
		value += 24 + maxi(target.strength, target.intelligence) / 25.0
	return value * chance


static func is_control(id: int) -> bool:
	return id in [0x16, 0x17, 0x66, 0x67, 0x1A]


## 集中打击仍能行动的威胁，预计击溃后转火。只使用公开战况，不读取玩家待执行指令。
static func target_priority(engine, index: int, plan: EnemyRoundPlan) -> float:
	var unit = engine.allies[index]
	var scale := 1.0
	if engine.chapter >= 4 and unit.id == engine.allied_strategist_id and plan.player_sp > 0:
		scale += 0.28
	if unit.strikes_twice and engine.chapter >= 4:
		scale += 0.15
	if OfficerLoot.TACTIC_DAMAGE_BONUSES.has(unit.accessory) and plan.player_sp > 0:
		scale += 0.12
	if unit.accessory == OfficerLoot.QINGNANG_BOOK and engine.revival_available.has(unit):
		scale *= 0.85
	if plan.focus == index and engine.chapter >= 4:
		scale += 0.24
	if not engine.can_command_officer(0, index):
		scale *= 0.25
	elif plan.reserved_controls.has(index) or unit.suspicion_turns > 0 or unit.confusion_turns > 0:
		scale *= 0.55
	return scale


static func player_physical_pressure(engine) -> float:
	var value: float = 0.0
	var count: int = 0
	for unit in engine.allies:
		if not unit.is_alive:
			continue
		value += 1.0 if unit.strength >= unit.intelligence else 0.5
		count += 1
	return 0.0 if count == 0 else value / count


static func player_tactic_pressure(engine) -> float:
	if engine.allied_sp <= 0 or engine.allied_tactic_ids == null or engine.allied_tactic_ids.size() == 0:
		return 0.0
	var best := 0
	for i in engine.allies.size():
		if engine.can_command_officer(0, i):
			best = maxi(best, engine.allies[i].intelligence)
	return minf(1.0, engine.allied_sp / 24.0) * minf(1.0, (1.0 - player_physical_pressure(engine)) + best / 440.0)


static func enemy_tactic_pressure(engine) -> float:
	var casters: int = 0
	for unit in engine.enemies:
		if unit.is_alive and unit.intelligence >= unit.strength and (0 if unit.tactic_ids == null else unit.tactic_ids.size()) > 0:
			casters += 1
	return minf(1.0, casters / 3.0)


static func score_side_tactic(engine, actor_index: int, tactic, plan: EnemyRoundPlan) -> float:
	if tactic.id > 0x0F and plan.reserved_side_tactics.has(tactic.id):
		return 0.0
	var actor = engine.enemies[actor_index]
	var own = engine.effects[1]
	var player = engine.effects[0]
	var physical: float = player_physical_pressure(engine)
	var magic: float = player_tactic_pressure(engine)
	var first: int = engine.first_living(engine.allies)
	if first < 0:
		return 0.0
	var chance: float = engine.tactic_probability(1, actor, engine.allies[first], tactic)
	if tactic.id == SanguowaiTactics.DISPEL_FORMATION:
		var opposing: int = engine.formation(0)
		if opposing == FormationRules.FormationId.SCATTER or engine.formation_turns(0) == 1:
			return 0.0
		var urgency := 96.0 if opposing == FormationRules.FormationId.BAGUA and not engine.formation_gate_known(1) else 48.0
		return urgency * chance
	if tactic.id == SanguowaiTactics.IDENTIFY_FORMATION:
		return (14 + (1 - enemy_tactic_pressure(engine)) * 16) if (engine.formation(0) == FormationRules.FormationId.BAGUA \
			and not engine.formation_gate_known(1) and not plan.reserved_side_tactics.has(SanguowaiTactics.DISPEL_FORMATION)) else 0.0
	if tactic.id in [SanguowaiTactics.GUARD, 0x13, 0x14, 0x5F, 0x72] and plan.protection_planned:
		return 0.0
	if tactic.id >= SanguowaiTactics.ID_OFFSET:
		match tactic.sanguowai_id:
			0x1F:
				if player.reduced_tactic_damage or player.tactic_immunity > 0:
					return 0.0
				if not player_knows_damage(engine):
					return 0.0
				return magic * 43 * chance
			0x2A:
				return 39 * chance if (engine.is_fixed_battle and player.guard and not player.feigned_retreat) else 0.0
			0x32:
				if own.smoke_shield or own.physical_immunity > 0 or plan.formation == FormationRules.FormationId.SILENCE:
					return 0.0
				return physical * 36 * chance
			_:
				return 0.0
	match tactic.id:
		SanguowaiTactics.GUARD:
			return (15 + physical * 15) if (not own.guard and not own.feigned_retreat and own.physical_immunity == 0) else 0.0
		0x11:
			return (magic * 24) if (not own.fire_protection and player_knows_damage(engine, 1, 5)) else 0.0
		0x12:
			return (magic * 27) if (engine.water_nearby and not own.water_protection and player_knows_damage(engine, 6, 10)) else 0.0
		0x13:
			return magic * 47 * chance if player.tactic_immunity == 0 and plan.player_sp > 0 else 0.0
		0x14:
			var urgency := 48 if engine.enemies.any(func(u): return u.is_alive and u.soldiers < u.max_soldiers * 0.25) else 34
			return physical * urgency * chance if own.physical_immunity == 0 else 0.0
		SanguowaiTactics.DISPEL:
			# 解己方异常必成，只有驱散对方增益的收益受命中率影响。
			var cleanse: int = own.bound_officers.size() * 56 + own.defectors.size() * 68 + mini(1, own.tactic_immunity) * 82
			cleanse += 26 if own.reduced_tactic_damage or own.feigned_retreat else 0
			cleanse += 12 * own.taunted_officers.size()
			for unit in engine.enemies:
				if unit.is_alive and (unit.suspicion_turns > 0 or unit.confusion_turns > 0):
					cleanse += 42
			var dispel: int = mini(1, player.physical_immunity) * 65 + player.tactic_reflections.size() * 12
			dispel += 32 if player.smoke_shield or player.guard else 0
			dispel += player.double_strike.size() * 18
			return cleanse + dispel * chance
		_:
			if tactic.id <= 0x0A:
				return score_damage_tactic(engine, actor_index, BattleTypes.BattleCommand.ALL_TARGETS, tactic, plan)
			return score_group_healing(engine, actor, tactic, plan) if (tactic.id >= 0x0B and tactic.id <= 0x0F) else 0.0


static func player_knows_damage(engine, first: int = 1, last: int = SanguowaiTactics.TRAP) -> bool:
	if engine.allied_tactic_ids == null:
		return false
	for id in engine.allied_tactic_ids:
		if id >= first and id <= last and SanguowaiTactics.is_damage_tactic(id):
			return true
	return false


static func score_friendly_tactic(engine, actor_index: int, target_index: int, tactic, plan: EnemyRoundPlan) -> float:
	var actor = engine.enemies[actor_index]
	var target = engine.enemies[target_index]
	var own = engine.effects[1]
	if tactic.id == SanguowaiTactics.REVIVAL:
		if target.has_fled or target.is_alive or plan.enemy_hp[target_index] > 0 or engine.pending_revival(target):
			return 0.0
		if target.id <= 4 and target.max_soldiers < actor.max_soldiers * 0.50:
			return 0.0
		var value: float = 20 + maxi(target.intelligence, target.strength) / 14.0
		if target_index == 0 or target.intelligence >= 205 and engine.enemy_points(target_index) >= 6:
			value += 16
		if plan.formation != FormationRules.FormationId.SCATTER and alive_count(engine.enemies) == 4:
			value += 13
		return value + minf(1, SanguowaiTactics.revival_soldiers(target.max_soldiers) / float(maxi(1, target.max_soldiers))) * 28
	if not target.is_alive or plan.reserved_target_tactics.has(_target_key(tactic.id, target_index)):
		return 0.0
	if tactic.sanguowai_id == 0x2E:
		if not own.tactic_reflections.is_empty() or plan.protection_planned or engine.effects[0].tactic_immunity > 0:
			return 0.0
		var need: float = 14.0 + (255 - target.intelligence) / 16.0
		if target_index == 0 or target.intelligence >= 205 and engine.enemy_points(target_index) >= 8:
			need += 9
		if target.soldiers < target.max_soldiers * 0.5:
			need += 7
		return need * player_tactic_pressure(engine)
	if tactic.id == 0x18:
		return (10 + target.agility / 22.0) if (not own.haste.has(target_index) and target.agility < 190) else 0.0
	if tactic.id == SanguowaiTactics.DOUBLE_STRIKE:
		return (19 + target.strength / 18.0) if (not own.double_strike.has(target_index) and target.strength >= target.intelligence) else 0.0
	if tactic.id < 0x0B or tactic.id > 0x0F:
		return 0.0
	return healing_value(engine, plan, target, plan.enemy_hp[target_index], SanguowaiTactics.battle_healing(tactic, actor))


static func healing_value(engine, plan: EnemyRoundPlan, target, current: float, healing: int) -> float:
	if healing <= 0 or current >= target.max_soldiers or not target.is_alive:
		return 0.0
	var recovery := 0
	if target.accessory == OfficerLoot.QINGLING_BOOK:
		recovery = maxi(1, target.max_soldiers / 20)
	var restored: float = clampf(target.max_soldiers - current - recovery, 0, healing)
	if restored <= 0:
		return 0.0
	var fraction: float = restored / maxi(1, target.max_soldiers)
	var health: float = current / maxi(1, target.max_soldiers)
	var value: float = fraction * (100 if health < 0.4 else (58 if health < 0.65 else 22))
	if health < 0.28:
		value += 16
	elif plan.healing_planned or engine.round_number - engine.last_enemy_heal_round <= 1:
		value *= 0.38
	if target.id <= 4:
		value *= 0.55
	return value if engine.can_command_officer(1, engine.enemies.find(target)) else 0.0


static func score_group_healing(engine, actor, tactic, plan: EnemyRoundPlan) -> float:
	var healing := SanguowaiTactics.battle_healing(tactic, actor, alive_count(engine.enemies) - 1)
	var score: float = 0.0
	for index in range(engine.enemies.size()):
		score += healing_value(engine, plan, engine.enemies[index], plan.enemy_hp[index], healing)
	return score


static func score_opponent_tactic(engine, actor_index: int, target_index: int, tactic, plan: EnemyRoundPlan) -> float:
	var target = engine.allies[target_index]
	if not target.is_alive or (plan.player_hp[target_index] <= 0 and not target.zero_soldier_alive):
		return 0.0
	var source_id: int = tactic.sanguowai_id
	if SanguowaiTactics.is_damage_tactic(tactic.id):
		return score_damage_tactic(engine, actor_index, target_index, tactic, plan)
	if engine.effects[0].tactic_reflections.has(target_index) or plan.reserved_target_tactics.has(_target_key(tactic.id, target_index)):
		return 0.0
	var chance: float = engine.tactic_probability(1, engine.enemies[actor_index], target, tactic)
	if source_id == 0x29:
		return 42 * chance if engine.is_fixed_battle and engine.effects[0].guard and not engine.effects[0].feigned_retreat \
			and not engine.effects[0].taunted_officers.has(target_index) else 0.0
	if is_control(tactic.id):
		if not engine.can_command_officer(0, target_index) or target.suspicion_turns > 0 or target.confusion_turns > 0 \
				or not plan.reserved_controls.is_empty() or (plan.focus == target_index and plan.player_hp[target_index] < target.max_soldiers * 0.55):
			return 0.0
		if tactic.id == 0x1A:
			# 暗杀用于处理满兵强敌，避免对残兵和青囊书浪费高额策略值。
			if engine.round_number - engine.last_enemy_assassination_round < 5 or engine.round_number - engine.last_enemy_control_round <= 1:
				return 0.0
			if plan.player_hp[target_index] < target.max_soldiers * 0.65 or engine.revival_available.has(target):
				return 0.0
			var threat: float = maxf(target.strength, target.intelligence) / 255.0
			return (43.0 + 27.0 * threat) * chance * plan.player_hp[target_index] / maxi(1, target.max_soldiers)
		var force: float = target.strength / 255.0
		var wisdom: float = target.intelligence / 255.0 if plan.player_sp > 0 else 0.0
		var value := 8.0 + 15.0 * maxf(force, wisdom)
		match tactic.id:
			0x16:
				value += 8.0 * wisdom
			0x17:
				if alive_count(engine.allies) < 2:
					return 0.0
				value += 14.0 * force * force
			0x66, 0x67:
				value *= 2.2 if tactic.id == 0x66 and alive_count(engine.allies) > 1 else 1.8
		# 允许特殊战况下连续干扰，但避免每回合反复锁住同一人。
		if engine.round_number - engine.enemy_control_targets.get(target_index, -10) <= 2:
			value *= 0.16
		elif engine.round_number - engine.last_enemy_control_round <= 1:
			value *= 0.18
		return value * chance
	if tactic.id == 0x1C:
		return estimate_enemy_attack(engine, actor_index, target_index, plan, true)[0] * chance if not engine.effects[1].ambush.has(actor_index) else 0.0
	return 0.0


static func score_damage_tactic(engine, actor_index: int, selected: int, tactic, plan: EnemyRoundPlan) -> float:
	var source_id: int = tactic.sanguowai_id
	if (tactic.category == 0 and engine.water_nearby) or engine.wood_stone_blocked(source_id, 1) \
			or (source_id == 0x2F and not engine.trap_allowed) or (tactic.id >= 6 and tactic.id <= 10 and not engine.water_nearby):
		return 0.0
	var divisor: int = maxi(1, alive_count(engine.allies) - 1) if (selected == BattleTypes.BattleCommand.ALL_TARGETS and SanguowaiTactics.group_selectable(source_id)) else 1
	var actor = engine.enemies[actor_index]
	var score: float = 0.0
	var start: int = 0 if selected == BattleTypes.BattleCommand.ALL_TARGETS else selected
	var limit: int = engine.allies.size() if selected == BattleTypes.BattleCommand.ALL_TARGETS else selected + 1
	for target_index in range(start, limit):
		var target = engine.allies[target_index]
		if not target.is_alive:
			continue
		var reflected: bool = engine.effects[0].tactic_reflections.has(target_index)
		var recipient = actor if reflected else target
		var remaining: float = plan.enemy_hp[actor_index] if reflected else plan.player_hp[target_index]
		if remaining <= 0:
			continue
		var amount := expected_tactic_damage(engine, actor, recipient, tactic, divisor, remaining, reflected)
		var probability: float = engine.tactic_probability(1, actor, recipient, tactic)
		var value := damage_value(recipient, remaining, amount, probability)
		if reflected:
			score -= value * 1.25
		else:
			# 厚血目标上固定伤害的占比降低。兼顾绝对削兵、击溃和同伴集火。
			var weight := 1.0 if source_id == 0x2F else clampf(recipient.max_soldiers / (11500.0 * recipient.troop_scale), 1.0, 2.9)
			if engine.formation(0) == FormationRules.FormationId.BAGUA and not engine.formation_gate_known(1):
				# 生门未知，优先用伤害计避开反击。
				weight *= 1.6
			if amount >= remaining:
				weight = 1.0
			score += value * weight * target_priority(engine, target_index, plan)
	return score


static func expected_tactic_damage(engine, actor, target, tactic, divisor: int, troops: float, reflected := false) -> int:
	var reduced: bool = engine.effects[1].reduced_tactic_damage
	var side := 1 if reflected else 0
	var damage: int
	if tactic.id == SanguowaiTactics.TRAP:
		damage = SanguowaiTactics.trap_damage(ceili(troops), reduced)
	else:
		# 第 7 档接近平均伤害，不抽取真实战斗的随机数。
		damage = SanguowaiTactics.elemental_damage(tactic, actor.intelligence, 7, divisor, reduced)
	return engine.adjusted_tactic_damage(tactic, actor, target, side, damage)


static func reserve_enemy_action(engine, actor_index: int, choice: EnemyOption, plan: EnemyRoundPlan) -> void:
	if choice.kind == BattleTypes.BattleActionKind.FORMATION:
		plan.formation = choice.id
		plan.formation_queued = true
		return
	if choice.kind == BattleTypes.BattleActionKind.ATTACK:
		# Forecast cap keeps physical focus from wasting every later
		# action on a unit already estimated to collapse.
		var projected: float = estimate_enemy_attack(engine, actor_index, choice.target, plan, false)[1]
		plan.player_hp[choice.target] = maxf(0, plan.player_hp[choice.target] - projected)
		if projected > 0:
			plan.focus = choice.target
		return
	if choice.kind != BattleTypes.BattleActionKind.TACTIC:
		return
	var tactic = engine.database.tactic(choice.id)
	if tactic.cursor_attribute == 0:
		_add_unique(plan.reserved_side_tactics, tactic.id)
	else:
		plan.reserved_target_tactics[_target_key(tactic.id, choice.target)] = tactic.id
	if is_control(tactic.id):
		_add_unique(plan.reserved_controls, choice.target)
	if tactic.category < 3:
		plan.volley_planned = true
	if tactic.id in [SanguowaiTactics.GUARD, 0x13, 0x14, 0x5F, 0x6E, 0x72]:
		plan.protection_planned = true
	if tactic.id == 0x1A:
		var victim = engine.allies[choice.target]
		plan.player_hp[choice.target] *= 1.0 - engine.tactic_probability(1, engine.enemies[actor_index], victim, tactic)
		plan.focus = choice.target
	if tactic.id == SanguowaiTactics.REVIVAL:
		plan.enemy_hp[choice.target] = float(SanguowaiTactics.revival_soldiers(engine.enemies[choice.target].max_soldiers))
		return
	if tactic.id >= 0x0B and tactic.id <= 0x0F:
		var caster = engine.enemies[actor_index]
		plan.healing_planned = true
		var heal_all: bool = choice.target == BattleTypes.BattleCommand.ALL_TARGETS
		var healing := SanguowaiTactics.battle_healing(tactic, caster, alive_count(engine.enemies) - 1 if heal_all else 1)
		var start: int = 0 if heal_all else choice.target
		var limit: int = engine.enemies.size() if heal_all else choice.target + 1
		for index in range(start, limit):
			if engine.enemies[index].is_alive:
				plan.enemy_hp[index] = minf(engine.enemies[index].max_soldiers, plan.enemy_hp[index] + healing)
		return
	if not SanguowaiTactics.is_damage_tactic(tactic.id):
		return
	var group: bool = choice.target == BattleTypes.BattleCommand.ALL_TARGETS or tactic.cursor_attribute == 0
	var divisor: int = maxi(1, alive_count(engine.allies) - 1) if (group and SanguowaiTactics.group_selectable(tactic.sanguowai_id)) else 1
	var from: int = 0 if group else choice.target
	var to: int = engine.allies.size() if group else choice.target + 1
	for target in range(from, to):
		if not engine.allies[target].is_alive or engine.effects[0].tactic_reflections.has(target):
			continue
		var caster2 = engine.enemies[actor_index]
		var amount: float = expected_tactic_damage(engine, caster2, engine.allies[target], tactic, divisor, plan.player_hp[target]) \
			* engine.tactic_probability(1, caster2, engine.allies[target], tactic)
		plan.player_hp[target] = maxf(0, plan.player_hp[target] - amount)
		if not group:
			plan.focus = target
