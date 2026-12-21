#
# 决策清单：
# 1. static class → 全局 class_name WorldVisualRules（extends RefCounted，全部 static func）。
# 2. WorldVisualData / WorldVisualCategory 两个 [Serializable] 类 → 本文件内 inner class
# 3. Resources.Load<TextAsset>("Rom/world_visual_data") →
#    Rom/ 目录下，非 World/ 目录）。JsonUtility.FromJson → JSON.parse_string + 手写
#    Data() 返回 null；WaterMask/WaterPalette 在 null 时安全返回 0（仅资源损坏时可达，
#    正常构建 json 必定存在，selfcheck 有断言）。
#    排列，json 实测 id=0..6 顺序一致）→ 原样按下标取，不重排。
extends RefCounted
class_name WorldVisualRules

class WorldVisualData extends RefCounted:
	var schema_version: int = 0
	var source_sha256: String = ""
	var categories: Array = []  # 元素 WorldVisualCategory

	static func from_dict(d: Dictionary) -> WorldVisualData:
		var v := WorldVisualData.new()
		v.schema_version = int(d.get("schemaVersion", 0))
		v.source_sha256 = String(d.get("sourceSha256", ""))
		var cats: Array = d.get("categories", [])
		for e in cats:
			v.categories.append(WorldVisualCategory.from_dict(e))
		return v

class WorldVisualCategory extends RefCounted:
	var id: int = 0
	var water_masks: Array[int] = []
	var block_palettes: Array[int] = []

	static func from_dict(d: Dictionary) -> WorldVisualCategory:
		var v := WorldVisualCategory.new()
		v.id = int(d.get("id", 0))
		for m in d.get("waterMasks", []):
			v.water_masks.append(int(m))
		for p in d.get("blockPalettes", []):
			v.block_palettes.append(int(p))
		return v

static var visual_data: WorldVisualData = null

static func data() -> WorldVisualData:
	if visual_data == null:
		var text := FileAccess.get_file_as_string("res://assets/resources/Rom/world_visual_data.json")
		if text == "":
			push_error("Missing original world visual data.")
			return null
		var parsed: Variant = JSON.parse_string(text)
		if parsed == null or not (parsed is Dictionary):
			push_error("Missing original world visual data.")
			return null
		visual_data = WorldVisualData.from_dict(parsed)
	return visual_data

const WORLD_PEAKS := [0x09, 0x31, 0x32, 0x33, 0x34, 0x55, 0x07, 0x67]
const RIDGE_ATLAS := "res://assets/tilesets/fc2/world_ridges.png"
# 前四行沿用原野山脊和山洞，补景行复用同一套四向邻接位序。
const CITY_RIDGE_ROW := 4
const CITY_CAVE_ROW := 5
const CITY_SNOW_ROW := 6
const WOODS_ROW := 7
const VILLAGE_BANK_ROW := 8


static func ridge_coords(block: int, mask: int) -> Vector2i:
	var snow := block == 0x55 or block == 0x67
	var cave := block == 0x07 or block == 0x67
	return Vector2i(mask, int(snow) + 2 * int(cave))


static func landscape_coords(place: int, block: int, mask: int) -> Vector2i:
	match place:
		33:
			return Vector2i(mask, WOODS_ROW)
		84, 88:
			return Vector2i(mask, CITY_CAVE_ROW if block == MapSceneryRules.TOWN_CAVE else CITY_RIDGE_ROW)
		103:
			return Vector2i(mask, CITY_SNOW_ROW)
	return ridge_coords(block, mask)


# Original OAM/reference: leader X128, logic Y112; NES sprite Y is one lower.
const CAMERA_ANCHOR_X: int = 128
const CAMERA_ANCHOR_Y: int = 112
const SPRITE_Y_OFFSET: int = -1
const WALKING_STEP_PIXELS: int = 16
const NTSC_FRAMES_PER_SECOND: float = 60.0
# This Waixing ROM sets bit02 at $F30E on normal directional input.
const NORMAL_STEPS_PER_SECOND: float = 7.5

static func pixels_per_frame(original_movement_flags: int) -> int:
	# $F3A9/$E660 select the plus/minus1 or2 delta table entry.
	return 2 if (original_movement_flags & 2) != 0 else 1

