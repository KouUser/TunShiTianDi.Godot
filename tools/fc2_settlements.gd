## 城池制图。门和桥定位主街，徐州城的门楼、民居、墙体和石路组合保持原始像素比例。
extends RefCounted

const EXTERIOR := WorldVisualRules.TOWN_EXTERIOR
const WALLS := WorldVisualRules.TOWN_WALLS
const Art := preload("res://tools/town_art.gd")
const DOORS := [0x31, 0x35, 0x36, 0xc3]
const BRIDGES := [0x7d, 0x9d, 0xb0, 0xb1, 0xb2]
const PARTS := "res://tools/map_parts/city.json"

var plans: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PARTS))
var landscaped := {}
var houses := {}
var plots := {}
var yards := {}
var roads := {}
var solid := {}
var foundations := {}
var casts := {}
var shadows := {}


func compose(p) -> void:
	landscaped.clear()
	houses.clear()
	casts.clear()
	plots.clear()
	yards.clear()
	roads.clear()
	solid.clear()
	foundations.clear()
	var grass: Array = p.LAWNS + p.PATHS + [0xab, 0x2f, 0x37, 0x9e, 0xa4]
	if p.place == 101:
		# 额外两行墙脚仍有南流的河水，沿最后一行的水宽接到画面外。
		for x in p.size.x:
			if p.at(x, p.size.y - 3) == 0x40:
				p.ids[(p.size.y - 2) * p.size.x + x] = 0x40
				p.ids[(p.size.y - 1) * p.size.x + x] = 0x40
				p.stamp(x, p.size.y - 2, 2, "54/54")
	p.surface(grass + [0x43], 2, "65")
	if p.place in MapSceneryRules.SNOW_TOWNS:
		p.tile_surface(MapSceneryRules.SNOW_GROUND, p.fallback.get_region(Rect2i(144, 176, 16, 16)))
	# 汝南西边的密道与山坡共用邻接。不能把可通行的洞口盖成草地。
	if p.ids.has(0xb5):
		p.Terrain.mountains(p, [0xb5, 0xc6])
	var fixed := {}
	for i in p.ids.size():
		var id: int = p.ids[i]
		var pos := Vector2i(i % p.size.x, i / p.size.x)
		if id in [0xab, 0x9e] or id in p.PATHS:
			roads[pos] = true
			if pos.x == 0 or pos.y <= 1 or pos.x == p.size.x - 1 or pos.y >= p.size.y - 2:
				fixed[pos] = true
		elif id in DOORS:
			roads[pos + Vector2i.DOWN] = true
			fixed[pos + Vector2i.DOWN] = true
			if id == 0x31:
				# 宫门到护城河的石阶贯穿前庭，接到桥头或主街。
				for offset in range(1, 6):
					var dest := pos + Vector2i.DOWN * offset
					var floor_id: int = p.at(dest.x, dest.y)
					if floor_id not in grass or floor_id in [0x2f, 0x37]:
						break
					roads[dest] = true
					fixed[dest] = true
					if floor_id == 0xab or floor_id in p.PATHS:
						break
		elif id in BRIDGES:
			for step in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				fixed[pos + step] = true
	# 城门两侧的收边石必须成对。固定门廊内外两排，不能把门口当作支路末端裁掉。
	var gates: Array[Vector2i] = []
	for pos: Vector2i in roads:
		if p.at(pos.x - 1, pos.y) != 0x38 or p.at(pos.x + 2, pos.y) != 0x38:
			continue
		if not roads.has(pos + Vector2i.RIGHT):
			continue
		var step := 0
		if p.at(pos.x - 1, pos.y - 1) in EXTERIOR:
			step = 1
		elif p.at(pos.x - 1, pos.y + 1) in EXTERIOR:
			step = -1
		if step == 0:
			continue
		var start := Vector2i(pos.x - 1, pos.y - maxi(0, step))
		var open := true
		for dx in 2:
			if p.at(pos.x + dx, pos.y - step) not in EXTERIOR:
				open = false
		if not open:
			continue
		gates.append(start)
		for dx in 2:
			for offset in 2:
				fixed[pos + Vector2i(dx, offset * step)] = true
	# 只收掉能沿另一侧连续通行的多余路宽。门前、桥头和城门不收窄。
	for step in [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.UP, Vector2i.LEFT]:
		narrow(step, fixed)
	for pos: Vector2i in roads.keys():
		var id: int = p.at(pos.x, pos.y)
		if id not in grass or id in [0x2f, 0x37]:
			roads.erase(pos)
	for pos: Vector2i in roads.keys():
		# 门前院落离主街仅隔一格时，沿门轴放一块石板接通。
		if p.at(pos.x, pos.y - 1) in DOORS and roads.has(pos + Vector2i.DOWN * 2):
			if p.at(pos.x, pos.y + 1) in [0x69, 0x8b, 0x8c, 0x8d]:
				roads[pos + Vector2i.DOWN] = true
	# 独院的门石接到实有的小路，不把院墙或树丛变成能穿过的石板。
	if p.place == 92:
		for x in range(4, 9):
			roads[Vector2i(x, 7)] = true
		for x in range(8, 11):
			roads[Vector2i(x, 6)] = true
		roads[Vector2i(10, 5)] = true
	if p.place == 99:
		roads[Vector2i(5, 7)] = true
		roads[Vector2i(5, 8)] = true
		roads[Vector2i(5, 9)] = true
		# 零陵南门外侧是可走的环城小道，保留通向西屋的路。
		roads[Vector2i(25, 27)] = true
		for x in [24, 25]:
			roads[Vector2i(x, 28)] = true
			roads[Vector2i(x, 29)] = true
	if p.place == 102:
		# 雪地小屋的门阶朝东，接向城外通道。
		for x in range(24, 29):
			roads[Vector2i(x, 5)] = true
		for y in range(6, 9):
			roads[Vector2i(28, y)] = true
	if p.place == 81:
		# 内环转角收窄后，补齐两条横街间的一块路面。
		pave_landing(p, Rect2i(21, 9, 1, 1))
	if p.place == 125:
		# 青州城墙转角下方的两块可走草地接通东西街，屋脚和路影随路缘收口。
		for x in [13, 14]:
			if p.at(x, 18) == 0x69:
				roads[Vector2i(x, 18)] = true
	if p.place == 126:
		xuzhou_streets(p, grass)
	if p.place == 111:
		# 长安的两块桥头石紧靠门槛。
		var gate: int = p.ids.find(0x31)
		if gate >= 0:
			var exit := Vector2i(gate % p.size.x, gate / p.size.x + 1)
			roads[exit] = true
			roads[exit + Vector2i.RIGHT] = true
	if p.place == 101:
		changsha_streets(p)
	if p.place == 87:
		# 斜岸两边的台阶以转角石相接，避免石阶仅在对角碰到。
		for turn in [Vector2i(9, 16), Vector2i(11, 17), Vector2i(20, 17), Vector2i(22, 16)]:
			roads[turn] = true
		pave_landing(p, Rect2i(13, 18, 5, 3))
		# 建业从桥到南门同一条双列大道，两头不留单列的瓶颈。
		for y in range(18, 31):
			for x in [15, 16]:
				if p.at(x, y) == 0xab:
					roads[Vector2i(x, y)] = true
	# 吴城宫后保留紧贴护城河的内环路，两端接到侧街。
	if p.place == 90:
		for x in range(20, 28):
			roads.erase(Vector2i(x, 21))
		pave_landing(p, Rect2i(18, 22, 12, 1))
	for i in p.ids.size():
		if p.ids[i] in [0xb0, 0xb1, 0xb2]:
			var col := Vector2i(i % p.size.x, i / p.size.x)
			for step in [Vector2i.UP, Vector2i.DOWN]:
				for offset in range(1, 5):
					var tail: Vector2i = col + step * offset
					var block: int = p.at(tail.x, tail.y)
					if p.place == 96 and step == Vector2i.DOWN and block == 0x69:
						# 涪水南桥头穿过内城门，原地形在这里用一排草地断开。
						roads[tail] = true
						continue
					if block not in p.PATHS + [0xab]:
						break
					roads[tail] = true
	for pos: Vector2i in roads:
		p.stamp(pos.x, pos.y, 2, paving(pos))
	for i in p.ids.size():
		var pos := Vector2i(i % p.size.x, i / p.size.x)
		var id: int = p.ids[i]
		if id in WALLS:
			wall(p, pos)
		elif id in BRIDGES:
			bridge(p, pos, id)
		elif id in p.HOMES:
			house(p, pos)
		elif id == 0x2a and p.at(pos.x + 2, pos.y + 3) == 0x31:
			palace(p, pos)
	for start in gates:
		p.stamp(start.x, start.y, 2, "043d3f05/0c31350d")
		for dy in 2:
			for dx in 4:
				solid[start + Vector2i(dx, dy)] = true
	courtyards(p, grass + [0xba, 0x43])
	ground_shadows(p, grass + [0xb9, 0xba, 0x43])
	draw_wells(p)
	p.Terrain.grove(p, [0x2f], p.motif(2, "43"), 0x27, landscaped)
	p.Terrain.grove(p, [0x37], p.motif(0x28, "07"), 0x17)


