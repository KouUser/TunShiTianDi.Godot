# 与 battle_formations.gd 头注完全一致（campaign_key_events.gd 先例）：
# BattleEngine.gd 声明 formations/FormationLevel 等状态并逐成员转发
# （RollOfficerLoot 公开为实例方法 `func RollOfficerLoot(): return
# BattleOfficerLoot.RollOfficerLoot(self)`；UseLootBook 私有可只在内部分发处直调）。
#
#    [item:int, owner:BattleUnit|null]（game_state.Recruit 返回
#    SanguowaiTactics.Rows 数组 → Rows() 函数（data 层已落地签名）；
#    engine.Database/engine.effects/engine.Next/engine.Log/engine.Units/
#    engine.ClearDamageDeathStatus/engine.RecordEffect/engine.SelectTarget/
#    后续波次），按名直调。
# 3. 同分部方法 Formation(side) 调用 → BattleFormations.Formation(engine, side)
#    `actor.Inventory.Remove(id)` → .erase(id)（GDScript Array 等价方法，
#    GDScript erase 静默，一致）。
# 5. 三目链 `id==StrategyBook?… : id==FireBook?5 : id==WaterBook?10 : 15`
#    右结合逐字；文案 `"使用了" + Database.Item(id).name + "。"` 与
#    `"落雷击中" + … + "，损失 " + loss + " 兵。"`（int 隐式转串）→ str()。
# 6. targets[i].Soldiers -= loss：BattleUnit 引用语义数组元素就地修改，

extends RefCounted
class_name BattleOfficerLoot

# 名器占用的区间固定，降低概率时空出的部分不转给其他物品。
const TROPHY_RANGE := 64
# 下标为战斗地区的章节。第一章用开局铜武器，其后用上一章代表武器的攻击力。
const REFERENCE_ATTACK := [0, 20, 40, 60, 95, 120, 155, 185, 225]
const TROPHY_POINTS := [0, 16, 16, 24, 32, 40, 48, 64, 64] # 每 256 点
const ACCESSORY_PERCENT := [0, 25, 40, 50, 60, 75, 80, 100, 100]
const CRITICAL_SPEAR_CHANCE := 16 # 颜良的会心枪占 16/256，独立于其他名器的区间。
const YELLOW_TURBAN_SHIELD_CHANCE := 48
const PILL_FIRST_CHAPTER := 4
const PILL_CHANCE := 8
# 32000 同时整除为 256 份和 1000 份，可精确合并装备与饰品的概率。
const SEAL_RANGE := 32000
const SEAL_BONUS_PER_MILLE := 200
const SEAL_PER_POINT := SEAL_RANGE / 256
const SEAL_PER_MILLE := SEAL_RANGE / 1000
# 每个 1/256 可均分给 1～5 名武将，再均分给每人 1～4 个装备部位，且能精确换算到千分率。
const PARTS_PER_POINT := 18000
const PARTS_PER_MILLE := PARTS_PER_POINT * 256 / 1000
# 每名击败的持有者单独判定，单位为千分之一。张角和颜良沿用指定概率。
const ACCESSORY_RATES := {
	OfficerLoot.TIGER_TALLY: 40,
	OfficerLoot.JADE_GUI: 80,
	OfficerLoot.MENGDE_BOOK: 50,
	OfficerLoot.TAIPING_ART: 1000,
	OfficerLoot.FAQIU_SEAL: 100,
	OfficerLoot.BENHU_TALLY: 10,
	OfficerLoot.WHITE_FEATHER_FAN: 50,
	OfficerLoot.DUNJIA_BOOK: 5,
	OfficerLoot.QINGLING_BOOK: 20,
	OfficerLoot.QINGNANG_BOOK: 25,
	OfficerLoot.BROCADE_BRACER: 100,
}


## 返回武器保留的概率份数（满值 4）。按装备本身的单回合系数计算，不受持有者兵力、阵法影响。
static func weapon_weight(chapter: int, unit) -> int:
	var reference := OfficerLoot.damage_coefficient(REFERENCE_ATTACK[clampi(chapter, 1, 8)])
	var power := BattleRules.weapon_coefficient(unit) * (2 if unit.strikes_twice else 1)
	if unit.weapon == OfficerLoot.CRITICAL_SPEAR:
		# 会心枪的奋战率从 16/256 提升至 54/256，平均伤害约高 16%。
		power = roundi(power * 1.16)
	if power * 2 > reference * 5:
		return 0
	if power > reference * 2:
		return 1
	if power * 2 > reference * 3:
		return 2
	if power * 4 > reference * 5:
		return 3
	return 4