static func steps_per_second(original_movement_flags: int) -> float:
	return float(pixels_per_frame(original_movement_flags)) * NTSC_FRAMES_PER_SECOND / float(WALKING_STEP_PIXELS)

static func begin_walking_step(gait_counter: int) -> int:
	return gait_counter & 0x80

static func gait_frame(gait_counter: int) -> int:
	return (gait_counter >> 7) & 1

static func advance_gait(gait_counter: int, moving: bool, original_movement_flags: int = 2, frozen: bool = false) -> int:
	if frozen:
		return gait_counter
	# F421 adds1/3 when moving; C8A7 always adds1 when not frozen.
	var count: int = (gait_counter & 0x1F) + ((4 if (original_movement_flags & 2) != 0 else 2) if moving else 1)
	return (gait_counter ^ 0x80) & 0x80 if count >= 0x20 else (gait_counter & 0x80) | count

## 密道使用室内图集。大地图等其他图集的同号格不是宝箱。
static func is_chest(category: int, block: int) -> bool:
	return (block == 1 or block == 2) and category in [1, 2, 4]

## Bits0..3 are TL/TR/BL/BR8px quadrants using animated original CHR FF.
static func water_mask(category: int, block: int) -> int:
	var data := WorldVisualRules.data()
	if data == null:
		return 0
	return data.categories[maxi(0, mini(6, category))].water_masks[block & 255]

static func water_palette(category: int, block: int) -> int:
	var data := WorldVisualRules.data()
	if data == null:
		return 0
	return data.categories[maxi(0, mini(6, category))].block_palettes[block & 255]

# 村镇水岸的四边用低四位，组合相邻岸边形成原版斜角。
# 桥面不截断水道。出图边界按水处理，避免河道延伸到屏外时出现封口。
const TOWN_CHANNEL := [0x40, 0x7d, 0x9d, 0xa5, 0xa6, 0xb0, 0xb1, 0xb2]
const ISLAND_TOWNS := [90, 93, 96, 126]
const TOWN_PATHS := [0x68, 0x6a, 0x6b, 0x6c, 0x6d, 0x6e, 0x6f, 0x70, 0x71, 0x72, 0x7b]
# 三类街屋依次为青瓦、红瓦和雪城青瓦。拼图、前景和日照使用相同的起止格。
const HOUSE_START := [0x24, 0x4f, 0xbe]
const HOUSE_SPAN := [0x25, 0x21, 0xc4]
const HOUSE_END := [0x26, 0x22, 0xbf]
const TOWN_WALLS := [0x38, 0x39, 0x3b, 0x3c, 0x3d, 0x3e, 0x3f, 0x42, 0x4d, 0x50,
		0x55, 0x5e, 0x5f, 0xae, 0xaf, 0xb4]
const TOWN_SIDE_WALLS := [0x39, 0x3b, 0x55, 0xae, 0xaf, 0xb4]
const TOWN_EXTERIOR := [0x3a, 0xb9, 0xba]
const PALACE_BODY := Rect2i(-2, -3, 6, 4)
const PALACE_YARD := Rect2i(-3, -3, 8, 5)
const WELL_LIFT := 3
const VILLAGE_BANKS := {1: "67", 2: "7a", 4: "79", 8: "66", 5: "7c", 6: "7d",
		9: "6f", 10: "7b", 16: "7e", 32: "7f"}
const SHORE_ATLAS := "res://assets/tilesets/fc2/town_banks.png"


const CITY_RIM := 16
const BRIDGE_SHADOW := 32
const PALACE_RIM := 48
const PALACE_MOAT := PALACE_RIM + 9
const PALACE_REAR := 64
const ISLAND_CORNER := 70
const ISLAND_STREET := ISLAND_CORNER + 2
# 岩壁旁的缓弯另占两行，低四位仍为北、东、南、西的岸线。
const CAVE_WALL_RIM := 80
const EARTH_WALL_RIM := 96
# 邪马台村的水块按暗水所在的 8×8 象限索引。桥栏与暗水分开选取。
const VILLAGE_BRIDGE_N := 256
const VILLAGE_BRIDGE_S := 272
# 城里一格水可以同时接土台和草岸。岸线、桥影和雪面分别选择，避免雪岸丢掉桥影。
const CITY_BANK := 0x80
const SNOW_BANK := 0x40
const CAST_NORTH := 0x10
const CAST_WEST := 0x20
const CAVE_STONE := [0x04, 0xb8, 0xdb, 0x2c, 0x32, 0x33, 0x4a, 0xb1, 0xb2, 0xb3, 0xb4, 0xb5,
	0xb6, 0xb9, 0xba, 0xbb, 0xc0, 0xc7, 0xc8, 0xca, 0xcb, 0xd2, 0xd3, 0xdd, 0xde,
	0xe3, 0xed, 0xee, 0xef, 0xf0, 0xf1, 0xf2]