# 陈家村、荆州村庄里的井为 2D。按原图从井架到落影的左右边界去掉村土，
# 井底下保留本地院落的土坡、草纹或檐影。井和路灯不共用图案。
func draw_wells(p) -> void:
	if not p.ids.has(0x43):
		return
	var well: Image = p.motif(0x0f, "2d")
	for i in p.ids.size():
		if p.ids[i] != 0x43:
			continue
		var cell := Vector2i(i % p.size.x, i / p.size.x)
		var dest := cell * 16
		dest.y -= WorldVisualRules.well_lift(p.ids, i, p.size.x)
		for row in 16:
			var src := Rect2i(Art.WELL_LEFT[row], row, Art.WELL_END[row] - Art.WELL_LEFT[row], 1)
			p.canvas.blit_rect(well, src, dest + src.position)


# 先根据实际墙脚和路面确定投影范围。树下留出整条阴影，树冠最后遮挡，
# 路灯和花草只放在没有投影的空地。以连续段两端选择二代的收边图案。
func ground_shadows(p, ground: Array) -> void:
	var details: Array[Vector2i] = []
	for i in p.ids.size():
		var pos := Vector2i(i % p.size.x, i / p.size.x)
		if p.ids[i] not in ground or roads.has(pos) or solid.has(pos):
			continue
		var above := pos + Vector2i.UP
		if foundations.has(above):
			casts[pos] = "wall"
		elif roads.has(above):
			casts[pos] = "road"
		elif p.at(pos.x, pos.y - 1) in [0x27, 0x2c, 0x2d, 0x2e, 0x48, 0x49, 0x4a]:
			casts[pos] = "eave"
		if not yards.has(pos) and p.ids[i] == 0x69:
			if (pos.y & 1) and (pos.x * 3 + pos.y * 7 + p.place) % 11 == 0:
				details.append(pos)
	for pos: Vector2i in casts:
		var kind: String = casts[pos]
		var first: bool = casts.get(pos + Vector2i.LEFT, "") != kind
		var last: bool = casts.get(pos + Vector2i.RIGHT, "") != kind
		var snow: bool = p.at(pos.x, pos.y) in MapSceneryRules.SNOW_GROUND
		var key := kind + str(int(first)) + str(int(last)) + ("snow" if snow else "")
		if not shadows.has(key):
			var heavy := kind == "wall"
			var row: Image = p.motif(2, "2e" if heavy else "2c").get_region(Rect2i(0, 0, 16, 8))
			var end: Image = p.motif(2, "2d").get_region(Rect2i(0, 0, 8, 8))
			if not heavy:
				# 石板路的薄影用原版半幅尾块，内侧和中段连续。
				end = p.motif(2, "84").get_region(Rect2i(4, 0, 8, 8))
				end.flip_x()
			if first:
				row.blit_rect(end, Rect2i(0, 0, 8, 8), Vector2i.ZERO)
			if last:
				end.flip_x()
				row.blit_rect(end, Rect2i(0, 0, 8, 8), Vector2i(8, 0))
			p.Terrain.clear_ground(row, 0x29)
			if snow:
				p.Terrain.clear_ground(row, 0x19)
			shadows[key] = row
		p.canvas.blend_rect(shadows[key], Rect2i(0, 0, 16, 8), pos * 16)
	for pos in details:
		if clear_site(p, pos):
			p.stamp(pos.x, pos.y, 2, "0a")


