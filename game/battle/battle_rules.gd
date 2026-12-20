extends RefCounted
class_name BattleRules

# 一代武器档次仅供配装和战利品评估使用。
const WEAPON_COEFFICIENTS: Array = [
	12, 25, 38, 56, 84, 128, 192, 435, 289, 655, 1024, 1280, 768, 1536, 1792, 1792, 2048, 2048, 2048, 4096
]
# 吞二 $A7C1 的相邻两项相同，取 16 档。$A7E1/$A7E7 为连续会心倍率。
const PHYSICAL_VARIANCE := [20, 23, 23, 23, 23, 25, 25, 25, 25, 25, 25, 28, 28, 28, 28, 30]
const CRITICAL_POWER := [309, 358, 409, 512, 768]
# CPU $99B8/$99C8: the low/high halves form 16 Q8 tactic multipliers.
const TACTIC_VARIANCE: Array = [153, 204, 204, 204, 256, 256, 256, 256, 256, 256, 256, 256, 307, 307, 358, 358]

# 武将按战场类型匹配一项专长。阵法的平地判定和水计的临水判定另算。
const TERRAIN_AFFINITIES := {
	BattleBackdrop.BackdropTerrain.PLAINS: 2,
	BattleBackdrop.BackdropTerrain.HILLS: 4,
	BattleBackdrop.BackdropTerrain.FOREST: 6,
	BattleBackdrop.BackdropTerrain.WATER: 8,
}


# File 0x5E010, CPU $8000-$805F: this is usually floor(value*Q8/256),
# but the ROM increments bytes $11/$12 using INC without propagating
# their overflow. Reproduce that behavior, not idealized arithmetic.
static func multiply_q8(value: int, multiplier: int) -> int:
	var lo: int = 0
	var mid: int = 0
	var a: int = value & 255
	var b: int = (value >> 8) & 255
	var c: int = (value >> 16) & 255
	var factor_lo: int = multiplier & 255
	var factor_hi: int = (multiplier >> 8) & 255
	for n in range(24):
		var carry: int = lo >> 7
		lo = (lo << 1) & 255
		var next: int = mid >> 7
		mid = ((mid << 1) | carry) & 255
		carry = next
		next = a >> 7
		a = ((a << 1) | carry) & 255
		carry = next
		next = b >> 7
		b = ((b << 1) | carry) & 255
		carry = next
		next = c >> 7
		c = ((c << 1) | carry) & 255
		if next == 0:
			continue
		var sum: int = lo + factor_lo
		lo = sum & 255
		if sum > 255:
			mid = (mid + 1) & 255
		sum = mid + factor_hi
		mid = sum & 255
		if sum > 255:
			a = (a + 1) & 255
	return mid | (a << 8) | (b << 16)


# 吞二物攻的 24 位定点乘法。$C40C 的 INC 只加第三字节，不再向高位进位。
static func physical_q8(value: int, factor: int) -> int:
	var product := value * factor
	if product <= 0xFFFFFF:
		return product >> 8
	var result := 0
	for bit in range(23, -1, -1):
		result <<= 1
		if value & (1 << bit):
			result = (result & ~0xFFFFFF) | ((result + factor) & 0xFFFFFF)
	return (result >> 8) & 0xFFFFFF


## 旧版装备档位供配装评估，物理结算使用面板攻击。
static func weapon_coefficient(unit) -> int:
	if unit.loot_weapon_id != 0:
		return OfficerLoot.damage_coefficient(unit.attack)
	return WEAPON_COEFFICIENTS[clampi(unit.weapon_index, 0, 19)]


## 普攻落空率。烟盾取 8/256 + 30% = 53/160，与静寂阵取高，不叠加。
static func physical_miss_odds(smoke_shield: bool, formation: int) -> Vector2i:
	if smoke_shield:
		return Vector2i(53, 160)
	return Vector2i(72 if formation == FormationRules.FormationId.SILENCE else 8, 256)


## 命中后的奋战概率，x 为成功数，y 为总数。会心枪和背水阵共用一档。
static func critical_odds(actor, formation: int) -> Vector2i:
	var boosted: bool = actor.loot_weapon_id == OfficerLoot.CRITICAL_SPEAR or formation == FormationRules.FormationId.BACKWATER
	var base := 54 if boosted else 16
	if actor.accessory == OfficerLoot.BENHU_TALLY:
		# 以 1280 为分母，精确叠加 4/5，其他装备仍按原来的随机字节判定。
		return Vector2i(mini(1280, base * 5 + 1024), 1280)
	return Vector2i(base, 256)


