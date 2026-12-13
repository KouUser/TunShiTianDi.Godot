class_name PlaceMap
extends RefCounted
## 保存原始场景的区域、传送点和动态覆盖规则。存档使用每区 16 行的编码，地图绘制跳过填充行。

const ChestMapRulesScript := preload("res://game/world/chest_map_rules.gd")

const MAP_WIDTH: int = 512           # ROM 列数（RomDatabase.BlockAt 界检同源）
const ENCODED_HEIGHT: int = 1024     # ROM 编码行数（含区 15 行 padding）
const CONTINUOUS_HEIGHT: int = 960   # 64 * ViewportRules.RegionHeight
const LOU_SANG_PLACE: int = 0x7F      # 楼桑村：唯一拥有专属水面/岸线贴片的地点

static var shore_neighbors: Array = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]

## 本类只保留"剧情变体槽 $6570[slot]"槽号清单（变化检测用）。
class VariantLayer extends RefCounted:
	var slot: int = 0

var database: RomDatabase = null
var catalog: MapCatalog = null

var place: int = 0
var category: int = 0
var place_name: String = ""
var lousang: bool = false
var has_shore: bool = false          # shoreTiles.Length>=4 ⇔ 仅楼桑村

var variants: Array = []            # 元素 VariantLayer
var npcs: Array = []                # 元素 NpcSpawn
var warps: Array = []               # 元素 WarpMarker
var opened_chest: RomBlockTile = null

var has_water: bool = false
var water_quadrants: Dictionary = {}         # Vector2i 四分块格 → waterPalette(0-3)
var shore_cells: Array = []                  # 4 × Dictionary(cell→true)；hasShore=false 时保持空
var opened_chest_cells: Dictionary = {}       # 宝箱打开后的显示格
var water_phase: int = 0
var water_window: Rect2i             # ShowWaterPhase 计算出的可视窗口

var ending_active: bool = false              # endingGround.gameObject.activeSelf
var ending_water_active: bool = false
var _ending_layer_created: bool = false
var ending_tiles: Dictionary = {}            # cell → RomBlockTile
var ending_water: Dictionary = {}            # 四分块格 → palette
var ending_bounds: Rect2i

var _scenery_layer_created: bool = false
var scenery_ground_active: bool = false
var scenery_water_active: bool = false
var _tent_layer_created: bool = false
var tent_edges_active: bool = false
var tent_edges: Dictionary = {}              # cell → TentSoilStrip 描述
var scenery_tiles: Dictionary = {}           # cell → RomBlockTile
var scenery_wet: Dictionary = {}             # 四分块格 → palette
var scenery_bounds: Rect2i
var scenery_anchor: Vector2i = Vector2i.ZERO
var scenery_current: bool = false


static func build(database: RomDatabase, catalog: MapCatalog, place: int) -> PlaceMap:
	var map := PlaceMap.new()
	map.database = database
	map.catalog = catalog
	map.place = place
	var place_obj = database.place(place)
	map.category = place_obj.category if place_obj != null else 0
	map.place_name = place_obj.name if place_obj != null else ""
	map.lousang = place == LOU_SANG_PLACE
	map.has_shore = map.lousang  # 生成器 L347：shoreTiles 仅楼桑村非空
	for edge in range(4):
		map.shore_cells.append({})
	var slots: Dictionary = {}
	for region in database.data.regions:
		if region.variant >= 0:
			slots[region.slot] = true
	var sorted_slots: Array = slots.keys()
	sorted_slots.sort()
	for slot in sorted_slots:
		var layer := VariantLayer.new()
		layer.slot = slot
		map.variants.append(layer)
	var decorated: Array = []
	for index in range(database.data.npcs.size()):
		var npc = database.data.npcs[index]
		if npc.place == place:
			decorated.append([npc.slot, index])
	decorated.sort()
	for pair in decorated:
		var npc = database.data.npcs[pair[1]]
		var spawn := NpcSpawn.new()
		spawn.npc_index = pair[1]
		spawn.slot = npc.slot
		spawn.general_id = npc.general_id
		spawn.text1 = npc.text1
		spawn.text2 = npc.text2
		spawn.cell = cell(npc.x, npc.y)
		map.npcs.append(spawn)
	for warp in database.data.warps:
		if warp.source_x < 0 or warp.source_x >= MAP_WIDTH or warp.source_y < 0 or warp.source_y >= ENCODED_HEIGHT:
			continue
		if not ViewportRules.is_canonical_tile_y(warp.source_y):
			continue
		var source_tile = map.block(cell(warp.source_x, warp.source_y), null)
		if source_tile == null or source_tile.behavior >= 0x10:
			continue
		var marker := WarpMarker.new()
		marker.cell = cell(warp.source_x, warp.source_y)
		marker.warp_id = warp.id
		marker.destination_place = warp.place
		marker.destination_x = warp.destination_x
		marker.destination_y = warp.destination_y
		map.warps.append(marker)
	map.opened_chest = catalog.tile(map.category, 2)  # 生成器 tileSet[2]
	return map