# 二代城内纵桥。60 与 61 分别含左栏与右栏，宽桥只延续两栏之间的桥板。
func bridge(p, pos: Vector2i, id: int) -> void:
	match id:
		0x7d:
			p.stamp(pos.x, pos.y, 2, "68")
		0x9d:
			p.stamp(pos.x, pos.y, 2, "69")
		0xb0:
			p.stamp(pos.x, pos.y, 2, "60")
		0xb1:
			p.stamp(pos.x, pos.y, 2, "61")
		0xb2:
			p.canvas.blit_rect(p.motif(2, "6061"), Rect2i(8, 0, 16, 16), pos * 16)
			p.cover(pos.x, pos.y, 1, 1)


func clear_site(p, pos: Vector2i) -> bool:
	for delta in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var near: Vector2i = pos + delta
		if casts.has(near) or yards.has(near) or solid.has(near) or roads.has(near):
			return false
		if p.at(near.x, near.y) not in [0x3a, 0x69]:
			return false
	return true


# 长沙两岸分别沿屋前和桥轴铺路。0xab 包含整片可走的滩地，斜河道两侧要留草岸。
func changsha_streets(p) -> void:
	roads.clear()
	# 北市经西桥接南门，东端沿护城河通向宫桥。
	for lane in [Rect2i(8, 5, 13, 1), Rect2i(13, 6, 1, 1), Rect2i(20, 6, 1, 4),
			Rect2i(21, 9, 5, 1), Rect2i(8, 10, 6, 1), Rect2i(13, 11, 1, 2),
			Rect2i(8, 13, 11, 1), Rect2i(10, 14, 2, 2)]:
		pave_landing(p, lane)
	# 西街转到南屋背后，东街从宫桥直达右岸两户。
	for lane in [Rect2i(18, 14, 1, 4), Rect2i(19, 17, 3, 1), Rect2i(21, 18, 1, 3),
			Rect2i(18, 20, 3, 1), Rect2i(25, 10, 1, 11), Rect2i(26, 15, 4, 1),
			Rect2i(26, 20, 4, 1)]:
		pave_landing(p, lane)


