## 原版宝箱地图规则（D8FA-D94D 每城 8 格宝箱窗口 + 隐藏搜索 64 槽）。
##
## - 5 个 [Serializable] 数据类 → 本文件 inner class（from_dict 同 rom_data 约定）。
##   res://assets/resources/Rom/chest_map_data.json。
##   * Data 加载缺文件/解析失败/Validate 失败 → push_error + 返回 null
##     （原 throw InvalidOperationException/ArgumentException；不缓存，下次重试）。
##   * FlagKey/HiddenFlagKey 越界 ArgumentOutOfRangeException → push_error + 返回 -1。
## - TryCurrencyAward 的 out amount/out isFood → 返回 [ok, amount, isFood]
##   保留对外使用的"便捷版"（走缓存 Data()）原名，"显式 data 版本"重命名加后缀 In：
##   FindAtIn / FindHiddenAtIn / ResolveBlockIn / TryCurrencyAwardIn /
##   context 参数不加类型。
##   preload 别名引用）。
##   相同的显式边界检查（places 范围检查已照搬）。

class_name ChestMapRules
extends RefCounted

const CHEST_MAP_RESOURCE_PATH := "res://assets/resources/Rom/chest_map_data.json"

const OfficerLootScript := preload("res://game/data/officer_loot.gd")

enum SearchPayloadKind {
	EMPTY,
	CURRENCY,
	SHARED_KEY_ITEM,
	CHARACTER_ITEM,
	HIDDEN_EVENT,
	UNSUPPORTED,
}

static var _cached = null


## 原版宝箱数据表（惰性加载 + Validate）。加载失败返回 null（原 throw）。
static func data():
	if _cached == null:
		if not FileAccess.file_exists(CHEST_MAP_RESOURCE_PATH):
			push_error("Missing original per-place chest-map table.")
			return null
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CHEST_MAP_RESOURCE_PATH))
		if not (parsed is Dictionary):
			push_error("Failed to parse original per-place chest-map table.")
			return null
		var data := ChestMapData.from_dict(parsed)
		if not validate(data):
			return null
		_cached = data
	return _cached


static func validate(data) -> bool:
	if data == null or data.schema_version != 1 or data.places == null or data.places.size() != 128:
		push_error("Expected128 original per-place chest windows.")
		return false
	for place in range(128):
		var row = data.places[place]
		if row == null or row.place != place or row.slots == null or row.slots.size() != 8:
			push_error("Expected8 ordered original chest entries per place.")
			return false
		for slot in range(8):
			if row.slots[slot] == null or row.slots[slot].slot != slot or row.slots[slot].mask != (0x80 >> slot):
				push_error("Original chest bit order must be80,40,...01.")
				return false
	if data.hidden_slots != null:
		if data.hidden_slots.size() != 64:
			push_error("Expected64 original hidden-search slots.")
			return false
		for slot in range(64):
			if data.hidden_slots[slot] == null or data.hidden_slots[slot].slot != slot:
				push_error("Hidden-search slots must retain original0..63 order.")
				return false
	return true


static func supports_source(sha256: String) -> bool:
	var data = ChestMapRules.data()
	if data == null:
		return false
	return data.compatible_source_sha256 != null and data.compatible_source_sha256.find(sha256) >= 0


# Six-digit keys hold individual bits of the original6600[place] byte.
static func flag_key(place: int, slot: int) -> int:
	if place < 0 or place >= 128 or slot < 0 or slot >= 8:
		push_error("ArgumentOutOfRangeException: place/slot")
		return -1
	return ((0x6600 + place) << 8) | (0x80 >> slot)


static func opened_mask(context, place: int) -> int:
	var mask := 0
	for slot in range(8):
		if context.flag(flag_key(place, slot)):
			mask |= 0x80 >> slot
	return mask


static func hidden_flag_key(slot: int) -> int:
	if slot < 0 or slot >= 64:
		push_error("ArgumentOutOfRangeException: slot")
		return -1
	return ((0x6680 + slot) << 8) | 1


## Call only AFTER no chest-window coordinate matched. An
## already-found hidden match still wins over earlier duplicates.
static func find_hidden_at(global_x: int, global_y: int):
	return find_hidden_at_in(data(), global_x, global_y)


