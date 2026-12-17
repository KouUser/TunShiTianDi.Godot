## 世界和地点各用一张固定的 TileMapLayer。镜头移动不改底层格子。
class_name StitchedMap
extends Node2D

const DETAIL := 4
const CACHE_SIZE := 6

var _layouts := {}
var _missing := {}
var _patterns: Dictionary[String, TileMapPattern] = {}
var _world: TileMapLayer
var _local: TileMapLayer
var _place := -1
var _wall_margin := 0
var _foot_margin := 0
var _margin_block := 0
var _active: Array[TerrainPage] = []
var revision := 0
var _source: StitchedMap
var _world_request := ""

# 一代没有原始地形的附加场景，离屏寻路也要用同一份图页。
static var _extra_index := {}
static var _extra_blocks := PackedByteArray()


static func extra_block(terrain: StitchedMap, place: int, x: int, y: int) -> int:
	var p := Vector2i(x, ViewportRules.encoded_tile_y_to_continuous_tile_y(y))
	if is_instance_valid(terrain):
		var layout := terrain.layout_for(place)
		if layout != null:
			return maxi(0, layout.painted_block(p))
	if _extra_index.is_empty():
		_extra_blocks = FileAccess.get_file_as_bytes("res://assets/maps/blocks.bytes")
		_extra_index = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/index.json"))
	for entry: Dictionary in _extra_index.get(str(place), []):
		var rect := Rect2i(entry.x, entry.y, entry.width, entry.height)
		if rect.has_point(p):
			var offset := p - rect.position
			return _extra_blocks[int(entry.offset) + offset.y * rect.size.x + offset.x]
	return 0


## 主线程读取游戏数据时，让资源加载器并行解析大地图。场景实例化和铺格仍在主线程。
func request_world_map() -> void:
	if _source != null or _layouts.has(0) or not _world_request.is_empty():
		return
	var path := PlaceTerrain.scene_path(0)
	if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
		_world_request = path


func _exit_tree() -> void:
	# 启动中断时也要取回尚未消费的请求。
	if not _world_request.is_empty():
		ResourceLoader.load_threaded_get(_world_request)
		_world_request = ""


func setup(source: StitchedMap = null) -> bool:
	_source = source
	_world = $WorldGround
	_local = $PlaceGround
	if _source != null:
		_patterns = _source._patterns
		return true
	var layout := layout_for(0)
	if layout == null or _world.tile_set == null:
		return false
	for i in _world.tile_set.get_patterns_count():
		var pattern := _world.tile_set.get_pattern(i)
		_patterns[pattern.resource_name] = pattern
	# 大地图常驻，过城门和跨图页都无需重铺十二万格。
	for page in layout.pages:
		_place_page(_world, page, page.bounds, Rect2i())
	return true


func layout_for(place: int) -> PlaceTerrain:
	if _source != null:
		return _source.layout_for(place)
	if place < 0 or _missing.has(place):
		return null
	if _layouts.has(place):
		return _layouts[place]
	var path := PlaceTerrain.scene_path(place)
	var packed: PackedScene
	if path == _world_request:
		packed = ResourceLoader.load_threaded_get(path) as PackedScene
		_world_request = ""
	if packed == null:
		if not ResourceLoader.exists(path):
			_missing[place] = true
			return null
		packed = load(path) as PackedScene
	if packed == null:
		return null
	var layout := packed.instantiate() as PlaceTerrain
	if layout == null or layout.place_id != place:
		push_error("Invalid place scene " + path)
		if layout != null:
			layout.free()
		return null
	if _layouts.size() >= CACHE_SIZE:
		for key in _layouts.keys():
			if key != 0:
				var old: PlaceTerrain = _layouts[key]
				_layouts.erase(key)
				old.free()
				break
	# 编辑层只提供地形编号和改动通知，实际地表使用保留接缝细节的图块。
	layout.enabled = false
	layout.hide()
	add_child(layout)
	layout.changed.connect(_terrain_changed)
	_layouts[place] = layout
	return layout


func _terrain_changed() -> void:
	revision += 1