func pave_landing(p, area: Rect2i) -> void:
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			if p.at(x, y) == 0xab:
				roads[Vector2i(x, y)] = true


func narrow(step: Vector2i, fixed: Dictionary) -> void:
	var side := Vector2i(step.y, step.x)
	var remove: Array[Vector2i] = []
	for pos: Vector2i in roads:
		if fixed.has(pos) or roads.has(pos + step) or not roads.has(pos - step):
			continue
		var a := roads.has(pos + side)
		var b := roads.has(pos - side)
		if not a and not b:
			continue
		if a and not roads.has(pos - step + side):
			continue
		if b and not roads.has(pos - step - side):
			continue
		remove.append(pos)
	for pos in remove:
		roads.erase(pos)


func paving(pos: Vector2i) -> String:
	var left := roads.has(pos + Vector2i.LEFT)
	var right := roads.has(pos + Vector2i.RIGHT)
	var up := roads.has(pos + Vector2i.UP)
	var down := roads.has(pos + Vector2i.DOWN)
	if up and down and left != right:
		if right and roads.has(pos + Vector2i(1, 1)) and roads.has(pos + Vector2i(1, -1)):
			return "36" if pos.y & 1 else "3d"
		if left and roads.has(pos + Vector2i(-1, 1)) and roads.has(pos + Vector2i(-1, -1)):
			return "6a" if pos.y & 1 else "7d"
	if left and right:
		if up or down:
			return "3e"
		return "35" if pos.x & 1 else "37"
	if left:
		return "3f"
	if right:
		return "3d"
	return "3f" if not up or not down else ("36" if pos.y & 1 else "3d")