static func trophy_points(chapter: int, unit) -> int:
	return TROPHY_POINTS[clampi(chapter, 1, 8)] * weapon_weight(chapter, unit) / 4


## 新进地区时先限制精锐武器。练兵后恢复本章常用装备，超过基准两倍的武器仍受限。
static func veteran_weight(chapter: int, unit, party_level: int) -> int:
	var parts := weapon_weight(chapter, unit)
	if parts <= 1:
		return parts
	var start: int = EncounterRules.TROOP_STARTING_LEVELS[clampi(chapter, 1, 8)]
	return mini(4, parts + maxi(0, party_level - start))


static func accessory_rate(chapter: int, item: int, boosted := false) -> int:
	var rate: int = ACCESSORY_RATES.get(item, 0)
	if item != OfficerLoot.TAIPING_ART and item != OfficerLoot.BENHU_TALLY:
		rate = roundi(rate * ACCESSORY_PERCENT[clampi(chapter, 1, 8)] / 100.0)
	return mini(1000, rate + SEAL_BONUS_PER_MILLE) if boosted and rate > 0 else rate


static func _seal_points(points: int) -> int:
	if points <= 0:
		return 0
	return mini(SEAL_RANGE, points * SEAL_PER_POINT + SEAL_BONUS_PER_MILLE * SEAL_PER_MILLE)


static func _has_faqiu_seal(engine) -> bool:
	for ally in engine.units(0):
		if ally.accessory == OfficerLoot.FAQIU_SEAL:
			return true
	return false


## 陈留前阵只记录司马昭实际交出的剑，不在连战中途入包。后阵失败时随战斗一起丢弃。
static func previous_wave_reward(previous, battle_id: int) -> Array:
	if battle_id == 0x47 and previous != null and previous.is_fixed_battle and previous.fixed_battle_id == 0x46:
		return roll_officer_loot(previous)
	return [0, null]


## 正式结算与战役模拟共用。每名武将每场最多掉一件，不占用其他武将的饰品机会。
static func roll_rewards(engine) -> Array:
	if engine.is_fixed_battle and engine.fixed_battle_id in [0x3D, 0x46, 0x48, 0x4D]:
		return [] # 兵变、连战前阵和袁绍放行均不单独发放战利品。
	var reserved := {}
	var main := roll_officer_loot(engine, reserved)
	var rewards := []
	if main[0] != 0:
		rewards.append(main)
	rewards.append_array(roll_accessories(engine, main[1], reserved))
	return rewards


static func _reserve_chance(reserved: Dictionary, unit, points: int, choices: int = 1) -> void:
	if unit.accessory != 0:
		reserved[unit] = reserved.get(unit, 0) + points * PARTS_PER_POINT / choices


static func _slot_points(chapter: int, unit, slot: int, base: int) -> int:
	return base * weapon_weight(chapter, unit) / 4 if slot == OfficerInventory.WORN else base


# 先等概率选持有者和部位，再按该部位的实际掉率判定。饰品互斥需要计入所有候选人的份额。
static func _equipment_drop(engine, candidates: Dictionary, base: int, roll: int,
		reserved: Dictionary) -> Array:
	var selected = null
	if not candidates.is_empty() and roll >= 0 and roll < base:
		selected = candidates.keys()[engine.next(candidates.size())]
	var result := [0, null]
	for unit in candidates:
		if unit != selected and unit.accessory == 0:
			continue
		var slots: Array = candidates[unit]
		var pick: int = engine.next(slots.size()) if unit == selected else -1
		var points := 0
		for i in slots.size():
			var rate := _slot_points(engine.chapter, unit, slots[i], base)
			points += rate
			if i == pick and roll < rate:
				result = [unit.entry_id(slots[i]), unit]
		_reserve_chance(reserved, unit, points, candidates.size() * slots.size())
	return result