static func has_terrain_advantage(officer_id: int, terrain: int) -> bool:
	if not TERRAIN_AFFINITIES.has(terrain):
		return false
	var profile = NostalgicOfficer.get_entry(officer_id)
	return profile != null and profile.terrain == TERRAIN_AFFINITIES[terrain]


## 双方均以实际余兵、武力和武器对抗目标防具。基础防御保证空装时分母非零。
static func _physical_base(attacker, target) -> int:
	var strength := clampi(attacker.strength, 0, 255)
	var attack := clampi(attacker.attack, 1, 255)
	var defense := clampi(target.defense, 0, 255)
	var power: int = (strength + 50) * (attack + 25 + attacker.level)
	var resistance: int = 100 * (defense + 12 + target.level / 2)
	# 兵多时前排接战空间有限，避免优势一方首击直接全灭小队。
	var troops := float(attacker.soldiers)
	if target.max_soldiers > 0 and troops > target.max_soldiers:
		troops = sqrt(troops * target.max_soldiers)
	# 对低防目标仍保留装备收益，避免高攻名器造成数倍溢出。
	return roundi(troops * 1.15 * power / (resistance + 0.05 * power))


static func physical_damage(attacker, target, variance_index: int,
		critical: bool = false, castle_multiplier: int = 256,
		guard: bool = false, doubled: bool = false, ambush: bool = false, infiltrate: bool = false,
		formation_attack: int = 256, formation_defense: int = 256,
		formation_attack_terrain: int = 256, formation_defense_terrain: int = 256,
		battle_terrain: int = BattleBackdrop.BackdropTerrain.NONE) -> int:
	if attacker == null or target == null or not attacker.is_alive:
		return 0
	var damage := (_physical_base(attacker, target) * castle_multiplier) >> 8
	damage = (damage * PHYSICAL_VARIANCE[variance_index & 15]) >> 8
	if critical:
		damage = (damage * CRITICAL_POWER[mini(attacker.critical_streak, CRITICAL_POWER.size() - 1)]) >> 8
	if infiltrate:
		damage = multiply_q8(damage, 281)
	if formation_attack_terrain != 256:
		damage = damage * formation_attack_terrain / 256
	if formation_attack != 256:
		damage = damage * formation_attack / 256
	if formation_defense_terrain != 256:
		damage = damage * formation_defense_terrain / 256
	if formation_defense != 256:
		damage = damage * formation_defense / 256
	if target.defending:
		damage >>= 1
	# 击柔和倍击仍在末尾加一前依次生效。
	if guard:
		damage >>= 1
	if doubled:
		damage = (damage << 1) & 0xFFFFFF
	elif ambush:
		damage = multiply_q8(damage, 179)
	damage += 1
	# 每次命中按攻击者的擅长地形增加本次物理伤害的 1/8，零头舍去。
	if has_terrain_advantage(attacker.id, battle_terrain):
		damage += damage >> 3
	return temper_burst(damage, target.max_soldiers)


## 大部队有纵深。超过半数兵力的单次重击收益递减，仍可追击、集火收尾。
static func temper_burst(damage: int, capacity: int) -> int:
	if capacity <= 0:
		return damage
	var threshold := maxi(5000, capacity / 2)
	if damage <= threshold:
		return damage
	var excess := damage - threshold
	var depth := maxi(1, threshold / 2)
	return threshold + int(float(excess) * depth / (depth + excess))


static func tactic_damage(power: int, actor_ability: int, variance_index: int,
		elemental_protection: bool = false, target_defends: bool = false, guard: bool = false,
		outgoing_halved: bool = false, group_divisor: int = 1) -> int:
	var damage: int = multiply_q8(power & 65535, actor_ability & 255)
	damage = multiply_q8(damage & 65535, TACTIC_VARIANCE[variance_index & 15])
	if group_divisor > 1:
		@warning_ignore("integer_division")
		damage = damage / group_divisor
	if outgoing_halved:
		damage >>= 1
	if elemental_protection:
		damage >>= 1
	if target_defends:
		damage >>= 1
	if guard:
		damage >>= 1
	return mini(0xFFFFFF, damage + 1)


# Original menu retreat $9FB6-$9FD8, thresholds at 0x3A6A6.
static func retreat_threshold(fixed_battle: bool, first_enemy_id: int) -> int:
	return 4 if fixed_battle else (30 if first_enemy_id < 2 else (27 if first_enemy_id < 4 else (24 if first_enemy_id < 8 else 20)))
