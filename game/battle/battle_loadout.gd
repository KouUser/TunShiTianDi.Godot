extends RefCounted
class_name BattleLoadout


static func available_tactics(database: RomDatabase, officer_id: int, level: int) -> Array:
	return SanguowaiTactics.player_tactics(officer_id, level)


static func available_field_tactics(officer_id: int, level: int) -> Array:
	return SanguowaiTactics.player_tactics(officer_id, level, true)


## 守军防具按原防具档次搭配，三列为护甲、头盔、盾牌的物品编号。
const GUARD_ARMOR := [
	[0x58, 0, 0], [0x59, 0, 0], [0x5A, 0, 0], [0x5A, 0x68, 0],
	[0x59, 0x69, 0], [0x5B, 0x68, 0], [0x5E, 0, 0], [0x5C, 0x68, 0],
	[0x5B, 0x69, 0x131], [0x5C, 0x69, 0x132], [0x60, 0x6A, 0x132], [0x5C, 0x69, 0x134],
	[0x60, 0x6B, 0x135], [0x5D, 0x6A, 0x133], [0x61, 0x6A, 0x137], [0x61, 0x6B, 0x136],
]
const ACCESSORY_BONUS := 20

# 每章按剑、刀、枪、斧、弓五类抽取其一。盾牌与武器均为实际装备。
const VETERAN_WEAPONS := [
	[], [], [0x10A, 0x11E, 0x114, 0x10F, 0x119],
	[0x10B, 0x11E, 0x45, 0x110, 0x11A],
	[0x10B, 0x48, 0x45, 0x110, 0x11B],
	[0x46, 0x48, 0x49, 0x13D, 0x145],
	[0x4C, 0x48, 0x141, 0x13A, 0x146],
	[0x138, 0x123, OfficerLoot.CRITICAL_SPEAR, 0x14D, 0x147],
	[0x4F, 0x13C, 0x143, 0x13E, 0x147],
]
const VETERAN_SHIELDS := [0, 0, 0x132, 0x133, 0x134, 0x135, 0x136, 0x137, 0x14B]
const VETERAN_ARMOR := [0, 0, 3, 5, 7, 8, 9, 10, 10]
const GUARD_WEAPON := [0, 0, 3, 4, 5, 7, 13, 13, 14]
const GUARD_DEFENSE := [0, 0, 4, 7, 8, 9, 12, 12, 14]
const GUARD_TROOPS := [0, 0, 100, 120, 150, 240, 450, 420, 210]


static func equip_veteran(database, unit, chapter: int, choice: int) -> void:
	unit.is_veteran = true
	unit.name = "精锐兵"
	unit.strength = mini(235, unit.strength + chapter * 12)
	unit.agility += 16
	unit.max_soldiers *= 2
	unit.soldiers = unit.max_soldiers
	unit.weapon = VETERAN_WEAPONS[chapter][choice]
	var gear: Array = GUARD_ARMOR[VETERAN_ARMOR[chapter]]
	unit.armor = gear[0]
	unit.helmet = gear[1]
	unit.shield = VETERAN_SHIELDS[chapter]
	apply_equipment(database, unit)


## 在固定等级的兵力上按章节补齐守军装备，重要据点另有近卫增援。
static func reinforce_garrison(database, unit, battle_id: int, chapter: int, leader: bool) -> void:
	if chapter == 1:
		# 黄巾军先补随行士兵的基础装备，三兄弟按驻军等级成长。
		if unit.id <= 4:
			unit.strength += 16
			equip_enemy(database, unit, 3, 1)
		return
	var stronghold := OfficerLoot.BOSS_DROPS.has(battle_id) or battle_id in [28, 61, 0x47, 77]
	var bonus := 8 + mini(chapter, 6) * 3
	if not stronghold and unit.id <= 4:
		unit.strength = mini(220, unit.strength + 8 * chapter)
		unit.agility += 16
		equip_enemy(database, unit, GUARD_WEAPON[chapter] - 1, GUARD_DEFENSE[chapter] - 1)
		bonus += 10 * chapter
	if stronghold:
		# 最后两场连续作战，保留强攻和八卦阵，避免高防、高兵力重复叠加。
		if chapter == 8:
			bonus = 12 if leader else 5
		else:
			bonus += (14 if leader else 8) + chapter * (4 if leader else 2)
		if unit.id <= 4:
			unit.name = "近卫兵"
			unit.strength = mini(240, unit.strength + 12 * chapter)
			unit.agility += 32
			equip_enemy(database, unit, GUARD_WEAPON[chapter], GUARD_DEFENSE[chapter])
			bonus += GUARD_TROOPS[chapter]
		elif chapter >= 3 and chapter < 8:
			var gear: Array = GUARD_ARMOR[GUARD_DEFENSE[chapter]]
			for part in 3:
				var field: String = OfficerInventory.SLOTS[part + 1]
				var current: int = unit.get(field)
				if gear[part] != 0 and (current == 0 or database.item(gear[part]).defense > database.item(current).defense):
					unit.set(field, gear[part])
			apply_equipment(database, unit)
	# 守军兵力仍按 16 位结算经验。
	unit.max_soldiers = mini(65535, unit.max_soldiers * (100 + bonus) / 100)
	unit.soldiers = unit.max_soldiers