func wall(p, pos: Vector2i) -> void:
	var x := pos.x
	var y := pos.y
	var v: int = p.at(x, y)
	solid[pos] = true
	var side := v in WorldVisualRules.TOWN_SIDE_WALLS
	# 徐州两侧直墙为 06；04、05 是城门两边的收边石，不是直墙。
	if side:
		p.stamp(x, y, 2, "06")
		return
	var left_gate := roads.has(pos + Vector2i.LEFT)
	var right_gate := roads.has(pos + Vector2i.RIGHT)
	var face := "0d" if left_gate else ("0c" if right_gate else "0b")
	var cap := "05" if left_gate else ("04" if right_gate else ("02" if x & 1 else "03"))
	if v in [0x3f, 0x3e] and p.at(x, y + 1) in WALLS:
		p.stamp(x, y, 2, "06")
		if p.at(x, y - 1) in EXTERIOR:
			p.stamp(x, y - 1, 2, "06")
			solid[pos + Vector2i.UP] = true
		return
	var extension := WorldVisualRules.rampart_extension(v, p.at(x, y - 1), p.at(x, y + 1))
	if extension == 0:
		p.stamp(x, y, 2, face)
		foundations[pos] = true
		return
	var cap_y := y + mini(extension, 0)
	p.stamp(x, cap_y, 2, cap + "/" + face)
	solid[Vector2i(x, cap_y)] = true
	solid[Vector2i(x, cap_y + 1)] = true
	foundations[Vector2i(x, cap_y + 1)] = true
	if right_gate:
		var span: int = p.span(x + 1, y, p.PATHS + [0xab])
		if span in [1, 2, 3] and p.at(x + 1 + span, y) in WALLS:
			for dx in span:
				var extra := cap_y if cap_y < y else y + 1
				if p.at(x + dx + 1, extra) in EXTERIOR:
					p.stamp(x + dx + 1, extra, 2, "3d" if dx == 0 else "3f")
					solid[Vector2i(x + dx + 1, extra)] = true


# 二代徐州的两套街屋。四格宽的民居保持整排，较短或较长的仅减少或增加中间一间。
# 立面两端连同外墙和瓦檐的底色都保留，门扇对准实际入口。
func house(p, pos: Vector2i) -> void:
	var x := pos.x
	var y := pos.y
	var n: int = p.span(x + 1, y, WorldVisualRules.HOUSE_SPAN)
	if n < 1 or p.at(x + n + 1, y) not in WorldVisualRules.HOUSE_END:
		return
	var traditional: bool = p.at(x, y) == 0x4f
	houses[pos] = n + 2
	var template: Array = plans.house if traditional else plans.shops
	var roof: String = template[1].substr(4, 2) + template[1].substr(6, 2).repeat(n) + template[1].substr(10, 2)
	var front := "18"
	for j in n:
		if p.at(x + 1 + j, y + 1) in DOORS:
			front += "1a"
		else:
			front += "6f" if not traditional and (j == 1 or n == 1) else "19"
	p.stamp(x, y, 2, roof + "/" + front + "1d")
	reserve_plot(pos, n + 2, 2)


func reserve_plot(pos: Vector2i, width: int, height: int) -> void:
	for row in height:
		for col in width:
			var cell := pos + Vector2i(col, row)
			solid[cell] = true
			plots[cell] = true


