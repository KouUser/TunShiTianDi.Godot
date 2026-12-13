## Godot --headless --path . -s res://tools/bake_maps.gd
## 按地点轮廓、成组建筑和地表连接关系合成完整底图。用连续 Y 寻址，去掉每区最后一行存储填充。
## 重新生成会覆盖同名底图。生成后运行 bake_ground_tiles.gd，再用 --import 导入 PNG。
extends SceneTree

const ROOT := "res://assets/maps/"
const GROUPS := ["0_world", "1_rooms", "2_caves", "3_palaces", "4_forts", "5_towns", "6_ruins"]
const REGION := Vector2i(16, ViewportRules.REGION_HEIGHT)
const COLUMNS := MapSceneryRules.COLUMNS
const PAGE := 8 # 世界按 8×8 区分页，最大纹理 2048×1920。
const NAMES := {0: "world", 5: "starting_house", 124: "daxing", 125: "qingzhou",
	126: "xuzhou", 127: "lousang", 113: "luoyang"}

var painter := preload("res://tools/fc2_map_sections.gd").new()
var colors := preload("res://tools/map_colors.gd").new()
const Cutouts := preload("res://tools/scenery_cutouts.gd")
var db: RomDatabase
var rules: MapSceneryRules
var index := {}
var blocks := PackedByteArray()
var count := 0
var failed := false


func _initialize() -> void:
	if painter.library == null or painter.library.get_size() != Vector2i(1024, 1024):
		printerr("缺少二代场景素材，请先运行 bake_fc2_tiles.gd")
		quit(1)
		return
	db = RomDatabase.load_data()
	rules = MapSceneryRules.new(db)
	for group in GROUPS:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROOT + group))
	for place in 128:
		var category: int = db.place(place).category
		var bounds := _bounds_for(place, category)
		if bounds.is_empty():
			continue
		var texture: Texture2D = load(RomArt.MAP_ROOT + "maps_%d.png" % category)
		var source := texture.get_image()
		source.convert(Image.FORMAT_RGBA8)
		index[str(place)] = []
		if place == 0:
			# 大地图整幅合成再分页。分页边界两边必须能互相查询山脊、林冠和河岸。
			var world: Rect2i = bounds[0]
			for page: Rect2i in bounds:
				world = world.merge(page)
			var data := _layout(place, category, world)
			var panorama := painter.compose(place, category, world.size, data, source)
			if painter.Terrain.ridge_atlas(painter).save_png(WorldVisualRules.RIDGE_ATLAS) != OK:
				printerr("写入动态山脊失败")
				failed = true
			colors.paint(panorama, place, category, data)
			for page: Rect2i in bounds:
				var start := page.position - world.position
				var image := panorama.get_region(Rect2i(start * 16, page.size * 16))
				var ids := PackedByteArray()
				for row in page.size.y:
					var pos := (start.y + row) * world.size.x + start.x
					ids.append_array(data.slice(pos, pos + page.size.x))
				_save_page(place, category, page, ids, image)
		else:
			for rect: Rect2i in bounds:
				var data: PackedByteArray
				if category == 3 and rect == bounds[0]:
					data = painter.interiors.hall_blocks(place)
				else:
					data = _layout(place, category, rect)
				_save_page(place, category, rect, data, painter.compose(place, category, rect.size, data, source))
	if painter.banks.build(painter).save_png(WorldVisualRules.SHORE_ATLAS) != OK:
		printerr("写入村镇岸线失败")
		failed = true
	if painter.banks.shadow_water.save_png(WorldVisualRules.SHADOW_WATER) != OK:
		printerr("写入岸影水面动画失败")
		failed = true
	if not failed and not colors.overlays():
		printerr("写入补景色板失败")
		failed = true
	if not failed:
		var refs := FileAccess.open(ROOT + "blocks.bytes", FileAccess.WRITE)
		refs.store_buffer(blocks)
		refs.close()
		var file := FileAccess.open(ROOT + "index.json", FileAccess.WRITE)
		file.store_string(JSON.stringify(index, "\t") + "\n")
		file.close()
	print("Stitched %d maps for %d places, %d cells" % [count, index.size(), blocks.size()])
	quit(1 if failed else 0)


