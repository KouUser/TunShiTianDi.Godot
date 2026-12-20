## 从二代廖化山寨读取完整的帐、哨楼、草地和粮垛，营口及帐门仍用原事件坐标。
extends RefCounted

const PARTS := "res://tools/map_parts/outpost.json"
const GROUND := [0x90, 0x91, 0x92]
var plans: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PARTS))


var structures: Array[Dictionary] = []
var occupied: Array[Rect2i] = []


func compose(p) -> void:
	structures.clear()
	occupied.clear()
	p.surface([0x04], 6, "1818/1818")
	if p.ids.has(0x17):
		inside(p)
		return
	p.surface(GROUND + [0x05, 0x06, 0x07, 0x0c, 0x0d, 0x51], 6, "1819/1918")
	var crown: Image = p.Terrain.tree_crown(p.motif(6, "07"), 0x17)
	# 先保留栅栏、开门帐、哨楼的完整占地与影尾，再安排闭门帐和草丛。
	# 原版楼影最后 8 px 是纯土，栅栏前允许把哨楼上移半格。
	for y in p.size.y:
		for x in p.size.x:
			var id: int = p.at(x, y)
			if id in [0x0e, 0x0f, 0x14, 0x15, 0x16, 0x51, 0xbb]:
				occupied.append(Rect2i(x * 16, y * 16, 16, 16))
			if id == 0x08 and p.at(x + 2, y + 1) == 0x12:
				reserve(p, Vector2i(x + 1, y) * 16, "open")
				occupied.append(Rect2i(x * 16, y * 16, 16, 32))
				if x % 3 == 0:
					p.stamp(x, y, 6, "18/19")
					for row in 2:
						p.canvas.blend_rect(crown, p.Terrain.CELL, Vector2i(x, y + row) * 16)
				else:
					p.stamp(x, y, 6, "18/c8")
	for y in p.size.y:
		for x in p.size.x:
			if p.at(x, y) == 0x0c and p.at(x, y + 1) == 0x0d:
				var offset := 0 if p.at(x, y + 2) in GROUND else 8
				reserve(p, Vector2i(x * 16, y * 16 - offset), "watch")
	for y in p.size.y:
		for x in p.size.x:
			if p.at(x, y) == 0x05:
				closed_tent(p, x, y)
	for y in range(1, p.size.y - 2):
		for x in range(1, p.size.x - 2):
			if (x * 7 + y * 3 + x * y) % 27 == 4 and p.at(x, y) == 0x90:
				reserve(p, Vector2i(x, y) * 16, "grass" if x % 2 else "meadow")
	p.Terrain.grove(p, [0x51], p.motif(6, "07"), 0x17)
	fences(p)


func closed_tent(p, x: int, y: int) -> void:
	var width: int = 2 + p.span(x + 1, y, [0x06])
	if p.at(x + width - 1, y) != 0x07:
		return
	var stocked: bool = width == 3 and (x * 2 + y / 4) % 4 == 1
	var part := "supplies" if stocked else "closed"
	var left := -16 if width == 2 else 0
	for dx in [left, -16 - left]:
		for dy in [0, 8, -8]:
			if reserve(p, Vector2i(x * 16 + dx, y * 16 + dy), part):
				return
	push_error("营帐无完整落点 %d (%d,%d)" % [p.place, x, y])


func reserve(p, dest: Vector2i, name: String) -> bool:
	var art: Image = p.motif(6, plans[name])
	var rect := Rect2i(dest, art.get_size())
	if name == "watch":
		rect.size.y -= 8
	if not Rect2i(Vector2i.ZERO, p.size * 16).encloses(rect):
		return false
	for other in occupied:
		if other.intersects(rect):
			return false
	occupied.append(rect)
	structures.append({"name": name, "rect": rect})
	p.canvas.blit_rect(art, Rect2i(Vector2i.ZERO, rect.size), dest)
	if name == "open":
		p.cover(dest.x / 16, dest.y / 16, 4, 3)
	return true


