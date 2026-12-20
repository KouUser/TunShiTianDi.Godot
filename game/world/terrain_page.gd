class_name TerrainPage
extends Resource
## 拼接底图覆盖的连续格坐标。保留烘焙时的地块，供关卡编辑与剧情变体比较。

@export_file("*.png") var image_path: String
@export var bounds: Rect2i
@export_storage var baked: PackedByteArray


# 这几张营帐的帘顶原本就在页面首行，向上借一格帐外土地给帘影。
const TENT_ROOMS := [76, 77, 78, 79, 80, 107, 114, 115, 116, 118, 119, 122]


# 墙顶和墙脚占用额外的画面空间，不参与寻路、传送和编辑格坐标。
static func wall_margin(place: int, category: int) -> int:
	if TimeRiftMap.SITE_NAMES.has(place):
		return 0 # 二代原图已包含墙顶和墙脚。
	if category in [3, 6] or (category == 4 and place in TENT_ROOMS):
		return 1
	if category == 5 and place != 127:
		return 1
	# 同图集内的密道和废墟没有封闭的外墙。
	return 1 if category == 1 and place not in [17, 34] else 0


# 城南墙脚之外要多一行承接阴影。仅增加画面，不能让补景盖回这一行。
static func foot_margin(place: int, category: int) -> int:
	if TimeRiftMap.SITE_NAMES.has(place):
		return 0
	return wall_margin(place, category) + int(category == 5 and place != 127)


func block_at(cell: Vector2i) -> int:
	var local := cell - bounds.position
	return baked[local.y * bounds.size.x + local.x]


static func margin_block(place: int, category: int) -> int:
	if category == 4:
		return MapSceneryRules.PASS_SOIL
	if category == 6:
		return 0x5d
	if category == 5:
		if place == 127:
			return MapSceneryRules.VILLAGE_EARTH
		return MapSceneryRules.TOWN_SNOW if place in MapSceneryRules.SNOW_TOWNS else MapSceneryRules.TOWN_GRASS
	return 0
