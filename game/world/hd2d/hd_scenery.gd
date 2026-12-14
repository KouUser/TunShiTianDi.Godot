class_name HdScenery
extends RefCounted
## 地表拆成高度沿南北方向变化的条带，由 CanvasTerrain 写进可见区域的高度图。

enum Surface { GROUND, LEAVES, ROOF, WALL, BRIDGE, RIDGE, STONE, FURNITURE, CANVAS, PILLAR, RAMPART, HALL_PROP, CHEST }
var paint_strip: Callable


func strip(kind: Surface, rect: Rect2, north: float, south: float) -> void:
	paint_strip.call(kind, rect, north, south)
