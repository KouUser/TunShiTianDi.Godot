extends RefCounted
## 在景帝陵底图上重排三层。格子坐标和阻挡一起写入，火盆的实时光源读同一个格子。
const Tomb := preload("res://game/story/cao_cao_tomb.gd")
const WIDTH := Tomb.AREA.size.x
const STONE := 0xb1
const FLOOR := 0xb7
var grid: PackedByteArray


func _put(p: Vector2i, tile: int, id := FLOOR) -> void:
	var i := 2 * (p.y * WIDTH + p.x)
	grid[i] = tile
	grid[i + 1] = id


func _room(x: int, y: int, w: int, h: int, tile := 0x40) -> void:
	for row in range(y, y + h):
		for col in range(x, x + w):
			var p := Vector2i(col, row)
			if tile == 0x30:
				_put(p, tile + ((row + col) & 1), STONE)
			else:
				_put(p, tile)


func _pair(center: Vector2i, distance: int, blue := false) -> void:
	for side in [-1, 1]:
		var p := center + Vector2i(distance * side, 0)
		# 保留原地砖编号。景帝陵的铜盏、阻挡和实时灯光共用同一个标记。
		grid[2 * (p.y * WIDTH + p.x) + 1] = Tomb.BLUE_LAMP if blue else Tomb.RED_LAMP


func _standing(p: Vector2i, top: int, bottom: int) -> void:
	var i := 2 * (p.y * WIDTH + p.x)
	grid[i + 1] = top
	grid[i + 2 * WIDTH + 1] = bottom


## 原版把落影画在物件本格、右邻和下一排。先还原同款无影地砖，再放回物件。
func _separate_floor() -> void:
	for i in Tomb.AREA.get_area():
		var tile := int(grid[2 * i])
		var p := Vector2i(i % WIDTH, i / WIDTH)
		if tile in [0x41, 0x42, 0x43, 0x44, 0x45, 0x53, 0x76, 0x9d]:
			grid[2 * i] = 0x40
		elif tile in [0x91, 0x92, 0x93, 0x94, 0x95]:
			grid[2 * i] = 0x90
		elif tile == 0x74:
			_put(p, 0x40, Tomb.STATUE_TOP)
			_put(p + Vector2i.DOWN, 0x40, Tomb.STATUE_BASE)
		elif tile in [0x75, 0xa2]:
			var floor_id := 0x40 if tile == 0x75 else 0x90
			var wall := 0x38 + (p.x & 1) if p.y == 1 else floor_id
			_put(p, wall, Tomb.PILLAR_TOP)
			_put(p + Vector2i.DOWN, floor_id, Tomb.PILLAR_BASE)
		elif tile in [0x78, 0x79]:
			_put(p, 0x40 if tile == 0x78 else 0x90, Tomb.LAMP_STAND)


func _floor_inlay(p: Vector2i, motif: int) -> void:
	# 原图每幅纹样占四格，第二排的原图块序号在第一排之后八位。
	for y in 2:
		for x in 2:
			_put(p + Vector2i(x, y), motif + y * 8 + x, Tomb.FLOOR_INLAY)


func _platform(x: int, y: int, w: int, h: int) -> void:
	_room(x, y, w, h, 0x85)
	_room(x + 1, y + h - 1, w - 2, 1, 0x86)
	for row in h:
		var edge := 0 if row == 0 else (2 if row == h - 1 else 1)
		_put(Vector2i(x, y + row), [0x84, 0x8c, 0x8d][edge])
		_put(Vector2i(x + w - 1, y + row), [0x87, 0x8f, 0x8e][edge])
	for col in range(1, w - 1):
		_put(Vector2i(x + col, y), 0x7e + (col & 1))


func arrange(place: int, data: PackedByteArray) -> void:
	grid = data
	_separate_floor()
	match place:
		Tomb.COURT:
			_court()
		Tomb.GALLERY:
			_gallery()
		Tomb.CRYPT:
			_crypt()
	# 台阶与实际传送点同源，避免复用另一层时留下一扇无效的门。
	for p: Vector2i in Tomb.STAIRS[place]:
		var dest: int = Tomb.STAIRS[place][p][0]
		var up := dest < place or p in [Tomb.WEST_ROOM, Tomb.EAST_ROOM]
		var stairs_up := 0x68 if place == Tomb.CRYPT else 0x62
		_put(p, stairs_up if up else 0x64)
	if place == Tomb.COURT:
		_put(Tomb.EXIT, 0x62)
	# 给重新凿开的墓道补上连续的墙脚。
	for y in range(Tomb.AREA.size.y - 1):
		for x in WIDTH:
			var i := (x + y * WIDTH) * 2
			if grid[i] in [0x30, 0x31] and grid[i + WIDTH * 2 + 1] == FLOOR:
				grid[i] = 0x38 + (x & 1)


