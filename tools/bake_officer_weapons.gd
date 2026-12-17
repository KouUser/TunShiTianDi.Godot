extends SceneTree
## 从原角色的行走、攻击图块生成换武器的帧。原图不改，共用底图的武将按编号分开。
## Godot --headless --path . -s res://tools/bake_officer_weapons.gd

const ORIGIN := Vector2i(16, 17)
const INK := {
	"w": Color.WHITE, "s": Color("b5b3c8"), "d": Color("79768d"),
	"g": Color("ffb632"), "b": Color("9e5634"), "h": Color("ffbb81"),
	"e": Color("000001"), "a": Color("f8b880"), "n": Color("303349"),
	"r": Color("cb1530"), "k": Color("261932"), "y": Color("ffef78"),
}

# 以朝左的角色左上角为原点，起手、击出两帧各自的握点。弓手以放箭的手为准。
const GRIPS := {
	0x16: [5,9,-2,8], 0x17: [4,10,-5,8], 0x1B: [4,10,-3,8], 0x1C: [-1,3,2,11],
	0x21: [3,10,-2,7], 0x27: [2,10,-2,9], 0x29: [-1,10,-5,9], 0x2A: [1,9,-3,8],
	0x2D: [-2,9,-5,8], 0x2F: [5,10,-2,8], 0x32: [3,9,-2,8], 0x34: [4,10,-1,9],
	0x3D: [4,10,-2,7], 0x3E: [4,9,-2,8], 0x45: [3,10,-1,10], 0x46: [4,9,-5,9],
	0x47: [4,9,-4,9], 0x49: [4,9,-2,9], 0x4A: [2,11,-5,9], 0x4D: [2,11,-1,10],
	0x4E: [2,10,-2,8], 0x4F: [2,10,-3,8], 0x50: [2,10,-2,8], 0x52: [3,9,-2,8],
	0x59: [3,11,-2,8], 0x5D: [1,10,-4,9], 0x5E: [2,9,-4,9], 0x5F: [1,10,-4,9],
	0x60: [1,9,-4,8], 0x61: [1,10,-3,9], 0x63: [3,11,-4,9], 0x64: [2,9,-4,9],
	0x67: [2,9,-2,8], 0x68: [3,9,-2,8], 0x72: [1,10,-2,8],
}

# 甘宁、太史慈、鲍隆、曹休的前四块图是人物，原兵器在其余图块中。
const BOW_BODIES := [0x45, 0x51, 0x52, 0x61]

var attack := BattleAttackArt.get_shared()
var canvas: Image
var anchor := ORIGIN


func _initialize() -> void:
	var sheet := Image.create_empty(576, 55 * 32, false, Image.FORMAT_RGBA8)
	var count := 0
	for id in range(6, 217):
		var base := attack.officer_clip_id(id)
		var family := WeaponRules.for_officer(id)
		if base < 0 or (family == WeaponRules.attack_family(base) and base not in BattleAttackArt.REPAIRED_THRUSTS):
			continue
		if not GRIPS.has(base) and base != 0x5A and not (family == WeaponRules.BOW and base in BOW_BODIES):
			push_error("缺少握点 %02x" % base)
			quit(1)
			return
		var clip: BattleAttackArt.Clip = attack.clips_by_id[BattleAttackArt.WEAPON_CLIPS[family]]
		for pose in clip.poses.size():
			draw_attack(id, base, family, pose)
			sheet.blit_rect(canvas, Rect2i(Vector2i.ZERO, canvas.get_size()), ActorColors.weapon_rect(id, pose).position)
		count += 1
	print("Weapon attacks ", count)
	var err := sheet.save_png(ActorColors.WEAPON_POSES)
	quit(bake_walk() if err == OK else err)


func stamp(x: int, y: int, rows: Array) -> void:
	for j in rows.size():
		for i in rows[j].length():
			var ink: String = rows[j][i]
			if ink != ".":
				canvas.set_pixelv(anchor + Vector2i(x + i, y + j), INK[ink])


