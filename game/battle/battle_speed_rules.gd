extends RefCounted
class_name BattleSpeedRules

# E794/E79C, including the literal phase0 overlap with identityD7.
# Normal campaign phases are1..8; phase0 is retained as source data.
const STORY_FACTORS: Array = [0x00D7, 0x0100, 0x0140, 0x0180, 0x01C0, 0x01E6, 0x0219, 0x0200, 0x0200]


static func has_story_growth(general_id: int) -> bool:
	match general_id:
		0x41, 0x9D, 0xA9, 0xAA, 0xAC, 0xAD, 0xB0, 0xD5, 0xD7:
			return true
	return false


static func resolve(general_id: int, base_speed: int, story_phase: int, physical_bag) -> int:
	var speed: int = base_speed & 255
	if has_story_growth(general_id):
		if story_phase < 0 or story_phase >= STORY_FACTORS.size():
			push_error("ArgumentOutOfRangeException: storyPhase")
			return 0
		# E75B stores only10, even if C15F also produced a high byte.
		speed = BattleRules.multiply_q8(speed, STORY_FACTORS[story_phase]) & 255
	if physical_bag != null:
		for at in range(8):
			if at >= physical_bag.size():
				break
			if physical_bag[at] == 0x21:
				return mini(255, speed + (speed >> 1))
	return speed
