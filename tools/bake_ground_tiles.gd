## Godot --headless --path . -s res://tools/bake_ground_tiles.gd
## 把美术已接好边的地图拆成原生 16×16 图块。相同像素只收录一次，不改变任何原图。
extends SceneTree

const ROOT := "res://assets/maps/"
const OUTPUT := "res://assets/tilesets/field_ground.res"
const CUTOUT_ATLAS := "res://assets/tilesets/scenery_cutouts.png"
const Cutouts := preload("res://tools/scenery_cutouts.gd")
const SIZE := Vector2i(16, 16)
const COLUMNS := 32

var tiles := TileSet.new()
var positions := {}
var pieces: Array[Image] = []
var cutouts: Array[Image] = []
var cells := 0


func _initialize() -> void:
	var index = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "index.json"))
	if not index is Dictionary or index.is_empty():
		quit(1)
		return
	tiles.tile_size = SIZE
	var blocks := FileAccess.get_file_as_bytes(ROOT + "blocks.bytes")
	for place in index:
		for page_index in index[place].size():
			var page: Dictionary = index[place][page_index]
			var offset := int(page["offset"])
			var length := int(page["width"]) * int(page["height"])
			var ids := blocks.slice(offset, offset + length)
			if ids.size() != length or not _add_page(page["image"], int(place), ids, page_index):
				quit(1)
				return
	var rows := ceili(float(pieces.size()) / COLUMNS)
	var atlas := Image.create_empty(COLUMNS * SIZE.x, rows * SIZE.y, false, Image.FORMAT_RGBA8)
	var items := Image.create_empty(atlas.get_width(), (rows + HdField.STATIC_ROW) * SIZE.y, false, Image.FORMAT_RGBA8)
	if not Cutouts.add_overlays(items):
		quit(1)
		return
	for i in pieces.size():
		atlas.blit_rect(pieces[i], Rect2i(Vector2i.ZERO, SIZE), _coords(i) * SIZE)
		items.blit_rect(cutouts[i], Rect2i(Vector2i.ZERO, SIZE), (_coords(i) + Vector2i(0, HdField.STATIC_ROW)) * SIZE)
	if items.save_png(CUTOUT_ATLAS) != OK:
		push_error("Cannot write " + CUTOUT_ATLAS)
		quit(1)
		return
	var source := TileSetAtlasSource.new()
	source.texture = ImageTexture.create_from_image(atlas)
	source.texture_region_size = SIZE
	for i in pieces.size():
		source.create_tile(_coords(i))
	tiles.add_source(source, 0)
	var err := ResourceSaver.save(tiles, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	print("Ground tiles: ", index.size(), " places, ", tiles.get_patterns_count(), " patterns, ",
			cells, " cells, ", pieces.size(), " unique tiles, save ", error_string(err))
	quit(0 if err == OK else 1)


@warning_ignore("integer_division")
static func _coords(i: int) -> Vector2i:
	return Vector2i(i % COLUMNS, i / COLUMNS)


func _add_page(file: String, place: int, ids: PackedByteArray, page_index: int) -> bool:
	var path := ROOT + file
	var category := int(file[0])
	var scene := Cutouts.Palette.scene_for(place, category, category == 3 and page_index > 0)
	var margin := TerrainPage.wall_margin(place, category)
	var image := Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK or image.get_size() % SIZE != Vector2i.ZERO:
		push_error("Invalid map page: " + path)
		return false
	image.convert(Image.FORMAT_RGBA8)
	var pattern := TileMapPattern.new()
	pattern.resource_name = path.get_file()
	var size := image.get_size() / SIZE
	var roles := Cutouts.page_roles(scene, ids, size.x)
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			var tile := image.get_region(Rect2i(cell * SIZE, SIZE))
			var pixels := tile.get_data()
			var slot := (y - margin) * size.x + x
			var role := roles[slot] if slot >= 0 and slot < roles.size() else Cutouts.Kind.NONE
			# 同色格有时是树影，有时是地面。前景不同的格不能共用一个图集位置。
			pixels.append(role)
			if not positions.has(pixels):
				positions[pixels] = _coords(pieces.size())
				pieces.append(tile)
				cutouts.append(Cutouts.extract(tile, role))
			pattern.set_cell(cell, 0, positions[pixels], 0)
	tiles.add_pattern(pattern)
	cells += size.x * size.y
	return true