func erase(x: int, y: int, width: int, height: int) -> void:
	canvas.fill_rect(Rect2i(anchor + Vector2i(x, y), Vector2i(width, height)), Color.TRANSPARENT)


func layer(id: int, base: int, pose: int, mask: int, shift := Vector2i.ZERO) -> void:
	var cells = attack.clips_by_id[base].poses[pose].enemy
	var sprite := attack.decode_actor_pose(cells, mask, attack.unit_palette(id), null, id, pose)
	var pixels: Image = sprite.image.source_texture.get_image()
	canvas.blend_rect(pixels, Rect2i(Vector2i.ZERO, pixels.get_size()), anchor + sprite.Offset + shift)


# 只处理握点外侧的旧兵器，腿脚、头盔和衣甲保留原帧。
func remove_old(base: int, step: int, hand: Vector2i) -> void:
	if base in [0x67, 0x68]:
		return # 卸弓使用图块掩码。
	if base == 0x1C:
		if step == 0:
			erase(-16, -17, 16, 23)
		else:
			erase(-16, 9, 18, 4)
			erase(1, 13, 1, 2)
		return
	if step == 0 and base < 0x4B:
		erase(-16, -17, 48, 16) # 举在头顶的刀剑和斧柄。
		match base:
			0x16: erase(16, -1, 6, 4)
			0x17: erase(-16, 1, 19, 4)
			0x29: erase(9, -1, 6, 2)
			0x3E: erase(14, -1, 5, 2)
		return
	if base < 0x45:
		erase(-16, hand.y - 1, hand.x + 16, 5)
	elif base < 0x4B:
		erase(-16, hand.y - 1, hand.x + 16, 3)
		erase(-16, hand.y + 1, 14 if base == 0x45 else 11, 4)
	else:
		# 枪的缨、尖与长杆在人物之外，指尖至手腕的袖口留在底图。
		erase(-16, 5, 12, 9)
		erase(-4, hand.y - 2, hand.x + 4, 5)
		if base == 0x59:
			erase(-5, 12, 4, 3)
		if base == 0x4E:
			erase(-5, 13, 4, 1)
		if base == 0x72:
			erase(-16, 7, 16, 8)


func draw_attack(id: int, base: int, family: int, pose: int) -> void:
	anchor = ORIGIN
	canvas = Image.create_empty(48, 32, false, Image.FORMAT_RGBA8)
	var step := mini(pose, 1)
	var source_pose := 1 - step if base in [0x1C, 0x5A] else step
	if family == WeaponRules.BOW and base in BOW_BODIES:
		draw_archer(id, base, pose)
		return
	var archer := base in [0x67, 0x68]
	layer(id, base, source_pose, ~15 if archer else -1)
	if base == 0x5A:
		# 文丑原图枪头中段错开了一格，伸出帧的木色又和杆连成一条线。
		stamp(-12 if step == 0 else -16, 9 if step == 0 else 7, ["..wsgr.", "wwssgbb", "..dd.rr"])
		return
	var grip: Array = GRIPS[base]
	var x: int = grip[step * 2]
	var y: int = grip[step * 2 + 1]
	remove_old(base, step, Vector2i(x, y))
	if id == 0x7A:
		eye_patch(5 - step * 2, 4)
	if id == 0x87:
		stamp(0, 4, ["eea", "wea"])
	if family == WeaponRules.BOW:
		# 黄忠的弓、弦和向前平伸的手。肩部继续用原武将的甲色。
		layer(0x41, 0x65, pose, 15 if pose == 0 else 79)
		if pose == 0:
			stamp(0, 4, ["hh","bhh","..hh","...hh"])
		else:
			stamp(-1, 7, ["hhhh","bbhh"])
		return
	# 这些原帧是向后高举或持弓。改为向前举起时，手腕前移一至两格，避开脸和盔沿。
	if step == 0 and family in [WeaponRules.BLADE, WeaponRules.SWORD]:
		if base in [0x16, 0x2A, 0x2F, 0x32, 0x46, 0x47, 0x49, 0x67, 0x68]:
			x -= 2 if base == 0x68 else 1
			stamp(x + 1, y - 1, ["hh", "bb"])
		elif base == 0x1C:
			stamp(x + 1, y, ["hh", "bb"])
	if family == WeaponRules.SPEAR or id in [0x1D, 0x25]:
		polearm(id, x, y, grip[2])
	elif id == 0x87:
		# 王双的流星锤沿用斧系节拍。
		var reach := mini(13, x + 16)
		for i in reach - 4:
			stamp(x - i, y - (i if step == 0 else 0), ["s" if i % 2 else "d"])
		stamp(x - reach, y - (11 if step == 0 else 3),
			["...g...",".dsssd.",".swssd.","gssdddg",".sdddk.",".dddk..","...g..."])
	elif family == WeaponRules.BLADE and id != 0x5E:
		sweep(x, y, step == 0)
	else:
		slash(id, x, y, step == 0)
	stamp(x, y - 1, ["hh","hb"])


