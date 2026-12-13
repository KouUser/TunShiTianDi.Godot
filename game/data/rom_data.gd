class_name RomData
extends RefCounted

var schema_version: int = 0
var source_file: String = ""
var source_sha256: String = ""
var method: String = ""
var characters: Array[RomCharacter] = []
var items: Array[RomItem] = []
var tactics: Array[RomTactic] = []
var dialogues: Array[RomDialogue] = []
var regions: Array[RomRegion] = []
var region_records: Array[RomMapRecord] = []
var event_variants: Array[RomMapRecord] = []
var tilesets: Array[RomTileset] = []
var warps: Array[RomWarp] = []
var npcs: Array[RomNpc] = []
var battles: Array[RomBattle] = []
var shops: Array[RomShop] = []
var treasures: Array[RomTreasure] = []
var places: Array[RomPlace] = []
var glyphs: Array[RomGlyph] = []
var extra_tables: Array[RomNumericTable] = []
var names: Array[String] = []


static func from_dict(d: Dictionary) -> RomData:
	var v := new()
	v.schema_version = _J.get_int(d, "schemaVersion")
	v.source_file = _J.get_str(d, "sourceFile")
	v.source_sha256 = _J.get_str(d, "sourceSha256")
	v.method = _J.get_str(d, "method")
	for e in _J.arr(d, "characters"): v.characters.append(RomCharacter.from_dict(e))
	for e in _J.arr(d, "items"): v.items.append(RomItem.from_dict(e))
	for e in _J.arr(d, "tactics"): v.tactics.append(RomTactic.from_dict(e))
	for e in _J.arr(d, "dialogues"): v.dialogues.append(RomDialogue.from_dict(e))
	for e in _J.arr(d, "regions"): v.regions.append(RomRegion.from_dict(e))
	for e in _J.arr(d, "regionRecords"): v.region_records.append(RomMapRecord.from_dict(e))
	for e in _J.arr(d, "eventVariants"): v.event_variants.append(RomMapRecord.from_dict(e))
	for e in _J.arr(d, "tilesets"): v.tilesets.append(RomTileset.from_dict(e))
	for e in _J.arr(d, "warps"): v.warps.append(RomWarp.from_dict(e))
	for e in _J.arr(d, "npcs"): v.npcs.append(RomNpc.from_dict(e))
	for e in _J.arr(d, "battles"): v.battles.append(RomBattle.from_dict(e))
	for e in _J.arr(d, "shops"): v.shops.append(RomShop.from_dict(e))
	for e in _J.arr(d, "treasures"): v.treasures.append(RomTreasure.from_dict(e))
	for e in _J.arr(d, "places"): v.places.append(RomPlace.from_dict(e))
	for e in _J.arr(d, "glyphs"): v.glyphs.append(RomGlyph.from_dict(e))
	for e in _J.arr(d, "extraTables"): v.extra_tables.append(RomNumericTable.from_dict(e))
	for e in _J.arr(d, "names"): v.names.append("" if e == null else String(e))
	return v


## JsonUtility 缺失字段默认值辅助（key 缺失或为 JSON null → 默认值）。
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


