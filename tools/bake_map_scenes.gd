## Godot --headless --path . -s res://tools/bake_map_scenes.gd
## 只生成缺失的地点。显式传入 -- --replace 才会用拼接源覆盖手工修改。
extends SceneTree

const ROOT := "res://assets/maps/"
const TILES := preload("res://assets/tilesets/world_map.tres")


func _initialize() -> void:
	var db: RomDatabase = RomDatabase.load_data()
	var index = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "index.json"))
	var blocks := FileAccess.get_file_as_bytes(ROOT + "blocks.bytes")
	if db == null or not index is Dictionary or blocks.is_empty():
		quit(1)
		return
	var count := 0
	var total := 0
	var replace := OS.get_cmdline_user_args().has("--replace")
	for key in index:
		var place := int(key)
		if OS.get_cmdline_user_args().has("--sites") and not TimeRiftMap.SITE_NAMES.has(place):
			continue
		if OS.get_cmdline_user_args().has("--tomb") and not CaoCaoTomb.contains(place):
			continue
		if OS.get_cmdline_user_args().has("--rift") and not TimeRiftMap.contains(place):
			continue
		if OS.get_cmdline_user_args().has("--sishui") and place != WorldTransitionRules.SI_SHUI_CAMP:
			continue
		if OS.get_cmdline_user_args().has("--ruins") and place != LuoyangRuins.PLACE:
			continue
		if OS.get_cmdline_user_args().has("--palaces") and db.place(place).category != 3:
			continue
		var path := PlaceTerrain.scene_path(place)
		if FileAccess.file_exists(path) and not replace:
			continue
		var layout := PlaceTerrain.new()
		layout.name = "Terrain%03d" % place
		layout.tile_set = TILES
		layout.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		layout.place_id = place
		layout.category = db.place(place).category
		layout.origin_cell = Vector2i(1024, 1024)
		for entry in index[key]:
			var page := TerrainPage.new()
			page.bounds = Rect2i(entry["x"], entry["y"], entry["width"], entry["height"])
			page.image_path = ROOT + entry["image"]
			var offset := int(entry["offset"])
			page.baked = blocks.slice(offset, offset + page.bounds.get_area())
			if page.baked.size() != page.bounds.get_area() or not ResourceLoader.exists(page.image_path):
				printerr("Invalid map source ", page.image_path)
				layout.free()
				quit(1)
				return
			layout.origin_cell = layout.origin_cell.min(page.bounds.position)
			layout.pages.append(page)
		var source := WorldScene.LOUSANG_MAP_SOURCE if place == PlaceMap.LOU_SANG_PLACE else layout.category
		for page in layout.pages:
			for y in page.bounds.size.y:
				for x in page.bounds.size.x:
					var cell := page.bounds.position + Vector2i(x, y)
					var block := page.block_at(cell)
					layout.set_cell(cell - layout.origin_cell, source, Vector2i(block & 15, block >> 4))
					total += 1
		if place == LuoyangRuins.PLACE:
			for row in LuoyangRuins.TRAIL.size():
				for col in LuoyangRuins.TRAIL[row].length():
					var cell := LuoyangRuins.ORIGIN + Vector2i(col, row)
					var tile := LuoyangRuins.block_at(cell)
					if tile >= 0:
						layout.paint_block(cell, tile)
						total += 1
		var scene := PackedScene.new()
		var error := scene.pack(layout)
		if error == OK:
			error = ResourceSaver.save(scene, path)
		layout.free()
		if error != OK:
			printerr(path, " ", error_string(error))
			quit(1)
			return
		count += 1
	print("Baked ", count, " place scenes, ", total, " cells")
	quit()
