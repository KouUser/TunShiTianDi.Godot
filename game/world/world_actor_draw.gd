extends RefCounted
class_name WorldActorDraw

var id: int = 0
var direction: int = 0
var animation: int = 0
var x: int = 0
var y: int = 0
## 精灵使用原始世界坐标，x、y 仅用于窗口遮挡和单独捕获人物层。
var world_position := Vector2.ZERO
var opacity := 1.0
var bed: bool = false
var under_quilt := false
var flip_x = null
