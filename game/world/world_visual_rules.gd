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


static func ridge_coords(block: int, mask: int) -> Vector2i:
	var snow := block == 0x55 or block == 0x67
	var cave := block == 0x07 or block == 0x67
	return Vector2i(mask, int(snow) + 2 * int(cave))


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
const SHORE_ATLAS := "res://assets/tilesets/fc2/town_banks.png"
const SHADOW_WATER := "res://assets/tilesets/fc2/water_shadows.png"


const CITY_RIM := 16
const BRIDGE_SHADOW := 32
const PALACE_RIM := 48
const PALACE_REAR := 64
const ISLAND_CORNER := 70
# 邪马台村的水块按暗水所在的 8×8 象限索引。桥栏与暗水分开选取。
const VILLAGE_WATER := {0: "63", 1: "81", 3: "64", 4: "8f", 5: "97", 7: "80"}
const VILLAGE_BRIDGE_N := 256
const VILLAGE_BRIDGE_S := 272
# 城里一格水可以同时接土台和草岸。岸线、桥影和雪面分别选择，避免雪岸丢掉桥影。
const CITY_BANK := 0x80
const SNOW_BANK := 0x40
const CAST_NORTH := 0x10
const CAST_WEST := 0x20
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


static func shore_mask(cells: PackedByteArray, i: int, width: int, town: int = -1) -> int:
	var bits := 0
	if cells[i] == CAVE_WATER:
		var rim := CAVE_RIM
		for side in 4:
			var offset := -width if side == 0 else (width if side == 2 else (1 if side == 1 else -1))
			var land := cells[i + offset]
			if land != CAVE_WATER:
				bits |= 1 << side
				if land in [0xd6, 0xd7, 0xd8]:
					rim = EARTH_RIM
		return rim + bits if bits else 0
	if cells[i - width] not in TOWN_CHANNEL:
		bits |= 1
	if cells[i + 1] not in TOWN_CHANNEL:
		bits |= 2
	if cells[i + width] not in TOWN_CHANNEL:
		bits |= 4
	if cells[i - 1] not in TOWN_CHANNEL:
		bits |= 8
	if town == 127:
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
		if town in [90, 93, 96, 126]:
			# 侧岸倒影从东北角的下半格起，拐到东南角时只留四分之一格。
			var tip := 0x74 if town == 96 else 0x2f
			var end := 0x77 if town == 96 else 0x2f
			if cells[i - 1] == tip and cells[i - width - 1] == 0x40 and cells[i - width] == 0x40:
				return ISLAND_CORNER
			if cells[i - width - 1] == end and cells[i - 1] == 0x40 and cells[i - width] == 0x40:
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
			if has_city_bank(cells[i + width], town):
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
	if shore >= PALACE_RIM and shore < PALACE_RIM + 9:
		return [0, 12, 12, 0, 10, 0, 0, 8, 5][shore - PALACE_RIM]
	if shore >= PALACE_REAR and shore < ISLAND_CORNER:
		return 3 if shore >= PALACE_REAR + 3 else 0
	if shore == ISLAND_CORNER or shore == ISLAND_CORNER + 1:
		return 4 if shore == ISLAND_CORNER else 1
	return (3 if shore & 1 else 0) | (5 if shore & 8 else 0)


# 邪马台村 63 和洞窟的水纹相对城内错开半格，明水、暗水必须同时换行。
static func shadow_row(category: int, quadrant: int, village := false) -> int:
	return quadrant ^ 2 if village or category in [1, 2] else quadrant


static func shore_coords(mask: int) -> Vector2i:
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
