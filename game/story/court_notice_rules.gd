## 原版朝廷朝会：bank0D A072 场景投影 + 9E9E 拜访分支。
##
##   Project/ProjectCall 现场构造→返回→只读消费，无“拷贝后各自修改”的用法；返回引用
##   原样返回 result（DialogueId 保留 originalTextId）。GDScript 无异常中止，记录差异。
## - static readonly int[] → const Array（元素值 0x7E… 原样，长度不变）。
## - 无 out/ref 参数。

class_name CourtNoticeRules
extends RefCounted

const TOWNS := [0x7E, 0x6F, 0x6A, 0x66, 0x64, 0x5D, 0x57, 0x51]
const ROOMS := [0x03, 0x0A, 0x0C, 0x15, 0x1D, 0x24, 0x27, 0x35]
const CHAPTER_TEXT := [0xC4, 0x88, 0x88, 0x89, 0x8A, 0x8A, 0x8D, 0x8E, 0x8F, 0x90]

## Original bank0D A072 scene projection and9E9E call branches.


static func town_for_room(room: int) -> int:
	for i in ROOMS.size():
		if ROOMS[i] == room:
			return TOWNS[i]
	return -1


static func is_court_town(town: int) -> bool:
	return TOWNS.has(town)


static func project(phase: int, parent_town: int, current_town: int, pending_town: int,
		cao_pi_state: int, story4: bool, story5: bool,
		original_text_id: int, original_one_time: bool):
	var result := CourtSceneProjection.new()
	result.visible = phase != 1 and parent_town == current_town
	result.dialogue_id = original_text_id
	result.one_time_line = original_one_time
	result.name_table_index = -1
	result.current_town_after_load = current_town
	if not result.visible or pending_town == parent_town:
		return result
	result.one_time_line = false
	if pending_town != 0:
		result.current_town_after_load = pending_town
		result.name_table_index = pending_town
		result.dialogue_id = 0x0CF
		return result
	if phase == 4 and story4:
		result.dialogue_id = 0x2A2
	elif phase == 4 and story5:
		result.dialogue_id = 0x2A4
	else:
		var index: int = phase + (1 if cao_pi_state == 0 else 0)
		if index < 0 or index >= CHAPTER_TEXT.size():
			push_error("ArgumentOutOfRangeException: phase")
			return result
		result.dialogue_id = 0x200 | CHAPTER_TEXT[index]
	return result


static func project_call(phase: int, parent_town: int, current_town: int, pending_town: int, story12: bool):
	var result := CourtCallProjection.new()
	result.current_town_after_call = current_town
	result.name_table_index = -1
	if phase == 1:
		result.first_dialogue = 0x078
	elif parent_town == 0x64 and story12:
		result.first_dialogue = 0x319
	elif parent_town == current_town:
		result.first_dialogue = 0x079
	elif pending_town != 0 and pending_town != parent_town:
		result.current_town_after_call = pending_town
		result.name_table_index = pending_town
		result.first_dialogue = 0x0CE
	elif is_court_town(parent_town):
		result.current_town_after_call = parent_town
		result.first_dialogue = 0x075
		result.requires_arrival_fade = true
	else:
		result.first_dialogue = 0x07A
	return result


class CourtSceneProjection extends RefCounted:
	var visible := false
	var dialogue_id := 0
	var one_time_line := false
	var name_table_index := 0
	var current_town_after_load := 0

	func clone():
		var v := CourtSceneProjection.new()
		v.visible = visible
		v.dialogue_id = dialogue_id
		v.one_time_line = one_time_line
		v.name_table_index = name_table_index
		v.current_town_after_load = current_town_after_load
		return v


class CourtCallProjection extends RefCounted:
	var first_dialogue := 0
	var current_town_after_call := 0
	var name_table_index := 0
	var requires_arrival_fade := false

	func clone():
		var v := CourtCallProjection.new()
		v.first_dialogue = first_dialogue
		v.current_town_after_call = current_town_after_call
		v.name_table_index = name_table_index
		v.requires_arrival_fade = requires_arrival_fade
		return v