# 普通守军只从常规装备里选。按一回合的伤害系数找相近档次，避免越级配到名器。
const REGULAR_WEAPONS := {
	WeaponRules.SWORD: [0x108, 0x41, 0x109, 0x10A, 0x10B, 0x46, 0x4C, 0x4D, 0x138],
	WeaponRules.BLADE: [0x11C, 0x11D, 0x11E, 0x48, 0x123],
	WeaponRules.SPEAR: [0x112, 0x113, 0x43, 0x114, 0x44, 0x45, 0x49, 0x4A, 0x141],
	WeaponRules.AXE: [0x40, 0x42, 0x10F, 0x110, 0x13A],
	WeaponRules.BOW: [0x118, 0x119, 0x11A, 0x11B, 0x47, 0x145, 0x4B, 0x146, 0x147],
}


static func _weapon_power(item) -> int:
	var power: int = OfficerLoot.damage_coefficient(item.attack) if OfficerLoot.is_extended(item.id) else item.damage_coefficient
	return power * (2 if item.two_attacks else 1)


static func _regular_weapon(database, officer_id: int, weapon_index: int) -> int:
	var base := 0x3F + clampi(weapon_index, 1, 19)
	var category := WeaponRules.for_officer(officer_id)
	if category == 0 or WeaponRules.family(base) == category:
		return base
	var target := _weapon_power(database.item(base))
	var closest := 0
	var gap := 0
	for item in REGULAR_WEAPONS[category]:
		var distance := absi(_weapon_power(database.item(item)) - target)
		if closest == 0 or distance < gap:
			closest = item
			gap = distance
	return closest


static func equip_enemy(database, unit, weapon_index: int, defense_index: int, battle_id: int = -1) -> void:
	# 黄巾三城逐步换装。首战不用跨章武器，复战由张宝持昆吾剑。
	if battle_id >= 0 and battle_id <= 2:
		weapon_index = mini(weapon_index, 1 if battle_id == 0 else 2)
		defense_index = mini(defense_index, 2 + battle_id)
	elif battle_id in [3, 5]:
		weapon_index = mini(weapon_index, 2)
		defense_index = mini(defense_index, 4)
	# 荆南以后，普通守军的旧防具会落后两个章节，按驻防地补齐护具。
	elif battle_id >= 0x1B and battle_id < 0x37:
		var tier := 9 if battle_id < 0x20 else (11 if battle_id < 0x28 else 12)
		defense_index = maxi(defense_index, tier)
	unit.weapon = OfficerLoot.boss_weapon(battle_id, unit.id)
	if unit.weapon == 0:
		unit.weapon = OfficerLoot.trophy_weapon(unit.id)
	if unit.weapon == 0:
		unit.weapon = OfficerLoot.signature_weapon(unit.id)
	if unit.weapon == 0:
		unit.weapon = _regular_weapon(database, unit.id, weapon_index)
	var gear: Array = GUARD_ARMOR[defense_index & 15]
	unit.armor = gear[0]
	unit.helmet = gear[1]
	unit.shield = gear[2]
	apply_equipment(database, unit)


## 装备面板试穿和战斗共用这一计算。试穿只替换本地的一个部位。
static func equipment_totals(database, owner, group: int = -1, replacement: int = 0) -> Vector2i:
	var weapon = database.item(replacement if group == 0 else owner.weapon)
	var defense := 0
	for i in range(1, 4):
		var id: int = replacement if i == group else owner.get(OfficerInventory.SLOTS[i])
		var piece = database.item(id) if id != 0 else null
		if piece != null:
			defense += piece.defense
	return Vector2i(weapon.attack if weapon != null else 0, mini(255, defense))


