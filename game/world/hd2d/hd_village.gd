class_name HdVillage
extends HdScenery
## 村镇共用原有地块编号。三维层只定义起伏，轮廓和贴图取自实时 TileMap。
## 几何跟随地图缓存，转场镜头与游戏镜头分别采样各自的视口。

const CACHE_KEY := &"_hd_relief"


static func geometry(layout: PlaceTerrain) -> ArrayMesh:
	if layout.has_meta(CACHE_KEY):
		return layout.get_meta(CACHE_KEY) as ArrayMesh
	var village := HdVillage.new()
	for page in layout.pages:
		village._build_page(layout, page)
	var mesh := village.finish()
	if mesh:
		layout.set_meta(CACHE_KEY, mesh)
		layout.changed.connect(layout.remove_meta.bind(CACHE_KEY), CONNECT_ONE_SHOT)
	return mesh


func _build_page(layout: PlaceTerrain, page: TerrainPage) -> void:
	var lousang := layout.place_id == PlaceMap.LOU_SANG_PLACE
	var shift := page.bounds.position - layout.pages[0].bounds.position
	var cells := {}
	var reserved := {}
	for i in page.baked.size():
		var local := Vector2i(i % page.bounds.size.x, i / page.bounds.size.x)
		var id := layout.painted_block(page.bounds.position + local)
		if id < 0:
			id = page.baked[i]
		var tile := shift + local
		cells[tile] = id
		if id == 0x31:
			# 殿前台阶、灯座和墙角沿用树的碰撞编号，不给这些格子画树影。
			_reserve(reserved, Rect2i(tile - Vector2i(3, 3), Vector2i(8, 5)))
			_palace(Vector2(tile))
		elif lousang and id in [0x35, 0x36]:
			# 楼桑的美术两间都是四格宽，通行数据分别为五格和三格。
			var start := tile - Vector2i(2, 1)
			_reserve(reserved, Rect2i(start, Vector2i(4, 2)))
			_house(Vector2(start), 4)
			if id == 0x35:
				_tree(Vector2(start) + Vector2(4, 0))
	for tile: Vector2i in cells:
		if reserved.has(tile):
			continue
		var p := Vector2(tile)
		match cells[tile]:
			0x2f, 0x37:
				_tree(p)
			0x24, 0x4f:
				var width := 1
				while cells.get(tile + Vector2i(width, 0), -1) in [0x25, 0x21]:
					width += 1
				if cells.get(tile + Vector2i(width, 0), -1) in [0x26, 0x22]:
					_house(p, width + 1)
			0x7d:
				if lousang:
					strip(Surface.BRIDGE, Rect2(p - Vector2(0, 0.5), Vector2(1, 2)), 0.13, 0.13)
			0x9d, 0xb0, 0xb1, 0xb2:
				strip(Surface.BRIDGE, Rect2(p, Vector2.ONE), 0.12, 0.12)
			0x38, 0x39, 0x3b, 0x3c, 0x3d, 0x3e, 0x3f, 0x42, 0x4d, 0x50, 0x55, 0x5e, 0x5f:
				if not lousang:
					strip(Surface.RAMPART, Rect2(p, Vector2.ONE), 1.0, 0.44)
			0xb5:
				strip(Surface.RIDGE, Rect2(p, Vector2.ONE), 1.4, 0.12)
			0x43, 0xa4:
				if not lousang:
					strip(Surface.FURNITURE, Rect2(p, Vector2.ONE), 0.54, 0.06)


static func _reserve(reserved: Dictionary, area: Rect2i) -> void:
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			reserved[Vector2i(x, y)] = true


func _tree(p: Vector2) -> void:
	# 两段树冠在原图第六个像素处相接。
	var top := 0.94 + 0.05 * sin(p.x * 21.0 + p.y * 2.7)
	strip(Surface.LEAVES, Rect2(p, Vector2(1, 0.375)), top, 0.86)
	strip(Surface.LEAVES, Rect2(p + Vector2(0, 0.375), Vector2(1, 0.625)), 0.86, 0.10)


func _house(p: Vector2, width: int) -> void:
	strip(Surface.ROOF, Rect2(p, Vector2(width, 1)), 1.93, 1.38)
	strip(Surface.WALL, Rect2(p + Vector2(0.125, 1), Vector2(width - 0.25, 1)), 1.38, 0.04)


func _palace(door: Vector2) -> void:
	strip(Surface.ROOF, Rect2(door - Vector2(1.5, 3), Vector2(4.5, 1)), 3.30, 2.75)
	strip(Surface.WALL, Rect2(door - Vector2(1, 2), Vector2(3.75, 1)), 2.75, 1.94)
	strip(Surface.ROOF, Rect2(door - Vector2(2.5, 1), Vector2(6.25, 1)), 1.94, 1.38)
	strip(Surface.WALL, Rect2(door - Vector2(2, 0), Vector2(5.35, 1)), 1.38, 0.04)
