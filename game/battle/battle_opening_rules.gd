extends RefCounted
class_name BattleOpeningRules

# AEB8 + AF6B/AFC3, includes unused fixed battle slots faithfully.
const DIALOGUE_IDS: Array = [166, 183, 174, -1, -1, -1, 291, 292, 641, 647, 294, 296, 645, 263, 640, 641, 643, 645, 643, 647, 644, 646, 642, -1, 641, 647, 621, -1, 640, 644, 645, 768, 640, 644, 642, 645, 512, 646, 641, 640, 645, 642, 647, 640, 646, 643, 641, 646, 641, 640, -1, 644, 641, 642, -1, 646, 642, 697, 640, 645, 644, 702, 728, 642, 643, 646, 734, 644, 640, 641, 743, 749, 350, 0, 0, 774, -1, 608, 720, -1]
# E11E-E13F compares eight bytes at E190, including the original
# adjacent instruction bytes. Retain actual behavior of this ROM.
const SPECIAL_MUSIC_BYTES: Array = [54, 71, 32, 142, 237, 76, 13, 209]


static func taunt_dialogue(battle_id: int) -> int:
	return DIALOGUE_IDS[battle_id] if battle_id >= 0 and battle_id < DIALOGUE_IDS.size() else -1


static func taunt_speaker(battle_id: int, first_enemy_id: int) -> int:
	return 0x57 if battle_id == 0x4d else first_enemy_id


static func forces_enemy_surprise(battle_id: int) -> bool:
	return battle_id == 0x39 or battle_id == 0x3D or battle_id == 0x4E or battle_id == 0x48


static func is_special_music_battle(battle_id: int) -> bool:
	return battle_id >= 0 and SPECIAL_MUSIC_BYTES.find(battle_id & 255) >= 0


static func music_id(battle_id: int, first_enemy_id: int, rift_stage: int = 0) -> int:
	if battle_id == TimeRiftBattle.PATROL:
		return SoundRules.RIFT_PATROL_MUSIC
	if TimeRiftBattle.is_guard(battle_id):
		# 二代 $E2C4 的决战表命中袁术、刘璋和司马懿。鲁城曹操和司马师沿用剧情战曲。
		if battle_id == TimeRiftBattle.FINAL or rift_stage in [1, 2]:
			return SoundRules.RIFT_DECISIVE_MUSIC
		return SoundRules.RIFT_STORY_MUSIC
	var id: int = 0x80 if battle_id < 0 else battle_id & 255
	if SPECIAL_MUSIC_BYTES.find(id) >= 0:
		return 0x25
	return 0x26 if id < 0x80 else (0x24 if first_enemy_id >= 8 else 0x23)


static func appearance_indices(enemies) -> Array:
	var result: Array = []
	for i in range(enemies.size()):
		if i == 0 or enemies[i].id != enemies[i - 1].id:
			result.append(i)
	return result


# 9BAB-9BC0 scans all 25 original D774/D78D offsets: a full 5x5
# square, including the current tile. Only behavior 0x10 is water.
static func water_nearby(db, x: int, y: int, category: int, map_variants = null, place := -1) -> bool:
	return nearby_terrain(db, x, y, category, map_variants, 0x10, -1, place)


# Translate the source wood/rock terrain test to this world's forest
# (03) and mountain (04) tiles, with the same five-by-five search.
static func wood_nearby(db, x: int, y: int, category: int, map_variants, place := -1) -> bool:
	return nearby_terrain(db, x, y, category, map_variants, 3, 4, place)


static func nearby_terrain(db, x: int, y: int, category: int, map_variants,
		first: int, second: int = -1, place := -1) -> bool:
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var behavior: int = db.behavior_at(x + dx, ViewportRules.offset_tile_y(y, dy), category, map_variants, place)
			if behavior == first or behavior == second:
				return true
	return false


class DefeatLocation extends RefCounted:
	var table_row: int = 0
	var place: int = 0
	var x: int = 0
	var y: int = 0
	var town_place: int = 0
	var town_x: int = 0
	var town_y: int = 0
	var world_x: int = 0
	var world_y: int = 0
	var location_stack: Array = []


class DefeatDestination extends RefCounted:
	# bank0D 9FDA; 6012..6021. 6011 is reset to stack depth 2.
	const ROWS: Array = [
		[0, 127, 5, 0, 2, 1, 6, 28, 9, 7, 7, 19, 9, 23, 12, 23],
		[0, 126, 3, 0, 11, 3, 8, 1, 11, 7, 7, 18, 13, 7, 12, 1],
		[0, 111, 10, 0, 7, 18, 8, 30, 9, 8, 10, 10, 13, 9, 15, 29],
		[0, 106, 12, 0, 7, 18, 8, 30, 11, 8, 2, 9, 13, 22, 15, 26],
		[0, 102, 21, 0, 7, 18, 8, 30, 13, 5, 13, 16, 13, 10, 15, 25],
		[0, 100, 29, 0, 7, 18, 8, 30, 9, 18, 3, 14, 7, 29, 7, 30],
		[0, 93, 36, 0, 7, 18, 8, 30, 11, 12, 1, 7, 7, 25, 7, 20],
		[0, 87, 39, 0, 7, 18, 8, 30, 9, 16, 13, 19, 9, 30, 15, 20],
		[0, 81, 53, 0, 7, 18, 8, 30, 13, 9, 5, 14, 0, 26, 14, 10],
	]

	static func resolve(current_court: int, inherited_xu_zhou: bool):
		var row: int = 0
		if inherited_xu_zhou:
			for i in range(8, 0, -1):
				if ROWS[i][1] == current_court:
					row = i
					break
		var raw: Array = ROWS[row].duplicate()
		var loc = DefeatLocation.new()
		loc.table_row = row
		loc.place = raw[2]
		loc.x = raw[6] + 16 * raw[7]
		loc.y = raw[4] + 16 * raw[5]
		loc.town_place = raw[1]
		loc.town_x = raw[14] + 16 * raw[15]
		loc.town_y = raw[12] + 16 * raw[13]
		loc.world_x = raw[10] + 16 * raw[11]
		loc.world_y = raw[8] + 16 * raw[9]
		loc.location_stack = raw
		return loc