static func apply_equipment(database, unit) -> void:
	var totals := equipment_totals(database, unit)
	unit.attack = totals.x
	unit.defense = totals.y
	var helmet = database.item(unit.helmet) if unit.helmet != 0 else null
	unit.helmet_defense = helmet.defense if helmet != null else 0
	var armor = database.item(unit.armor) if unit.armor != 0 else null
	var shield = database.item(unit.shield) if unit.shield != 0 else null
	unit.armor_defense = (armor.defense if armor != null else 0) + (shield.defense if shield != null else 0)
	unit.weapon_index = 0 if unit.weapon == 0 else unit.weapon - 0x3F
	unit.loot_weapon_id = 0
	unit.loot_weapon_strikes_twice = false
	if OfficerLoot.is_extended(unit.weapon):
		var weapon = database.item(unit.weapon)
		unit.loot_weapon_id = unit.weapon
		unit.loot_weapon_strikes_twice = weapon.two_attacks
		unit.weapon_index = OfficerLoot.weapon_pose(weapon.kind)


# Without6010/physical-bag context this public factory deliberately
# retains raw speed. Character level is not a story-phase substitute.
static func from_character(database: RomDatabase, id: int, level: int = 1, enemy: bool = false,
		garrison_level: int = 0, battle_id: int = -1):
	var source = database.character(id)
	if source == null:
		push_error("ArgumentOutOfRangeException: id")
		return null
	if enemy:
		var profile = NostalgicOfficer.get_entry(id)
		level = garrison_level if garrison_level > 0 else (profile.enemy_level if profile != null else 1)
	var soldiers: int = NostalgicOfficer.army_cap(source, level, enemy)
	var unit = BattleTypes.BattleUnit.new()
	unit.id = id
	unit.level = level
	unit.name = source.name
	unit.strength = source.strength
	unit.intelligence = source.intelligence
	unit.agility = source.agility
	unit.soldiers = soldiers
	unit.max_soldiers = soldiers
	if enemy:
		# 可招降的守将在攻城胜利后也会进入野战名单。
		unit.can_reappear_in_field = not source.npc_template and source.chapter >= 1 and source.chapter <= 8 \
				and (source.initial_encounter != 0 or source.recruit_enabled != 0)
		equip_enemy(database, unit, source.weapon_id, source.defense_index, battle_id)
		unit.accessory = OfficerLoot.enemy_accessory(id, battle_id)
		unit.max_soldiers = troop_limit(soldiers, unit.accessory, true)
		unit.soldiers = unit.max_soldiers
		unit.intelligence = intellect(unit.intelligence, unit.accessory)
	else:
		unit.weapon_index = source.weapon_id
		unit.attack = source.attack
		unit.defense = source.defense
		unit.armor_defense = source.defense
	unit.tactic_ids = SanguowaiTactics.enemy_tactics(id, level, unit.intelligence, unit.strength) if enemy else SanguowaiTactics.player_tactics(id, level)
	return unit


static func from_party(database: RomDatabase, state, member):
	if state == null:
		push_error("ArgumentNullException: state")
		return null
	if member == null:
		push_error("ArgumentNullException: member")
		return null
	var unit = from_character(database, member.id, state.level)
	unit.agility = initial_speed(database, state, member.id, member.physical_slot)
	unit.soldiers = member.soldiers
	unit.max_soldiers = member.maximum_soldiers
	unit.zero_soldier_alive = member.soldiers == 0 and member.zero_soldier_alive
	for slot in OfficerInventory.SLOTS:
		unit.set(slot, member.get(slot))
	apply_equipment(database, unit)
	unit.agility = accessory_stat(unit.agility, member.accessory, OfficerLoot.SPEED_SHOES)
	unit.strength = accessory_stat(unit.strength, member.accessory, OfficerLoot.XIANG_YU_GLOVES)
	unit.intelligence = intellect(unit.intelligence, unit.accessory)
	unit.copy_items_from(member)
	return unit


static func troop_limit(base: int, item: int, enemy: bool = false) -> int:
	if item != OfficerLoot.TIGER_TALLY:
		return base
	# 我方历练成长可超过 65535，只有敌方沿用原来的虎符上限。
	var boosted := base * 120 / 100
	return mini(65535, boosted) if enemy else boosted


