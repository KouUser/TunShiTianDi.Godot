## 汉化覆盖表与主数据表共用字形、回调和字段解析规则。
class_name RomReferenceTranslation
extends RefCounted

var schema_version: int = 0
var source_rom: String = ""
var source_sha256: String = ""
var logic_rom_sha256: String = ""
var font_resource: String = ""
var characters: Array = []
var items: Array = []
var tactics: Array = []
var name_table: Array = []
var dialogues: Array = []
var menus: Array = []
var ui_strings: Array = []
var glyphs: Array = []


static func from_dict(d: Dictionary) -> RomReferenceTranslation:
	var v := new()
	v.schema_version = JsonFields.get_int(d, "schemaVersion")
	v.source_rom = JsonFields.get_str(d, "sourceRom")
	v.source_sha256 = JsonFields.get_str(d, "sourceSha256")
	v.logic_rom_sha256 = JsonFields.get_str(d, "logicRomSha256")
	v.font_resource = JsonFields.get_str(d, "fontResource")
	for e in JsonFields.array(d, "characters"): v.characters.append(RomTranslatedName.from_dict(e))
	for e in JsonFields.array(d, "items"): v.items.append(RomTranslatedName.from_dict(e))
	for e in JsonFields.array(d, "tactics"): v.tactics.append(RomTranslatedName.from_dict(e))
	for e in JsonFields.array(d, "nameTable"): v.name_table.append(RomTranslatedName.from_dict(e))
	for e in JsonFields.array(d, "dialogues"): v.dialogues.append(RomTranslatedDialogue.from_dict(e))
	for e in JsonFields.array(d, "menus"): v.menus.append(RomReferenceMenu.from_dict(e))
	for e in JsonFields.array(d, "uiStrings"): v.ui_strings.append(RomUiTranslation.from_dict(e))
	for e in JsonFields.array(d, "glyphs"): v.glyphs.append(RomData.RomGlyph.from_dict(e))
	return v


class RomTranslatedName extends RefCounted:
	var id: int = 0
	var name: String = ""
	var valid: bool = false

	static func from_dict(d: Dictionary) -> RomTranslatedName:
		var v := RomTranslatedName.new()
		v.id = JsonFields.get_int(d, "id")
		v.name = JsonFields.get_str(d, "name")
		v.valid = JsonFields.get_bool(d, "valid")
		return v


class RomTranslatedDialogue extends RefCounted:
	var id: int = 0
	var text: String = ""
	var valid: bool = false
	var logic_id_exists: bool = false
	var reference_callbacks: Array = []
	var raw: Array[int] = []

	static func from_dict(d: Dictionary) -> RomTranslatedDialogue:
		var v := RomTranslatedDialogue.new()
		v.id = JsonFields.get_int(d, "id")
		v.text = JsonFields.get_str(d, "text")
		v.valid = JsonFields.get_bool(d, "valid")
		v.logic_id_exists = JsonFields.get_bool(d, "logicIdExists")
		for e in JsonFields.array(d, "referenceCallbacks"):
			v.reference_callbacks.append(RomData.RomCallback.from_dict(e))
		v.raw = JsonFields.ints(d, "raw")
		return v


class RomReferenceMenu extends RefCounted:
	var id: int = 0
	var offset: int = 0
	var header: Array[int] = []
	var text: String = ""
	var valid: bool = false

	static func from_dict(d: Dictionary) -> RomReferenceMenu:
		var v := RomReferenceMenu.new()
		v.id = JsonFields.get_int(d, "id")
		v.offset = JsonFields.get_int(d, "offset")
		v.header = JsonFields.ints(d, "header")
		v.text = JsonFields.get_str(d, "text")
		v.valid = JsonFields.get_bool(d, "valid")
		return v


class RomUiTranslation extends RefCounted:
	var key: String = ""
	var value: String = ""

	static func from_dict(d: Dictionary) -> RomUiTranslation:
		var v := RomUiTranslation.new()
		v.key = JsonFields.get_str(d, "key")
		v.value = JsonFields.get_str(d, "value")
		return v