func draw_archer(id: int, base: int, pose: int) -> void:
	# 弦在身后，离弦后回直。人物的头盔、手臂仍挡在弦的前面。
	if pose > 0:
		for y in range(0, 14):
			var x := -2 if pose == 2 else (1 if y >= 3 and y < 11 else 0)
			stamp(x, y, ["s"])
	layer(id, base, mini(pose, 1), 0x0F)
	# 黄忠的三帧弓向前错开，给原人物留出头盔和脸的位置。
	if pose == 0:
		if base == 0x45:
			erase(11, -1, 3, 1)
		else:
			erase(0, 9, 3 if base == 0x51 else 2, 3)
		layer(0x41, 0x65, pose, 0x0F, Vector2i(-2, 2))
		stamp(-3, 0, [".ah", ".bhh", "..bhh", "...bhh", "....bhh", ".....bhh", "......bhh", ".......b"])
	else:
		layer(0x41, 0x65, pose, 0x4F, Vector2i(-2, 0))
		stamp(-3, 7, ["haahhh", "bbbhhb"])
		if pose == 1:
			stamp(0, -1, ["g"])
			stamp(-10, 5, [".s", "wwggggggggrr", ".d"])
		else:
			stamp(-16, 5, [".s", "wwggggrr", ".d"])


func polearm(id: int, x: int, y: int, extended_x: int) -> void:
	# 整根跟手平移，起手、刺出两帧保持相同长度，避免枪杆伸缩。
	var tip := -16 + x - extended_x
	var tail := tip + 22
	stamp(tip + 4, y, ["b".repeat(tail - tip - 3)])
	stamp(tail - 3, y, ["hh.g"])
	if id in [0x1D, 0x25]:
		stamp(tip, y - 2, ["..wwwss","...ssdd","wwwsssg","...ssdd","..wwssd"])
	elif is_halberd(id):
		stamp(tip, y - 3, ["..wss...", "....ds..", "...dsg.r", "wwwssgbb", "...ddg.r", "....ds..", "..wss..."])
	elif id == 0xAD:
		stamp(tip, y - 1, ["..ww.gr","wsssdgb",".ws..r."])
	else:
		stamp(tip, y - 1, ["..wsgr.","wwssgbb","..dd.rr"])


# 仿关羽原图的宽背、亮刃与短尖。起手与出手共用一个握点基准，刀柄沿同一直线。
func sweep(x: int, y: int, ready: bool) -> void:
	if ready:
		for i in range(6):
			stamp(x - ((i + 1) >> 1), y - i, ["b"])
		stamp(x - 8, y - 14, [
			"..w.....", ".ws.....", "wsd.....", ".wsd....", ".wsd....",
			"..wsd...", "..wsd...", "...wsd..", "...wsg..", "....gy..", "....g..."])
	else:
		var start := maxi(x - 14, -16)
		stamp(start + 7, y, ["b".repeat(x - start - 6)])
		stamp(start, y - 2, ["w.......", "wddddddg", ".wsssssg", "..wwwwwg"])