static func _pick_equipment(engine, pool: Array, candidates: Dictionary, base: int) -> void:
	if candidates.is_empty():
		return
	var unit = candidates.keys()[engine.next(candidates.size())]
	var slots: Array = candidates[unit]
	var slot: int = slots[engine.next(slots.size())]
	pool.append([unit.entry_id(slot), unit, _slot_points(engine.chapter, unit, slot, base)])


## 佩印时只给实际存在的类别分配区间，先选持有者和部位，再给折减后的概率加 20 个百分点。
## 同一人最多一件，先留足他的饰品概率。主掉落合计超出一件时，先缩减普通装备，再缩减智复丹。
static func _roll_with_seal(engine, roll: int, gear: Dictionary, trophies: Dictionary,
		pill_owner, spear_owner, shield_owner, reserved: Dictionary) -> Array:
	var pool := []
	_pick_equipment(engine, pool, trophies, TROPHY_POINTS[clampi(engine.chapter, 1, 8)])
	if spear_owner != null:
		pool.append([spear_owner.weapon, spear_owner, CRITICAL_SPEAR_CHANCE])
	if shield_owner != null:
		pool.append([shield_owner.shield, shield_owner, YELLOW_TURBAN_SHIELD_CHANCE])
	if pill_owner != null:
		pool.append([SupplementalItems.TACTICS_PILL, pill_owner, PILL_CHANCE])
	_pick_equipment(engine, pool, gear, OfficerLoot.DROP_THRESHOLD)
	var result := [0, null]
	var start := 0
	for drop in pool:
		var owner = drop[1]
		var points := mini(_seal_points(drop[2]), SEAL_RANGE - start)
		if owner.accessory != 0:
			var accessory := accessory_rate(engine.chapter, owner.accessory, true) * SEAL_PER_MILLE
			var used: int = reserved.get(owner, 0) * SEAL_PER_POINT / PARTS_PER_POINT
			points = mini(points, SEAL_RANGE - accessory - used)
			_reserve_chance(reserved, owner, points, SEAL_PER_POINT)
		if roll >= start and roll < start + points:
			result = [drop[0], owner]
		# 即使已抽中，也要记录后续候选人各自的份额，供饰品互斥结算使用。
		start += points
	return result


## 只有胜场可掉落。野战不一定有战役编号，落凤坡的装备仅用于出战。
static func _can_drop(engine) -> bool:
	return engine.outcome == BattleTypes.BattleOutcome.VICTORY \
			and engine.get(&"fixed_battle_id") != LuofengBattle.BATTLE_ID


static func roll_accessories(engine, main_owner = null, reserved: Dictionary = {}) -> Array:
	var rewards := []
	if not _can_drop(engine):
		return rewards
	var boosted := _has_faqiu_seal(engine)
	var battle_id: int = engine.fixed_battle_id if engine.is_fixed_battle else -1
	for index in engine.enemies.size():
		var unit = engine.enemies[index]
		var item: int = unit.accessory
		if item == 0 or item != OfficerLoot.enemy_accessory(unit.id, battle_id) or unit.has_fled:
			continue
		if unit == main_owner:
			continue
		if battle_id == OfficerLoot.HAN_XUAN_SIEGE and unit.id == 0x40 and item == OfficerLoot.TIGER_TALLY:
			# 攻城时击溃或制伏韩玄都必得虎符，不受发丘印和章节折减影响。
			if not engine.can_command_officer(1, index):
				rewards.append([item, unit])
			continue
		if not unit.can_reappear_in_field and OfficerLoot.boss_weapon(battle_id, unit.id) != 0:
			continue
		if item == OfficerLoot.JADE_GUI and OfficerLoot.JADE_GARRISONS.get(battle_id) != unit.id:
			continue
		# 张角首战和复战都只交出太平要术，用计策制伏他也可以取得。
		if unit.is_alive and (item != OfficerLoot.TAIPING_ART or engine.can_command_officer(1, index)):
			continue
		var chance := accessory_rate(engine.chapter, item, boosted)
		var available := 1000
		if reserved.has(unit):
			# 只在本人未出其他物品时抽饰品，补回互斥占用的概率。
			available = 1000 * PARTS_PER_MILLE - reserved[unit]
			chance *= PARTS_PER_MILLE
		if chance >= available or engine.next(available) < chance:
			rewards.append([item, unit])
	return rewards


