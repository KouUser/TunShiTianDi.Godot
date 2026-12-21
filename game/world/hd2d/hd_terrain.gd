class_name HdTerrain
extends HdScenery
## 使用遮挡、剧情和开箱状态结算后的地块。大地图和多层洞窟只画镜头范围内的起伏。

const CAVE_STONE := WorldVisualRules.CAVE_STONE
const CAVE_FLOOR := [0xb7, 0xbc, 0xbd, 0xbe, 0xc4, 0xc5, 0xc6, 0xc9, 0xcc, 0xcd, 0xcf, 0xd1, 0xd6,
	0xd7, 0xd8, 0xe4, 0xe5, 0xe6]


## 正殿与侧室共用一张图。使用图页中的王座格锚定屏风和灯光，不受镜头裁切影响。
static func throne_cell(page: TerrainPage) -> Vector2i:
	var seat := page.baked.find(0x2c)
	if seat < 0:
		return Vector2i(-1, -1)
	var width := page.bounds.size.x
	return page.bounds.position + Vector2i(seat % width, seat / width)


static func build(layout: PlaceTerrain, blocks: Dictionary[Vector2i, int],
		tiles: Dictionary[Vector2i, Vector2i], base: Vector2, paint: Callable) -> void:
	var category := 2 if layout.place_id == 17 else layout.category
	var tomb := CaoCaoTomb.contains(layout.place_id)
	var screen_row := Rect2i()
	if category == 3:
		var throne := throne_cell(layout.pages[0])
		if throne.x >= 0:
			# 屏风与左右两段毯边借用殿墙编号，不能从这里往座前投整排墙影。
			screen_row = Rect2i(throne - Vector2i(3, 1), Vector2i(7, 1))
	var relief := HdTerrain.new()
	relief.paint_strip = paint
	for tile in tiles:
		var id := blocks[tile]
		if id == 0:
			continue
		var p := Vector2(tile) - base
		if WorldVisualRules.is_chest(category, id):
			# 按当前帧的透明轮廓写高度。开盖时仅抬高后沿，前方箱身仍然贴地。
			relief.strip(Surface.CHEST, Rect2(p, Vector2.ONE), 0.56 if id == 2 else 0.47, 0.32, p.y + 1.0)
			continue
		match category:
			0:
				relief._land(p, id)
			1:
				relief._room(p, id)
			2:
				if tomb and id in [CaoCaoTomb.RED_LAMP, CaoCaoTomb.BLUE_LAMP, CaoCaoTomb.LAMP_STAND]:
					relief.strip(Surface.STONE, Rect2(p, Vector2.ONE), 0.50, 0.02)
				elif tomb and id in [CaoCaoTomb.STATUE_TOP, CaoCaoTomb.PILLAR_TOP]:
					relief.strip(Surface.STONE, Rect2(p, Vector2.ONE), 1.52, 0.78, p.y + 2.0)
				elif tomb and id in [CaoCaoTomb.STATUE_BASE, CaoCaoTomb.PILLAR_BASE]:
					relief.strip(Surface.STONE, Rect2(p, Vector2.ONE), 0.78, 0.04, p.y + 1.0)
				elif tomb and id == CaoCaoTomb.FLOOR_INLAY:
					# 这个阻挡编号在普通洞窟属于岩壁，在陵墓里是与地面齐平的纹砖。
					continue
				elif tomb and id == CaoCaoTomb.ALTAR_BLOCK:
					relief.strip(Surface.STONE, Rect2(p, Vector2.ONE), 0.76, 0.76)
				elif id in CAVE_STONE:
					var below: int = blocks.get(tile + Vector2i.DOWN, 0)
					var lip: bool = below != 0xb1 if tomb else below not in CAVE_STONE
					relief.strip(Surface.STONE, Rect2(p, Vector2.ONE), 0.83, 0.11 if lip else 0.83)
			3:
				if id == 0x25 and screen_row.has_point(tile):
					# 保留屏风原有的受光面，避免上方帷幕压暗画面。
					relief.strip(Surface.HALL_SCREEN, Rect2(p, Vector2.ONE), 1.0, 0.64)
				elif id == 0x13 or is_brazier(tile, blocks):
					relief.strip(Surface.HALL_PROP, Rect2(p, Vector2.ONE), 0.5, 0.07)
				elif id == 0x25 and layout.pages[0].bounds.has_point(tile):
					relief._interior_wall(p)
				else:
					relief._hall(p, id)
			4:
				# 小帐和粮堆的外缘可以伸进旁边的土格。仅补相邻格，透明处仍显示地面。
				if id == 0x90:
					if _beside_tent(blocks, tile):
						relief.strip(Surface.CANVAS, Rect2(p, Vector2.ONE), 0.46, 0.06)
				else:
					relief._camp(p, id)
			6:
				relief._ruins(p, id)


