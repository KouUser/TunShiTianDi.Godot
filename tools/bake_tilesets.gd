# TileSet 生成器：把 ROM 图集构建成编辑器可浏览的 .tres 资源（assets/tilesets/）。
# 这是 assets/tilesets/*.tres 的唯一生成入口；运行时 world_scene.gd 只 load，不再构建。
# 用法：
#   1) Godot --headless --path . -s res://tools/bake_tilesets.gd   → 写岸线 png + 四个 .tres
#   2) Godot --headless --path . --import                          → 岸线 png 入库
#   3) 再跑一次本脚本                                             → 岸线源改引用导入 png 后重存
# 逻辑与 game/world/world_scene.gd 原 _build_*_tileset 逐式同源（2026-12-06 搬入）。
extends SceneTree

const OUT_DIR := "res://assets/tilesets/"
const SHORE_PNG := OUT_DIR + "shore_lousang_atlas.png"
const TILE_PIXELS: int = 16
const WATER_PIXELS: int = 8


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var database = RomDatabase.load_data()
	if database == null:
		printerr("RomDatabase load failed")
		quit(1)
		return
	var art := RomArt.new(database)

	var map_tileset := _build_map_tileset(art)
	var water_tileset := _build_water_tileset(art)
	var soil_tileset := _build_soil_tileset(art)
	var shore_tileset := _build_shore_tileset(art)

	var shore_source: TileSetAtlasSource = shore_tileset.get_source(0) if shore_tileset.get_source_count() > 0 else null
	if shore_source != null and shore_source.texture != null:
		var img := shore_source.texture.get_image()
		if img != null:
			img.save_png(ProjectSettings.globalize_path(SHORE_PNG))
			print("shore atlas png written: ", SHORE_PNG, " ", img.get_size())

	# 若岸线 png 已被导入（第二遍运行），把纹理换成导入版再存，避免内嵌像素。
	if shore_source != null and ResourceLoader.exists(SHORE_PNG):
		var imported: Texture2D = load(SHORE_PNG)
		if imported != null and shore_source.texture != imported:
			shore_source.texture = imported
			print("shore source texture rebound to imported png")

	var rc := 0
	for entry in [["world_map", map_tileset], ["world_water", water_tileset],
			["world_soil", soil_tileset], ["world_shore", shore_tileset]]:
		var path: String = OUT_DIR + String(entry[0]) + ".tres"
		var err := ResourceSaver.save(entry[1], path)
		print("save ", path, " -> ", err)
		if err != OK:
			rc = 1
	quit(rc)


func _add_atlas_source(tileset: TileSet, texture: Texture2D, region: Vector2i) -> TileSetAtlasSource:
	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = region
	tileset.add_source(source)
	return source


func _fill_atlas_grid(source: TileSetAtlasSource, region: Vector2i) -> void:
	var texture_size := source.texture.get_size()
	for y in range(0, texture_size.y - region.y + 1, region.y):
		for x in range(0, texture_size.x - region.x + 1, region.x):
			source.create_tile(Vector2i(x / region.x, y / region.y))


## 动态格和整页地图来自同一轮分色。首次制作地图前仍能用原图集构建。
func _painted(texture: Texture2D) -> Texture2D:
	var path := preload("res://tools/map_colors.gd").OUTPUT + texture.resource_path.get_file()
	return load(path) if not texture.resource_path.is_empty() and ResourceLoader.exists(path) else texture


func _build_map_tileset(art: RomArt) -> TileSet:
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(TILE_PIXELS, TILE_PIXELS)
	for category in 7:
		var image: PixelImage = art.maps[category]
		if image == null or image.source_texture == null:
			continue
		var source := _add_atlas_source(tileset, _painted(image.source_texture), Vector2i.ONE * TILE_PIXELS)
		_fill_atlas_grid(source, Vector2i.ONE * TILE_PIXELS)
	if art.lousang_map != null and art.lousang_map.source_texture != null:
		var source := _add_atlas_source(tileset, _painted(art.lousang_map.source_texture), Vector2i.ONE * TILE_PIXELS)
		_fill_atlas_grid(source, Vector2i.ONE * TILE_PIXELS)
	if ResourceLoader.exists(WorldVisualRules.RIDGE_ATLAS):
		var ridges := TileSetAtlasSource.new()
		ridges.texture = _painted(load(WorldVisualRules.RIDGE_ATLAS))
		ridges.texture_region_size = Vector2i.ONE * TILE_PIXELS
		tileset.add_source(ridges, WorldScene.RIDGE_MAP_SOURCE)
		_fill_atlas_grid(ridges, ridges.texture_region_size)
	return tileset


