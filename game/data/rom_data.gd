## ROM 原始字段按原键名解码，保留缺失字段的默认值。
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
	v.schema_version = JsonFields.get_int(d, "schemaVersion")
	v.source_file = JsonFields.get_str(d, "sourceFile")
	v.source_sha256 = JsonFields.get_str(d, "sourceSha256")
	v.method = JsonFields.get_str(d, "method")
	for e in JsonFields.array(d, "characters"): v.characters.append(RomCharacter.from_dict(e))
	for e in JsonFields.array(d, "items"): v.items.append(RomItem.from_dict(e))
	for e in JsonFields.array(d, "tactics"): v.tactics.append(RomTactic.from_dict(e))
	for e in JsonFields.array(d, "dialogues"): v.dialogues.append(RomDialogue.from_dict(e))
	for e in JsonFields.array(d, "regions"): v.regions.append(RomRegion.from_dict(e))
	for e in JsonFields.array(d, "regionRecords"): v.region_records.append(RomMapRecord.from_dict(e))
	for e in JsonFields.array(d, "eventVariants"): v.event_variants.append(RomMapRecord.from_dict(e))
	for e in JsonFields.array(d, "tilesets"): v.tilesets.append(RomTileset.from_dict(e))
	for e in JsonFields.array(d, "warps"): v.warps.append(RomWarp.from_dict(e))
	for e in JsonFields.array(d, "npcs"): v.npcs.append(RomNpc.from_dict(e))
	for e in JsonFields.array(d, "battles"): v.battles.append(RomBattle.from_dict(e))
	for e in JsonFields.array(d, "shops"): v.shops.append(RomShop.from_dict(e))
	for e in JsonFields.array(d, "treasures"): v.treasures.append(RomTreasure.from_dict(e))
	for e in JsonFields.array(d, "places"): v.places.append(RomPlace.from_dict(e))
	for e in JsonFields.array(d, "glyphs"): v.glyphs.append(RomGlyph.from_dict(e))
	for e in JsonFields.array(d, "extraTables"): v.extra_tables.append(RomNumericTable.from_dict(e))
	for e in JsonFields.array(d, "names"): v.names.append("" if e == null else String(e))
	return v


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
		v.id = JsonFields.get_int(d, "id")
		v.name = JsonFields.get_str(d, "name")
		v.original_name = JsonFields.get_str(d, "originalName")
		v.strength = JsonFields.get_int(d, "strength")
		v.intelligence = JsonFields.get_int(d, "intelligence")
		v.agility = JsonFields.get_int(d, "agility")
		v.chapter = JsonFields.get_int(d, "chapter")
		v.sprite_id = JsonFields.get_int(d, "spriteId")
		v.palette = JsonFields.get_int(d, "palette")
		v.weapon_id = JsonFields.get_int(d, "weaponId")
		v.defense_index = JsonFields.get_int(d, "defenseIndex")
		v.enemy_soldier_code = JsonFields.get_int(d, "enemySoldierCode")
		v.ally_soldier_code = JsonFields.get_int(d, "allySoldierCode")
		v.tactic_profile = JsonFields.get_int(d, "tacticProfile")
		v.attack = JsonFields.get_int(d, "attack")
		v.defense = JsonFields.get_int(d, "defense")
		v.portrait_index = JsonFields.get_int(d, "portraitIndex")
		v.has_portrait = JsonFields.get_bool(d, "hasPortrait")
		v.npc_template = JsonFields.get_bool(d, "npcTemplate")
		v.initial_encounter = JsonFields.get_int(d, "initialEncounter")
		v.recruit_enabled = JsonFields.get_int(d, "recruitEnabled")
		v.offset = JsonFields.get_int(d, "offset")
		v.raw = JsonFields.ints(d, "raw")
		v.portrait_slices = JsonFields.ints(d, "portraitSlices")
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
		v.id = JsonFields.get_int(d, "id")
		v.name = JsonFields.get_str(d, "name")
		v.original_name = JsonFields.get_str(d, "originalName")
		v.kind = JsonFields.get_str(d, "kind")
		v.price = JsonFields.get_int(d, "price")
		v.display_price = JsonFields.get_int(d, "displayPrice")
		v.attack = JsonFields.get_int(d, "attack")
		v.defense = JsonFields.get_int(d, "defense")
		v.damage_coefficient = JsonFields.get_int(d, "damageCoefficient")
		v.two_attacks = JsonFields.get_bool(d, "twoAttacks")
		v.offset = JsonFields.get_int(d, "offset")
		v.original_offset = JsonFields.get_int(d, "originalOffset")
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
		v.id = JsonFields.get_int(d, "id")
		v.name = JsonFields.get_str(d, "name")
		v.minimum_intelligence = JsonFields.get_int(d, "minimumIntelligence")
		v.sp_cost = JsonFields.get_int(d, "spCost")
		v.power = JsonFields.get_int(d, "power")
		v.category = JsonFields.get_int(d, "category")
		v.priority = JsonFields.get_int(d, "priority")
		v.cursor_attribute = JsonFields.get_int(d, "cursorAttribute")
		v.scope_attribute = JsonFields.get_int(d, "scopeAttribute")
		v.recovery_attribute = JsonFields.get_int(d, "recoveryAttribute")
		v.learned_at_levels = JsonFields.ints(d, "learnedAtLevels")
		v.offset = JsonFields.get_int(d, "offset")
		v.sanguowai_id = JsonFields.get_int(d, "sanguowaiId")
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
		v.id = JsonFields.get_int(d, "id")
		v.text = JsonFields.get_str(d, "text")
		v.raw = JsonFields.ints(d, "raw")
		v.offset = JsonFields.get_int(d, "offset")
		for e in JsonFields.array(d, "callbacks"): v.callbacks.append(RomCallback.from_dict(e))
		return v