## 同一个地点号可能指向相隔很远的多间屋子，按相邻区分组，避免中间铺满空白。
func _bounds_for(place: int, category: int) -> Array[Rect2i]:
	var regions := {}
	if place == 0:
		# 保留已发布的 12 页坐标和编辑范围，即使最南几行仅为海面补景。
		return _pages(Rect2i(3, 3, 21, 25))
	elif IndoorScenery.supports(category):
		var room = rules._indoors._editor_room(place, category)
		if room != null:
			for cell: int in room.cells:
				regions[(cell / 512 / REGION.y) * COLUMNS + (cell % 512) / REGION.x] = true
	elif rules._place_regions[place] != null:
		regions = rules._place_regions[place].duplicate()
		if rules._town_water_regions[place] != null:
			regions.merge(rules._town_water_regions[place])

	var result: Array[Rect2i] = []
	var ids := regions.keys()
	ids.sort()
	for id: int in ids:
		if not regions.erase(id):
			continue
		var queue: Array[int] = [id]
		var box := Rect2i(Vector2i(id % COLUMNS, id / COLUMNS), Vector2i.ONE)
		var head := 0
		while head < queue.size():
			var current := queue[head]
			head += 1
			for neighbor: int in rules._neighbors(current):
				if regions.erase(neighbor):
					queue.append(neighbor)
					var pos := Vector2i(neighbor % COLUMNS, neighbor / COLUMNS)
					box = box.merge(Rect2i(pos, Vector2i.ONE))
		result.append_array(_pages(box))
	if category == 3:
		result[0] = painter.interiors.hall_bounds(place)
		# 徐州的寝室在正殿左手边，原先独立的楼上空间已合入主图。
		if place == 3:
			result.resize(1)
		elif place in [9, 35]:
			# 地牢西侧的回程梯在相邻分屏。借用东侧的一列空白，保留两个传送坐标。
			result[1].position.x -= 1
	return result


func _pages(box: Rect2i) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	for y in range(box.position.y, box.end.y, PAGE):
		for x in range(box.position.x, box.end.x, PAGE):
			var page := box.intersection(Rect2i(x, y, PAGE, PAGE))
			result.append(Rect2i(page.position * REGION, page.size * REGION))
	return result


func _layout(place: int, category: int, area: Rect2i) -> PackedByteArray:
	var layout := PackedByteArray()
	layout.resize(area.get_area())
	for row in area.size.y:
		var y := area.position.y + row
		var encoded := ViewportRules.continuous_tile_y_to_encoded_tile_y(y)
		for col in area.size.x:
			var x := area.position.x + col
			var tile := db.block_at(x, encoded, category, null, place)
			var scenery := rules.try_get_block(place, category, x, y, null, tile)
			if scenery[0]:
				tile = scenery[1]
			if category == 3 and col == 0 and WorldTransitionRules.find_stair(db, x, encoded, place) != null:
				tile = 0x03
			layout[row * area.size.x + col] = tile
	if category == 1:
		painter.interiors.fit_room(place, area, layout)
	elif place == 101:
		# 长沙西北记录所已有传送记录 127，旧图却是整扇实墙。
		var entry = db.data.warps[127]
		var door := Vector2i(entry.source_x, ViewportRules.encoded_tile_y_to_continuous_tile_y(entry.source_y)) - area.position
		assert(entry.id == 127 and entry.place == 1 and area.has_point(door + area.position))
		layout[door.y * area.size.x + door.x] = 0x36
	return layout


func _save_page(place: int, category: int, area: Rect2i, data: PackedByteArray, image: Image) -> void:
	var offset := blocks.size()
	blocks.append_array(data)
	var name := "%03d" % place
	if NAMES.has(place):
		name += "_" + NAMES[place]
	var file := "%s/%s_%03d_%03d.png" % [GROUPS[category], name, area.position.x, area.position.y]
	# 只有地点 0 是已整幅分色的大地图。独立关隘也使用地表图集。
	if place != 0:
		var is_dungeon: bool = category == 3 and not index[str(place)].is_empty()
		colors.paint(image, place, category, data, is_dungeon)
		if category == 3 and not is_dungeon:
			Cutouts.trim_column_shadows(image, data, TerrainPage.wall_margin(place, category))
		if category == 4 and place not in TerrainPage.TENT_ROOMS:
			Cutouts.trim_camp(image, painter.outposts.structures, _soil(6, category))
		if place == PlaceMap.LOU_SANG_PLACE:
			Cutouts.trim_huts(image, data, _soil(0x0f, colors.Scene.VILLAGE))
	var err := image.save_png(ROOT + file)
	if err != OK:
		push_error("Cannot write %s (%s)" % [file, error_string(err)])
		failed = true
		return
	index[str(place)].append({"image": file, "x": area.position.x, "y": area.position.y,
		"width": area.size.x, "height": area.size.y, "offset": offset})
	count += 1


## 分离旧投影后露出的土面必须与营地、村庄周围同相位。
func _soil(bank: int, scene: int) -> Image:
	var soil := painter.motif(bank, "1819/1918").duplicate() as Image
	colors.paint(soil, -1, scene, PackedByteArray([0x69, 0x69, 0x69, 0x69]))
	return soil