class RomCharacter extends RefCounted:
	var id: int = 0
	var name: String = ""
	var original_name: String = ""
	var strength: int = 0
	var intelligence: int = 0
	var agility: int = 0
	var chapter: int = 0
	var sprite_id: int = 0
	var palette: int = 0
	var weapon_id: int = 0
	var defense_index: int = 0
	var enemy_soldier_code: int = 0
	var ally_soldier_code: int = 0
	var tactic_profile: int = 0
	var attack: int = 0
	var defense: int = 0
	var portrait_index: int = 0
	var has_portrait: bool = false
	var npc_template: bool = false
	var initial_encounter: int = 0
	var recruit_enabled: int = 0
	var offset: int = 0
	var raw: Array[int] = []
	var portrait_slices: Array[int] = []

	static func from_dict(d: Dictionary) -> RomCharacter:
		var v := RomCharacter.new()
		v.id = _J.get_int(d, "id")
		v.name = _J.get_str(d, "name")
		v.original_name = _J.get_str(d, "originalName")
		v.strength = _J.get_int(d, "strength")
		v.intelligence = _J.get_int(d, "intelligence")
		v.agility = _J.get_int(d, "agility")
		v.chapter = _J.get_int(d, "chapter")
		v.sprite_id = _J.get_int(d, "spriteId")
		v.palette = _J.get_int(d, "palette")
		v.weapon_id = _J.get_int(d, "weaponId")
		v.defense_index = _J.get_int(d, "defenseIndex")
		v.enemy_soldier_code = _J.get_int(d, "enemySoldierCode")
		v.ally_soldier_code = _J.get_int(d, "allySoldierCode")
		v.tactic_profile = _J.get_int(d, "tacticProfile")
		v.attack = _J.get_int(d, "attack")
		v.defense = _J.get_int(d, "defense")
		v.portrait_index = _J.get_int(d, "portraitIndex")
		v.has_portrait = _J.get_bool(d, "hasPortrait")
		v.npc_template = _J.get_bool(d, "npcTemplate")
		v.initial_encounter = _J.get_int(d, "initialEncounter")
		v.recruit_enabled = _J.get_int(d, "recruitEnabled")
		v.offset = _J.get_int(d, "offset")
		v.raw = _J.ints(d, "raw")
		v.portrait_slices = _J.ints(d, "portraitSlices")
		return v


class RomItem extends RefCounted:
	var id: int = 0
	var name: String = ""
	var original_name: String = ""
	var kind: String = ""
	var price: int = 0
	var display_price: int = 0
	var attack: int = 0
	var defense: int = 0
	var damage_coefficient: int = 0
	var two_attacks: bool = false
	var offset: int = 0
	var original_offset: int = 0

	static func from_dict(d: Dictionary) -> RomItem:
		var v := RomItem.new()
		v.id = _J.get_int(d, "id")
		v.name = _J.get_str(d, "name")
		v.original_name = _J.get_str(d, "originalName")
		v.kind = _J.get_str(d, "kind")
		v.price = _J.get_int(d, "price")
		v.display_price = _J.get_int(d, "displayPrice")
		v.attack = _J.get_int(d, "attack")
		v.defense = _J.get_int(d, "defense")
		v.damage_coefficient = _J.get_int(d, "damageCoefficient")
		v.two_attacks = _J.get_bool(d, "twoAttacks")
		v.offset = _J.get_int(d, "offset")
		v.original_offset = _J.get_int(d, "originalOffset")
		return v


class RomTactic extends RefCounted:
	var id: int = 0
	var name: String = ""
	var minimum_intelligence: int = 0
	var sp_cost: int = 0
	var power: int = 0
	var category: int = 0
	var priority: int = 0
	var cursor_attribute: int = 0
	var scope_attribute: int = 0
	var recovery_attribute: int = 0
	var learned_at_levels: Array[int] = []
	var offset: int = 0
	var sanguowai_id: int = 0

	static func from_dict(d: Dictionary) -> RomTactic:
		var v := RomTactic.new()
		v.id = _J.get_int(d, "id")
		v.name = _J.get_str(d, "name")
		v.minimum_intelligence = _J.get_int(d, "minimumIntelligence")
		v.sp_cost = _J.get_int(d, "spCost")
		v.power = _J.get_int(d, "power")
		v.category = _J.get_int(d, "category")
		v.priority = _J.get_int(d, "priority")
		v.cursor_attribute = _J.get_int(d, "cursorAttribute")
		v.scope_attribute = _J.get_int(d, "scopeAttribute")
		v.recovery_attribute = _J.get_int(d, "recoveryAttribute")
		v.learned_at_levels = _J.ints(d, "learnedAtLevels")
		v.offset = _J.get_int(d, "offset")
		v.sanguowai_id = _J.get_int(d, "sanguowaiId")
		return v


class RomDialogue extends RefCounted:
	var id: int = 0
	var text: String = ""
	var raw: Array[int] = []
	var offset: int = 0
	var callbacks: Array = []
	# 重新赋值的写法（rom_database.ApplyTranslation 赋未类型化 [callback]/[]），
	# GDScript 类型数组不接受未类型化 Array → 字段放宽为 Array（值语义不变）。

	static func from_dict(d: Dictionary) -> RomDialogue:
		var v := RomDialogue.new()
		v.id = _J.get_int(d, "id")
		v.text = _J.get_str(d, "text")
		v.raw = _J.ints(d, "raw")
		v.offset = _J.get_int(d, "offset")
		for e in _J.arr(d, "callbacks"): v.callbacks.append(RomCallback.from_dict(e))
		return v


