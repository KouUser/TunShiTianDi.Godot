## FC《吞食天地》原版记录官（存档画面）规则：二档 UI 存档位 ↔ 三档原生 JSON 存档、
## 速度选项原始值、主菜单动作集合。存储仍是原生 JSON，不是 NES SRAM 导入器。
##
## - public sealed class RecordSlotInfo → 本文件 inner class（与
##   ChestMapRules 的 [Serializable] 数据类同法；不新占 class_name，
##   外部用 RecordRules.RecordSlotInfo.new()）。
##   `x ?? y` 一律翻译成 `x if not x.is_empty() else y`。
## - ArgumentOutOfRangeException（ValidateMask / RawTextSpeed）→ GDScript 无异常：
##   push_error + 早退（MainActions/UiSlots 返回空数组；RawTextSpeed 返回 -1 哨兵）。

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


const UI_SLOT_COUNT: int = 2
const LEGACY_SLOT_COUNT: int = 3
const DEFAULT_SPEED_SELECTION: int = 1
const MAIN_MENU_ID: int = 0x27
const SUMMARY_MENU_ID: int = 0x28
const SPEED_MENU_ID: int = 0x29
const CONFIRMATION_MENU_ID: int = 0x2A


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


## 源: static RecordAction[] MainActions(int occupiedMask)。
static func main_actions(occupied_mask: int) -> Array:
	if not validate_mask(occupied_mask):
		return []
	if occupied_mask == 0:
		return [RecordAction.CREATE]
	if occupied_mask == 3:
		return [RecordAction.START, RecordAction.DELETE]
	return [RecordAction.START, RecordAction.CREATE,
		RecordAction.DELETE, RecordAction.COPY]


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
	if mask < 0 or mask > 3:
		push_error("ArgumentOutOfRangeException: mask")
		return false
	return true
