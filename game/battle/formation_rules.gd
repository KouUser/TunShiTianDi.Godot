extends RefCounted
class_name FormationRules

enum FormationId {
	SCATTER = 0,
	CRANE = 1,
	WHITE_HORSE = 2,
	SQUARE = 3,
	FISH = 4,
	ARROW = 5,
	LINE = 6,
	BACKWATER = 7,
	SILENCE = 8,
	BAGUA = 9,
}

## Shared formation rules from the merged design, section 6.5.
## Array columns are fixed officer slots ordered from one wing to the other.
const BREAK_TACTIC_ID: int = 0x70
const IDENTIFY_TACTIC_ID: int = 0x75
const SLOT_COUNT: int = 5

const SILENCE_TURNS: Array = [5, 4, 3, 5, 4, 6, 5, 4, 3, 5, 4, 6, 5, 2, 7, 5]
const ATTACK: Array = [
	[256, 256, 256, 256, 256], [307, 307, 384, 307, 307], [256, 256, 256, 256, 256],
	[409, 307, 409, 307, 409], [25, 384, 384, 384, 25], [12, 192, 460, 192, 12],
	[384, 384, 384, 384, 384], [512, 512, 512, 512, 512], [256, 256, 256, 256, 256],
	[256, 256, 256, 256, 256]
]
const DEFENSE: Array = [
	[256, 256, 256, 256, 256], [256, 281, 332, 281, 256], [256, 256, 256, 256, 256],
	[204, 153, 204, 153, 204], [128, 153, 153, 153, 128], [25, 179, 256, 179, 25],
	[358, 358, 358, 358, 358], [384, 384, 384, 384, 384], [128, 128, 128, 128, 128],
	[256, 256, 256, 256, 256]
]
const SPEED_BYTES: Array = [
	[0, 0, 0, 0, 0], [0, 0, 0, 0, 0], [30, 20, 20, 10, 10], [236, 226, 236, 226, 236],
	[0, 0, 0, 0, 0], [0, 251, 0, 251, 0], [10, 10, 10, 10, 10], [0, 0, 0, 0, 0],
	[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]
]


static func is_known(id: int) -> bool:
	return id >= 0 and id <= FormationId.BAGUA


static func name(id: int) -> String:
	return SanguowaiTactics.formation(id if is_known(id) else FormationId.SCATTER).name


static func cost(id: int) -> int:
	return SanguowaiTactics.formation(id if is_known(id) else FormationId.SCATTER).sp_cost


static func level(id: int) -> int:
	return SanguowaiTactics.formation(id if is_known(id) else FormationId.SCATTER).learned_at_levels[0]


static func can_carry(id: int) -> bool:
	return is_known(id) and id < FormationId.BACKWATER


static func can_maintain(id: int, alive: int) -> bool:
	return id == FormationId.SCATTER or \
		is_known(id) and alive >= (5 if id == FormationId.BAGUA else 4)


const MENU_ORDER: Array = [
	FormationId.SCATTER, FormationId.CRANE, FormationId.SQUARE, FormationId.WHITE_HORSE,
	FormationId.FISH, FormationId.ARROW, FormationId.LINE, FormationId.BACKWATER,
	FormationId.SILENCE, FormationId.BAGUA
]


static func reflection_gate(opening: int) -> int:
	return (opening + 1) % SLOT_COUNT


static func white_horse_counter(own: int, opposing: int) -> bool:
	return own == FormationId.WHITE_HORSE and opposing == FormationId.SQUARE


static func has_rough_terrain_modifier(id: int) -> bool:
	return id >= FormationId.SQUARE and id <= FormationId.LINE


static func attack_multiplier(own: int, opposing: int, slot: int, flat: bool) -> int:
	if white_horse_counter(opposing, own):
		return 256
	@warning_ignore("integer_division")
	return ATTACK[own][slot] * attack_terrain_multiplier(own, opposing, flat) / 256


static func defense_multiplier(own: int, opposing: int, slot: int, flat: bool) -> int:
	if white_horse_counter(opposing, own) or own == FormationId.SILENCE and opposing == FormationId.SILENCE:
		return 256
	@warning_ignore("integer_division")
	return DEFENSE[own][slot] * defense_terrain_multiplier(own, opposing, flat) / 256


static func attack_terrain_multiplier(own: int, opposing: int, flat: bool) -> int:
	if flat or white_horse_counter(opposing, own):
		return 256
	if own == FormationId.CRANE:
		return 230
	return 204 if has_rough_terrain_modifier(own) else 256


static func defense_terrain_multiplier(own: int, opposing: int, flat: bool) -> int:
	return 307 if (not flat and has_rough_terrain_modifier(own) and not white_horse_counter(opposing, own)) else 256


static func castle_multiplier(own: int, opposing: int, slot: int, previous: int) -> int:
	if own == FormationId.SQUARE and opposing != FormationId.WHITE_HORSE and (slot & 1) == 0:
		@warning_ignore("integer_division")
		return previous + (256 - previous) / 2
	return previous


static func speed(id: int, slot: int, agility: int, flat: bool) -> int:
	var adjustment: int = SPEED_BYTES[id][slot]
	if flat and (id == FormationId.SQUARE or id == FormationId.FISH):
		adjustment = (adjustment + 0xF6) & 255
	return maxi(0, agility - adjustment) if (adjustment & 128) != 0 else mini(255, agility + adjustment)


static func hit_threshold(own: int, opposing: int, threshold: int) -> int:
	if opposing == FormationId.FISH or opposing == FormationId.BAGUA:
		return threshold >> 1
	if own == FormationId.ARROW or own == FormationId.SILENCE and opposing != FormationId.SILENCE:
		return threshold + 3
	return threshold


## 所有伤害计策按实际受击方的阵法结算。与普攻倍率一样，256 表示原值。
static func incoming_tactic_multiplier(formation: int) -> int:
	match formation:
		FormationId.WHITE_HORSE: return 384
		FormationId.BACKWATER: return 512
		_: return 256


static func blocks_retreat(id: int) -> bool:
	return id == FormationId.BACKWATER


static func blocks_tactic(own: int, opposing: int, tactic_id: int) -> bool:
	if own == FormationId.BACKWATER:
		return tactic_id >= 1 and tactic_id <= 0x0A or tactic_id == 0x1D or tactic_id == 0x1E
	if own != FormationId.SILENCE or opposing == FormationId.SILENCE:
		return false
	return tactic_id >= 0x0B and tactic_id <= 0x0F or tactic_id == 0x13 or tactic_id == 0x14 or \
		tactic_id == 0x19 or tactic_id == 0x1D or tactic_id == 0x1E or \
		tactic_id == 0x5F or tactic_id == 0x6E or tactic_id == 0x72 or \
		tactic_id == SanguowaiTactics.GUARD or tactic_id == SanguowaiTactics.DOUBLE_STRIKE


static func timed_rounds(id: int, roll: int) -> int:
	return 3 + roll % 3 if id == FormationId.BACKWATER else \
		(SILENCE_TURNS[roll & 15] if id == FormationId.SILENCE else 0)
