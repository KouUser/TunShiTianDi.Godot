class_name PlaceTerrain
extends TileMapLayer
## 用地图画笔编辑本地点的图块。相同底图上的门、宝箱和剧情变化由游戏状态控制。
## 地图使用连续 Y，编辑器中的 (0, 0) 对应 origin_cell。

@export_range(0, 127) var place_id: int
@export_range(0, 6) var category: int
@export var origin_cell: Vector2i
@export var pages: Array[TerrainPage] = []

## 城镇立面由整页的图块决定。快照与实时画面可读同一份，编辑时整份失效。
var building_heights: Dictionary[Vector2i, Image] = {}


func _init() -> void:
	# 通行和出入口由格子行为判定。精简版引擎未包含 NavigationServer2D 后端。
	navigation_enabled = false
	changed.connect(_invalidate_heights)


func _invalidate_heights() -> void:
	building_heights = {}


static func scene_path(place: int) -> String:
	return "res://assets/maps/place_%03d.tscn" % place


func _ready() -> void:
	if get_tree().current_scene == self:
		# F6 单独预览整张地图，编辑器和游戏都采用最近邻采样。
		var rect := get_used_rect()
		var size_px := Vector2(rect.size * tile_set.tile_size)
		if size_px.x > 0 and size_px.y > 0:
			var ratio := get_viewport_rect().size / size_px
			scale = Vector2.ONE * minf(ratio.x, ratio.y)
			position = (get_viewport_rect().size - size_px * scale) * 0.5 - Vector2(rect.position * tile_set.tile_size) * scale


## 正在游戏中改变一格后立即通知可见地形和水面刷新。负数表示恢复底图。
func paint_block(cell: Vector2i, block: int) -> void:
	var local := cell - origin_cell
	if block < 0:
		erase_cell(local)
	else:
		var source := WorldScene.LOUSANG_MAP_SOURCE if place_id == PlaceMap.LOU_SANG_PLACE else category
		set_cell(local, source, Vector2i(block & 15, block >> 4))
	changed.emit()


func painted_block(cell: Vector2i) -> int:
	var coords := get_cell_atlas_coords(cell - origin_cell)
	if coords == Vector2i(-1, -1):
		return -1
	return coords.x + coords.y * 16


func edited_block(cell: Vector2i) -> int:
	var block := painted_block(cell)
	# 地牢回程梯原来藏在黑边。开锁时左门框 28 也变成 27，二者都是实墙，
	# 保留整图中的墙面，只有栅门 F4 随剧情变成可通行的 A8。
	if category == 3:
		if pages.size() == 1 or cell.x < pages.back().bounds.position.x:
			return maxi(0, block)
		if block in [0x03, 0x28]:
			return block
	# 店内陈设、草庐卧榻与长沙门洞已按整图摆放。室外黑格要保留原来的回城行为。
	if block > 0 and place_id in [1, 25, 101]:
		return block
	if block < 0:
		return -1
	for page in pages:
		if page.bounds.has_point(cell):
			return -1 if block == page.block_at(cell) else block
	return block