static func find_hidden_at_in(data, global_x: int, global_y: int):
	if data == null or data.hidden_slots == null:
		return null
	for slot in range(data.hidden_slots.size() - 1, -1, -1):
		if data.hidden_slots[slot].x == global_x and data.hidden_slots[slot].y == global_y:
			return data.hidden_slots[slot]
	return null


static func classify_payload(item_id: int, hidden: bool = false) -> int:
	if item_id < 0 or item_id > 255:
		return SearchPayloadKind.UNSUPPORTED
	if item_id == 0:
		return SearchPayloadKind.EMPTY
	if item_id <= 12:
		return SearchPayloadKind.CURRENCY
	#0D..0F enter the source's currency path but point into machine
	#code instead of valid amount records; no real source loot uses them.
	if item_id < 0x10:
		return SearchPayloadKind.UNSUPPORTED
	if item_id < 0x17:
		return SearchPayloadKind.SHARED_KEY_ITEM
	if item_id < 0x80:
		return SearchPayloadKind.CHARACTER_ITEM
	return SearchPayloadKind.HIDDEN_EVENT if hidden else SearchPayloadKind.UNSUPPORTED


static func can_discard_for_pending_award(inventory_byte: int) -> bool:
	return OfficerLootScript.is_extended(inventory_byte) \
		or (inventory_byte >= 0 and inventory_byte <= 255 and (inventory_byte & 0x7F) >= 0x28)


## Legacy kind0 global slot maps by physical source offset,
## preserving aliases and FIRST-coordinate-match semantics. OR the masks
## for saved legacy records. A place absent from the save is unrecoverable.
static func legacy_opened_mask_for_source(data, place: int, legacy_source_offset: int) -> int:
	if data == null or data.places == null or place < 0 or place >= data.places.size():
		return 0
	for entry in data.places[place].slots:
		if entry.source_offset == legacy_source_offset:
			var first = find_at_in(data, place, entry.x, entry.y)
			if first != null and first.slot == entry.slot:
				return entry.mask
	return 0


static func legacy_opened_mask_for_source_cached(place: int, legacy_source_offset: int) -> int:
	return legacy_opened_mask_for_source(data(), place, legacy_source_offset)


static func find_at(place: int, global_x: int, global_y: int):
	return find_at_in(data(), place, global_x, global_y)


static func find_at_in(data, place: int, global_x: int, global_y: int):
	if data == null or data.places == null or place < 0 or place >= data.places.size():
		return null
	# Do not skip zero/itemless entries or search later duplicates: the
	# original compares all coordinates and stops on its FIRST match.
	for entry in data.places[place].slots:
		if entry.x == global_x and entry.y == global_y:
			return entry
	return null


static func resolve_block(block: int, place: int, global_x: int, global_y: int, open_mask: int) -> int:
	return resolve_block_in(data(), block, place, global_x, global_y, open_mask)


static func resolve_block_in(data, block: int, place: int, global_x: int, global_y: int, open_mask: int) -> int:
	if block != 1:
		return block
	var match_ = find_at_in(data, place, global_x, global_y)
	return 2 if (match_ != null and (open_mask & match_.mask) != 0) else block


## The caller supplies the random byte AFTER one original FA9D advance.
## This method never silently substitutes a fixed award for that draw.
static func try_currency_award(code: int, random_byte_after_advance: int) -> Array:
	return try_currency_award_in(data(), code, random_byte_after_advance)


static func try_currency_award_in(data, code: int, random_byte_after_advance: int) -> Array:
	var amount := 0
	var is_food := false
	if data == null or data.currencies == null or code < 1 or code > 12:
		return [false, amount, is_food]
	for currency in data.currencies:
		if currency.code == code:
			amount = currency.base_amount + (random_byte_after_advance & currency.random_mask)
			is_food = currency.is_food
			return [true, amount, is_food]
	return [false, amount, is_food]


