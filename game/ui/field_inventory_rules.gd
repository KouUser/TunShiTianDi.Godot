extends RefCounted
class_name FieldInventoryRules

enum FieldItemAction { USE, GIVE, EQUIP, DISCARD }

## （L8，值 0..5）。
enum FieldItemStage { MEMBER, ITEM, ACTION, TARGET, MESSAGE, CLOSED }

const SLOT_COUNT: int = 8
const ACTIONS_X: int = 177
const ACTIONS_Y: int = 65
const ACTIONS_WIDTH: int = 62
const ACTIONS_HEIGHT: int = 78
const ACTION_TEXT_X: int = 192
const ACTION_TEXT_Y: int = 72
const TARGET_X: int = 161
const TARGET_Y: int = 17
const TARGET_WIDTH: int = 78
const TARGET_TEXT_X: int = 176
const TARGET_TEXT_Y: int = 24
const TARGET_CURSOR_X: int = 168
const TARGET_CURSOR_Y: int = 32

static func action_label(action: int) -> String:
	match action:
		FieldItemAction.USE:
			return "使用"
		FieldItemAction.GIVE:
			return "交给"
		FieldItemAction.EQUIP:
			return "装备"
		FieldItemAction.DISCARD:
			return "丢弃"
		_:
			push_error("ArgumentOutOfRangeException: action")
			return ""


static func move_item_cursor(current: int, vertical: int) -> int:
	if current < 0 or current >= SLOT_COUNT:
		push_error("ArgumentOutOfRangeException: current")
		return current
	if vertical == 0:
		return current
	return (current + (1 if vertical > 0 else -1) + SLOT_COUNT) % SLOT_COUNT


# Empty slots remain selectable. Confirming one redraws Item with cursor zero.
static func confirm_item(raw_item: int) -> int:
	return FieldItemStage.ITEM if raw_item == 0 else FieldItemStage.ACTION


static func back(stage: int) -> int:
	match stage:
		FieldItemStage.MEMBER:
			return FieldItemStage.CLOSED
		FieldItemStage.ITEM:
			return FieldItemStage.MEMBER
		FieldItemStage.ACTION, FieldItemStage.TARGET, \
		FieldItemStage.MESSAGE:
			return FieldItemStage.ITEM
		_:
			return FieldItemStage.CLOSED


# $8958 flags and $8773: only medicine IDs $30..$34 select a use target.
static func needs_target(action: int, raw_item: int) -> bool:
	if action == FieldItemAction.GIVE:
		return true
	var id: int = OfficerLoot.inventory_id(raw_item)
	return action == FieldItemAction.USE and (id >= 0x30 and id <= 0x34 or OfficerLoot.is_healing_stone(id))


## $8958/$8773 使用拒绝台词。
static func use_refusal_dialogue(raw_item: int, owner_alive: bool) -> int:
	var id := OfficerLoot.inventory_id(raw_item)
	if not owner_alive:
		return 0x00C
	return 0x023 if id >= 0x38 and not OfficerLoot.is_healing_stone(id) and not SupplementalItems.contains(id) else -1


static func can_discard(raw_item: int) -> bool:
	return OfficerLoot.inventory_id(raw_item) >= 0x28


static func discard_refusal_dialogue(raw_item: int) -> int:
	return -1 if can_discard(raw_item) else 0x012


# $8851-$88EE: three independent equipment groups; non-equipment is -1.
static func equipment_group(raw_item: int) -> int:
	var id := OfficerLoot.inventory_id(raw_item)
	if OfficerLoot.is_extended(id):
		return OfficerLoot.equipment_group(id)
	return -1 if id < 0x40 or SupplementalItems.contains(id) else 0 if id < 0x58 else 1 if id < 0x66 else 2


static func can_transfer(same_owner: bool, target_item_count: int) -> bool:
	return same_owner or target_item_count < SLOT_COUNT