func _land(p: Vector2, id: int) -> void:
	var r := Rect2(p, Vector2.ONE)
	if id in WorldVisualRules.WORLD_PEAKS:
		# 山峰与洞口共用岩面，沿原来的轮廓筛掉绿地和白雪。
		var peak := 1.15 + 0.19 * sin(p.x * 3.7 + p.y * 0.8)
		strip(Surface.RIDGE, r, peak, 0.08)
	elif id in [0x06, 0x39, 0x53]:
		strip(Surface.LEAVES, r, 0.74, 0.08)
	elif id == 0x08:
		strip(Surface.RIDGE, r, 0.38, 0.05)
	elif id in [0x0c, 0x0d, 0x11, 0x56, 0x58]:
		strip(Surface.ROOF, r, 1.55, 0.88, p.y + 2.0)
	elif id in [0x0e, 0x0f, 0x10, 0x57, 0x5c]:
		strip(Surface.WALL, r, 0.88, 0.06, p.y + 1.0)
	elif id in [0x2c, 0x2d, 0x3b, 0x3c, 0x3d, 0x3e, 0x3f, 0x63, 0x64, 0x65, 0x66]:
		strip(Surface.WALL, r, 0.70, 0.06, p.y + 1.0)
	elif id in [0x0a, 0x0b]:
		strip(Surface.BRIDGE, r, 0.12, 0.12)


func _prop(p: Vector2) -> void:
	strip(Surface.FURNITURE, Rect2(p + Vector2(0.06, 0.04), Vector2(0.88, 0.9)), 0.50, 0.07)


## 墙沿和砖面的明暗已画在原图上。相连的墙共用一个高度，避免灯光和景深逐格重置。
func _interior_wall(p: Vector2) -> void:
	strip(Surface.STONE, Rect2(p, Vector2.ONE), 1.0, 1.0)


func _room(p: Vector2, id: int) -> void:
	if (id >= 0x16 and id <= 0x21) or id in [0xa1, 0xa2, 0xa3, 0xa6, 0xa7]:
		_interior_wall(p)
	# 57、5a 分别可能摆圆凳和屏风，空地部分由前景蒙版剔除。
	elif id in [0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f,
			0x15, 0x22, 0x23, 0x55, 0x57, 0x5a, 0x6c, 0x6d, 0x9e]:
		strip(Surface.FURNITURE, Rect2(p, Vector2.ONE), 0.55, 0.12)
	elif id == 0x14:
		_prop(p)


## 火盆和殿墙共用编号，投影和点光源按同一条规则定位。
static func is_brazier(tile: Vector2i, blocks: Dictionary[Vector2i, int]) -> bool:
	return blocks.get(tile) == 0x25 and blocks.get(tile + Vector2i.UP) == 0x7b \
			and blocks.get(tile + Vector2i.DOWN) == 0x7b


func _hall(p: Vector2, id: int) -> void:
	match id:
		0x25, 0x26, 0x27, 0x28, 0xf4:
			strip(Surface.STONE, Rect2(p, Vector2.ONE), 1.0, 0.64)
		0x0b:
			strip(Surface.PILLAR, Rect2(p, Vector2.ONE), 1.86, 0.98, p.y + 2.0)
		0x24:
			strip(Surface.PILLAR, Rect2(p, Vector2.ONE), 0.98, 0.04, p.y + 1.0)
		0x2c, 0x38, 0x39, 0x3a:
			_prop(p)


static func _beside_tent(blocks: Dictionary[Vector2i, int], tile: Vector2i) -> bool:
	for y in range(-1, 2):
		for x in range(-1, 2):
			if blocks.get(tile + Vector2i(x, y), 0) in [0x05, 0x06, 0x07, 0x0c, 0x0d]:
				return true
	return false


func _camp(p: Vector2, id: int) -> void:
	var r := Rect2(p, Vector2.ONE)
	match id:
		0x08, 0x10, 0x51:
			strip(Surface.LEAVES, r, 0.93, 0.08, p.y + 1.0)
		0x09, 0x0a, 0x0b:
			strip(Surface.CANVAS, r, 1.55, 0.88, p.y + 2.0)
		0x11, 0x12, 0x13:
			strip(Surface.CANVAS, r, 0.88, 0.05, p.y + 1.0)
		0x05, 0x06, 0x07, 0x91, 0x92:
			strip(Surface.CANVAS, r, 0.69, 0.05)
		0x0c, 0x0d:
			strip(Surface.PILLAR, r, 1.68 if id == 0x0c else 0.9, 0.9 if id == 0x0c else 0.08, p.y + (2.0 if id == 0x0c else 1.0))
		0x0e, 0x0f, 0x14, 0x15, 0x16:
			strip(Surface.RAMPART, r, 0.64, 0.06)
		0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d:
			strip(Surface.CANVAS, r, 1.0, 0.38)
		# 连续台面和前沿共用一条落地线，不能按单件家具逐格留缝。
		0x61:
			strip(Surface.FURNITURE, r, 0.55, 0.55, p.y + 2.0)
		0x60:
			strip(Surface.FURNITURE, r, 0.55, 0.05, p.y + 1.0)
		0x84, 0x64, 0x88, 0x1e:
			_prop(p)


func _ruins(p: Vector2, id: int) -> void:
	match id:
		0x5a, 0x5b, 0x5c, 0x98, 0x99:
			strip(Surface.FURNITURE, Rect2(p, Vector2.ONE), 0.18, 0.05)
		0x24, 0x57, 0x59, 0x26:
			strip(Surface.WALL, Rect2(p, Vector2.ONE), 0.72, 0.42)
		0x1e, 0x2e, 0x27, 0x58, 0x20, 0x45, 0x22, 0x35, 0x36:
			strip(Surface.WALL, Rect2(p, Vector2.ONE), 0.42, 0.05)
		0x53, 0x55, 0x38, 0x3f, 0x3c, 0x4d, 0x56, 0x5e, 0x5f:
			strip(Surface.RAMPART, Rect2(p, Vector2.ONE), 0.64, 0.28)