static func roll_officer_loot(engine, reserved: Dictionary = {}) -> Array:
	if not _can_drop(engine):
		return [0, null]
	if engine.is_fixed_battle and engine.fixed_battle_id == 0x47:
		return engine.previous_wave_loot
	if engine.is_fixed_battle and engine.fixed_battle_id == OfficerLoot.HAN_XUAN_SIEGE:
		# 本战的单件奖励由饰品结算发放，胜邪剑仍可在野战中取得。
		return [0, null]
	var boosted := _has_faqiu_seal(engine)
	var total := SEAL_RANGE if boosted else 256
	# 可反复遇到的主将只抽一次名器，未命中也不再从普通装备中重抽。
	if engine.is_fixed_battle and OfficerLoot.BOSS_DROPS.has(engine.fixed_battle_id):
		for i in engine.enemies.size():
			var boss = engine.enemies[i]
			var weapon := OfficerLoot.boss_weapon(engine.fixed_battle_id, boss.id)
			if weapon != 0 and boss.weapon == weapon and not boss.has_fled and not engine.can_command_officer(1, i):
				if boss.can_reappear_in_field:
					var points := trophy_points(engine.chapter, boss)
					if boosted:
						points = _seal_points(points)
					_reserve_chance(reserved, boss, points, SEAL_PER_POINT if boosted else 1)
					if engine.next(total) >= points:
						return [0, null]
				return [weapon, boss]
		return [0, null]
	# 精锐仍必掉一件。越级武器让出的概率归盾牌，发丘印不改变必掉奖励。
	for unit in engine.enemies:
		if unit.is_veteran and not unit.is_alive and not unit.has_fled:
			var parts := veteran_weight(engine.chapter, unit, engine.formation_level)
			var weapon: bool = engine.next(2) == 0 and (parts == 4 or engine.next(4) < parts)
			# 五名上阵武将都戴着同款盾时，已恢复正常掉率的武器优先。少带人不能触发。
			if not weapon and parts == 4:
				var party: Array = engine.units(0)
				weapon = party.size() == 5 and party.all(func(ally): return ally.shield == unit.shield)
			return [unit.weapon if weapon else unit.shield, unit]
	var roll: int = engine.next(total)
	# 黄巾野外额外留出 48/256 给阵亡杂兵的皮盾，名将和攻城掉率不变。
	var shield_owner = null
	if not engine.is_fixed_battle and engine.chapter == 1 and (boosted or roll >= total - YELLOW_TURBAN_SHIELD_CHANCE):
		for unit in engine.enemies:
			if unit.id <= 4 and unit.shield != 0 and not unit.is_alive and not unit.has_fled:
				if not boosted:
					return [unit.shield, unit]
				shield_owner = unit
				break
	# 同一名武将可能参与多个区间。先按实际候选人数算出各自占用的概率。
	var gear := {}
	var trophies := {}
	var pill_owner = null
	var spear_owner = null
	for enemy in engine.enemies:
		# 计策封住全军也可能获胜，胜利并不代表每个敌将都已被击败。
		if enemy.is_alive or enemy.has_fled:
			continue
		# 剧情饰品持有者只交出珍品，普通武器、防具和智复丹留给其他敌兵。
		var rare_only: bool = enemy.accessory != 0 and (not enemy.can_reappear_in_field \
				or enemy.accessory == OfficerLoot.JADE_GUI)
		if not rare_only and pill_owner == null and engine.chapter >= PILL_FIRST_CHAPTER and enemy.id > 4 \
				and enemy.intelligence >= NostalgicOfficer.ADVISER_INTELLIGENCE:
			pill_owner = enemy
		var slots: Array = enemy.worn_indices()
		slots.erase(OfficerInventory.WORN + 4)
		if enemy.weapon == OfficerLoot.signature_weapon(0xBC):
			# 吕布各剧情身份共用方天画戟，普通掉落和发丘印都排除这一个槽位。
			slots.erase(OfficerInventory.WORN)
		elif enemy.weapon != 0 and enemy.weapon == OfficerLoot.trophy_weapon(enemy.id):
			if enemy.weapon == OfficerLoot.CRITICAL_SPEAR:
				spear_owner = enemy
			else:
				trophies[enemy] = [OfficerInventory.WORN]
			slots.erase(OfficerInventory.WORN)
		if rare_only:
			# 庞统的凤鸣剑没有独立首领战。司马懿的狼顾剑留到反计战。
			if enemy.id == 0x9D and enemy.weapon == OfficerLoot.signature_weapon(enemy.id):
				gear[enemy] = [OfficerInventory.WORN]
		elif not slots.is_empty():
			gear[enemy] = slots
	if boosted:
		return _roll_with_seal(engine, roll, gear, trophies, pill_owner, spear_owner, shield_owner, reserved)
	var trophy_start := OfficerLoot.DROP_THRESHOLD
	var pill_start := trophy_start + TROPHY_RANGE
	var spear_start := pill_start + PILL_CHANCE
	var ordinary := _equipment_drop(engine, gear, OfficerLoot.DROP_THRESHOLD, roll, reserved)
	var named := _equipment_drop(engine, trophies, TROPHY_POINTS[clampi(engine.chapter, 1, 8)],
			roll - trophy_start, reserved)
	if pill_owner != null:
		_reserve_chance(reserved, pill_owner, PILL_CHANCE)
	if spear_owner != null:
		_reserve_chance(reserved, spear_owner, CRITICAL_SPEAR_CHANCE)
	if roll >= pill_start:
		if roll < spear_start and pill_owner != null:
			return [SupplementalItems.TACTICS_PILL, pill_owner]
		if roll >= spear_start and roll < spear_start + CRITICAL_SPEAR_CHANCE and spear_owner != null:
			return [spear_owner.weapon, spear_owner]
		return [0, null]
	return named if roll >= trophy_start else ordinary


