## 标题、记录官、行军菜单和 JSON 文件使用相同的三档编号。
class_name RecordRules
extends RefCounted

enum RecordAction {
	START,
	CREATE,
	DELETE,
	COPY,
}

enum RecordSlotKind {
	EMPTY,
	ESTABLISHED_UNSTARTED,
	STARTED,
	UNREADABLE,
}


## 源: public sealed class RecordSlotInfo（同文件内的槽位读取结果）。
class RecordSlotInfo extends RefCounted:
	var slot: int = 0
	var kind: int = RecordSlotKind.EMPTY
	var state = null
	var error: String = ""
	var saved_at: int = 0

	var is_occupied: bool:
		get:
			return kind != RecordSlotKind.EMPTY

	var can_start: bool:
		get:
			return kind == RecordSlotKind.ESTABLISHED_UNSTARTED or kind == RecordSlotKind.STARTED

	var display_level: int:
		get:
			if kind == RecordSlotKind.ESTABLISHED_UNSTARTED:
				return 0
			if state == null:
				return 0
			return int(state.level)


const UI_SLOT_COUNT := 3
const LEGACY_SLOT_COUNT := UI_SLOT_COUNT
const ALL_SLOTS := (1 << UI_SLOT_COUNT) - 1


static func is_ui_slot(slot: int) -> bool:
	return slot >= 1 and slot <= UI_SLOT_COUNT


static func is_legacy_slot(slot: int) -> bool:
	return slot >= 1 and slot <= LEGACY_SLOT_COUNT


## 源: static int RawTextSpeed(int selection)。越界原为 throw → push_error + 返回 -1。
static func raw_text_speed(selection: int) -> int:
	if selection < 0 or selection > 2:
		push_error("ArgumentOutOfRangeException: selection")
		return -1
	return selection * 2


## 损坏的档位占用位置，但不能作为复制来源或被覆盖。
static func main_actions(valid_mask: int, occupied_mask: int) -> Array:
	if not validate_mask(valid_mask) or not validate_mask(occupied_mask):
		return []
	var actions := [RecordAction.CREATE, RecordAction.START]
	if valid_mask != 0:
		if occupied_mask != ALL_SLOTS:
			actions.append(RecordAction.COPY)
		actions.append(RecordAction.DELETE)
	return actions


## 源: static int[] UiSlots(int mask)。
static func ui_slots(mask: int) -> Array:
	if not validate_mask(mask):
		return []
	var slots: Array = []
	for slot in range(1, UI_SLOT_COUNT + 1):
		if (mask & (1 << (slot - 1))) != 0:
			slots.append(slot)
	return slots


static func validate_mask(mask: int) -> bool:
	if mask < 0 or mask > ALL_SLOTS:
		push_error("ArgumentOutOfRangeException: mask")
		return false
	return true
