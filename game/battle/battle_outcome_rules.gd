extends RefCounted
class_name BattleOutcomeRules

enum BattleOutcomeAnimation { NONE, VICTORY, RETREAT, DEFEAT }

const CELEBRATION_FRAMES: int = 120
const RETREAT_POSE_FRAMES: int = 6
const RETREAT_FRAMES_PER_LIVING_OFFICER: int = RETREAT_POSE_FRAMES * 2


static func celebration_gait(frame: int) -> int:
	# A3FE adds3, then the original visible actor's C8A7 adds1.
	var steps: int = maxi(0, mini(CELEBRATION_FRAMES, frame + 1))
	var gait_row: int
	@warning_ignore("integer_division")
	gait_row = steps / 8
	return ((gait_row & 1) << 7) | ((steps % 8) * 4)


static func celebration_animation(frame: int) -> int:
	return celebration_gait(frame) >> 7


static func retreat_duration(living_officers: int) -> int:
	return maxi(0, mini(5, living_officers)) * RETREAT_FRAMES_PER_LIVING_OFFICER


## Original pose byte1=front; byte2 with flag40=left.
static func retreat_direction(frame: int, living_ordinal: int) -> int:
	if living_ordinal < 0:
		return 1
	var local: int = maxi(0, frame) - living_ordinal * RETREAT_FRAMES_PER_LIVING_OFFICER
	return 1 if local < 0 else (2 if local < RETREAT_POSE_FRAMES else 3)


static func living_order(units) -> Array:
	var order: Array[int] = []
	var i: int = 0
	while i < units.size() and i < 5:
		if units[i].is_alive:
			order.append(i)
		i += 1
	return order


static func living_ordinal(order, unit_index: int) -> int:
	return -1 if order == null else order.find(unit_index)
