extends RefCounted
class_name CharacterCatalog

class Entry extends RefCounted:
	var id: int = 0
	var name: String = ""
	## 战斗/通用行走外观。
	var walking: CharacterAppearance = null
	## 地图上使用的行走外观；为空时用上面的通用外观。
	var field_walking: CharacterAppearance = null
	var portrait: AtlasTexture = null

	static func from_dict(d: Dictionary) -> Entry:
		var v := Entry.new()
		v.id = int(d.get("id", 0))
		v.name = String(d.get("name", ""))
		v.walking = _appearance(d.get("walking"), v.id, false)
		v.field_walking = _appearance(d.get("fieldWalking"), v.id, true)
		v.portrait = _sprite(d.get("portrait"))
		return v

	static func _appearance(raw: Variant, id: int, field: bool) -> CharacterAppearance:
		if raw == null or not (raw is Dictionary):
			return null
		var d: Dictionary = raw
		var v := CharacterAppearance.new()
		v.side_frames_face_left = bool(d.get("sideFramesFaceLeft", true))
		var raw_frames: Variant = d.get("frames", null)
		if raw_frames is Array:
			var costume := ActorColors.variant(id, field)
			for i in mini(6, (raw_frames as Array).size()):
				v.frames[i] = _sprite((raw_frames as Array)[i], costume)
		return v

	## 角色资源保留原始图集区域，帧纹理直接供 Sprite2D 复用。
	static func _sprite(raw: Variant, costume: PixelImage = null) -> AtlasTexture:
		if raw == null or not (raw is Dictionary):
			return null
		var d: Dictionary = raw
		var path := String(d.get("texture", ""))
		if path == "":
			return null
		var image := costume if costume != null else BattleCharacterArt.load_png(path)
		if image == null:
			push_error("Unreadable CharacterCatalog texture: " + path)
			return null
		var sprite := AtlasTexture.new()
		sprite.atlas = image.source_texture
		var r: Variant = d.get("rect", [])
		if r is Array and r.size() == 4:
			sprite.region = Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
		return sprite

var entries: Array = []  # 元素 Entry

static func load_data():
	var path := "res://assets/resources/World/CharacterCatalog.json"
	if not FileAccess.file_exists(path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null or not (parsed is Dictionary):
		push_error("Invalid World/CharacterCatalog conversion.")
		return null
	var catalog := CharacterCatalog.new()
	for e in (parsed as Dictionary).get("entries", []):
		catalog.entries.append(Entry.from_dict(e))
	return catalog

func field_walk(id: int) -> CharacterAppearance:
	if id < 0 or id >= entries.size() or entries[id] == null:
		return null
	return entries[id].field_walking if entries[id].field_walking != null else entries[id].walking