func slash(id: int, x: int, y: int, ready: bool) -> void:
	if ready:
		for i in range(2, 12):
			stamp(x - i, y - i, ["gs" if id == 0x5E else "ws"])
		stamp(x - 3, y - 3, ["..g",".yb","gb."])
	else:
		var tip := maxi(-16, x - 15)
		var width := x - tip - 3
		if id == 0x5E:
			stamp(tip, y, ["sg".repeat(width).left(width + 1), "d".repeat(width + 1)])
		else:
			stamp(tip, y - 1, ["." + "w".repeat(width), "w" + "s".repeat(width)])
		stamp(x - 2, y - 2, ["g..","yb.","gbr","b.."])


# 六帧顺序为正面两步、背面两步、侧面两步。数字是兵器所在列，从 1 开始。
# 背面以右边缘计数。0 表示空手或持械手臂已收起，保留原来的披风、盔缨。
# 9 是横握在腰前的斧。姜维、袁胤、曹丕、韩忠等空手底图不参与换装。
const UNARMED := [0x12, 0x17, 0xBB, 0xDA]
const EDGE := {
	0x01: "333333", 0x04: "323230", 0x05: "343333", 0x06: "323232",
	0x0C: "003200", 0x10: "323200",
	0x19: "222223", 0x1C: "323221", 0x2A: "330022", 0x32: "322223",
	0x35: "233234", 0x41: "323233", 0x43: "222223",
	0x45: "003200", 0x4B: "232334", 0x52: "232321", 0x53: "222232",
	0x56: "320034", 0x60: "222232", 0x66: "222211", 0x6C: "233232",
	0x79: "322223", 0x7C: "233234", 0x80: "232334",
	0x84: "323221", 0x89: "333323", 0x8A: "323232", 0x8B: "003200",
	0x8D: "002290", 0x91: "223221", 0x93: "323221", 0x96: "323221",
	0x97: "332230", 0xA8: "222221", 0xAD: "323232", 0xAF: "343233",
	0xB4: "332232", 0xB8: "322223", 0xBE: "323290",
	0xC2: "330022", 0xC3: "323232", 0xCA: "320023", 0xD1: "322223",
	0xD7: "323233", 0xD9: "323333", 0xDB: "002290", 0xDC: "323290",
	0xDF: "332232", 0xE3: "222232", 0xE4: "323333", 0xE5: "232334",
	0xE6: "340093", 0xE9: "322233", 0xEA: "222223", 0xEB: "321223", 0xEF: "222223",
	0xFC: "233223",
}

# 地图造型独立选取。地图借图时可见的兵器不一定和本人战斗时一致。
const FIELD_HELD := {
	0x01: WeaponRules.SWORD, 0x05: WeaponRules.BLADE, 0x06: WeaponRules.SPEAR,
	0x0C: WeaponRules.AXE, 0x10: WeaponRules.SWORD, 0x35: WeaponRules.SPEAR,
	0x45: WeaponRules.AXE, 0x52: WeaponRules.SWORD, 0x53: WeaponRules.SPEAR,
	0x60: WeaponRules.SWORD, 0x66: WeaponRules.SWORD, 0x7C: WeaponRules.SWORD,
	0x89: WeaponRules.SPEAR, 0x97: WeaponRules.SPEAR, 0xAF: WeaponRules.SPEAR,
	0xCA: WeaponRules.BLADE, 0xE3: WeaponRules.SWORD, 0xEA: WeaponRules.SPEAR,
	0xF1: WeaponRules.SWORD, 0xFC: WeaponRules.SWORD,
}


