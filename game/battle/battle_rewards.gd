class_name BattleRewards
extends RefCounted

## 奖励只读取战斗数据，阵亡或逃跑的敌人仍计入初始兵力与能力。
const SUPPLY_RATES := [43616, 20, 40, 61, 122, 204, 409, 716, 1024]
const EXPERIENCE_RATES := [214, 5, 8, 10, 15, 17, 20, 25, 30]


static func experience_reward(battle: BattleContext) -> int:
	# 落凤坡按同历练的蜀地杂兵折算，不能按每队 65535 兵计经验。
	var luofeng := battle.fixed_battle_id == LuofengBattle.BATTLE_ID
	if battle.use_enhanced_enemy_ai or luofeng:
		var soldiers := 0
		var enemy_level := 1
		for unit in battle.enemies:
			enemy_level = maxi(enemy_level, unit.level)
			if luofeng:
				var slot: int = unit.level - EncounterRules.TROOP_STARTING_LEVELS[LuofengBattle.SHU]
				soldiers += EncounterRules.TROOP_COUNTS[LuofengBattle.SHU][slot]
			else:
				soldiers += unit.max_soldiers
		var reward := Progression.battle_experience(battle.chapter, battle.is_fixed_battle and not luofeng, soldiers, enemy_level, battle.formation_level)
		return reward * 10 if luofeng else reward
	var sum: int = 0
	for u in battle.enemies:
		sum += BattleRules.multiply_q8(u.max_soldiers & 65535, EXPERIENCE_RATES[clampi(battle.chapter, 0, 8)])
	return BattleRules.multiply_q8(sum & 65535, 3 << 8) if battle.is_fixed_battle else sum


static func gold_reward(battle: BattleContext) -> int:
	# 以普通蜀地兵士的基础武力计算赏金，彩蛋山贼的武智都是 7。
	var luofeng := battle.fixed_battle_id == LuofengBattle.BATTLE_ID
	var ability: int = battle.enemies.size() * EncounterRules.REBEL_STATS[LuofengBattle.SHU][0] if luofeng else battle.initial_enemy_ability
	var value: int = BattleRules.multiply_q8(ability, SUPPLY_RATES[clampi(battle.chapter, 0, 8)])
	var base := BattleRules.multiply_q8(value & 65535, (4 if battle.is_fixed_battle else 2) << 8)
	if luofeng:
		return (base * 2 / 3) * 5
	# 前两章保留购买第一轮装备的收入。中后期减少野外刷钱，攻城赏金不变。
	return base * 2 / 3 if battle.use_enhanced_enemy_ai and not battle.is_fixed_battle and battle.chapter >= 3 else base


static func food_reward(battle: BattleContext) -> int:
	var value: int = BattleRules.multiply_q8(battle.initial_enemy_food_ability, SUPPLY_RATES[clampi(battle.chapter, 0, 8)])
	# $9AD5 multiplies food by five within the common reward helper;
	# $9A6C applies a second factor of five for a fixed battle.
	value = BattleRules.multiply_q8(value & 65535, 5 << 8)
	return BattleRules.multiply_q8(value & 65535, 5 << 8) if battle.is_fixed_battle else value