const CAVE_WATER := 0xbf
const CAVE_RIM := 288
const EARTH_RIM := 304
const SNOW_RIM := 320
const VILLAGE_RIM := 336
const RUINS_RIM := 352
const WORLD_RIM := 368
# 大地图的草岸、斜角和窄河轮廓，水面透过透明像素显示。
const WORLD_BANKS := [0x15, 0x16, 0x17, 0x18, 0x24, 0x25, 0x26, 0x27,
		0x28, 0x29, 0x2a, 0x2b, 0x2e, 0x4f]
const WORLD_SNOW_RIM := WORLD_RIM + 16
# 北方城池的中间屋檐、门和右下角与草原城池共用图块，不能全局换色。
const NORTH_STRUCTURES := [0x56, 0x57, 0x58, 0x63, 0x64, 0x65, 0x66,
		0x12, 0x14, 0x19, 0x1a, 0x1b, 0x2f, 0x30]
const WORLD_SNOW_TILES := WORLD_BANKS + [0x0d, 0x0f, 0x10] + NORTH_STRUCTURES
const SNOW_LAND := [0x53, 0x54, 0x55, 0x5a, 0x67]


## 土岸占陆地格。低四位为左、右、上、下临水，另有两个内角。
## 普通草岸画在水格内。桥下水道也参与绘制两侧岸纹。
static func land_bank(place: int, id: int, west: int, east: int, north: int, south: int,
		sw: int, se: int) -> int:
	if id in TOWN_CHANNEL:
		return 0
	if place == PlaceMap.LOU_SANG_PLACE:
		var sides := int(west in TOWN_CHANNEL) | (int(east in TOWN_CHANNEL) << 1) \
				| (int(north in TOWN_CHANNEL) << 2) | (int(south in TOWN_CHANNEL) << 3)
		if sides == 0:
			return 32 if se in TOWN_CHANNEL else (16 if sw in TOWN_CHANNEL else 0)
		return sides if VILLAGE_BANKS.has(sides) else 0
	var sides := int(west == 0x40) | (int(east == 0x40) << 1) \
			| (int(north == 0x40) << 2) | (int(south == 0x40) << 3)
	if place == 96 and id in [0x74, 0x77, 0x78, 0x7a, 0x8b, 0x8c]:
		return sides
	if place in ISLAND_TOWNS and (id == 0x2f or (id == 0x69 and south == 0x40)):
		return sides
	return 0


## 楼桑的桥头、沿河路和下拐角盖在平岸上。路南侧露出整排岩壁的那一格才挡路。
static func exposed_bank(place: int, id: int, sides: int) -> bool:
	if place == PlaceMap.LOU_SANG_PLACE and id in TOWN_PATHS:
		return bool(sides & 8)
	return sides != 0


static func land_bank_at(place: int, cells: PackedByteArray, i: int, width: int) -> int:
	var west := i % width > 0
	var east := i % width < width - 1
	var south := i + width < cells.size()
	return land_bank(place, cells[i], cells[i - 1] if west else -1, cells[i + 1] if east else -1,
			cells[i - width] if i >= width else -1, cells[i + width] if south else -1,
			cells[i + width - 1] if west and south else -1, cells[i + width + 1] if east and south else -1)


## 横墙占两格，墙帽可能在北边的补景行，墙脚也可能落在南侧的草地格里。
static func rampart_extension(id: int, north: int, south: int) -> int:
	if id in TOWN_SIDE_WALLS:
		return 0
	if north in TOWN_EXTERIOR:
		return -1
	return 1 if south in TOWN_EXTERIOR else 0


static func well_lift(cells: PackedByteArray, i: int, width: int) -> int:
	# 靠近下一排屋檐的井架要退后三像素，仍在原格触发交互。
	if i >= width and i + width < cells.size() and cells[i - width] == 0x69 \
			and cells[i + width] in [0x21, 0x24, 0x4f]:
		return WELL_LIFT
	return 0


