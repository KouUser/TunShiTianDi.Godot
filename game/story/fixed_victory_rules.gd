extends RefCounted
class_name FixedVictoryRules

const DIALOGUES: Array = [
	202, 202, 202, -1, -1, 214, -1, 293, -1, -1,
	295, -1, -1, 264, -1, -1, -1, -1, -1, 344,
	-1, -1, -1, -1, -1, -1, 463, -1, 784, -1,
	-1, 769, -1, -1, -1, -1, 513, -1, -1, 791,
	795, 794, -1, -1, -1, -1, -1, -1, -1, -1,
	-1, -1, -1, -1, 610, -1, -1, 698, -1, -1,
	-1, -1, 729, -1, -1, -1, 735, -1, -1, -1,
	748, 750, 351, -1, -1, 775, -1, 609, 723, 762,
]


static func dialogue_id(battle_id: int) -> int:
	return -1 if battle_id < 0 or battle_id >= DIALOGUES.size() else DIALOGUES[battle_id]


static func speaker_id(battle_id: int, first_enemy_id: int) -> int:
	# $B028 -> $B01B calls $CFA9 with Sun Quan $57 before its message.
	return 0x57 if battle_id == 0x4D else first_enemy_id
