class_name RomReferenceTranslation
extends RefCounted

const RomDataScript := preload("res://game/data/rom_data.gd")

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
	v.schema_version = _J.get_int(d, "schemaVersion")
	v.source_rom = _J.get_str(d, "sourceRom")
	v.source_sha256 = _J.get_str(d, "sourceSha256")
	v.logic_rom_sha256 = _J.get_str(d, "logicRomSha256")
	v.font_resource = _J.get_str(d, "fontResource")
	for e in _J.arr(d, "characters"): v.characters.append(RomTranslatedName.from_dict(e))
	for e in _J.arr(d, "items"): v.items.append(RomTranslatedName.from_dict(e))
	for e in _J.arr(d, "tactics"): v.tactics.append(RomTranslatedName.from_dict(e))
	for e in _J.arr(d, "nameTable"): v.name_table.append(RomTranslatedName.from_dict(e))
	for e in _J.arr(d, "dialogues"): v.dialogues.append(RomTranslatedDialogue.from_dict(e))
	for e in _J.arr(d, "menus"): v.menus.append(RomReferenceMenu.from_dict(e))
	for e in _J.arr(d, "uiStrings"): v.ui_strings.append(RomUiTranslation.from_dict(e))
	for e in _J.arr(d, "glyphs"): v.glyphs.append(RomDataScript.RomGlyph.from_dict(e))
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


class RomTranslatedName extends RefCounted:
	var id: int = 0
	var name: String = ""
	var valid: bool = false

	static func from_dict(d: Dictionary) -> RomTranslatedName:
		var v := RomTranslatedName.new()
		v.id = _J.get_int(d, "id")
		v.name = _J.get_str(d, "name")
		v.valid = _J.get_bool(d, "valid")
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
		v.id = _J.get_int(d, "id")
		v.text = _J.get_str(d, "text")
		v.valid = _J.get_bool(d, "valid")
		v.logic_id_exists = _J.get_bool(d, "logicIdExists")
		for e in _J.arr(d, "referenceCallbacks"):
			v.reference_callbacks.append(RomDataScript.RomCallback.from_dict(e))
		v.raw = _J.ints(d, "raw")
		return v


class RomReferenceMenu extends RefCounted:
	var id: int = 0
	var offset: int = 0
	var header: Array[int] = []
	var text: String = ""
	var valid: bool = false

	static func from_dict(d: Dictionary) -> RomReferenceMenu:
		var v := RomReferenceMenu.new()
		v.id = _J.get_int(d, "id")
		v.offset = _J.get_int(d, "offset")
		v.header = _J.ints(d, "header")
		v.text = _J.get_str(d, "text")
		v.valid = _J.get_bool(d, "valid")
		return v


class RomUiTranslation extends RefCounted:
	var key: String = ""
	var value: String = ""

	static func from_dict(d: Dictionary) -> RomUiTranslation:
		var v := RomUiTranslation.new()
		v.key = _J.get_str(d, "key")
		v.value = _J.get_str(d, "value")
		return v