class RomCallback extends RefCounted:
	var kind: int = 0
	var bank: int = 0
	var address: int = 0
	var index: int = 0

	static func from_dict(d: Dictionary) -> RomCallback:
		var v := RomCallback.new()
		v.kind = JsonFields.get_int(d, "kind")
		v.bank = JsonFields.get_int(d, "bank")
		v.address = JsonFields.get_int(d, "address")
		v.index = JsonFields.get_int(d, "index")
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
		v.x = JsonFields.get_int(d, "x")
		v.y = JsonFields.get_int(d, "y")
		v.bank = JsonFields.get_int(d, "bank")
		v.slot = JsonFields.get_int(d, "slot")
		v.record = JsonFields.get_int(d, "record")
		v.variant = JsonFields.get_int(d, "variant")
		v.offset = JsonFields.get_int(d, "offset")
		return v


class RomMapRecord extends RefCounted:
	var bank: int = 0
	var slot: int = 0
	var tiles: Array[int] = []
	var raw: Array[int] = []
	var offset: int = 0

	static func from_dict(d: Dictionary) -> RomMapRecord:
		var v := RomMapRecord.new()
		v.bank = JsonFields.get_int(d, "bank")
		v.slot = JsonFields.get_int(d, "slot")
		v.tiles = JsonFields.ints(d, "tiles")
		v.raw = JsonFields.ints(d, "raw")
		v.offset = JsonFields.get_int(d, "offset")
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
		v.id = JsonFields.get_int(d, "id")
		v.metatiles = JsonFields.ints(d, "metatiles")
		v.behaviors = JsonFields.ints(d, "behaviors")
		v.block_palettes = JsonFields.ints(d, "blockPalettes")
		v.metatile_offset = JsonFields.get_int(d, "metatileOffset")
		v.behavior_offset = JsonFields.get_int(d, "behaviorOffset")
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
		v.id = JsonFields.get_int(d, "id")
		v.source_x = JsonFields.get_int(d, "sourceX")
		v.source_y = JsonFields.get_int(d, "sourceY")
		v.destination_x = JsonFields.get_int(d, "destinationX")
		v.destination_y = JsonFields.get_int(d, "destinationY")
		v.place = JsonFields.get_int(d, "place")
		v.source_direction = JsonFields.get_int(d, "sourceDirection")
		v.destination_direction = JsonFields.get_int(d, "destinationDirection")
		v.offset = JsonFields.get_int(d, "offset")
		v.raw = JsonFields.ints(d, "raw")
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
		v.place = JsonFields.get_int(d, "place")
		v.slot = JsonFields.get_int(d, "slot")
		v.general_id = JsonFields.get_int(d, "generalId")
		v.x = JsonFields.get_int(d, "x")
		v.y = JsonFields.get_int(d, "y")
		v.text1 = JsonFields.get_int(d, "text1")
		v.text2 = JsonFields.get_int(d, "text2")
		v.sprite_flags = JsonFields.get_int(d, "spriteFlags")
		v.condition_address = JsonFields.get_int(d, "conditionAddress")
		v.y1 = JsonFields.get_int(d, "y1")
		v.y2 = JsonFields.get_int(d, "y2")
		v.x_packed = JsonFields.get_int(d, "xPacked")
		v.offset = JsonFields.get_int(d, "offset")
		v.raw = JsonFields.ints(d, "raw")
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
		v.id = JsonFields.get_int(d, "id")
		v.general_ids = JsonFields.ints(d, "generalIds")
		v.x = JsonFields.get_int(d, "x")
		v.y = JsonFields.get_int(d, "y")
		v.has_position = JsonFields.get_bool(d, "hasPosition")
		v.offset = JsonFields.get_int(d, "offset")
		v.position_raw = JsonFields.ints(d, "positionRaw")
		return v