## 二代五株林占用同种树的 2×2 空间。地表、前景和光照共用左上角索引。
static func grove_origins(cells: PackedByteArray, width: int) -> PackedInt32Array:
	var result := PackedInt32Array()
	if width < 2 or (not cells.has(0x2f) and not cells.has(0x37)):
		return result
	var available := PackedByteArray()
	available.resize(cells.size())
	for i in cells.size():
		if cells[i] in [0x2f, 0x37] and not land_bank_at(PlaceMap.LOU_SANG_PLACE, cells, i, width):
			available[i] = cells[i]
	# 宫殿院角及村屋的屋檐复用了树格的碰撞。
	for i in cells.size():
		if cells[i] not in [0x31, 0x35, 0x36]:
			continue
		var plot := PALACE_YARD if cells[i] == 0x31 else Rect2i(-2, -1, 4, 2)
		plot.position += Vector2i(i % width, i / width)
		plot = plot.intersection(Rect2i(0, 0, width, cells.size() / width))
		for y in range(plot.position.y, plot.end.y):
			for x in range(plot.position.x, plot.end.x):
				available[y * width + x] = 0
	for i in range(cells.size() - width):
		var tree := available[i]
		if tree == 0 or i % width == width - 1:
			continue
		if available[i + 1] == tree and available[i + width] == tree and available[i + width + 1] == tree:
			result.append(i)
			available[i + 1] = 0
			available[i + width] = 0
			available[i + width + 1] = 0
	return result


# 用本格和相邻八格判断陆地。斜岸可能只在角上接雪，不能隔着河把对岸也染白。
static func world_snow_cover(cells: PackedByteArray, i: int, width: int) -> int:
	var slot := WORLD_SNOW_TILES.find(cells[i])
	if slot < 0:
		return 0
	var x := i % width
	var start := i - x
	for row in range(maxi(0, start - width), mini(cells.size(), start + width * 2), width):
		for col in range(maxi(0, x - 1), mini(width, x + 2)):
			var block := cells[row + col]
			if block in SNOW_LAND or block in NORTH_STRUCTURES:
				return WORLD_SNOW_RIM + slot
	return 0


## 水边的树格通常是草地。带护城河的正殿借用同一编号挡路，实际铺的是土台。
## 按整页找宫殿，避免镜头移出殿门后，土台边缘突然变成草岸。
static func palace_island(cells: PackedByteArray, width: int) -> Rect2i:
	var roof := cells.find(0x2a)
	if width < 8 or roof < width or roof + 4 * width >= cells.size():
		return Rect2i()
	if cells[roof + 3 * width + 2] != 0x31 or cells[roof - 1] != 0x2f or cells[roof - width] != 0x40:
		return Rect2i()
	return Rect2i(roof % width - 1, roof / width, 8, 4 if cells[roof + 4 * width] == 0x40 else 5)


## 只给水岸的邻接判断提供地面类型，不改原始碰撞、树冠或角色脚下的图块。
static func shore_neighbor(id: int, pos: Vector2i, island: Rect2i, town: int) -> int:
	if id != 0x2f:
		return id
	# 徐州宫后的两侧先是草坡，石灯以下才是土台。
	if island.has_point(pos) and not (town == 126 and pos.y < island.position.y + 2):
		return id
	return MapSceneryRules.TOWN_GRASS


