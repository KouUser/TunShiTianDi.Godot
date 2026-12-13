extends RefCounted
class_name MapCatalog

class Placement extends RefCounted:
	var index: int = 0
	var x: int = 0
	var y: int = 0
	var general_id: int = 0


class Entry extends RefCounted:
	var resource: String = ""
	var npcs: Array = []  # 元素 Placement，slot 升序


var database: RomDatabase = null
var maps: Array = []  # 128 × Entry
var _tile_cache: Dictionary = {}  # category*256+(block&255) → RomBlockTile


static func load_data(database: RomDatabase) -> MapCatalog:
	if database == null:
		push_error("Cannot build MapCatalog without RomDatabase.")
		return null
	return MapCatalog.new(database)


func _init(rom_database: RomDatabase) -> void:
	database = rom_database
	var buckets: Array = []
	for place in range(128):
		buckets.append([])
	# 生成器等价扫描：index = ROM npc 表下标；(slot, index) 二元组排序
	for index in range(database.data.npcs.size()):
		var npc = database.data.npcs[index]
		if npc.place >= 0 and npc.place < 128:
			buckets[npc.place].append([npc.slot, index])
	for place in range(128):
		var entry := Entry.new()
		var place_obj = database.place(place)
		if place_obj != null:
			entry.resource = "rom:%02X" % place
		var decorated: Array = buckets[place]
		decorated.sort()  # Array of [slot,index]：先 slot 后 index，逐元素字典序
		for pair in decorated:
			var npc = database.data.npcs[pair[1]]
			var placement := Placement.new()
			placement.index = pair[1]
			placement.x = npc.x
			placement.y = npc.y  # 编码 Y（WorldMapIndex L86 等价）
			placement.general_id = npc.general_id
			entry.npcs.append(placement)
		maps.append(entry)


func has_map(place: int) -> bool:
	return place >= 0 and place < maps.size() and maps[place] != null \
			and not maps[place].resource.is_empty()


## 无失败路径（place 无效时与原实现一致返回 null）。
func load_place(place: int) -> PlaceMap:
	if not has_map(place):
		return null
	return PlaceMap.build(database, self, place)


## 7 类 × 256 地块共享缓存（= Unity tiles[category*256+block]，生成公式见
## WorldAssetGenerator.BlockTile L388-390）。越界返回 null（原界检逐行照抄）。
func tile(category: int, block: int) -> RomBlockTile:
	var index: int = category * 256 + (block & 255)
	if category < 0 or category >= 7 or index >= 7 * 256:
		return null
	if _tile_cache.has(index):
		return _tile_cache[index]
	var tile := RomBlockTile.new()
	tile.category = category
	tile.block = block & 255
	tile.behavior = database.data.tilesets[RomDatabase.tileset_for_category(category)].behaviors[block & 255]
	tile.water_mask = WorldVisualRules.water_mask(category, tile.block)
	tile.water_palette = WorldVisualRules.water_palette(category, tile.block)
	_tile_cache[index] = tile
	return tile


func tent_soil_strip(offset: int) -> Dictionary:
	var side: int = int(offset / 8)
	return {"side": side, "category": 4, "block": MapSceneryRules.PASS_SOIL,
		"x": offset, "width": 8, "pivotX": 1 - side}
