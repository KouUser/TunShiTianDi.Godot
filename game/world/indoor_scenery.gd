extends RefCounted
class_name IndoorScenery

const ChestMapRulesScript := preload("res://game/world/chest_map_rules.gd")

const WIDTH: int = 512
const HEIGHT: int = 64 * 15  # 64 * ViewportRules.RegionHeight（常量表达式里不引用其它脚本，值一致=960）
const BLACK_BACKGROUND: int = 0x00
const _CELL_KEY_SPAN: int = 524288  # 2^19 > Width*Height，元组键打包跨度

class Footprint extends RefCounted:
	var cells: Dictionary = {}  # int cell → true

var _database: RomDatabase = null
var _enabled_variants: Array[int] = []
var _entrances: Array = []
var _components: Dictionary = {}  # _Key(category,cell) → Footprint
var _anchor_fallbacks: Dictionary = {}  # 同上，可含 null（负缓存）
var _editor_footprints: Dictionary = {}  # place → Footprint


func _init(database: RomDatabase) -> void:
	_database = database
	for i in range(256):
		_enabled_variants.append(1)
	for i in range(128):
		_entrances.append(null)
	for warp in database.data.warps:
		_add_entrance(warp.place, warp.destination_x, warp.destination_y)
	for npc in database.data.npcs:
		_add_entrance(npc.place, npc.x, npc.y)
	for place in range(_entrances.size()):
		var place_obj = database.place(place)
		var category: int = place_obj.category if place_obj != null else 0
		if not supports(category) or _entrances[place] != null:
			continue
		var chest_data = ChestMapRulesScript.data()
		if chest_data == null:
			# 宝箱补种子（warps/npcs 种子已建立，行为=宝箱表缺失时的降级）。
			push_error("Chest table unavailable while seeding indoor entrances.")
			return
		for slot in chest_data.places[place].slots:
			if _database.rom_block_at(slot.x, slot.y, category) == 1:
				_add_entrance(place, slot.x, slot.y)


static func supports(category: int) -> bool:
	return category >= 1 and category <= 3


func visibility_region(place: int, category: int, x: int, encoded_y: int) -> int:
	var room: Footprint = _room(2 if place == 17 else category, x, encoded_y)
	# 缺少房间轮廓时 try_get_block 仅显示脚下一格。
	return room.get_instance_id() if room != null else -1 - _encoded_cell(x, encoded_y)


func try_get_block(place: int, category: int, x: int, continuous_y: int, flags, existing_block: int,
		anchor_x: int, anchor_encoded_y: int) -> Array:
	var block: int = existing_block
	if not supports(category):
		return [false, block]
	# 密道的宝箱表登记在室内 17，岩壁、湿地仍要按洞窟的可见范围取图。
	if place == 17:
		category = 2
	var cell: int = _cell(x, continuous_y)
	var room = _room(category, anchor_x, anchor_encoded_y) if anchor_x >= 0 else _editor_room(place, category)
	var inside: bool
	if room == null:
		inside = anchor_x < 0 or cell == _encoded_cell(anchor_x, anchor_encoded_y)
	else:
		inside = room.cells.has(cell)
	if _is_visible(category, existing_block) and inside:
		return [false, block]
	block = BLACK_BACKGROUND
	return [true, block]


func contains(category: int, x: int, encoded_y: int, flags, anchor_x: int, anchor_encoded_y: int) -> bool:
	if not supports(category):
		return true
	var room = _room(category, anchor_x, anchor_encoded_y)
	return room == null or room.cells.has(_encoded_cell(x, encoded_y))


func _add_entrance(place: int, x: int, encoded_y: int) -> void:
	if place < 0 or place >= _entrances.size():
		return
	var place_obj = _database.place(place)
	if not supports(place_obj.category if place_obj != null else 0):
		return
	var cell: int = _encoded_cell(x, encoded_y)
	if cell < 0:
		return
	if _entrances[place] == null:
		_entrances[place] = []
	_entrances[place].append(cell)