static func shore_mask(cells: PackedByteArray, i: int, width: int, town: int = -1) -> int:
	var bits := 0
	if cells[i] == CAVE_WATER:
		var rim := CAVE_RIM
		var wall := false
		for side in 4:
			var offset := -width if side == 0 else (width if side == 2 else (1 if side == 1 else -1))
			var land := cells[i + offset]
			if land != CAVE_WATER:
				bits |= 1 << side
				wall = wall or land in CAVE_STONE
				if land in [0xd6, 0xd7, 0xd8]:
					rim = EARTH_RIM
		if wall:
			rim = EARTH_WALL_RIM if rim == EARTH_RIM else CAVE_WALL_RIM
		return rim + bits if bits else 0
	if cells[i - width] not in TOWN_CHANNEL:
		bits |= 1
	if cells[i + 1] not in TOWN_CHANNEL:
		bits |= 2
	if cells[i + width] not in TOWN_CHANNEL:
		bits |= 4
	if cells[i - 1] not in TOWN_CHANNEL:
		bits |= 8
	if town == PlaceMap.LOU_SANG_PLACE or TimeRiftMap.is_pass(town):
		# 二代土岸只向右下投影。凸角外侧只接 81，西岸起点只接 8F。
		var nw := cells[i - width - 1] not in TOWN_CHANNEL
		var shade := village_shadow(bool(bits & 1), bool(bits & 8), nw)
		if cells[i + width] == 0x7d:
			return VILLAGE_BRIDGE_N + shade
		if cells[i - width] == 0x7d:
			return VILLAGE_BRIDGE_S + shade
		return VILLAGE_RIM + shade if shade else 0
	if town == 113:
		return RUINS_RIM + bits if bits else 0
	# 城镇在陆地上画堤面，水面只接北岸和西岸的投影。桥柱东侧也有投影。
	# 阴影从实际岸边延伸，斜对面有陆地时河心仍然留空。
	if town >= 0:
		# 徐州等城的宫后草土坡只占水格下半段，窄河仍能看到北岸的倒影。
		if town in ISLAND_TOWNS:
			# 东岸倒影只占四分之一格。吴和建业的对岸紧贴石路，仍需画出草岸和转角。
			var tip := 0x74 if town == 96 else 0x2f
			var end := 0x77 if town == 96 else 0x2f
			if cells[i - 1] == tip and cells[i - width - 1] == 0x40 and cells[i - width] == 0x40:
				return ISLAND_STREET if has_city_bank(cells[i + 1], town) else ISLAND_CORNER
			if cells[i - width - 1] == end and cells[i - 1] == 0x40 and cells[i - width] == 0x40:
				if has_city_bank(cells[i + 1], town) and has_city_bank(cells[i + width], town):
					return ISLAND_STREET + 1
				return ISLAND_CORNER + 1
		if town == 126:
			var back := PALACE_REAR + (3 if bits & 1 else 0)
			if cells[i + width] in [0x2a, 0x20, 0x21, 0xa9, 0xaa]:
				return back + 1
			if cells[i + width + 1] == 0x2a:
				return back
			if cells[i + width - 1] == 0xaa:
				return back + 2
		if town == 81:
			var ledge := palace_rim(cells, i, width)
			if ledge:
				return ledge
		# 长安宫前只有一格水宽，半格台沿要与对岸的草坡、石路转角一起画。
		if town == 111 and bits & 4:
			var front := cells[i - width]
			if front in [0x4b, 0x48, 0x4a, 0x4c]:
				return PALACE_MOAT + (1 if bits & 2 else (2 if bits & 8 else 0))
			if front == 0x2f and cells[i - width + 1] == 0x4b:
				return PALACE_MOAT + 3
			if front == 0x2f and cells[i - width - 1] == 0x4c:
				return PALACE_MOAT + 4
		var bridge := cells[i - 1] in [0x9d, 0xb1]
		if bits:
			var shadow := (CAST_NORTH if bits & 1 else 0) | (CAST_WEST if bridge or bits & 8 else 0)
			# 渤海河流穿城而过。墙外的一段接雪原，石桥两边接城内的草坡。
			if town in MapSceneryRules.SNOW_TOWNS and (
					cells[i - width] in MapSceneryRules.SNOW_GROUND or cells[i + 1] in MapSceneryRules.SNOW_GROUND
					or cells[i + width] in MapSceneryRules.SNOW_GROUND or cells[i - 1] in MapSceneryRules.SNOW_GROUND):
				return CITY_BANK | SNOW_BANK | bits | shadow
			# 逐边辨认草地和沿河街道，不能让对岸的草边爬到宫殿土台、城墙或桥柱上。
			var rim := 0
			if has_city_bank(cells[i - width], town):
				rim |= 1
			if has_city_bank(cells[i + 1], town):
				rim |= 2
			# 宛城等地的纵墙在湖边收头，延续左右的草岸，沿水的整段横墙保持石面。
			if has_city_bank(cells[i + width], town) or cells[i + width] in [0x39, 0x3b, 0x55]:
				rim |= 4
			if has_city_bank(cells[i - 1], town):
				rim |= 8
			if rim:
				return CITY_BANK | rim | shadow
		if bridge:
			return BRIDGE_SHADOW + (bits & 1)
		if bits & 9 or bits == 6:
			return CITY_RIM + bits
		return 0
	return bits


