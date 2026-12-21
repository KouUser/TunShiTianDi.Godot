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
	var fort := TimeRiftMap.is_pass(layout.place_id)
	# 主线宫苑借树格挡路，二代原图的院边则是真树，只有正殿本身占用投影区域。
	var palace_area := WorldVisualRules.PALACE_BODY if TimeRiftMap.SITE_NAMES.has(layout.place_id) else WorldVisualRules.PALACE_YARD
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
			_reserve(reserved, Rect2i(tile + palace_area.position, palace_area.size))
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
	var grove_feet: Dictionary[Vector2i, float] = {}
	for i in WorldVisualRules.grove_origins(page.baked, page.bounds.size.x):
		var start := shift + Vector2i(i % page.bounds.size.x, i / page.bounds.size.x)
		var id: int = cells[start]
		if id in [0x2f, 0x37] and cells[start + Vector2i.RIGHT] == id \
				and cells[start + Vector2i.DOWN] == id and cells[start + Vector2i.ONE] == id:
			# 五棵树共用一张 2×2 抠图。整簇保持同一倍率，否则交叠的树冠会被切成方块。
			middles[start + Vector2i.RIGHT] = true
			for delta: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
				grove_feet[start + delta] = start.y + 2.0
	for tile: Vector2i in cells:
		if reserved.has(tile):
			continue
		var p := Vector2(tile)
		if fort and cells[tile] == TimeRiftMap.LAMP_BASE:
			# 灯身和底座共用落脚点，投影随日照变化。
			strip(Surface.FURNITURE, Rect2(p + Vector2.UP, Vector2(1, 2)), 1.45, 0.06)
			continue
		if not lousang and cells[tile] in WorldVisualRules.TOWN_WALLS:
			var outside := TerrainPage.margin_block(layout.place_id, 5)
			_city_wall(p, cells[tile], cells.get(tile + Vector2i.UP, outside),
					cells.get(tile + Vector2i.DOWN, outside))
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
				_tree(p, grove_feet.get(tile, p.y + 1.0))
				# 先画后排，再画交错的中间一株，最前排仍能正常遮住树干。
				if middles.has(tile):
					_tree(p + Vector2(-0.5, 0.5), grove_feet[tile])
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


func _city_wall(p: Vector2, id: int, north: int, south: int) -> void:
	var extra := WorldVisualRules.rampart_extension(id, north, south)
	var start := p + Vector2(0, mini(0, extra))
	var span := 1.0 + absi(extra)
	# 与二代城墙拼图一致。北角用纵墙的压顶石，接到横墙顶端，中段沿街连续铺开。
	var corner := id in [0x3e, 0x3f] and south in WorldVisualRules.TOWN_WALLS
	if id in WorldVisualRules.TOWN_SIDE_WALLS or corner:
		strip(Surface.WALL_WALK, Rect2(start, Vector2(1, span)), 1.5, 1.5,
				start.y + span if corner else -1.0)
		return
	# 城垛和砖面共用墙脚。临水短墙只有一格，保留第一层砖作压顶。
	var cap := 0.5 if extra else 0.25
	var height := span - cap
	var foot := start.y + span
	strip(Surface.CITY_WALL, Rect2(start, Vector2(1, cap)), height, height, foot)
	strip(Surface.CITY_WALL, Rect2(start + Vector2(0, cap), Vector2(1, span - cap)),
			height, 0.0, foot)


func _tree(p: Vector2, foot_y := -1.0) -> void:
	if foot_y < 0.0:
		foot_y = p.y + 1.0
	# 两段树冠在原图第六个像素处相接。
	var top := 0.94 + 0.05 * sin(p.x * 21.0 + p.y * 2.7)
	strip(Surface.LEAVES, Rect2(p, Vector2(1, 0.375)), top, 0.86, foot_y)
	strip(Surface.LEAVES, Rect2(p + Vector2(0, 0.375), Vector2(1, 0.625)), 0.86, 0.10, foot_y)


func _house(p: Vector2, width: int) -> void:
	strip(Surface.ROOF, Rect2(p, Vector2(width, 1)), 1.93, 1.38, p.y + 2.0)
	strip(Surface.WALL, Rect2(p + Vector2(0.125, 1), Vector2(width - 0.25, 1)), 1.38, 0.04, p.y + 2.0)


func _palace(door: Vector2) -> void:
	# 按整座楼取前景。斜檐、山墙和柱脚的实际边界已烘入同一张透明图。
	var origin := door + Vector2(WorldVisualRules.PALACE_BODY.position)
	var span := Vector2(WorldVisualRules.PALACE_BODY.size.x, 1)
	var foot_y := origin.y + 4.0
	strip(Surface.ROOF, Rect2(origin, span), 3.30, 2.75, foot_y)
	strip(Surface.WALL, Rect2(origin + Vector2(0, 1), span), 2.75, 1.94, foot_y)
	strip(Surface.ROOF, Rect2(origin + Vector2(0, 2), span), 1.94, 1.38, foot_y)
	strip(Surface.WALL, Rect2(origin + Vector2(0, 3), span), 1.38, 0.04, foot_y)
	# 二层墙左侧的空格只在部分庭院有树，其他庭院的抠图在此处全透明。
	_tree(origin + Vector2(0, 1))
