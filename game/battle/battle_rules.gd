extends RefCounted
class_name BattleRules

# Native ports of arithmetic/table rules verified against this ROM.
# Addresses here refer to the supplied Waixing/Japanese-based ROM, including
# its 16-byte file header. No CPU emulator is used by the Unity runtime.

# CPU $E6A9/$E6BD, files 0x7E6B9 / 0x7E6CD. Q8, not the UI attack stat.
const WEAPON_COEFFICIENTS: Array = [
	12, 25, 38, 56, 84, 128, 192, 435, 289, 655, 1024, 1280, 768, 1536, 1792, 1792, 2048, 2048, 2048, 4096
]
const WEAPON_REQUIRED_STRENGTH: Array = [
	0, 0, 0, 40, 60, 60, 70, 70, 95, 80, 80, 80, 95, 90, 90, 90, 90, 90, 90, 90
]
const WEAPON_REQUIRED_INTELLIGENCE: Array = [
	0, 0, 0, 255, 255, 255, 255, 255, 70, 255, 255, 255, 90, 255, 255, 255, 255, 255, 255, 255
]
# CPU $9950, file 0x39960. A critical hit selects 0x33 instead.
const PHYSICAL_VARIANCE: Array = [20, 23, 23, 23, 25, 25, 25, 25, 25, 25, 25, 25, 23, 23, 23, 20]
# CPU $99B8/$99C8: the low/high halves form 16 Q8 tactic multipliers.
const TACTIC_VARIANCE: Array = [153, 204, 204, 204, 256, 256, 256, 256, 256, 256, 256, 256, 307, 307, 358, 358]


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


static func soldier_digits_multiplier(soldiers: int) -> int:
	if soldiers <= 0:
		return 0
	var digits: int = 1
	var n: int = soldiers
	while n >= 10:
		digits += 1
		@warning_ignore("integer_division")
		n = n / 10
	return digits * digits


## 扩展装备的 weapon_index 只表示动作类别，伤害和布阵估算都取实际攻击。
static func weapon_coefficient(unit) -> int:
	if unit.loot_weapon_id != 0:
		return OfficerLoot.damage_coefficient(unit.attack)
	return WEAPON_COEFFICIENTS[clampi(unit.weapon_index, 0, 19)]


## 命中后的奋战概率，x 为成功数，y 为总数。会心枪和背水阵共用一档。
static func critical_odds(actor, formation: int) -> Vector2i:
	var boosted: bool = actor.loot_weapon_id == OfficerLoot.CRITICAL_SPEAR or formation == FormationRules.FormationId.BACKWATER
	var base := 54 if boosted else 16
	if actor.accessory == OfficerLoot.BENHU_TALLY:
		# 以 1280 为分母，精确叠加 4/5，其他装备仍按原来的随机字节判定。
		return Vector2i(mini(1280, base * 5 + 1024), 1280)
	return Vector2i(base, 256)


## castleMultiplier: Original battle table Q8 multiplier;
## use 256 for no castle reduction/random encounters.
static func physical_damage(attacker, target, variance_index: int,
		critical: bool = false, castle_multiplier: int = 256,
		guard: bool = false, doubled: bool = false, ambush: bool = false, infiltrate: bool = false,
		formation_attack: int = 256, formation_defense: int = 256,
		formation_attack_terrain: int = 256, formation_defense_terrain: int = 256,
		garrison_attack: bool = false) -> int:
	if attacker == null or target == null or not attacker.is_alive:
		return 0
	var w: int = maxi(0, mini(19, attacker.weapon_index))
	var damage: int = maxi(0, attacker.strength) * soldier_digits_multiplier(attacker.soldiers)
	var coefficient := weapon_coefficient(attacker)
	if attacker.strength < WEAPON_REQUIRED_STRENGTH[w] and \
			attacker.intelligence < WEAPON_REQUIRED_INTELLIGENCE[w]:
		coefficient >>= 1
	damage = multiply_q8(damage, coefficient)
	damage = multiply_q8(damage, 51 if critical else PHYSICAL_VARIANCE[variance_index & 15])
	var defense := clampi(target.defense, 0, 255)
	# 从荆南起，驻军等级越高越擅长对付重甲。只穿透超过 140 的部分。
	if garrison_attack and attacker.level >= 30 and defense > 140:
		var penetration := mini(40, 25 + (attacker.level - 30) / 2)
		defense -= (defense - 140) * penetration / 100
	damage = multiply_q8(damage, 255 - defense)
	# 守军的训练优势只影响向我方的物理伤害，守军等级固定，追平后加成归零。
	if garrison_attack:
		var lead := clampi(attacker.level - target.level, 0, 15)
		damage = damage * (100 + lead * 3) / 100
	damage = multiply_q8(damage, castle_multiplier)
	# 98C1-98D0 applies castle infiltration before defensive halves,
	# double-strike/ambush and the final+1, preserving truncation.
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
	# 会心已在选取威力系数时结算，击柔和倍击仍在末尾加一前依次生效。
	if guard:
		damage >>= 1
	if doubled:
		damage = (damage << 1) & 0xFFFFFF
	elif ambush:
		damage = multiply_q8(damage, 179)
	return mini(0xFFFFFF, damage + 1)


static func tactic_damage(power: int, actor_ability: int, variance_index: int,
		elemental_protection: bool = false, target_defends: bool = false, guard: bool = false,
		outgoing_halved: bool = false, group_divisor: int = 1, water_source_penalty: bool = false,
		water_incoming_boost: bool = false) -> int:
	var damage: int = multiply_q8(power & 65535, actor_ability & 255)
	damage = multiply_q8(damage & 65535, TACTIC_VARIANCE[variance_index & 15])
	if group_divisor > 1:
		@warning_ignore("integer_division")
		damage = damage / group_divisor
	if water_source_penalty:
		damage >>= 1
	if water_incoming_boost:
		damage <<= 1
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
