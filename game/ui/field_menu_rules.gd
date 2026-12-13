extends RefCounted
class_name FieldMenuRules

const ITEM_COUNT: int = 5
const MENU_X: int = 177
const MENU_Y: int = 17
const MENU_WIDTH: int = 62
const MENU_HEIGHT: int = 94
const MENU_TEXT_X: int = 192
const MENU_TEXT_Y: int = 24
const MENU_LINE_HEIGHT: int = 16
const CURSOR_X: int = 184
const CURSOR_Y: int = 32
const HELD_DIRECTION_REPEAT_FRAMES: int = 16
const PARTY_COMMANDS_X: int = 177
const PARTY_COMMANDS_Y: int = 145
const PARTY_COMMANDS_WIDTH: int = 62
const PARTY_COMMANDS_HEIGHT: int = 46
const MEMBER_LIST_X: int = 17
const MEMBER_LIST_Y: int = 17
const MEMBER_LIST_WIDTH: int = 78
const ORDER_TARGET_X: int = 97
const ORDER_TARGET_Y: int = 49
const INVENTORY_X: int = 97
const INVENTORY_Y: int = 17
const INVENTORY_WIDTH: int = 94
const INVENTORY_HEIGHT: int = 142
const ITEM_EQUIPMENT_X: int = 193
const ITEM_EQUIPMENT_Y: int = 17
const ITEM_EQUIPMENT_WIDTH: int = 46
const ITEM_EQUIPMENT_HEIGHT: int = 78

const DIALOGUE_X: int = 17
const DIALOGUE_Y: int = 145
const DIALOGUE_WIDTH: int = 158
const DIALOGUE_HEIGHT: int = 78
const DIALOGUE_TEXT_X: int = 24
const DIALOGUE_TEXT_Y: int = 152
const DIALOGUE_LINE_HEIGHT: int = 16
const DIALOGUE_VISIBLE_LINES: int = 3
const DIALOGUE_CHARACTER_ADVANCE: int = 16
const DIALOGUE_COLUMNS: int = 9
const INTRO_DIALOGUE_X: int = 49
const INTRO_DIALOGUE_TEXT_X: int = 56
const PAGE_ARROW_X: int = 89
const PAGE_ARROW_Y: int = 210
const PAGE_ARROW_WIDTH: int = 6
const PAGE_ARROW_HEIGHT: int = 3
# Measured at the original middle speed; control codes add their own delay.
const MIDDLE_SPEED_GLYPH_FRAMES: int = 6

const STATUS_PORTRAIT_X: int = 16
const STATUS_PORTRAIT_Y: int = 32
const STATUS_PORTRAIT_SIZE: int = 48
const STATUS_LEADER_TITLE_X: int = 72
const STATUS_LEADER_TITLE_Y: int = 32
const STATUS_LEADER_NAME_X: int = 72
const STATUS_LEADER_NAME_Y: int = 64
const STATUS_RESOURCES_X: int = 129
const STATUS_RESOURCES_Y: int = 33
const STATUS_RESOURCES_WIDTH: int = 110
const STATUS_RESOURCES_HEIGHT: int = 62
const STATUS_LEVEL_LABEL_X: int = 160
const STATUS_LEVEL_LABEL_Y: int = 24
const STATUS_LEVEL_X: int = 200
const STATUS_LEVEL_Y: int = 32
const STATUS_RESOURCE_LABEL_X: int = 144
const STATUS_RESOURCE_FIRST_Y: int = 48
const STATUS_RESOURCE_RIGHT_X: int = 224
const STATUS_PARTY_TOP: int = 97
const STATUS_PARTY_BOTTOM: int = 222
const STATUS_PARTY_RIGHT: int = 174
const STATUS_PARTY_NAME_X: int = 16
const STATUS_PARTY_NAME_Y: int = 104
const STATUS_SOLDIER_CURRENT_X: int = 88
const STATUS_SOLDIER_MAX_X: int = 144
const STATUS_SOLDIER_Y: int = 112
const STATUS_PARTY_LINE_HEIGHT: int = 16
const STATUS_STRATEGIST_X: int = 192
const STATUS_STRATEGIST_Y: int = 104
const STATUS_SP_X: int = 184
const STATUS_SP_Y: int = 160
const STATUS_MSP_X: int = 184
const STATUS_MSP_Y: int = 176
const STATUS_TACTIC_RIGHT_X: int = 232

const GENERAL_PORTRAIT_X: int = 16
const GENERAL_PORTRAIT_Y: int = 32
const GENERAL_NAME_X: int = 16
const GENERAL_NAME_Y: int = 96
const GENERAL_ATTRIBUTE_X: int = 80
const GENERAL_ATTRIBUTE_Y: int = 24
const GENERAL_NUMBER_RIGHT_X: int = 144
const GENERAL_NUMBER_Y: int = 32
const GENERAL_SP_Y: int = 112
const GENERAL_SOLDIER_Y: int = 128
const GENERAL_EQUIPMENT_X: int = 17
const GENERAL_EQUIPMENT_Y: int = 145
const GENERAL_EQUIPMENT_WIDTH: int = 94
const GENERAL_EQUIPMENT_HEIGHT: int = 62
const GENERAL_TACTICS_X: int = 113
const GENERAL_TACTICS_Y: int = 145
const GENERAL_TACTICS_WIDTH: int = 126
const GENERAL_TACTICS_HEIGHT: int = 62

static func label(index: int) -> String:
	match index:
		0:
			return "对话"
		1:
			return "调查"
		2:
			return "队伍"
		3:
			return "武将"
		4:
			return "道具"
		_:
			push_error("ArgumentOutOfRangeException: index")
			return ""


static func dispatch_address(index: int) -> int:
	match index:
		0:
			return 0x8000
		1:
			return 0x809B
		2:
			return 0x8306
		3:
			return 0x849F
		4:
			return 0x8686
		_:
			push_error("ArgumentOutOfRangeException: index")
			return -1


## Only a vertical direction moves the cursor; ends wrap.
static func move_selection(current: int, horizontal: int, vertical: int) -> int:
	if current < 0 or current >= ITEM_COUNT:
		push_error("ArgumentOutOfRangeException: current")
		return current
	if vertical == 0:
		return current
	return (current + (1 if vertical > 0 else -1) + ITEM_COUNT) % ITEM_COUNT


## Original field handler $F161 masks A=$80 and SELECT=$20.
static func opens_command_menu(original_pressed_mask: int) -> bool:
	return (original_pressed_mask & 0x80) != 0


static func opens_status(original_pressed_mask: int) -> bool:
	return (original_pressed_mask & 0xA0) == 0x20
