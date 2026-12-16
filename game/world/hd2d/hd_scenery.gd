class_name HdScenery
extends RefCounted
## 地表拆成高度沿南北方向变化的条带，由 CanvasTerrain 写进可见区域的高度图。

enum Surface {
	GROUND, LEAVES, ROOF, WALL, BRIDGE, RIDGE, STONE, FURNITURE, CANVAS, PILLAR,
	RAMPART, HALL_PROP, CHEST, CITY_WALL, WALL_WALK, HALL_SCREEN,
}
var paint_strip: Callable


## 多片组成同一物件时，显式传入共同的底边（格坐标）。连续山林、路面和纵向墙顶沿地形投影。
func strip(kind: Surface, rect: Rect2, north: float, south: float, foot_y := -1.0) -> void:
	paint_strip.call(kind, rect, north, south, foot_y)
