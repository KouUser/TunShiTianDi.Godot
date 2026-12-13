extends RefCounted
class_name SoldierCount

# Original LE16 table 0x33EE0. Only 128 entries are indexed by ASL.
const FIXED_COUNTS: Array = [
	0, 100, 104, 110, 115, 121, 126, 133, 139, 146, 153, 161, 169, 177, 186, 195,
	204, 214, 225, 236, 247, 259, 272, 285, 299, 314, 329, 346, 362, 380, 399, 418,
	439, 460, 483, 506, 531, 557, 585, 613, 643, 675, 708, 742, 779, 817, 857, 899,
	942, 989, 1037, 1088, 1141, 1197, 1255, 1317, 1381, 1449, 1519, 1594, 1672, 1754, 1839,
	1929, 2024, 2123, 2226, 2335, 2450, 2569, 2695, 2827, 2965, 3110, 3262, 3422, 3589, 3765, 3949,
	4142, 4345, 4557, 4780, 5014, 5259, 5516, 5786, 6069, 6365, 6677, 7003, 7346, 7705, 8082, 8477,
	8892, 9326, 9782, 10261, 10763, 11289, 11841, 12420, 13027, 13665, 14333, 15034, 15769, 16540, 17349, 18197,
	19087, 20020, 20999, 22026, 23103, 24233, 25418, 26661, 27965, 29332, 30767, 32271, 33849, 35505, 37241, 39062, 40972
]
# 0x3B575: five curves, one multiplier byte per decade.
const GROWTH: Array = [
	36, 36, 31, 31, 26, 34, 34, 34, 34, 26, 36, 36, 36, 31, 26,
	31, 34, 38, 38, 26, 38, 38, 36, 31, 26
]


static func decode(code: int, level: int = 1) -> int:
	code &= 255
	if code < 128:
		return FIXED_COUNTS[code]
	var curve: int = code & 127
	if curve != 0 and curve != 5 and curve != 10 and curve != 15 and curve != 20:
		push_error("ArgumentOutOfRangeException: code - Not an original five-tiger soldier growth code.")
		return 0
	var value: int = 100
	for step in range(1, maxi(1, level)):
		if step >= 50:
			value = (value + 2000) & 0xFFFFFF
		else:
			@warning_ignore("integer_division")
			value = BattleRules.multiply_q8(value & 65535, 256 + GROWTH[curve + mini(4, step / 10)])
	return value


# Deliberate deviation: the fixed-code generals no longer keep a
# permanent army cap. Each level adds one tenth of the general's own
# table value, so every general grows while the ratio between
# different bases is preserved forever (no shared ceiling can flatten
# them). The 24-bit bound matches the growth-code +2000 branch mask.
static func fixed_cap(code: int, level: int = 1) -> int:
	var base_value: int = FIXED_COUNTS[code & 255]
	@warning_ignore("integer_division")
	var grown: int = base_value + maxi(0, level - 1) * maxi(1, base_value / 10)
	return mini(0xFFFFFF, grown)


# The single ally army-cap curve: original growth codes decode through
# the five ROM curves; fixed codes gain their tenth per level above.
static func ally_cap(code: int, level: int = 1) -> int:
	return decode(code, level) if (code & 128) != 0 else fixed_cap(code, level)


static func enemy(code: int) -> int:
	return FIXED_COUNTS[code & 127]
