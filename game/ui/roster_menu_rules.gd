extends RefCounted
class_name RosterMenuRules

const MAIN_X: int = 177
const MAIN_Y: int = 145
const MAIN_WIDTH: int = 62
const MAIN_ROWS: int = 4
const RESERVE_X: int = 161
const RESERVE_Y: int = 17
const RESERVE_WIDTH: int = 78
# RosterRules.ReserveCapacity=255）。
const PAGE_SIZE: int = 8
const MAXIMUM_PAGES: int = 32
const CLOSE_DIALOGUE: int = 0x048
const NO_RESERVE_DIALOGUE: int = 0x058
const ACCEPTED_DIALOGUE: int = 0x060


static func label(operation: int) -> String:
	if operation == RosterOperation.VIEW:
		return "查看"
	if operation == RosterOperation.JOIN:
		return "加入"
	if operation == RosterOperation.LEAVE:
		return "离队"
	if operation == RosterOperation.DISMISS:
		return "解雇"
	push_error("ArgumentOutOfRangeException: operation")
	return ""


static func initial_refusal_dialogue(operation: int, party_count: int, reserve_count: int) -> int:
	if operation != RosterOperation.LEAVE and reserve_count == 0:
		return NO_RESERVE_DIALOGUE
	if operation == RosterOperation.JOIN and party_count >= 7:
		return 0x05A
	if operation == RosterOperation.LEAVE and reserve_count >= RosterRules.RESERVE_CAPACITY:
		return 0x05C
	return -1


static func prompt_dialogue(operation: int) -> int:
	if operation == RosterOperation.VIEW:
		return 0x057
	if operation == RosterOperation.JOIN:
		return 0x059
	if operation == RosterOperation.LEAVE:
		return 0x05B
	if operation == RosterOperation.DISMISS:
		return 0x05D
	push_error("ArgumentOutOfRangeException: operation")
	return -1


static func success_dialogue(operation: int) -> int:
	if operation == RosterOperation.JOIN:
		return 0x061
	if operation == RosterOperation.LEAVE:
		return 0x062
	if operation == RosterOperation.DISMISS:
		return 0x063
	push_error("ArgumentOutOfRangeException: operation")
	return -1


static func member_rows(reserve_count: int, page: int) -> int:
	if reserve_count < 1 or reserve_count > RosterRules.RESERVE_CAPACITY:
		push_error("ArgumentOutOfRangeException: reserveCount")
		return -1
	if page < 0 or page >= MAXIMUM_PAGES or page * PAGE_SIZE >= reserve_count:
		push_error("ArgumentOutOfRangeException: page")
		return -1
	return mini(PAGE_SIZE, reserve_count - page * PAGE_SIZE)


static func has_page_arrow(reserve_count: int) -> bool:
	return reserve_count > PAGE_SIZE


static func rows(reserve_count: int, page: int) -> int:
	return member_rows(reserve_count, page) + (1 if has_page_arrow(reserve_count) else 0)


static func next_page(reserve_count: int, page: int) -> int:
	member_rows(reserve_count, page)
	return page + 1 if (page + 1) * PAGE_SIZE < reserve_count else 0


static func is_page_arrow(reserve_count: int, page: int, selection: int) -> bool:
	return has_page_arrow(reserve_count) and selection == member_rows(reserve_count, page)


static func reserve_index(reserve_count: int, page: int, selection: int) -> int:
	return page * PAGE_SIZE + selection if selection >= 0 and selection < member_rows(reserve_count, page) else -1


## space. Its 8px glyph is on the lower half of the 16px menu row:
## x+23, y+15+row*16.
static func page_arrow_chr() -> PackedByteArray:
	return PackedByteArray([0, 0, 0x7E, 0x3C, 0x18, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