static func cell(x: int, encoded_y: int) -> Vector2i:
	return Vector2i(x, -ViewportRules.encoded_tile_y_to_continuous_tile_y(encoded_y) - 1)


static func encoded_y(cell: Vector2i) -> int:
	return ViewportRules.continuous_tile_y_to_encoded_tile_y(-cell.y - 1)


## （ground==null ⇔ database==null，同返回 false）。
func covers(cell: Vector2i) -> bool:
	if database == null:
		return false
	if cell.x < 0 or cell.x >= MAP_WIDTH:
		return false
	var ey: int = encoded_y(cell)
	return ey >= 0 and ey < ENCODED_HEIGHT


## 故单层查询即覆盖两层语义。越界返回 null（= Unity 未绘制区无 tile）。
func block(cell: Vector2i, variant_flags) -> RomBlockTile:
	if not covers(cell):
		return null
	var block: int = database.rom_block_at(cell.x, encoded_y(cell), category, variant_flags)
	return catalog.tile(category, block)


## （presentation/游戏层可按 variants[i].slot 做可见性联动），无副作用。
func show_variants(variant_flags) -> void:
	pass


static func variant_enabled(flags, slot: int) -> bool:
	return flags != null and slot >= 0 and slot < flags.size() and flags[slot] != 0


## 数据替身：waterQuadrants / shoreCells（重复写入=后写覆盖，同 SetTiles）。
func rebuild_overlays(variant_flags) -> void:
	if database == null:
		return
	water_quadrants = {}
	for edge in shore_cells:
		edge.clear()
	for row in range(CONTINUOUS_HEIGHT):
		for x in range(MAP_WIDTH):
			var cell := Vector2i(x, -row - 1)
			var tile := block(cell, variant_flags)
			if tile == null or tile.water_mask == 0:
				continue
			for quadrant in range(4):
				if (tile.water_mask & (1 << quadrant)) != 0:
					water_quadrants[water_cell(cell, quadrant)] = tile.water_palette & 3
			for edge in range(shore_cells.size()):
				if shore_at(cell, tile, edge, variant_flags):
					shore_cells[edge][cell] = true
	has_water = water_quadrants.size() > 0


func rebuild_cell(cell: Vector2i, variant_flags) -> void:
	var tile := block(cell, variant_flags)
	for quadrant in range(4):
		var wet: bool = tile != null and (tile.water_mask & (1 << quadrant)) != 0
		var wet_cell := water_cell(cell, quadrant)
		if wet:
			water_quadrants[wet_cell] = tile.water_palette & 3
		else:
			water_quadrants.erase(wet_cell)
	for edge in range(shore_cells.size()):
		if shore_at(cell, tile, edge, variant_flags):
			shore_cells[edge][cell] = true
		else:
			shore_cells[edge].erase(cell)


func show_opened_chests(opened: int, variant_flags) -> void:
	opened_chest_cells = {}
	if opened == 0 or opened_chest == null:
		return
	var chest_data = ChestMapRulesScript.data()
	if chest_data == null:
		return
	for slot in chest_data.places[place].slots:
		if (opened & slot.mask) == 0 or ChestMapRulesScript.find_at(place, slot.x, slot.y) != slot:
			continue
		var cell := self.cell(slot.x, slot.y)
		var tile := block(cell, variant_flags)
		if tile != null and tile.block == 1:
			opened_chest_cells[cell] = true


func show_water_phase(camera_x: int, camera_y: int, width: int, phase: int) -> void:
	var show_ending_water: bool = ending_active and ending_water_active
	var show_scenery_water: bool = scenery_water_active
	if not has_water and not show_ending_water and not show_scenery_water:
		return
	water_window = visible_cells(camera_x, camera_y, width, 8)
	water_phase = phase


static func visible_cells(camera_x: int, camera_y: int, width: int, size: int) -> Rect2i:
	var left := floori(float(camera_x) / float(size))
	var right := ceilf((float(camera_x) + float(width)) / float(size))
	var top := floori(float(camera_y) / float(size))
	var bottom := ceilf((float(camera_y) + float(GameDisplay.LOGICAL_HEIGHT)) / float(size))
	return Rect2i(left, top, right - left, bottom - top)


func hide_ending_backdrop() -> void:
	if not _ending_layer_created or not ending_active:
		return
	ending_active = false
	ending_water_active = false


func scenery_tile(database: RomDatabase, catalog: MapCatalog, rules: MapSceneryRules,
		cell: Vector2i, variant_flags, anchor_x: int = -1, anchor_encoded_y: int = -1) -> Array:
	var soil_offset: int = -1
	if not MapSceneryRules.supports(category):
		return [null, soil_offset]
	var original := self.block(cell, variant_flags)
	var block: int = original.block if original != null \
			else database.rom_block_at(cell.x, encoded_y(cell), category, variant_flags)
	var resolved = rules.try_get_block(place, category, cell.x, -cell.y - 1, variant_flags, block,
			anchor_x, anchor_encoded_y)
	if resolved[0]:
		return [catalog.tile(category, resolved[1]), soil_offset]
	soil_offset = rules.tent_soil_offset(place, block)
	if original == null:
		return [catalog.tile(category, block), soil_offset]
	return [null, soil_offset]