static func intellect(base: int, item: int) -> int:
	return accessory_stat(base, item, OfficerLoot.MENGDE_BOOK)


static func tactic_damage(base: int, actor, target, terrain_percent: int = 100,
		target_formation: int = FormationRules.FormationId.SCATTER) -> int:
	var attack: int = 100 + OfficerLoot.TACTIC_DAMAGE_BONUSES.get(actor.accessory, 0)
	var defense := 90 if target.accessory == OfficerLoot.JADE_GUI else 100
	# 阵法、地形和饰品一起取整，群攻分摊和陷井的基础上限已在此前结算。
	var incoming := FormationRules.incoming_tactic_multiplier(target_formation)
	return roundi(base * attack * defense * terrain_percent * incoming / (1000000.0 * 256))


static func accessory_stat(base: int, equipped: int, required: int) -> int:
	return mini(maxi(255, base), base + ACCESSORY_BONUS) if equipped == required else base


static func initial_speed(database: RomDatabase, state, id: int, physical_slot: int) -> int:
	if database == null:
		push_error("ArgumentNullException: database")
		return 0
	if state == null:
		push_error("ArgumentNullException: state")
		return 0
	var source = database.character(id)
	if source == null:
		push_error("ArgumentOutOfRangeException: id")
		return 0
	var bytes: Array = [0, 0, 0, 0, 0, 0, 0, 0]
	if physical_slot >= 0 and physical_slot < 7:
		var member = state.member_at_physical_slot(physical_slot)
		var vacant = null if member != null or state.vacant_slots == null else _find_vacant(state.vacant_slots, physical_slot)
		var bag = member.inventory if member != null else (null if vacant == null else vacant.inventory)
		var weapon: int = member.weapon if member != null else (0 if vacant == null else vacant.weapon)
		var armor: int = member.armor if member != null else (0 if vacant == null else vacant.armor)
		var helmet: int = member.helmet if member != null else (0 if vacant == null else vacant.helmet)
		if bag != null:
			for at in range(8):
				if at >= bag.size():
					break
				var raw: int = bag[at]
				bytes[at] = raw | 128 if raw != 0 and raw < 128 and (raw == weapon or raw == armor or raw == helmet) else raw
	elif physical_slot >= 7 and physical_slot < 12 and state.shared_item_slots != null:
		# E085 uses physical7..11. Their6100+8*slot bytes alias
		# shared6138..615F, not the enemy's Native Inventory list.
		var start: int = (physical_slot - 7) * 8
		for at in range(8):
			if start + at >= state.shared_item_slots.size():
				break
			bytes[at] = state.shared_item_slots[start + at]
	var profile = NostalgicOfficer.get_entry(id)
	return BattleSpeedRules.resolve(-1 if profile != null and profile.has_reference == true else id, source.agility, state.story_phase, bytes)


static func _find_vacant(vacant_slots, physical_slot: int):
	for slot in vacant_slots:
		if slot.physical_slot == physical_slot:
			return slot
	return null


static func restored_strategy_points(intelligence: int, maximum: int) -> int:
	if intelligence < NostalgicOfficer.ADVISER_INTELLIGENCE:
		return 0
	@warning_ignore("integer_division")
	return maxi(0, maximum) * mini(255, intelligence) / 255


## 军师贡献全部个人谋略，其余随队智将按面板数值合计后再取三分之一。
static func party_strategy_capacity(database: RomDatabase, state: GameState) -> int:
	if state.strategist_id < 0:
		return 0
	var strategist_points := 0
	var other_points := 0
	for member in state.party:
		if not state.is_alive(member) or not state.formation.has(member.id):
			continue
		var officer = database.character(member.id)
		if officer == null:
			continue
		var intelligence := intellect(officer.intelligence, member.accessory)
		var points := restored_strategy_points(intelligence, state.maximum_sp)
		if member.id == state.strategist_id:
			strategist_points = points
		else:
			other_points += points
	if strategist_points == 0:
		return 0
	@warning_ignore("integer_division")
	return strategist_points + other_points / 3


## 换人只改变可用上限，整队已消耗的点数始终只扣一次。
static func available_strategy_points(capacity: int, spent: int) -> int:
	return maxi(0, capacity - maxi(0, spent))