func _editor_room(place: int, category: int):
	if place < 0 or place >= _entrances.size() or _entrances[place] == null:
		return null
	if place == 17:
		category = 2
	if _editor_footprints.has(place):
		return _editor_footprints[place]
	var combined := Footprint.new()
	var rooms: Dictionary = {}
	for entrance in _entrances[place]:
		var room = _room(category, entrance % WIDTH,
				ViewportRules.continuous_tile_y_to_encoded_tile_y(int(entrance / WIDTH)))
		if room != null:
			rooms[room] = true
	for room in rooms:
		for cell in room.cells:
			combined.cells[cell] = true
	_editor_footprints[place] = combined
	return combined


func _room(category: int, anchor_x: int, anchor_encoded_y: int):
	var anchor: int = _encoded_cell(anchor_x, anchor_encoded_y)
	if anchor < 0:
		return null
	var key: int = _key(category, anchor)
	if _components.has(key):
		return _components[key]
	if _anchor_fallbacks.has(key):
		return _anchor_fallbacks[key]
	if _is_visible(category, _topology_block(category, anchor)):
		return _collect_room(category, anchor)

	# A scripted departure may briefly put the camera in a blank doorway cell.
	var y: int = int(anchor / WIDTH)
	for distance in range(1, 4):
		for dy in range(-distance, distance + 1):
			var dx: int = distance - absi(dy)
			var neighbor: int = _cell(anchor_x - dx, y + dy)
			if neighbor < 0 or not _is_visible(category, _topology_block(category, neighbor)):
				neighbor = _cell(anchor_x + dx, y + dy)
			if neighbor < 0 or not _is_visible(category, _topology_block(category, neighbor)):
				continue
			var room = _components[_key(category, neighbor)] if _components.has(_key(category, neighbor)) \
					else _collect_room(category, neighbor)
			_anchor_fallbacks[key] = room
			return room
	_anchor_fallbacks[key] = null
	return null


func _collect_room(category: int, origin: int):
	var room := Footprint.new()
	var pending: Array = []
	_try_add(category, origin, room, pending)
	var head := 0
	while head < pending.size():
		var cell: int = pending[head]
		head += 1
		var x: int = cell % WIDTH
		var y: int = int(cell / WIDTH)
		if x > 0:
			_try_add(category, cell - 1, room, pending)
		if x < WIDTH - 1:
			_try_add(category, cell + 1, room, pending)
		if y > 0:
			_try_add(category, cell - WIDTH, room, pending)
		if y < HEIGHT - 1:
			_try_add(category, cell + WIDTH, room, pending)
	return room


func _try_add(category: int, cell: int, room, pending: Array) -> void:
	var key: int = _key(category, cell)
	if _components.has(key) or not _is_visible(category, _topology_block(category, cell)):
		return
	room.cells[cell] = true
	_components[key] = room
	pending.append(cell)


func _topology_block(category: int, cell: int) -> int:
	var x: int = cell % WIDTH
	var y: int = ViewportRules.continuous_tile_y_to_encoded_tile_y(int(cell / WIDTH))
	var block: int = _database.rom_block_at(x, y, category)
	# Keeping the union across both event states avoids changing rooms as a gate opens.
	if _is_visible(category, block):
		return block
	return _database.rom_block_at(x, y, category, _enabled_variants)


static func _is_visible(category: int, block: int) -> bool:
	if block < 0 or block >= 0xF5 or block == 0 or block == 0x03 or block == 0xA5 or block == 0xB0:
		return false
	if category == 3:
		return true
	if block == 0x3B or block == 0x7B:
		return false
	return category == 2 or not (block == 0x3C or block == 0x4B or block == 0x4C or block == 0x76 \
			or block == 0x7C or block == 0x8E or block == 0xEA or block == 0xEB or block == 0xED \
			or block == 0xEE or block == 0xEF or block == 0xF0 or block == 0xF2)


static func _encoded_cell(x: int, y: int) -> int:
	return _cell(x, ViewportRules.encoded_tile_y_to_continuous_tile_y(y))


static func _cell(x: int, y: int) -> int:
	return y * WIDTH + x if x >= 0 and x < WIDTH and y >= 0 and y < HEIGHT else -1


static func _key(category: int, cell: int) -> int:
	return category * _CELL_KEY_SPAN + cell
