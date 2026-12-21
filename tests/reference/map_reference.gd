extends RefCounted
## 仅供对照测试。用完整地点模型生成图块，独立于 WorldScene 的逐格查询和缓存。

var database: RomDatabase
var catalog: MapCatalog
var rules: MapSceneryRules
var _maps: Dictionary[int, PlaceMap] = {}


func _init(db: RomDatabase) -> void:
	database = db
	catalog = MapCatalog.load_data(db)
	rules = MapSceneryRules.new(db)


func map_for(place: int, category: int) -> PlaceMap:
	if place < 0 or TimeRiftMap.contains(place) or CaoCaoTomb.contains(place):
		return null
	if not _maps.has(place):
		_maps[place] = catalog.load_place(place)
	var map := _maps[place]
	return map if map != null and map.category == category else null


func cell(map: PlaceMap, x: int, encoded_y: int, state, opened_chests: int) -> Array:
	if is_instance_valid(database.terrain):
		var painted := database.terrain.edited_block(state.place, x, encoded_y)
		if painted >= 0:
			return [RomDatabase.resolve_chest(painted, state.place, x, encoded_y, opened_chests), -1]
	var result: Array = map.scenery_tile(database, catalog, rules,
			PlaceMap.cell(x, encoded_y), state.map_variants, state.x, state.y)
	var tile: RomBlockTile = result[0]
	if tile == null:
		return [-1, result[1]]
	var block: int = tile.block
	if block == 1 and state.place >= 0 and opened_chests != 0 \
			and ChestMapRules.resolve_block(1, state.place, x, encoded_y, opened_chests) == 2:
		block = 2
	return [block, result[1]]