class RomShop extends RefCounted:
	var id: int = 0
	var item_ids: Array[int] = []
	var offset: int = 0

	static func from_dict(d: Dictionary) -> RomShop:
		var v := RomShop.new()
		v.id = JsonFields.get_int(d, "id")
		v.item_ids = JsonFields.ints(d, "itemIds")
		v.offset = JsonFields.get_int(d, "offset")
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
		v.kind = JsonFields.get_int(d, "kind")
		v.slot = JsonFields.get_int(d, "slot")
		v.x = JsonFields.get_int(d, "x")
		v.y = JsonFields.get_int(d, "y")
		v.item_id = JsonFields.get_int(d, "itemId")
		v.offset = JsonFields.get_int(d, "offset")
		v.position_raw = JsonFields.ints(d, "positionRaw")
		return v


class RomPlace extends RefCounted:
	var id: int = 0
	var name: String = ""
	var category: int = 0
	var incoming_warps: int = 0

	static func from_dict(d: Dictionary) -> RomPlace:
		var v := RomPlace.new()
		v.id = JsonFields.get_int(d, "id")
		v.name = JsonFields.get_str(d, "name")
		v.category = JsonFields.get_int(d, "category")
		v.incoming_warps = JsonFields.get_int(d, "incomingWarps")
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
		v.unicode = JsonFields.get_int(d, "unicode")
		v.atlas_index = JsonFields.get_int(d, "atlasIndex")
		v.width = JsonFields.get_int(d, "width")
		v.height = JsonFields.get_int(d, "height")
		v.advance = JsonFields.get_int(d, "advance")
		v.source_offset = JsonFields.get_int(d, "sourceOffset")
		v.rom_code = JsonFields.get_int(d, "romCode")
		v.row_bits = JsonFields.ints(d, "rowBits")
		return v


class RomNumericTable extends RefCounted:
	var name: String = ""
	var offset: int = 0
	var values: Array[int] = []
	var interpretation: String = ""

	static func from_dict(d: Dictionary) -> RomNumericTable:
		var v := RomNumericTable.new()
		v.name = JsonFields.get_str(d, "name")
		v.offset = JsonFields.get_int(d, "offset")
		v.values = JsonFields.ints(d, "values")
		v.interpretation = JsonFields.get_str(d, "interpretation")
		return v