func fences(p) -> void:
	for y in p.size.y:
		for x in p.size.x:
			var id: int = p.at(x, y)
			if id not in [0x0e, 0x0f, 0x14, 0x15, 0x16]:
				continue
			var upper: bool = p.at(x, y + 1) in [0x0f, 0x15]
			var lower: bool = p.at(x, y - 1) in [0x0f, 0x15]
			var part := "2d" if p.at(x + 1, y) in GROUND else "2c"
			if id == 0x0f or (id == 0x15 and p.at(x + 1, y) in GROUND):
				# 常山的内栏沿左半格立柱向下，与两端 C3、C2 同轴。
				part = "c0"
			elif id == 0x14:
				part = "c3" if upper else "c2"
			elif id == 0x15:
				if upper and lower and p.at(x - 1, y) == 0x0e:
					# T 形接头。上、下各取一个拐角的半格，右侧立柱贯穿。
					p.stamp(x, y, 6, "c4")
					p.canvas.blit_rect(p.motif(6, "c5"), Rect2i(0, 8, 16, 8), Vector2i(x * 16, y * 16 + 8))
					continue
				part = "c1" if upper and lower else ("c5" if upper else "c4")
			elif id == 0x0e and upper:
				part = "c3"
			elif id == 0x0e and lower:
				part = "c2"
			p.stamp(x, y, 6, part)


# 二代营帐内壁在左右各内收八像素，给一代的半格帐外土地留出原有位置。
func inside(p) -> void:
	var corner: int = p.ids.find(0x18)
	var x: int = corner % p.size.x
	var y: int = corner / p.size.x
	var width: int = p.span(x + 1, y, [0x17]) + 2
	var height := 2
	while p.at(x, y + height - 1) in [0x1a, 0x1c]:
		height += 1
	var door: int = p.ids.find(0x90, (y + height - 1) * p.size.x + x) % p.size.x
	assert(p.at(x + width - 1, y) == 0x19 and p.at(door, y + height - 1) == 0x90)
	p.surface([0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d], 6, "18")
	# 台子右边的 a1/a2 是原版画了投影的通路，阴影由场景实时生成。
	p.surface([0x90, 0x01, 0x02, 0xa1, 0xa2], 0x0e, "78")
	# 后帘移到预留的一排，原墙格露出帐内地面。
	assert(y > 0)
	for j in range(-1, height):
		var top := j == -1
		var front := j == height - 1
		for i in width:
			var col: int = x + i
			var row: int = y + j
			var id: int = p.at(col, row)
			if top or front or i == 0 or i == width - 1:
				var part := "7c"
				if i == 0:
					part = "7b" if top else ("a0" if front else "76")
				elif i == width - 1:
					part = "7d" if top else ("a1" if front else "77")
				elif front and abs(col - door) <= 1:
					part = ["93", "78", "9b"][col - door + 1]
				# 原版角布和侧帘本身带半块黑边，只取有帐布的一半。
				var inset := 8 if i == 0 else 0
				var w := 8 if i == 0 or i == width - 1 else 16
				var dest := Vector2i(col * 16 + inset, row * 16)
				p.canvas.blit_rect(p.motif(0x0e, part), Rect2i(inset, 0, w, 16), dest)
				p.cover(col, row, 1, 1)
			elif j == 0:
				p.stamp(col, row, 0x0e, "78")
			elif id == 0x84 and p.at(col + 1, row) == 0x64:
				# 架脚伸到下一行，不能遮挡相邻家具。
				assert(p.span(col, row + 1, [0x90]) >= 2)
				p.stamp(col, row, 0x0e, "8082/888a")
			elif id == 0x88:
				p.stamp(col, row, 0x0e, "16")
			elif id == 0x93:
				var length := 0
				while p.at(col, row + length + 1) == 0x96:
					length += 1
				var mat := "867f87/" + "8e948f/".repeat(length) + "969597"
				p.stamp(col, row, 0x0e, mat)
				p.stamp(col + 1, row + 1, 0x0e, "58")
			elif id == 0x61 and p.at(col - 1, row) != 0x61:
				_command_table(p, col, row)


func _command_table(p, x: int, y: int) -> void:
	var width: int = p.span(x, y, [0x61])
	assert(width >= 2 and p.span(x, y + 1, [0x60]) == width)
	# 二代营帐的台沿和木座只重复中段，框内沿用一代 61 格的织纹。
	var middle := width - 2
	p.stamp(x, y, 0x0e, "83" + "84".repeat(middle) + "85/8b" + "8c".repeat(middle) + "8d")
	for i in width:
		var left := 3 if i == 0 else 0
		var right := 12 if i == width - 1 else 16
		var cloth := Rect2i(16 + left, 6 * 16 + 3, right - left, 13)
		p.canvas.blit_rect(p.fallback, cloth, Vector2i((x + i) * 16 + left, y * 16 + 3))
