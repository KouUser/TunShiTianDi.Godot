class_name LuoyangRuins
extends RefCounted
## 城外可行走的焦土与出城格共用同一幅地面。坐标使用 TileMapLayer 的连续行。
const PLACE := 0x71
const ORIGIN := Vector2i(478, 195)
const NORTH_WALL := 210
const TRAIL := [
	"          L==r=r==R",
	"          b.,...,.b",
	"          b.......b",
	"          b.,.....,",
	"          r=.....,r",
	"           ......",
	"          .......",
	"          .......",
	"         ........",
	"       .........",
	"      ..........",
	"     ..........",
	"    ..........",
	" ............",
]
const TILES := {
	".": 0x82, ",": 0x99, # 焦土、倒木
	"L": 0x3f, "=": 0x38, "R": 0x5f, "b": 0x53, "r": 0x52, # 残墙
}


static func block_at(cell: Vector2i) -> int:
	var pos := cell - ORIGIN
	if pos.y < 0 or pos.y >= TRAIL.size() or pos.x < 0 or pos.x >= TRAIL[pos.y].length():
		return -1
	return TILES.get(TRAIL[pos.y][pos.x], -1)


## 北门外一行借给城墙立面。只让门洞通行，保留原来的画面，路两旁不触发出城。
static func exit_behavior(x: int, encoded_y: int) -> int:
	var y := ViewportRules.encoded_tile_y_to_continuous_tile_y(encoded_y)
	if x == ORIGIN.x + 1 and y == NORTH_WALL - 1:
		return 0
	if x > ORIGIN.x + 1 and x <= ORIGIN.x + TRAIL[0].length() and y >= ORIGIN.y - 1 and y < NORTH_WALL:
		return 0x14
	return 0x0f