const BOOK_SPELLS: Array = [0x24, 0x30, 0x2E, 0, 0x14, 0x20, 0x21, 0x13]


static func use_loot_book(engine, result, turn, actor, id: int) -> void:
	var source: int = BOOK_SPELLS[engine.next(BOOK_SPELLS.size())] if id == OfficerLoot.STRATEGY_BOOK else \
		(5 if id == OfficerLoot.FIRE_BOOK else (10 if id == OfficerLoot.WATER_BOOK else 15))
	actor.consume_item(id)
	engine.log_message(result, turn, actor.name + " 使用了" + engine.database.item(id).name + "。")
	if source == 0:
		# The strategy book can call thunder, independently of the officer's learned tactics.
		var side: int = turn.side ^ 1
		var targets = engine.units(side)
		for i in range(targets.size()):
			if not targets[i].is_alive:
				continue
			var damage := SanguowaiTactics.elemental_damage(
				SanguowaiTactics.rows()[5], actor.intelligence, engine.next(16), 1,
				engine.effects[turn.side].reduced_tactic_damage)
			var amount := BattleLoadout.tactic_damage(damage, actor, targets[i], 100, engine.formation(side))
			# 兵法书落雷单独结算，挑战扩军时也要折算战损，不附加火计的等级加成。
			if TimeRiftBattle.handles(engine.fixed_battle_id):
				amount = roundi(amount * targets[i].troop_scale)
			var loss := mini(targets[i].soldiers, amount)
			targets[i].soldiers -= loss
			targets[i].zero_soldier_alive = false
			engine.clear_damage_death_status(turn.side, i, targets[i])
			engine.record_effect(result, turn, side, i, id, loss,
				"落雷击中" + targets[i].name + "，损失 " + str(loss) + " 兵。")
		return

	var tactic = SanguowaiTactics.rows()[source]
	var target: int = BattleTypes.BattleCommand.ALL_TARGETS
	if id == OfficerLoot.STRATEGY_BOOK and tactic.cursor_attribute != 0 and source != 0x13:
		target = engine.select_target(engine.units(turn.side if tactic.cursor_attribute == 1 else turn.side ^ 1))
	turn.command = BattleTypes.BattleCommand.tactic(tactic.id, target)
	engine.resolve_tactic_effect(result, turn, actor, tactic)