func _court() -> void:
	# 保留两翼侧殿和北面柱廊。正中改为祭台，西侧的夹道可绕到原西廊。
	_room(32, 35, 17, 13)
	_room(20, 10, 2, 2, 0x85)
	_room(29, 39, 5, 3)
	_room(7, 32, 12, 2)
	_room(36, 47, 9, 7)
	for x in [34, 46]:
		for y in [36, 43]:
			_standing(Vector2i(x, y), Tomb.STATUE_TOP, Tomb.STATUE_BASE)
	_platform(38, 41, 5, 5)
	_pair(Vector2i(40, 44), 3)
	_pair(Vector2i(40, 51), 2)
	_pair(Vector2i(14, 55), 1, true)
	_pair(Vector2i(40, 27), 3)
	_pair(Vector2i(20, 17), 3)
	var altar := Tomb.ALTAR
	_platform(altar.x - 1, altar.y - 2, 3, 3)
	_put(altar + Vector2i.UP, 0x7b)
	for x in range(altar.x - 1, altar.x + 2):
		for y in range(altar.y - 2, altar.y + 1):
			grid[2 * (y * WIDTH + x) + 1] = Tomb.ALTAR_BLOCK


func _gallery() -> void:
	# 南侧石门通入中轴，三条横廊连通东西柱廊。柱脚放在原本不可通行的格子上。
	_room(2, 1, 72, 48, 0x30)
	_room(7, 46, 3, 6, 0x30)
	_room(63, 46, 4, 5, 0x30)
	_room(Tomb.MAIN_GATE.x - 3, 3, 7, 51)
	for y in [6, 21, 36]:
		_room(12, y + 4, 56, 3)
		for row in [y + 2, y + 8]:
			_pair(Vector2i(Tomb.MAIN_GATE.x, row), 3)
		for x in [12, 48]:
			_room(x, y, 20, 11)
			for col in [x + 2, x + 17]:
				for row in [y + 1, y + 7]:
					_standing(Vector2i(col, row), Tomb.PILLAR_TOP, Tomb.PILLAR_BASE)
	for x in [Tomb.WEST_GATE.x, Tomb.EAST_GATE.x]:
		_room(x - 2, 3, 5, 3)
		_room(x - 1, 17, 4, 4)
		_room(x - 1, 32, 4, 4)
		_room(x - 1, 47, 4, 7)
	_pair(Tomb.WEST_GATE, 1)
	_pair(Tomb.EAST_GATE, 1)
	_pair(Tomb.MAIN_GATE, 1, true)
	_pair(Vector2i(22, 53), 2)
	for p: Vector2i in [Tomb.WEST_ROOM, Tomb.EAST_ROOM]:
		_room(p.x - 5, 48, 11, 11, 0x30)
		_room(p.x - 3, 50, 7, 7)
		_pair(p + Vector2i(0, -4), 2)
	# 耳室和回廊位于同一图页，四周封墙，各由对应的石阶进出。
	_room(2, 49, 11, 1, 0x30)
	_room(66, 49, 11, 1, 0x30)
	_room(12, 50, 1, 8, 0x30)
	_room(66, 50, 1, 8, 0x30)


func _crypt() -> void:
	# 旧血书室改作东侧陪室。切开原方格迷宫，双龙石台居中，入口朝南。
	_room(19, 24, 27, 19, 0x30)
	_room(22, 26, 21, 15, 0x90)
	_room(30, 40, 5, 6, 0x90)
	_room(14, 44, 21, 2, 0x90)
	_room(6, 36, 12, 2, 0x90)
	_room(14, 12, 4, 3, 0x30)
	_room(48, 22, 1, 8, 0x90)
	_platform(25, 28, 15, 7)
	# 后排石像与两侧台阶之间各留一格青砖通道，前排仍在阶下。
	for x in [23, 41]:
		_standing(Vector2i(x, 28), Tomb.STATUE_TOP, Tomb.STATUE_BASE)
	for x in [25, 39]:
		_standing(Vector2i(x, 36), Tomb.STATUE_TOP, Tomb.STATUE_BASE)
	_floor_inlay(Vector2i(30, 29), 0x80)
	_floor_inlay(Vector2i(33, 29), 0x80)
	_pair(Vector2i(32, 30), 4, true)
	_pair(Vector2i(32, 35), 5)
	_pair(Vector2i(32, 40), 2, true)
	_pair(Vector2i(43, 8), 1)
	_pair(Vector2i(61, 6), 3)