func hide_scenery() -> void:
	scenery_current = false
	if not _scenery_layer_created:
		return
	scenery_ground_active = false
	scenery_water_active = false
	if _tent_layer_created:
		tent_edges_active = false


func show_scenery(database: RomDatabase, catalog: MapCatalog, rules: MapSceneryRules,
		variant_flags, camera_x: int, camera_y: int, width: int, variants_changed: bool,
		anchor_x: int, anchor_encoded_y: int) -> void:
	if not MapSceneryRules.supports(category):
		return
	if rules.has_separate_tents(place):
		# Tent layers must switch as a whole 16x15 region.
		anchor_x = anchor_x & ~15
		anchor_encoded_y = anchor_encoded_y & ~15
	elif not MapSceneryRules.is_indoor(category):
		anchor_x = -1
		anchor_encoded_y = -1
	_build_scenery(database, catalog, rules, variant_flags,
			visible_cells(camera_x, camera_y, width, 16), variants_changed, anchor_x, anchor_encoded_y)


func _build_scenery(database: RomDatabase, catalog: MapCatalog, rules: MapSceneryRules,
		variant_flags, bounds: Rect2i, refresh: bool,
		anchor_x: int = -1, anchor_encoded_y: int = -1) -> void:
	var anchor := Vector2i(anchor_x, anchor_encoded_y)
	if scenery_current and scenery_bounds == bounds \
			and scenery_anchor == anchor and not refresh:
		return
	_scenery_layer_created = true
	scenery_bounds = bounds
	scenery_anchor = anchor
	scenery_tiles = {}
	scenery_wet = {}
	tent_edges = {}
	var wet_count: int = 0
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, -y - 1)
			var result = scenery_tile(database, catalog, rules, cell, variant_flags, anchor_x, anchor_encoded_y)
			var tile: RomBlockTile = result[0]
			var soil_offset: int = result[1]
			if soil_offset >= 0:
				_set_tent_edge(catalog, cell, soil_offset)
			if tile == null:
				continue
			scenery_tiles[cell] = tile
			for quadrant in range(4):
				if (tile.water_mask & (1 << quadrant)) == 0:
					continue
				scenery_wet[water_cell(cell, quadrant)] = tile.water_palette & 3
				wet_count += 1
	scenery_ground_active = not scenery_tiles.is_empty()
	scenery_water_active = wet_count > 0
	scenery_current = true


func _set_tent_edge(catalog: MapCatalog, cell: Vector2i, offset: int) -> void:
	if offset < 0 and not _tent_layer_created:
		return
	_tent_layer_created = true
	if offset < 0:
		tent_edges.erase(cell)
	else:
		tent_edges[cell] = catalog.tent_soil_strip(offset)
		if not tent_edges_active:
			tent_edges_active = true


## 数据路径中 Block 在界内恒非 null ⇒ 实际只补界外格（与 Unity "prefab 未绘
## 制区"语义对应；世界地图的结局取景在可走区外，需要这层底图）。
func show_ending_backdrop(database: RomDatabase, catalog: MapCatalog, variant_flags,
		camera_x: int, camera_y: int, width: int, variants_changed: bool) -> void:
	var bounds := visible_cells(camera_x, camera_y, width, 16)
	if _ending_layer_created and ending_bounds == bounds \
			and not variants_changed and ending_active:
		return
	_ending_layer_created = true
	ending_active = true
	ending_water_active = true
	ending_bounds = bounds
	ending_tiles = {}
	ending_water = {}
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, -y - 1)
			if block(cell, variant_flags) != null:
				continue
			var tile := catalog.tile(category, database.rom_block_at(x, encoded_y(cell), category, variant_flags))
			if tile == null:
				continue
			ending_tiles[cell] = tile
			for quadrant in range(4):
				if (tile.water_mask & (1 << quadrant)) != 0:
					ending_water[water_cell(cell, quadrant)] = tile.water_palette & 3


static func water_cell(cell: Vector2i, quadrant: int) -> Vector2i:
	return Vector2i(cell.x * 2 + (quadrant & 1), cell.y * 2 - ((quadrant >> 1) & 1))


## 岸线只在"整格全水（mask==15）且四邻不全水"的边产生（mask 位 1左上 2右上
## 4左下 8右下；上邻=连续格 y+1）。
func shore_at(cell: Vector2i, tile: RomBlockTile, edge: int, variant_flags) -> bool:
	if tile == null or tile.water_mask != 15:
		return false
	var neighbor := block(cell + shore_neighbors[edge], variant_flags)
	return neighbor == null or neighbor.water_mask != 15


var has_exterior_scenery: bool:
	get:
		return MapSceneryRules.supports(category)