func bake_walk() -> Error:
	var sheet := Image.create_empty(192, 217 * 16, false, Image.FORMAT_RGBA8)
	var original := (load(ActorColors.COSTUMES) as Texture2D).get_image()
	var entries = BattleCharacterArt.read_catalog().entries
	var totals := [0, 0]
	for id in range(6, 217):
		var family := WeaponRules.for_officer(id)
		var base := attack.officer_clip_id(id)
		if base < 0:
			continue
		var changed := WeaponRules.attack_family(base) != family
		for field in 2:
			var key: String = entries[id].field_walking if field else entries[id].walking
			if key.is_empty():
				continue
			var body := key.right(2).hex_to_int()
			var borrowed: bool = field and FIELD_HELD.get(body, family) != family
			# 原图部分弓手出招正确，待机却握着另一种兵器。
			var hidden := family == WeaponRules.BOW and body != 0x46
			if body in UNARMED or not (changed or borrowed or hidden):
				continue
			if not EDGE.has(body):
				push_error("缺少行走边界 %02X %s" % [id, key])
				return ERR_INVALID_DATA
			var region := Rect2i(Vector2i(field, id) * ActorColors.STRIP, ActorColors.STRIP)
			var walk := original.get_region(region)
			if walk.is_invisible():
				walk = (load(BattleCharacterArt.RESOURCE_FOLDER + key + ".png") as Texture2D).get_image()
			for frame in 6:
				canvas = walk.get_region(Rect2i(frame * 16, 0, 16, 16))
				var back := frame in [2, 3]
				if back:
					canvas.flip_x()
				var edge := int(EDGE[body][frame])
				if edge > 0:
					dress_step(id, body, family, frame, edge)
				fix_face(id, body, frame)
				if back:
					canvas.flip_x()
				sheet.blit_rect(canvas, Rect2i(0, 0, 16, 16), region.position + Vector2i(frame * 16, 0))
			totals[field] += 1
	print("Weapon walk ", totals)
	return sheet.save_png(ActorColors.WEAPON_WALK)


func dress_step(id: int, body: int, family: int, frame: int, edge: int) -> void:
	anchor = Vector2i.ZERO
	# 保留原来的握点、护手、衣袖和下摆，只换露在手外的那段。
	if edge == 9:
		# 横握时沿用腰前的轮廓。
		if is_halberd(id):
			stamp(0, 9, ["..ws.", "...dg", "wwsgb", "...sg", "..ws."])
			return
		stamp(0, 10, ["wwss", "ssdg"] if family == WeaponRules.SWORD else ["w...", "wssd", ".wws"])
		return
	var x := edge - 1
	if body in [0x41, 0xD7, 0xAF, 0x56] and x >= 2:
		# 原三叉形的旁尖。用原图位置限定，避开脸侧和前臂。
		for p in [Vector2i(0, 2), Vector2i(0, 3), Vector2i(1, 3), Vector2i(1, 4)]:
			if p.x < x - 1 or frame == 4:
				canvas.set_pixelv(p, Color.TRANSPARENT)
	if body in [0x2A, 0xC2] and frame >= 4:
		for p in [Vector2i(1, 12), Vector2i(2, 13), Vector2i(2, 14), Vector2i(3, 15)]:
			var old: Vector2i = p if frame == 4 else p - Vector2i.RIGHT
			if old.y < 15 or frame == 5:
				canvas.set_pixelv(old, Color.TRANSPARENT)
	if body == 0x01 and family == WeaponRules.BOW and frame == 3:
		erase(0, 2, 1, 4)
	var y := 1 if frame in [1, 3, 4] else 0
	# 有的小人同一朝向的第二步把兵器放低。
	if canvas.get_pixel(x, 0).a == 0 and canvas.get_pixel(x, 1).a == 0:
		y = 2
	if id in [0x1D, 0x25]:
		stamp(clampi(x - 1, 0, 1), y, [".w.", "www", "sss", ".g.", ".b.", ".b."])
	elif is_halberd(id):
		stamp(clampi(x - 1, 0, 1), y, [".w.", "wsw", "sgs", ".r.", ".b.", ".b."])
	elif id == 0x87:
		stamp(maxi(0, x - 1), y, [".g..", "wss.", "ssdg", ".dd.", ".s..", ".d.."])
	elif id == 0x5E:
		stamp(x, y, ["s","g","s","g","s","g"])
	elif family == WeaponRules.SWORD:
		# 旧宽刃两侧的亮边。只擦掉颜色属于金属的像素，保留头盔与面部。
		if body in [0x05, 0x89]:
			trim_metal(x)
		stamp(x, y, ["w","s","s","s","s","g"])
		stamp(maxi(0, x - 1), y + 5, ["yg" if x == 0 else "gyg"])
	elif family == WeaponRules.SPEAR:
		stamp(x, y, ["w","s","s","r","b","b"])
		stamp(maxi(0, x - 1), y + 1, ["ws", ".s", "rg"])
	elif family == WeaponRules.BOW:
		clear_bow_edges(body, frame)
		stamp(0, 2, ["...g","..bs",".b.s",".b.s","b..s","b..s","g..s","b..s",".b.s",".b.s","..bs","...g"])
		stamp(0, 8, ["ghh"])
	elif family == WeaponRules.AXE:
		stamp(maxi(0, x - 2), y, ["..b.","wwgg","wsbd","dsb.","..b.","..b."])
	else:
		var start := maxi(0, x - 1)
		stamp(start, y, [".ww","wsd","ws.","sd.","gg."])
		stamp(x, y + 5, ["b"])