# 按整座院落向周围铺一圈原版过渡。先合并相邻的院地，再落墙脚、檐影和树丛。
# 63/6C 与 48/1E/40 是徐州街屋左右的原排列。窄巷在两栋房之间共用土面。
func courtyards(p, ground: Array) -> void:
	for pos: Vector2i in plots:
		for step in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var target: Vector2i = pos + step
			if roads.has(target) or solid.has(target) or p.at(target.x, target.y) not in ground:
				continue
			var left := plots.has(target + Vector2i.LEFT)
			var right := plots.has(target + Vector2i.RIGHT)
			var top := plots.has(target + Vector2i.UP)
			var bottom := plots.has(target + Vector2i.DOWN)
			var part := "26"
			if left and not right:
				if not plots.has(target + Vector2i(-1, -1)):
					part = "48" if plots.has(target + Vector2i(-1, 1)) else "4a"
				elif not plots.has(target + Vector2i(-1, 1)):
					part = "40"
				else:
					part = "49"
			elif right and not left:
				if not plots.has(target + Vector2i(1, -1)):
					part = "63"
				elif not plots.has(target + Vector2i(1, 1)):
					part = "6b"
				else:
					part = "6c"
			elif not left and not right:
				part = "17" if bottom else "1c"
				if bottom and top:
					part = "26"
			yards[target] = part
	for pos: Vector2i in yards.keys():
		if yards[pos] != "40":
			continue
		var east := pos + Vector2i.RIGHT
		var below := pos + Vector2i.DOWN
		if p.at(east.x, east.y) not in ground or yards.has(east) or roads.has(east) or solid.has(east):
			continue
		if roads.has(below) or p.at(below.x, below.y) in ground and not solid.has(below) and not yards.has(below):
			if not roads.has(below):
				yards[below] = "40"
			yards[pos] = "1e"
			yards[east] = "4a"
	streetside(p)
	# 两屋之间的土面合并后再收北沿。原路面收窄后也可能露出草地，不能只认 69。
	for pos: Vector2i in yards.keys():
		if yards[pos] != "26":
			continue
		var back := pos + Vector2i.UP
		var id: int = p.at(back.x, back.y)
		if id not in ground or id in [0x2f, 0x37, 0x43]:
			continue
		if not yards.has(back) and not solid.has(back) and not roads.has(back):
			yards[back] = "17"
	for pos: Vector2i in yards:
		if p.at(pos.x, pos.y) in MapSceneryRules.SNOW_GROUND:
			# 冀州城外小屋保留土色院沿，让下面已铺好的雪地透出来。
			var fringe := p.motif(2, yards[pos]).duplicate() as Image
			p.Terrain.clear_ground(fringe, 0x29)
			p.Terrain.clear_ground(fringe, 0x19)
			p.canvas.blend_rect(fringe, p.Terrain.CELL, pos * 16)
		else:
			p.stamp(pos.x, pos.y, 2, yards[pos])


