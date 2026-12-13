## 用游戏的地图材质导出四倍 PNG。需要实际渲染器，支持 -- --output <目录>。
## Godot --windowed --resolution 320x240 --path . -s res://tools/export_map_art.gd
extends SceneTree

const OUT := "res://build/maps_4x/"
const MAX_SIDE := 4096
const MAP_SHADER := preload("res://game/world/map_detail.gdshader")

var target: SubViewport
var sprite: Sprite2D


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Map export requires a graphical renderer.")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var pos := args.find("--output")
	var folder := args[pos + 1] if pos >= 0 and pos + 1 < args.size() else ProjectSettings.globalize_path(OUT)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(StitchedMap.ROOT + "index.json"))
	target = SubViewport.new()
	target.disable_3d = true
	target.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(target)
	var material := ShaderMaterial.new()
	material.shader = MAP_SHADER
	sprite = Sprite2D.new()
	sprite.material = material
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.centered = false
	sprite.scale = Vector2.ONE * StitchedMap.DETAIL
	target.add_child(sprite)
	await process_frame
	var count := 0
	for place in data:
		for page in data[place]:
			var path: String = page["image"]
			var file := folder.path_join(path)
			DirAccess.make_dir_recursive_absolute(file.get_base_dir())
			sprite.texture = load(StitchedMap.ROOT + path)
			var image := await _render_page()
			if image == null or image.save_png(file) != OK:
				printerr("Cannot export ", file)
				quit(1)
				return
			count += 1
			print("Map ", count, " ", path, " ", image.get_size())
	print("Exported ", count, " maps to ", folder)
	quit(0)


func _render_page() -> Image:
	# 大地图分片回读。每片都采样同一张完整原图，分页内部的描线也能取到邻居。
	var size := Vector2i(sprite.texture.get_size()) * StitchedMap.DETAIL
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	for y in range(0, size.y, MAX_SIDE):
		for x in range(0, size.x, MAX_SIDE):
			var offset := Vector2i(x, y)
			target.size = (size - offset).min(Vector2i.ONE * MAX_SIDE)
			sprite.position = -Vector2(offset)
			target.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var piece := target.get_texture().get_image()
			if piece == null or piece.get_size() != target.size:
				return null
			piece.convert(Image.FORMAT_RGBA8)
			image.blit_rect(piece, Rect2i(Vector2i.ZERO, target.size), offset)
	return image
