extends SceneTree
## Godot --headless --path . -s res://tools/bake_walk_frames.gd
## SpriteFrames 直接引用行走图集。使用 -- --verify-only 逐帧校验已有资源。

const OUTPUT := "res://assets/characters/"
const DIRECTIONS := [&"down", &"up", &"side"]


func _initialize() -> void:
	var art := BattleCharacterArt.new(RomDatabase.load_data())
	var sources := {}
	for entry in art.entries:
		sources[entry.walking] = true
		if not entry.field_walking.is_empty():
			sources[entry.field_walking] = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var verified := 0
	for name in sources:
		var sheet := art.load_data(name, 96, 16)
		if not _save_sheet(name, sheet, art):
			push_error("Cannot bake " + str(name))
			quit(1)
			return
		verified += 1
	print("Verified ", verified, " SpriteFrames sheets, ", verified * 6, " frames.")
	quit(0)


func _save_sheet(key: String, sheet: PixelImage, art: BattleCharacterArt) -> bool:
	var frames := SpriteFrames.new()
	frames.resource_name = key
	frames.remove_animation(&"default")
	if sheet == null or sheet.source_texture == null or sheet.source_texture.resource_path.is_empty():
		return false
	var source := sheet.source_texture.get_image()
	var index := 0
	for dir in DIRECTIONS:
		frames.add_animation(dir)
		frames.set_animation_speed(dir, 6)
		for tick in 2:
			var texture := AtlasTexture.new()
			texture.resource_scene_unique_id = "pose_%d" % index
			texture.atlas = sheet.source_texture
			texture.region = Rect2(index * 16, 0, 16, 16)
			texture.filter_clip = true
			frames.add_frame(dir, texture)
			if tick == 1 and art.frame_pair_duplicated(sheet, index):
				frames.set_meta("mirror_" + dir, true)
			index += 1
	var path := OUTPUT + key + ".tres"
	if not OS.get_cmdline_user_args().has("--verify-only") and ResourceSaver.save(frames, path) != OK:
		return false
	var saved := ResourceLoader.load(path, "SpriteFrames", ResourceLoader.CACHE_MODE_IGNORE) as SpriteFrames
	if saved == null:
		return false
	var i := 0
	for dir in DIRECTIONS:
		if saved.get_frame_count(dir) != 2 or saved.has_meta("mirror_" + dir) != frames.has_meta("mirror_" + dir):
			return false
		for tick in 2:
			var texture := saved.get_frame_texture(dir, tick) as AtlasTexture
			var region := Rect2i(i * 16, 0, 16, 16)
			if texture == null or texture.atlas != sheet.source_texture or texture.region != Rect2(region):
				return false
			var restored := texture.get_image()
			if restored == null or restored.get_size() != region.size:
				return false
			if restored.get_data() != source.get_region(region).get_data():
				return false
			i += 1
	return true