# 原版殿堂有临水土台、灯前石阶、林间庭院等多种布置。以门洞为锚放整座院落。
# 桥、门和路径仍按实际宽度留开，狭窄地方不把台阶画进河里。
func palace(p, pos: Vector2i) -> void:
	var left := pos + Vector2i.LEFT
	var landing := pos + Vector2i(0, 4)
	var island: bool = p.at(pos.x - 1, pos.y - 1) == 0x40
	var narrow: bool = p.at(pos.x - 1, pos.y) == 0x40
	var lane: bool = p.at(pos.x, pos.y + 4) == 0x40
	var wooded: bool = p.at(pos.x - 1, pos.y - 1) == 0x2f
	var style := "xuzhou"
	var moated: bool = p.place in [90, 93, 96, 126]
	if (moated and p.place != 126) or (island and (lane or p.at(pos.x + 1, pos.y + 4) == 0x2f)):
		style = "island"
	elif wooded:
		style = "grove"
	elif p.place == 87:
		style = "terrace"
	var rows: Array = plans[style]
	var start := 1 if style == "grove" else 0
	var body := PackedStringArray()
	for j in 4:
		var row: String = rows[j + start]
		body.append(row.substr(2, 12) if narrow else row)
	var tile := pos if narrow else left
	p.stamp(tile.x, tile.y, 2, "/".join(body))
	reserve_plot(pos, 6, 4)
	if narrow:
		return
	for j in 4:
		for dx in [0, 7]:
			var side := left + Vector2i(dx, j)
			var edge := body[j].substr(dx * 2, 2)
			palace_yard_edge(p, side, dx, edge)
			solid[side] = true
			landscaped[side] = true
	if style == "grove" and p.place != 99:
		# 临城墙的一排树冠用二代带墙影的原件。留出院地和零散树木。
		var header: String = rows[0]
		if foundations.has(left + Vector2i(0, -2)):
			header = "5f".repeat(8)
		p.stamp(left.x, left.y - 1, 2, header)
		for dx in 8:
			var back := left + Vector2i(dx, -1)
			landscaped[back] = true
			solid[back] = true
	elif p.place == 96:
		p.stamp(left.x, left.y - 1, 2, "787979797979797a")
		for dy in 4:
			p.stamp(left.x, left.y + dy, 2, "80")
			p.stamp(left.x + 7, left.y + dy, 2, "7b" if dy < 3 else "0e")
		for dx in 8:
			solid[left + Vector2i(dx, -1)] = true
	if moated:
		# 护城河上的石级与实际桥栏同宽。桥外用完整的土台、护岸和两端圆角。
		for dx in 8:
			var pt := landing + Vector2i(dx - 1, 0)
			var bridge_id: int = p.at(pt.x, pt.y + 1)
			var part: String = plans.island[4].substr(dx * 2, 2)
			if part == "70":
				part = "7e"
			if bridge_id in [0x9d, 0xb0, 0xb1, 0xb2]:
				part = "3f" if bridge_id == 0x9d else "70"
				roads[pt] = true
			else:
				roads.erase(pt)
			p.stamp(pt.x, pt.y, 2, part)
			solid[pt] = true
			landscaped[pt] = true
		return
	if lane:
		return
	var apron: String = rows[start + 4]
	# 一代部分宫前只有一格能上桥。用二代的台沿、灯座与石阶标出真实开口。
	for dx in 8:
		var point := landing + Vector2i(dx - 1, 0)
		var id: int = p.at(point.x, point.y)
		var part := apron.substr(dx * 2, 2)
		if id == 0x2f:
			if island:
				if dx in [0, 7]:
					part = "81" if dx == 0 else "83"
				else:
					part = "7e"
			elif dx in [0, 7]:
				part = "43" if style == "grove" else part
			else:
				part = "70"
			landscaped[point] = true
		else:
			if dx == 3 and p.at(point.x - 1, point.y) == 0x2f:
				part = "3f"
			roads[point] = true
		if not island and part in ["70", "43"]:
			var below := point + Vector2i.DOWN
			if p.at(below.x, below.y) in [0x69, 0x8b, 0x8d, 0x2f] and not roads.has(below):
				yards[below] = "1c"
		p.stamp(point.x, point.y, 2, part)
		if dx in [0, 7]:
			palace_yard_edge(p, point, dx, part)
		solid[point] = true
	if style == "grove":
		garden_edges(p, left)


# 宫苑紧邻河道或树丛时，院外没有一格空地可以铺过渡。
# 从二代院沿只取草色，合在院内黄土上，石灯、树冠、檐影和铺路石不动。
func garden_edges(p, left: Vector2i) -> void:
	var grass := [PaletteDisplay.color(0x29).to_rgba32(), PaletteDisplay.color(0x19).to_rgba32()]
	var soil := PaletteDisplay.color(0x27).to_rgba32()
	var top := 0 if p.place == 99 else -1
	for dx in [0, 7]:
		for dy in range(top, 5):
			var cell := left + Vector2i(dx, dy)
			var outside := cell + (Vector2i.LEFT if dx == 0 else Vector2i.RIGHT)
			if p.at(outside.x, outside.y) not in [0x40, 0x2f] or roads.has(cell):
				continue
			var edge := "6c" if dx == 0 else "49"
			if dy == top:
				edge = "63" if dx == 0 else "48"
			elif dy == 4:
				edge = "6b" if dx == 0 else "40"
			var fringe: Image = p.motif(2, edge)
			for y in 16:
				for x in 16:
					var pixel := fringe.get_pixel(x, y)
					var pos := cell * 16 + Vector2i(x, y)
					if pixel.to_rgba32() in grass and p.canvas.get_pixelv(pos).to_rgba32() == soil:
						p.canvas.set_pixelv(pos, pixel)


