extends RefCounted
## 攻城与时空错乱实战测试共用的下令策略。只使用已知阵门和当前可选的计策。
const C := BattleTypes.BattleCommand
const F := FormationRules.FormationId
const T := preload("res://game/data/sanguowai_tactics.gd")


static func castable(battle: BattleEngine, i: int, id: int, target: int) -> bool:
	if not battle.tactic_ids_for(0, i).has(id):
		return false
	var data = battle.database.tactic(id)
	return battle.tactic_cast_error(0, data, battle.command_strategy_points).is_empty() \
		and battle.tactic_target_error(data, target).is_empty()


static func issue_orders(battle: BattleEngine) -> void:
	var bagua: bool = battle.formation(1) == F.BAGUA
	var mask: int = battle.formation_gate_candidates(0) if bagua else 31
	var targets := []
	for j in battle.enemies.size():
		if battle.enemies[j].is_alive and not battle.effects[1].defectors.has(j) and mask & (1 << j):
			targets.append(j)
	if targets.is_empty():
		for j in battle.enemies.size():
			if battle.enemies[j].is_alive:
				targets.append(j)
	if targets.is_empty():
		return
	var target: int = targets[0]
	var hurt := []
	var dead := []
	var ready := []
	for i in battle.allies.size():
		var u = battle.allies[i]
		if battle.can_command_officer(0, i):
			ready.append(i)
		if not u.is_alive:
			dead.append(i)
		elif u.soldiers * 100 < u.max_soldiers * 52:
			hurt.append(i)
	hurt.sort_custom(func(i, j): return battle.allies[i].soldiers < battle.allies[j].soldiers)
	ready.sort_custom(func(i, j): return battle.allies[i].intelligence > battle.allies[j].intelligence)
	var own = battle.effects[0]
	var foe = battle.effects[1]
	var clear: bool = own.tactic_immunity > 0 or not own.defectors.is_empty() or not own.bound_officers.is_empty() \
		or foe.physical_immunity > 0 or foe.guard or foe.smoke_shield \
		or battle.allies.any(func(u): return u.is_alive and u.confusion_turns > 0)
	var solve := bagua and not battle.formation_gate_known(0)
	var probe := solve
	var guard: bool = not own.guard
	var buff: bool = battle.allies.size() > 2 and battle.allies[2].is_alive and not own.double_strike.has(2)
	var seal: bool = not foe.tactic_immunity
	for i in ready:
		var u = battle.allies[i]
		var cmd = null
		if clear and castable(battle, i, T.DISPEL, 0):
			cmd = C.tactic(T.DISPEL, 0)
			clear = false
		elif solve and castable(battle, i, T.IDENTIFY_FORMATION, target):
			cmd = C.tactic(T.IDENTIFY_FORMATION, target)
			solve = false
		elif solve and castable(battle, i, T.DISPEL_FORMATION, target):
			cmd = C.tactic(T.DISPEL_FORMATION, target)
			solve = false
		elif not dead.is_empty() and castable(battle, i, T.REVIVAL, dead[0]):
			cmd = C.tactic(T.REVIVAL, dead.pop_front())
		elif not hurt.is_empty() and castable(battle, i, 14, hurt[0]):
			cmd = C.tactic(14, hurt.pop_front())
		elif i != 2 and buff and not bagua and castable(battle, i, T.DOUBLE_STRIKE, 2):
			cmd = C.tactic(T.DOUBLE_STRIKE, 2)
			buff = false
		elif seal and u.intelligence >= 210 and castable(battle, i, 19, 0):
			cmd = C.tactic(19, 0)
			seal = false
		elif guard and i != 2 and castable(battle, i, T.GUARD, 0):
			cmd = C.tactic(T.GUARD, 0)
			guard = false
		elif bagua and not battle.formation_gate_known(0):
			if probe and i != 2:
				probe = false
				cmd = C.attack(target)
			else:
				cmd = C.defend()
		elif u.strength < 160 and castable(battle, i, 79, target):
			cmd = C.tactic(79, target)
		else:
			cmd = C.attack(target)
		battle.queue_command(i, cmd)