func edited_block(place: int, x: int, encoded_y: int) -> int:
	var layout := layout_for(place)
	if layout == null:
		return -1
	return layout.edited_block(Vector2i(x, ViewportRules.encoded_tile_y_to_continuous_tile_y(encoded_y)))


# 旧存档可能在已经合并的徐州楼上，或落在换位的墙柱上。只修正受影响的落点。
func restore_palace_position(state: GameState) -> void:
	var layout := layout_for(state.place)
	if layout == null:
		return
	var hall: TerrainPage = layout.pages[0]
	if state.place == 3 and state.x >= 112:
		state.x = 15
		state.y = 59
		return
	if state.place in [9, 35]:
		if state.x >= layout.pages[1].bounds.position.x:
			return
		if state.x >= hall.bounds.end.x - 1:
			state.x = hall.bounds.position.x + 1
			state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(hall.bounds.position.y + 4)
			return
	var cell := Vector2i(state.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(state.y))
	if layout.painted_block(cell) in [0x7b, 0x36, 0x03]:
		return
	# 王座前的中轴通道贯穿整殿，给换图前处于柱位的角色留一块可走的地面。
	state.x = hall.bounds.end.x - 8
	state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(
			clampi(cell.y, hall.bounds.position.y + 7, hall.bounds.position.y + 27))


func show_area(place: int, area: Rect2i) -> void:
	var layout := layout_for(place)
	var changed := _place != place
	_place = place
	# 转场有自己的视口，只需在快照中铺可见格，不移动或复制主场景的整张地图。
	var snapshot := _source != null
	var world := place == 0 and not snapshot
	if changed or snapshot:
		# 隐藏整个 TileMapLayer 会释放绘制分区，再次出城就要重建十二万格。
		# 切换画布可见层可保留已生成的分区。
		_world.visibility_layer = 1 if world else 0
		_local.visibility_layer = 0 if world else 1
		_local.clear()
	_active.clear()
	if layout == null:
		_wall_margin = 0
		_foot_margin = 0
		_margin_block = 0
		return
	_wall_margin = TerrainPage.wall_margin(place, layout.category)
	_foot_margin = TerrainPage.foot_margin(place, layout.category)
	_margin_block = TerrainPage.margin_block(place, layout.category)
	for page in layout.pages:
		var visual := page.bounds.grow_individual(0, _wall_margin, 0, _foot_margin)
		if not world and (changed or snapshot):
			_place_page(_local, page, visual, area if snapshot else Rect2i())
		if visual.intersects(area) and _patterns.has(page.image_path.get_file()):
			_active.append(page)


func _place_page(layer: TileMapLayer, page: TerrainPage, bounds: Rect2i, clip: Rect2i) -> void:
	var pattern: TileMapPattern = _patterns.get(page.image_path.get_file())
	if pattern == null or pattern.get_size() != bounds.size:
		push_error("Rebuild ground tiles for " + page.image_path)
		return
	if not clip.has_area():
		layer.set_pattern(bounds.position, pattern)
		return
	var visible_cells := bounds.intersection(clip)
	for y in range(visible_cells.position.y, visible_cells.end.y):
		for x in range(visible_cells.position.x, visible_cells.end.x):
			var cell := Vector2i(x, y)
			layer.set_cell(cell, 0, pattern.get_cell_atlas_coords(cell - bounds.position))


func has_visible_pages() -> bool:
	return not _active.is_empty()


## 快照把可见范围复制到临时地点层，也要沿用原图块的前景轮廓。
func atlas_coords(cell: Vector2i) -> Vector2i:
	var layer := _world if _place == 0 and _source == null else _local
	return layer.get_cell_atlas_coords(cell)


func block_at(cell: Vector2i) -> int:
	for page in _active:
		if page.bounds.has_point(cell):
			return page.block_at(cell)
	# 不让画面边界外的补景遮住额外的墙面。
	if _wall_margin > 0:
		for page in _active:
			if page.bounds.grow_individual(0, _wall_margin, 0, _foot_margin).has_point(cell):
				return _margin_block
	return -1