# 石灯、檐影和院树也带整格黄土，露在草地或雪地旁时一并收边。
func palace_yard_edge(p, pos: Vector2i, dx: int, part: String) -> void:
	var outside := pos + (Vector2i.LEFT if dx == 0 else Vector2i.RIGHT)
	if part in ["26", "1f", "0e", "43"] and p.at(outside.x, outside.y) in p.LAWNS:
		plots[pos] = true


# 当相邻两家共用窄院，按原版街区把土面接起来。石灯只落在原本挡路的树位。
func streetside(p) -> void:
	for start: Vector2i in houses:
		var width: int = houses[start]
		var rear := start + Vector2i.UP
		var side := start + Vector2i(width, 0)
		var lower := side + Vector2i.DOWN
		var pair := side + Vector2i(2, 0)
		if houses.has(pair) and yards.has(side) and yards.has(lower) \
				and yards.has(side + Vector2i.RIGHT) and yards.has(lower + Vector2i.RIGHT):
			var strip: Array = plans.market
			for offset in 2:
				var yard := side + Vector2i(offset, 0)
				var front := yard + Vector2i.DOWN
				yards[yard] = strip[1].substr(offset * 2, 2)
				yards[front] = "26" if offset else strip[2].left(2)
		if p.at(side.x, side.y) == 0x2f and p.at(lower.x, lower.y) == 0x2f and yards.has(side) and yards.has(lower):
			# 灯座后留草土过渡，脚下接石路。靠街用原版竖排，夹在街屋之间则把灯放在前排。
			var back := side + Vector2i.UP
			var east := side + Vector2i.RIGHT
			var street := roads.has(east) and roads.has(lower + Vector2i.RIGHT)
			var alley := houses.has(east)
			var lawn: bool = p.at(back.x, back.y) == 0x69 and not solid.has(back) and not roads.has(back)
			if (street or alley) and roads.has(lower + Vector2i.DOWN) and (lawn or roads.has(back)):
				if lawn:
					yards[back] = "17"
				yards[side] = "26" if alley else plans.lamps[1].substr(12, 2)
				yards[lower] = "1f" if alley else plans.lamps[2].substr(12, 2)
				landscaped[side] = true
				landscaped[lower] = true
		if width < 4:
			continue
		var available := true
		for col in width:
			var back := rear + Vector2i(col, 0)
			if yards.get(back) != "17" or p.at(back.x, back.y) != 0x69 or roads.has(back + Vector2i.UP):
				available = false
		var cap := rear + Vector2i(1, -1)
		if available and p.at(start.x, start.y) == 0x24 and p.at(cap.x, cap.y) == 0x69 \
				and not yards.has(cap) and not roads.has(cap) and not solid.has(cap):
			# 徐州独立民居背后的整片土坡，只有两侧能完整收边时才使用。
			yards[cap] = "17"
			var rim: String = plans.shops[0].substr(4, 6)
			for col in 3:
				yards[rear + Vector2i(col, 0)] = rim.substr(col * 2, 2)


# 徐州按二代的双列进城大道和单列支路铺设。位置以含上沿的底图为准。
# 这几条街在一代里原本宽窄反复变化，连通性由原来的通行数据决定。
func xuzhou_streets(p, ground: Array) -> void:
	roads.clear()
	for lane in [Rect2i(15, 1, 2, 6), Rect2i(1, 7, 29, 1), Rect2i(5, 8, 1, 11),
			Rect2i(2, 11, 4, 1), Rect2i(2, 15, 4, 1), Rect2i(19, 8, 1, 11),
			Rect2i(20, 13, 7, 1), Rect2i(26, 8, 1, 11), Rect2i(5, 18, 23, 1),
			Rect2i(10, 15, 6, 1), Rect2i(12, 19, 2, 8), Rect2i(12, 22, 16, 1),
			Rect2i(12, 26, 18, 1), Rect2i(14, 27, 2, 4), Rect2i(2, 22, 2, 1)]:
		for y in range(lane.position.y, lane.end.y):
			for x in range(lane.position.x, lane.end.x):
				var id: int = p.at(x, y)
				if id in ground and id not in [0x2f, 0x37]:
					roads[Vector2i(x, y)] = true