class RomCallback extends RefCounted:
	var kind: int = 0
	var bank: int = 0
	var address: int = 0
	var index: int = 0

	static func from_dict(d: Dictionary) -> RomCallback:
		var v := RomCallback.new()
		v.kind = _J.get_int(d, "kind")
		v.bank = _J.get_int(d, "bank")
		v.address = _J.get_int(d, "address")
		v.index = _J.get_int(d, "index")
		return v


class RomRegion extends RefCounted:
	var x: int = 0
	var y: int = 0
	var bank: int = 0
	var slot: int = 0
	var record: int = 0
	var variant: int = 0
	var offset: int = 0

	static func from_dict(d: Dictionary) -> RomRegion:
		var v := RomRegion.new()
		v.x = _J.get_int(d, "x")
		v.y = _J.get_int(d, "y")
		v.bank = _J.get_int(d, "bank")
		v.slot = _J.get_int(d, "slot")
		v.record = _J.get_int(d, "record")
		v.variant = _J.get_int(d, "variant")
		v.offset = _J.get_int(d, "offset")
		return v


class RomMapRecord extends RefCounted:
	var bank: int = 0
	var slot: int = 0
	var tiles: Array[int] = []
	var raw: Array[int] = []
	var offset: int = 0

	static func from_dict(d: Dictionary) -> RomMapRecord:
		var v := RomMapRecord.new()
		v.bank = _J.get_int(d, "bank")
		v.slot = _J.get_int(d, "slot")
		v.tiles = _J.ints(d, "tiles")
		v.raw = _J.ints(d, "raw")
		v.offset = _J.get_int(d, "offset")
		return v


class RomTileset extends RefCounted:
	var id: int = 0
	var metatiles: Array[int] = []
	var behaviors: Array[int] = []
	var block_palettes: Array[int] = []
	var metatile_offset: int = 0
	var behavior_offset: int = 0

	static func from_dict(d: Dictionary) -> RomTileset:
		var v := RomTileset.new()
		v.id = _J.get_int(d, "id")
		v.metatiles = _J.ints(d, "metatiles")
		v.behaviors = _J.ints(d, "behaviors")
		v.block_palettes = _J.ints(d, "blockPalettes")
		v.metatile_offset = _J.get_int(d, "metatileOffset")
		v.behavior_offset = _J.get_int(d, "behaviorOffset")
		return v


class RomWarp extends RefCounted:
	var id: int = 0
	var source_x: int = 0
	var source_y: int = 0
	var destination_x: int = 0
	var destination_y: int = 0
	var place: int = 0
	var source_direction: int = 0
	var destination_direction: int = 0
	var offset: int = 0
	var raw: Array[int] = []

	static func from_dict(d: Dictionary) -> RomWarp:
		var v := RomWarp.new()
		v.id = _J.get_int(d, "id")
		v.source_x = _J.get_int(d, "sourceX")
		v.source_y = _J.get_int(d, "sourceY")
		v.destination_x = _J.get_int(d, "destinationX")
		v.destination_y = _J.get_int(d, "destinationY")
		v.place = _J.get_int(d, "place")
		v.source_direction = _J.get_int(d, "sourceDirection")
		v.destination_direction = _J.get_int(d, "destinationDirection")
		v.offset = _J.get_int(d, "offset")
		v.raw = _J.ints(d, "raw")
		return v


class RomNpc extends RefCounted:
	var place: int = 0
	var slot: int = 0
	var general_id: int = 0
	var x: int = 0
	var y: int = 0
	var text1: int = 0
	var text2: int = 0
	var sprite_flags: int = 0
	var condition_address: int = 0
	var y1: int = 0
	var y2: int = 0
	var x_packed: int = 0
	var offset: int = 0
	var raw: Array[int] = []

	var text_id1: int:
		get:
			return text1
	var text_id2: int:
		get:
			return text2
	var conditional_routine: int:
		get:
			return condition_address
	var flags: int:
		get:
			return sprite_flags

	static func from_dict(d: Dictionary) -> RomNpc:
		var v := RomNpc.new()
		v.place = _J.get_int(d, "place")
		v.slot = _J.get_int(d, "slot")
		v.general_id = _J.get_int(d, "generalId")
		v.x = _J.get_int(d, "x")
		v.y = _J.get_int(d, "y")
		v.text1 = _J.get_int(d, "text1")
		v.text2 = _J.get_int(d, "text2")
		v.sprite_flags = _J.get_int(d, "spriteFlags")
		v.condition_address = _J.get_int(d, "conditionAddress")
		v.y1 = _J.get_int(d, "y1")
		v.y2 = _J.get_int(d, "y2")
		v.x_packed = _J.get_int(d, "xPacked")
		v.offset = _J.get_int(d, "offset")
		v.raw = _J.ints(d, "raw")
		return v


