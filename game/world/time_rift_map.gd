class_name TimeRiftMap
extends RefCounted
## 两个未被一代使用的地点号，仍在原有存档、地图和宝箱索引范围内。
const CAVE := 74
const WORLD := 75
const CAVE_RECT := Rect2i(128, 270, 32, 75)
const WORLD_RECT := Rect2i(0, 0, 512, 345)
const RUBBLE := 0x70 # 洛阳东侧可步行的碎石路
const ENTRANCE := Vector2i(141, 344)
const EXIT := Vector2i(149, 273)
const YUAN_SHU := Vector2i(144, 273)
# 原有五处宝箱。物品用本作补给，宝箱位随存档保存，重挑战不刷新。
const CHESTS := [
	Vector3i(157, 291, 0x34), Vector3i(141, 303, 0x30), Vector3i(132, 306, 0x34),
	Vector3i(152, 325, 0x33), Vector3i(156, 333, 0x30),
]
# 位置按制图时的连续行表示。只有进入原来的行军系统时才转换为带填充行的 Y。
const GATES := [Vector2i.ZERO, EXIT, Vector2i(55, 161), Vector2i(173, 63), Vector2i(287, 121)]
const START := [Vector2i.ZERO, Vector2i(141, 343), Vector2i(54, 149), Vector2i(184, 75), Vector2i(304, 115)]
const BOUNDS := [Rect2i(), CAVE_RECT, Rect2i(48, 149, 17, 16),
		Rect2i(161, 55, 30, 21), Rect2i(282, 115, 28, 10)]
const NAMES := ["", "袁术山洞", "成都城外", "鲁城城外", "洛阳城外"]


static func contains(place: int) -> bool:
	return place == CAVE or place == WORLD


static func cell(x: int, y: int) -> Vector2i:
	return Vector2i(x, ViewportRules.encoded_tile_y_to_continuous_tile_y(y))


static func encoded(point: Vector2i) -> Vector2i:
	return Vector2i(point.x, ViewportRules.continuous_tile_y_to_encoded_tile_y(point.y))


## 正常行军直接使用可编辑的场景，离屏逻辑和无窗口测试从同一批烘焙页读取。
static var _pages := {}
static var _blocks := PackedByteArray()


static func block_at(terrain: StitchedMap, place: int, x: int, y: int) -> int:
	var p := cell(x, y)
	if is_instance_valid(terrain):
		var layout := terrain.layout_for(place)
		if layout != null:
			return maxi(0, layout.painted_block(p))
	if _blocks.is_empty():
		_blocks = FileAccess.get_file_as_bytes("res://assets/maps/blocks.bytes")
		var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/index.json"))
		for id in [CAVE, WORLD]:
			var pages: Array[TerrainPage] = []
			for entry in index.get(str(id), []):
				var page := TerrainPage.new()
				page.bounds = Rect2i(entry.x, entry.y, entry.width, entry.height)
				page.baked = _blocks.slice(int(entry.offset), int(entry.offset) + page.bounds.get_area())
				pages.append(page)
			_pages[id] = pages
	for page: TerrainPage in _pages[place]:
		if page.bounds.has_point(p):
			return page.block_at(p)
	return 0
