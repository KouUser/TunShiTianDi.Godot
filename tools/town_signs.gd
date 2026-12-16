extends RefCounted
## 城镇门牌只在制图时合成。图块号相同的民居和商铺，按进门后实际到达的房间区分。

const STRIP := "res://tools/map_parts/town_signs.png"
const Town := preload("res://tools/town_art.gd")
enum Sign { INN, ROSTER, RECORD, GRAIN, WEAPON, ITEM }
# 传送目标按原版的 X、编码 Y、地点号区分。同一个军帐地点号下有多间用途不同的房间。
const ROOMS := {
	Vector3i(58, 24, 1): Sign.INN,
	Vector3i(487, 346, 1): Sign.ROSTER,
	Vector3i(24, 473, 1): Sign.RECORD,
	Vector3i(88, 25, 1): Sign.GRAIN,
	Vector3i(24, 25, 1): Sign.WEAPON,
	Vector3i(120, 25, 1): Sign.ITEM,
	Vector3i(72, 474, 122): Sign.INN,
}

# 二代的第四块牌是训练所。一代有粮店，沿用同一块木牌，依照「吞2城镇」粮字整理为原尺寸点阵。
const GRAIN_ROWS := [
	0x18c0, 0x5bf8, 0x3998, 0x19f8, 0x7f98, 0x19f8,
	0x3dc8, 0x3db0, 0x59b0, 0x19d8, 0x19cc, 0x1984,
]

var strip := Image.load_from_file(STRIP)


## 二代中文原版去掉 iNES 头后，$11200 起是宿、编、役、训、武、道。每块由左右两张 8×16 精灵拼成。
static func bake_strip(rom: PackedByteArray) -> Image:
	var image := Image.create_empty(16 * Sign.size(), 16, false, Image.FORMAT_RGBA8)
	for sign in Sign.size():
		for y in 16:
			for x in 16:
				var pos := 0x11200 + sign * 64 + (x >> 3) * 32 + (y >> 3) * 16 + (y & 7)
				var shift := 7 - (x & 7)
				var ink := ((rom[pos] >> shift) & 1) | (((rom[pos + 8] >> shift) & 1) << 1)
				if sign == Sign.GRAIN and y >= 2 and y <= 13 and x < 14:
					ink = 3 if GRAIN_ROWS[y - 2] & (0x8000 >> x) else 2
				image.set_pixel(sign * 16 + x, y, _wood(ink, x, y))
	return image


static func _wood(ink: int, x: int, y: int) -> Color:
	match ink:
		0: return Color.TRANSPARENT
		1: return Color("a36233")
		3: return Color("492812") if y == 0 or y == 15 or x == 15 else Color("351b0e")
	if y == 1:
		return Color("ffe1aa")
	if y == 14 or x == 0:
		return Color("c58a4e")
	return Color("f1c587") if y < 9 else Color("e8b778")


func paint_page(image: Image, db: RomDatabase, place: int, category: int,
		area: Rect2i, ids: PackedByteArray) -> void:
	if category not in [4, 5, 6] or place == PlaceMap.LOU_SANG_PLACE:
		return
	var camp := category == 4
	if camp and place in TerrainPage.TENT_ROOMS:
		return
	var margin := TerrainPage.wall_margin(place, category)
	for i in ids.size():
		var is_door := ids[i] == 0x12 if camp else Town.piece(ids[i]) == Town.Piece.DOOR
		if not is_door:
			continue
		# 徐州、青州的客栈用双格入口的右格，必须以门洞而非传送记录的左端对齐。
		var door := Vector2i(i % area.size.x, i / area.size.x)
		var cell := area.position + door
		var entry = WorldTransitionRules.find_ordinary_entry(db, cell.x,
				ViewportRules.continuous_tile_y_to_encoded_tile_y(cell.y))
		if entry == null:
			continue
		var target := Vector3i(entry.destination_x, entry.destination_y, entry.place)
		var sign: int = ROOMS.get(target, -1)
		if sign >= 0:
			# 瓦顶第一行是地面，军帐帘口的中线在门格中心右侧两像素。
			var origin := (door + Vector2i(0, margin - 1)) * 16
			origin += Vector2i(2, 2) if camp else Vector2i(0, 1)
			image.blend_rect(strip, Rect2i(sign * 16, 0, 16, 16), origin)