class RomBattle extends RefCounted:
	var id: int = 0
	var general_ids: Array[int] = []
	var x: int = 0
	var y: int = 0
	var has_position: bool = false
	var offset: int = 0
	var position_raw: Array[int] = []

	static func from_dict(d: Dictionary) -> RomBattle:
		var v := RomBattle.new()
		v.id = _J.get_int(d, "id")
		v.general_ids = _J.ints(d, "generalIds")
		v.x = _J.get_int(d, "x")
		v.y = _J.get_int(d, "y")
		v.has_position = _J.get_bool(d, "hasPosition")
		v.offset = _J.get_int(d, "offset")
		v.position_raw = _J.ints(d, "positionRaw")
		return v


class RomShop extends RefCounted:
	var id: int = 0
	var item_ids: Array[int] = []
	var offset: int = 0

	static func from_dict(d: Dictionary) -> RomShop:
		var v := RomShop.new()
		v.id = _J.get_int(d, "id")
		v.item_ids = _J.ints(d, "itemIds")
		v.offset = _J.get_int(d, "offset")
		return v


class RomTreasure extends RefCounted:
	var kind: int = 0
	var slot: int = 0
	var x: int = 0
	var y: int = 0
	var item_id: int = 0
	var offset: int = 0
	var position_raw: Array[int] = []

	static func from_dict(d: Dictionary) -> RomTreasure:
		var v := RomTreasure.new()
		v.kind = _J.get_int(d, "kind")
		v.slot = _J.get_int(d, "slot")
		v.x = _J.get_int(d, "x")
		v.y = _J.get_int(d, "y")
		v.item_id = _J.get_int(d, "itemId")
		v.offset = _J.get_int(d, "offset")
		v.position_raw = _J.ints(d, "positionRaw")
		return v


class RomPlace extends RefCounted:
	var id: int = 0
	var name: String = ""
	var category: int = 0
	var incoming_warps: int = 0

	static func from_dict(d: Dictionary) -> RomPlace:
		var v := RomPlace.new()
		v.id = _J.get_int(d, "id")
		v.name = _J.get_str(d, "name")
		v.category = _J.get_int(d, "category")
		v.incoming_warps = _J.get_int(d, "incomingWarps")
		return v


class RomGlyph extends RefCounted:
	## '？'(U+FF1F)=65295。
	var unicode: int = 0
	var atlas_index: int = 0
	var width: int = 0
	var height: int = 0
	var advance: int = 0
	var source_offset: int = 0
	var rom_code: int = 0
	var row_bits: Array[int] = []

	static func from_dict(d: Dictionary) -> RomGlyph:
		var v := RomGlyph.new()
		v.unicode = _J.get_int(d, "unicode")
		v.atlas_index = _J.get_int(d, "atlasIndex")
		v.width = _J.get_int(d, "width")
		v.height = _J.get_int(d, "height")
		v.advance = _J.get_int(d, "advance")
		v.source_offset = _J.get_int(d, "sourceOffset")
		v.rom_code = _J.get_int(d, "romCode")
		v.row_bits = _J.ints(d, "rowBits")
		return v


class RomNumericTable extends RefCounted:
	var name: String = ""
	var offset: int = 0
	var values: Array[int] = []
	var interpretation: String = ""

	static func from_dict(d: Dictionary) -> RomNumericTable:
		var v := RomNumericTable.new()
		v.name = _J.get_str(d, "name")
		v.offset = _J.get_int(d, "offset")
		v.values = _J.ints(d, "values")
		v.interpretation = _J.get_str(d, "interpretation")
		return v
