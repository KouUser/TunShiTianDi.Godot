## 从七个队列位置选择五名出战武将和三名地图角色。参见 0E:9C89、0E:842F。
## 状态 0x80 表示存活，0xC0 表示存活的军师。
class_name PartyDeploymentRules
extends RefCounted

const PARTY_SLOTS := 7
const BATTLE_SLOTS := 5
const MAP_ACTORS := 3
const NORMAL_ALIVE_STATUS := 0x80
const STRATEGIST_ALIVE_STATUS := 0xC0

## New reference-ROM 0E:9C89 battle slots and 0E:842F map actors.

## Ordinary living members in formation order, then one living strategist
## if a battle place remains. The fallback searches physical slots 6..0.
static func battle_physical_slots(formation_slots, statuses) -> Array:
	if not _require_tables(formation_slots, statuses):
		return []
	var result := []
	for i in range(PARTY_SLOTS):
		if result.size() >= BATTLE_SLOTS:
			break
		var slot: int = formation_slots[i]
		if slot >= 0 and slot < PARTY_SLOTS and statuses[slot] == NORMAL_ALIVE_STATUS:
			result.append(slot)
	if result.size() < BATTLE_SLOTS:
		for slot in range(PARTY_SLOTS - 1, -1, -1):
			if statuses[slot] == STRATEGIST_ALIVE_STATUS:
				result.append(slot)
				break
	return result


## First three living formation entries; C0 strategist is included.
static func map_physical_slots(formation_slots, statuses) -> Array:
	if not _require_tables(formation_slots, statuses):
		return []
	var result := []
	for i in range(PARTY_SLOTS):
		if result.size() >= MAP_ACTORS:
			break
		var slot: int = formation_slots[i]
		if slot < 0 or slot >= 0x80:
			break
		if slot < PARTY_SLOTS and (statuses[slot] & 0x80) != 0:
			result.append(slot)
	return result


static func _require_tables(formation_slots, statuses) -> bool:
	if formation_slots == null or formation_slots.size() < PARTY_SLOTS:
		push_error("ArgumentException: Seven formation entries are required. (formationSlots)")
		return false
	if statuses == null or statuses.size() < PARTY_SLOTS:
		push_error("ArgumentException: Seven physical status bytes are required. (statuses)")
		return false
	return true