static func has_city_bank(block: int, town: int) -> bool:
	if town == 105 and block == 0x2f:
		return true
	# 涪水整座岛用草坡地块占位，吴、建业、徐州的门前草地也已换成石阶和土台。
	if town == 96 or (block == 0x69 and town in [90, 93, 126]):
		return false
	return block in [0x3a, 0xab] or (block >= 0x68 and block <= 0x7b) or (block >= 0x8b and block <= 0x8f)


# 重建洛阳的殿墙四面紧临水格。给殿基补半格土台，桥心和水面的剩余半格照常显示。
static func palace_rim(cells: PackedByteArray, i: int, width: int) -> int:
	if cells[i + width] in [0x2a, 0x20, 0x21, 0xa9, 0xaa]:
		return PALACE_RIM
	if cells[i - width] in [0x4b, 0x48, 0x49, 0x4a, 0x4c]:
		return PALACE_RIM + (1 if cells[i - 1] != 0x9d else 2)
	if cells[i + 1] in [0x2a, 0x30, 0x4b] or (cells[i + 1] == 0x69 and cells[i - width + 1] == 0x2a):
		return PALACE_RIM + 3
	if cells[i - 1] in [0xaa, 0x46, 0x45, 0x4c]:
		return PALACE_RIM + 4
	if cells[i + width + 1] == 0x2a:
		return PALACE_RIM + 5
	if cells[i + width - 1] == 0xaa:
		return PALACE_RIM + 6
	if cells[i - width + 1] == 0x4b:
		return PALACE_RIM + 7
	if cells[i - width - 1] == 0x4c:
		return PALACE_RIM + 8
	return 0


static func village_shadow(north: bool, west: bool, northwest: bool) -> int:
	if north:
		return 7 if west else 3
	if west:
		return 5 if northwest else 4
	return 1 if northwest else 0


# 每一位对应一个 8×8 水面象限，顺序为左上、右上、左下、右下。
# 地形决定哪些象限用暗色，波纹帧仍由同一个水面时钟决定。
static func water_shadow_mask(shore: int) -> int:
	if (shore >= VILLAGE_BRIDGE_N and shore < CAVE_RIM) or (shore >= VILLAGE_RIM and shore < RUINS_RIM):
		return shore & 15
	if shore >= WORLD_RIM:
		return 0
	if shore >= CITY_BANK and shore < 256:
		return (3 if shore & CAST_NORTH else 0) | (5 if shore & CAST_WEST else 0)
	if shore == BRIDGE_SHADOW or shore == BRIDGE_SHADOW + 1:
		return 5 if shore == BRIDGE_SHADOW else 7
	if shore >= PALACE_RIM and shore < PALACE_MOAT:
		return [0, 12, 12, 0, 10, 0, 0, 8, 5][shore - PALACE_RIM]
	if shore >= PALACE_MOAT and shore < PALACE_REAR:
		return 12
	if shore >= PALACE_REAR and shore < ISLAND_CORNER:
		return 3 if shore >= PALACE_REAR + 3 else 0
	if shore in [ISLAND_CORNER, ISLAND_STREET]:
		return 4
	if shore in [ISLAND_CORNER + 1, ISLAND_STREET + 1]:
		return 1
	return (3 if shore & 1 else 0) | (5 if shore & 8 else 0)


static func shore_coords(mask: int) -> Vector2i:
	if mask == ISLAND_STREET or mask == ISLAND_STREET + 1:
		return Vector2i(2 if mask == ISLAND_STREET else 6, 0)
	if mask >= VILLAGE_BRIDGE_N and mask < CAVE_RIM:
		return Vector2i(0, mask >> 4)
	if mask >= CITY_BANK and mask < 256:
		return Vector2i(mask & 15, SNOW_RIM >> 4 if mask & SNOW_BANK else 0)
	return Vector2i(mask & 15, mask >> 4)


# $F523 calls $DD67 every16 frames; DD67 rotates original rows in8 phases.
static func water_phase(frame: int) -> int:
	return (frame / 16) & 7

# 水面图集为 64×224。横向 8 帧，每种地形纵向 4 行。
static func water_source_x(phase: int) -> int:
	return (phase & 7) * 8

static func water_source_y(category: int, row: int) -> int:
	return (category * 4 + (row & 3)) * 8