# 原来竖握的兵器会从弓梢、弓弦两端露出。只清外围的银色像素，不擦除彩色盔缨和手。
func clear_bow_edges(body: int, frame: int) -> void:
	if body == 0xEB:
		# 太史慈的银盔与手中长杆共色，只清除各帧对应的那一列。
		var x := int(EDGE[body][frame]) - 1
		erase(x, [0, 1, 0, 2, 0, 3][frame], 1, [7, 6, 7, 5, 7, 4][frame])
		var tail: int = [10, 12, 11, 13, 10, 12][frame]
		erase(x, tail, 1, 16 - tail)
		return
	if body in [0x35, 0x97, 0xAD]:
		erase(int(EDGE[body][frame]) - 1, 14, 1, 2)
	if frame in [2, 3]:
		if body in [0x60, 0xE3, 0x89]:
			erase(1, 14, 1, 2)
		elif body == 0x01 and frame == 3:
			erase(0, 14, 1, 1)
	for i in 3:
		for j in 16:
			if j >= 6 and j <= 10:
				continue
			if body == 0x56 and frame == 5 and j >= 11:
				continue
			var c := canvas.get_pixel(i, j)
			if c.r > 0.35 and absf(c.g - c.r) < 0.09 and c.b8 + 1 >= c.r8:
				canvas.set_pixel(i, j, Color.TRANSPARENT)


func trim_metal(x: int) -> void:
	for i in range(0, mini(x + 2, 4)):
		if i == x:
			continue
		for j in range(7):
			var c := canvas.get_pixel(i, j)
			if c.r > 0.42 and absf(c.g - c.r) < 0.09 and c.b8 + 1 >= c.r8:
				canvas.set_pixel(i, j, Color.TRANSPARENT)


func is_halberd(id: int) -> bool:
	return id in [0xB5, 0xB6, 0xB7, 0xBC, 0xC0, 0xC4, 0x28]


func eye_patch(x: int, y: int) -> void:
	stamp(x - 1, y - 1, [".eeee", "ene..", ".ee.."])


func fix_face(id: int, body: int, frame: int) -> void:
	anchor = Vector2i.ZERO
	if id == 0x7A:
		# 以本作的夏侯惇头像为准，眼罩在正面画面的左侧。
		if frame < 2:
			stamp(4, 4, ["eeeee.e","aeneaew",".ee..aa"])
		elif frame >= 4:
			eye_patch(5, 5)
	elif id == 0x87:
		# 借用张横的小人，眼角的深灰色不要连到盔沿。
		if frame < 2:
			stamp(5, 5, ["aeaaea", "weaaew"])
		elif frame >= 4 and body == 0x84:
			stamp(5, 5, ["aee","wea"])