class ChestMapData extends RefCounted:
	var schema_version: int = 0
	var source_sha256: String = ""
	var compatible_source_sha256: Array[String] = []
	var closed_block: int = 0
	var opened_block: int = 0
	var places: Array = []
	var currencies: Array = []
	var hidden_slots: Array = []

	static func from_dict(d: Dictionary) -> ChestMapData:
		var v := ChestMapData.new()
		v.schema_version = _J.get_int(d, "schemaVersion")
		v.source_sha256 = _J.get_str(d, "sourceSha256")
		for e in _J.arr(d, "compatibleSourceSha256"):
			v.compatible_source_sha256.append("" if e == null else String(e))
		v.closed_block = _J.get_int(d, "closedBlock")
		v.opened_block = _J.get_int(d, "openedBlock")
		for e in _J.arr(d, "places"): v.places.append(ChestMapPlace.from_dict(e))
		for e in _J.arr(d, "currencies"): v.currencies.append(ChestCurrency.from_dict(e))
		for e in _J.arr(d, "hiddenSlots"): v.hidden_slots.append(HiddenSearchSlot.from_dict(e))
		return v


class ChestCurrency extends RefCounted:
	var code: int = 0
	var is_food: bool = false
	var base_amount: int = 0
	var random_mask: int = 0
	var maximum_amount: int = 0
	var source_offset: int = 0

	static func from_dict(d: Dictionary) -> ChestCurrency:
		var v := ChestCurrency.new()
		v.code = _J.get_int(d, "code")
		v.is_food = _J.get_bool(d, "isFood")
		v.base_amount = _J.get_int(d, "baseAmount")
		v.random_mask = _J.get_int(d, "randomMask")
		v.maximum_amount = _J.get_int(d, "maximumAmount")
		v.source_offset = _J.get_int(d, "sourceOffset")
		return v


class ChestMapPlace extends RefCounted:
	var place: int = 0
	var pointer: int = 0
	var source_offset: int = 0
	var slots: Array = []

	static func from_dict(d: Dictionary) -> ChestMapPlace:
		var v := ChestMapPlace.new()
		v.place = _J.get_int(d, "place")
		v.pointer = _J.get_int(d, "pointer")
		v.source_offset = _J.get_int(d, "sourceOffset")
		for e in _J.arr(d, "slots"): v.slots.append(ChestMapSlot.from_dict(e))
		return v


class ChestMapSlot extends RefCounted:
	var slot: int = 0
	var mask: int = 0
	var x: int = 0
	var y: int = 0
	var item_id: int = 0
	var source_offset: int = 0
	var raw: Array[int] = []

	static func from_dict(d: Dictionary) -> ChestMapSlot:
		var v := ChestMapSlot.new()
		v.slot = _J.get_int(d, "slot")
		v.mask = _J.get_int(d, "mask")
		v.x = _J.get_int(d, "x")
		v.y = _J.get_int(d, "y")
		v.item_id = _J.get_int(d, "itemId")
		v.source_offset = _J.get_int(d, "sourceOffset")
		v.raw = _J.ints(d, "raw")
		return v


class HiddenSearchSlot extends RefCounted:
	var slot: int = 0
	var x: int = 0
	var y: int = 0
	var item_id: int = 0
	var source_offset: int = 0
	var raw: Array[int] = []

	static func from_dict(d: Dictionary) -> HiddenSearchSlot:
		var v := HiddenSearchSlot.new()
		v.slot = _J.get_int(d, "slot")
		v.x = _J.get_int(d, "x")
		v.y = _J.get_int(d, "y")
		v.item_id = _J.get_int(d, "itemId")
		v.source_offset = _J.get_int(d, "sourceOffset")
		v.raw = _J.ints(d, "raw")
		return v


## JsonUtility 缺失字段默认值辅助（与 rom_data.gd 的同名内部类保持一致）。
class _J extends RefCounted:
	static func arr(d: Dictionary, key: String) -> Array:
		var raw: Variant = d.get(key, [])
		return raw if raw is Array else []

	static func get_str(d: Dictionary, key: String) -> String:
		var raw: Variant = d.get(key, "")
		return "" if raw == null else String(raw)

	static func get_int(d: Dictionary, key: String) -> int:
		var raw: Variant = d.get(key, 0)
		return 0 if raw == null else int(raw)

	static func get_bool(d: Dictionary, key: String) -> bool:
		var raw: Variant = d.get(key, false)
		return false if raw == null else bool(raw)

	static func ints(d: Dictionary, key: String) -> Array[int]:
		var out: Array[int] = []
		for x in arr(d, key): out.append(0 if x == null else int(x))
		return out