func _build_water_tileset(art: RomArt) -> TileSet:
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(WATER_PIXELS, WATER_PIXELS)
	if art.water != null and art.water.source_texture != null:
		var source := _add_atlas_source(tileset, art.water.source_texture, Vector2i.ONE * WATER_PIXELS)
		_fill_atlas_grid(source, Vector2i.ONE * WATER_PIXELS)
	if art.lousang_water != null and art.lousang_water.source_texture != null:
		var source := _add_atlas_source(tileset, art.lousang_water.source_texture, Vector2i.ONE * WATER_PIXELS)
		_fill_atlas_grid(source, Vector2i.ONE * WATER_PIXELS)
	var shadows := TileSetAtlasSource.new()
	shadows.texture = load(WorldVisualRules.SHADOW_WATER)
	shadows.texture_region_size = Vector2i.ONE * WATER_PIXELS
	tileset.add_source(shadows, WorldScene.SHADOW_WATER_SOURCE)
	_fill_atlas_grid(shadows, shadows.texture_region_size)
	return tileset


## 帐墙外侧 8×16 土地条：maps_4 图集叠一个 8×16 网格源（只建两枚：偏移 0/8）。
func _build_soil_tileset(art: RomArt) -> TileSet:
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(WATER_PIXELS, TILE_PIXELS)
	var image: PixelImage = art.maps[4] if art.maps.size() > 4 else null
	if image != null and image.source_texture != null:
		var region := Vector2i(WATER_PIXELS, TILE_PIXELS)
		var source := _add_atlas_source(tileset, _painted(image.source_texture), region)
		var pass_soil := MapSceneryRules.PASS_SOIL
		for side in 2:
			source.create_tile(Vector2i(((pass_soil & 15) * 16 + side * 8) / WATER_PIXELS, (pass_soil >> 4)))
	return tileset


## 楼桑岸线：命令流按 边 0..3 次序在 16×16 格上叠放（a==0 跳过，其余整体覆盖），
## 单格至多 4 层 → 预合成 15 种掩码组合为一条 256×16 图集（tile 列=掩码）。
func _build_shore_tileset(art: RomArt) -> TileSet:
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(TILE_PIXELS, TILE_PIXELS)
	var shore: PixelImage = art.lousang_shore
	if shore != null:
		var atlas := Image.create_empty(TILE_PIXELS * 16, TILE_PIXELS, false, Image.FORMAT_RGBA8)
		for mask in range(1, 16):
			for edge in 4:
				if (mask & (1 << edge)) == 0:
					continue
				for y in TILE_PIXELS:
					for x in TILE_PIXELS:
						var color: Color = shore.pixels[(edge * TILE_PIXELS + x) + y * shore.width]
						if color.a == 0:
							continue
						atlas.set_pixel(mask * TILE_PIXELS + x, y,
								color)
		var source := _add_atlas_source(tileset, ImageTexture.create_from_image(atlas), Vector2i.ONE * TILE_PIXELS)
		for mask in range(1, 16):
			source.create_tile(Vector2i(mask, 0))
	if ResourceLoader.exists(WorldVisualRules.SHORE_ATLAS):
		var banks := _painted(load(WorldVisualRules.SHORE_ATLAS))
		var source := _add_atlas_source(tileset, banks, Vector2i.ONE * TILE_PIXELS)
		var pixels := banks.get_image()
		for y in banks.get_height() / TILE_PIXELS:
			for x in banks.get_width() / TILE_PIXELS:
				var cell := Vector2i(x, y)
				if pixels.get_region(Rect2i(cell * 16, Vector2i(16, 16))).get_used_rect().has_area():
					source.create_tile(cell)
	return tileset
