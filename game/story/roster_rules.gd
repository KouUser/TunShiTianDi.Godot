extends RefCounted
class_name RosterRules

enum RosterDestinationKind { PARTY = 0, RESERVE = 1, FULL = 2 }

const PARTY_CAPACITY: int = 7
# The ROM stores 64 slots. Native saves can retain every nonzero officer ID.
const RESERVE_CAPACITY: int = 255
const RESERVE_SLOTS: int = 64
const INVENTORY_PER_SLOT: int = 8
const FIRST_INVENTORY_ADDRESS: int = 0x6100
const LAST_PARTY_INVENTORY_ADDRESS: int = 0x6137
const PREVIEW_INVENTORY_ADDRESS: int = 0x6138
const ALIVE_RESERVE_STATE: int = 0xC0
const DEAD_RESERVE_STATE: int = 0xE0
const DISMISSED_GENERAL_STATE: int = 0x90

# 关兴、张苞满编入队时本就能留在编成所，手动寄存沿用同一规则，仍不可遣散。
const CANNOT_STORE: Array = [0xA8, 0xA9, 0xAA, 0xBC, 0xD5]
const CANNOT_DISMISS: Array = [0xD4, 0x9F, 0xD7, 0x41, 0xB0, 0xAE, 0xAF, 0x9D, 0x42, 0xB1, 0xA4, 0xA0, 0xAC, 0xAD, 0xBC, 0xD5, 0xD6]

const OfficerLootScript := preload("res://game/data/officer_loot.gd")


class RosterDestination extends RefCounted:
	var kind: int = 0
	var physical_slot: int = -1
	var formation_index: int = -1
	var reserve_index: int = -1
	var refusal_dialogue: int = -1


static func initial_physical_slot(id: int) -> int:
	return 0 if id == 0xA9 else (1 if id == 0xAA else (2 if id == 0xA8 else -1))


static func is_store_protected(id: int) -> bool:
	return CANNOT_STORE.has(id)


static func is_dismiss_protected(id: int) -> bool:
	return CANNOT_DISMISS.has(id)


static func first_empty_physical_slot(physical_ids) -> int:
	if not require_count(physical_ids, PARTY_CAPACITY, "physicalIds"):
		return -1
	for i in PARTY_CAPACITY:
		if physical_ids[i] == 0:
			return i
	return -1


static func first_empty_formation_index(formation_slots) -> int:
	if not require_count(formation_slots, PARTY_CAPACITY, "formationSlots"):
		return -1
	for i in PARTY_CAPACITY:
		if formation_slots[i] < 0 or formation_slots[i] >= 0x80:
			return i
	return -1


static func first_empty_reserve_index(reserve_ids) -> int:
	if not require_count(reserve_ids, RESERVE_SLOTS, "reserveIds"):
		return -1
	for i in reserve_ids.size():
		if reserve_ids[i] == 0:
			return i
	return -1


static func recruit_destination(physical_ids, formation_slots, reserve_ids):
	var order: int = first_empty_formation_index(formation_slots)
	var slot: int = first_empty_physical_slot(physical_ids)
	if order >= 0 and slot >= 0:
		var party_dest := RosterDestination.new()
		party_dest.kind = RosterDestinationKind.PARTY
		party_dest.physical_slot = slot
		party_dest.formation_index = order
		return party_dest
	var reserve: int = first_empty_reserve_index(reserve_ids)
	if reserve >= 0:
		var reserve_dest := RosterDestination.new()
		reserve_dest.kind = RosterDestinationKind.RESERVE
		reserve_dest.reserve_index = reserve
		return reserve_dest
	var full_dest := RosterDestination.new()
	full_dest.kind = RosterDestinationKind.FULL
	full_dest.refusal_dialogue = 0x26
	return full_dest


## Original order: full reserve5C, protected ID5F, then exactly ONE
## living party member65. The last check also rejects a selected dead
## member; it does not only protect the selected last living member.
static func store_refusal_dialogue(id: int, living_party_count: int, final_reserve_entry_occupied: bool) -> int:
	if final_reserve_entry_occupied:
		return 0x5C
	if is_store_protected(id):
		return 0x5F
	if living_party_count == 1:
		return 0x65
	return -1


static func dismiss_refusal_dialogue(id: int) -> int:
	return 0x74 if is_dismiss_protected(id) else -1


static func stored_general_state(deployed_status: int, previous_general_state: int = ALIVE_RESERVE_STATE) -> int:
	return DEAD_RESERVE_STATE if deployed_status == 0 else previous_general_state & 255


static func withdrawn_deployed_status(stored_general_state: int) -> int:
	return 0 if stored_general_state == DEAD_RESERVE_STATE else 0x80


static func withdrawn_soldiers(stored_general_state: int, current_maximum: int) -> int:
	return 0 if stored_general_state == DEAD_RESERVE_STATE else maxi(0, current_maximum)


## $9575 stable compaction of the supplied reserve table, retaining order.
static func compact_reserve(reserve_ids) -> void:
	if not require_count(reserve_ids, RESERVE_SLOTS, "reserveIds"):
		return
	var write: int = 0
	for read in reserve_ids.size():
		if reserve_ids[read] != 0:
			reserve_ids[write] = reserve_ids[read]
			write += 1
	while write < reserve_ids.size():
		reserve_ids[write] = 0
		write += 1


static func remove_reserve_at(reserve_ids, index: int) -> int:
	if not require_count(reserve_ids, RESERVE_SLOTS, "reserveIds"):
		return 0
	if index < 0 or index >= reserve_ids.size():
		push_error("ArgumentOutOfRangeException: index")
		return 0
	var id: int = reserve_ids[index]
	reserve_ids[index] = 0
	compact_reserve(reserve_ids)
	return id


static func remove_physical_slot_from_formation(formation_slots, physical_slot: int) -> void:
	if not require_count(formation_slots, PARTY_CAPACITY, "formationSlots"):
		return
	var write: int = 0
	for read in PARTY_CAPACITY:
		if formation_slots[read] >= 0 and formation_slots[read] < 0x80 and formation_slots[read] != physical_slot:
			formation_slots[write] = formation_slots[read]
			write += 1
	while write < PARTY_CAPACITY:
		formation_slots[write] = 0xFF
		write += 1


## Only story detachments A279/AF0E clear item bit80.
## Normal compilation storage preserves the inventory and its equipment.
## No recruitment path adds the character-table weapon to this inventory.
static func unequip_raw_slot(raw_items) -> void:
	if raw_items == null:
		push_error("ArgumentNullException: rawItems")
		return
	for i in raw_items.size():
		raw_items[i] = OfficerLootScript.inventory_id(raw_items[i])


static func require_count(values, minimum: int, arg_name: String) -> bool:
	if values == null:
		push_error("ArgumentNullException: " + arg_name)
		return false
	if values.size() < minimum:
		push_error("ArgumentException: Original slot table is too short. (" + arg_name + ")")
		return false
	return true
