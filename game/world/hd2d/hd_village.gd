class_name HdVillage
extends HdScenery
## 村镇共用地块编号，建筑从门、屋顶和墙面的实际位置确定轮廓。

static func paint_town(layout: PlaceTerrain, paint: Callable) -> void:
	var village := HdVillage.new()
	village.paint_strip = paint
	for page in layout.pages:
		village._build_page(layout, page)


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
		if lousang and WorldVisualRules.land_bank_at(layout.place_id, page.baked, i, page.bounds.size.x):
			reserved[tile] = true
		if id == 0x31:
			# 殿前台阶、灯座和墙角沿用树的碰撞编号，不给这些格子画树影。
			_reserve(reserved, Rect2i(tile + WorldVisualRules.PALACE_YARD.position, WorldVisualRules.PALACE_YARD.size))
			_palace(Vector2(tile))
		elif not lousang and id == 0x43:
			var lift := WorldVisualRules.well_lift(page.baked, i, page.bounds.size.x)
			strip(Surface.FURNITURE, Rect2(Vector2(tile) - Vector2(0, lift / 16.0), Vector2.ONE), 0.54, 0.06)
		elif lousang and id in [0x35, 0x36]:
			# 楼桑的美术两间都是四格宽，通行数据分别为五格和三格。
			var start := tile - Vector2i(2, 1)
			_reserve(reserved, Rect2i(start, Vector2i(4, 2)))
			_house(Vector2(start), 4)
			if id == 0x35:
				_tree(Vector2(start) + Vector2(4, 0))
	var middles := {}
	for i in WorldVisualRules.grove_origins(page.baked, page.bounds.size.x):
		var start := shift + Vector2i(i % page.bounds.size.x, i / page.bounds.size.x)
		var id: int = cells[start]
		if id in [0x2f, 0x37] and cells[start + Vector2i.RIGHT] == id \
				and cells[start + Vector2i.DOWN] == id and cells[start + Vector2i.ONE] == id:
			middles[start + Vector2i.RIGHT] = true
	for tile: Vector2i in cells:
		if reserved.has(tile):
			continue
		var p := Vector2(tile)
		if not lousang and cells[tile] in WorldVisualRules.TOWN_WALLS:
			var outside := TerrainPage.margin_block(layout.place_id, 5)
			var extra := WorldVisualRules.rampart_extension(cells[tile], cells.get(tile + Vector2i.UP, outside),
					cells.get(tile + Vector2i.DOWN, outside))
			var start := p + Vector2(0, mini(0, extra))
			strip(Surface.RAMPART, Rect2(start, Vector2(1, 1 + absi(extra))), 1.0, 0.44)
			continue
		if not lousang and cells[tile] in WorldVisualRules.HOUSE_START:
			var width := 1
			while cells.get(tile + Vector2i(width, 0), -1) in WorldVisualRules.HOUSE_SPAN:
				width += 1
			if cells.get(tile + Vector2i(width, 0), -1) in WorldVisualRules.HOUSE_END:
				_house(p, width + 1)
			continue
		match cells[tile]:
			0x2f, 0x37:
				_tree(p)
				# 先画后排，再画交错的中间一株，最前排仍能正常遮住树干。
				if middles.has(tile):
					_tree(p + Vector2(-0.5, 0.5))
			0x7d:
				if lousang:
					strip(Surface.BRIDGE, Rect2(p - Vector2(0, 0.5), Vector2(1, 2)), 0.13, 0.13)
			0x9d, 0xb0, 0xb1, 0xb2:
				strip(Surface.BRIDGE, Rect2(p, Vector2.ONE), 0.12, 0.12)
			0xb5:
				strip(Surface.RIDGE, Rect2(p, Vector2.ONE), 1.4, 0.12)
			0xa4:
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
	# 按整座楼取前景。斜檐、山墙和柱脚的实际边界已烘入同一张透明图。
	var origin := door + Vector2(WorldVisualRules.PALACE_BODY.position)
	var span := Vector2(WorldVisualRules.PALACE_BODY.size.x, 1)
	strip(Surface.ROOF, Rect2(origin, span), 3.30, 2.75)
	strip(Surface.WALL, Rect2(origin + Vector2(0, 1), span), 2.75, 1.94)
	strip(Surface.ROOF, Rect2(origin + Vector2(0, 2), span), 1.94, 1.38)
	strip(Surface.WALL, Rect2(origin + Vector2(0, 3), span), 1.38, 0.04)
	# 二层墙左侧的空格只在部分庭院有树，其他庭院的抠图在此处全透明。
	_tree(origin + Vector2(0, 1))
