class_name SupplementalItems
extends RefCounted

const CAMPING_TENT: int = 0x70
const TACTICS_PILL: int = 0x71
const STRATEGY_RESTORE_LIMIT: int = 30


static func contains(item_id: int) -> bool:
	return item_id == CAMPING_TENT or item_id == TACTICS_PILL
