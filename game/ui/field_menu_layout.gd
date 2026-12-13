class_name FieldMenuLayout
extends RefCounted
## 把菜单设计稿中的位置换算为逻辑像素，左右边缘分别取整，防止相邻控件出现缝隙。

var scale: float = 1.0


func _init(screen) -> void:
	var reference: float = float(GameDisplay.LOGICAL_HEIGHT) / 1080.0
	var aspect: float = float(screen.canvas_width) / (1920.0 * reference)
	scale = minf(reference * pow(aspect, 0.8), (float(screen.canvas_width) / 2.0 - 4.0) / 868.0)


func pixels(size: float) -> int:
	return maxi(1, roundi(size * scale))


## （left/top 为设计空间左上角；y 轴向上）。
func rect(left: float, top: float, width: float, height: float) -> Rect2i:
	@warning_ignore("integer_division")
	var half_width: int = GameDisplay.LOGICAL_WIDTH / 2
	@warning_ignore("integer_division")
	var half_height: int = GameDisplay.LOGICAL_HEIGHT / 2
	var x: int = half_width + roundi(left * scale)
	var y: int = half_height - roundi(top * scale)
	var right: int = half_width + roundi((left + width) * scale)
	var bottom: int = half_height - roundi((top - height) * scale)
	return Rect2i(x, y, right - x, bottom - y)


func centered(x: float, y: float, width: float, height: float) -> Rect2i:
	return rect(x - width / 2.0, y + height / 2.0, width, height)


var overview: Rect2i:
	get: return centered(-160.0, 0.0, 1300.0, 900.0)


# 右栏和左侧面板上下对齐，两个方向的框间距相同。
const COLUMN_GAP := 24.0
const SIDEBAR_LEFT := 490.0 + COLUMN_GAP
const SIDEBAR_WIDTH := 810.0 - SIDEBAR_LEFT
const COMMAND_HEIGHT := 560.0

var commands: Rect2i:
	get: return rect(SIDEBAR_LEFT, 450, SIDEBAR_WIDTH, COMMAND_HEIGHT)

var resources: Rect2i:
	get: return rect(SIDEBAR_LEFT, 450 - COMMAND_HEIGHT - COLUMN_GAP,
			SIDEBAR_WIDTH, 900 - COMMAND_HEIGHT - COLUMN_GAP)


# 从同一矩形划分行，首尾边界保持对称，避免行距取整后余量堆在最后一行。
static func row(bounds: Rect2i, index: int, count: int, max_height: int = 0) -> Rect2i:
	# 条目较少时限制行距，让整组条目在窗口内居中。
	if max_height > 0 and count * max_height < bounds.size.y:
		bounds.position.y += (bounds.size.y - count * max_height) >> 1
		bounds.size.y = count * max_height
	var step := float(bounds.size.y) / count
	var top := roundi(index * step)
	return Rect2i(bounds.position.x, bounds.position.y + top, bounds.size.x,
			roundi((index + 1) * step) - top)


var submenu: Rect2i:
	get: return centered(320.0, 310.0, 260.0, 200.0)

var roster: Rect2i:
	get: return rect(-690.0, 125.0, 786.3, 530.0)

var equipment: Rect2i:
	get: return rect(-810.0, 450.0, 650.0, 900.0)

var inventory: Rect2i:
	get: return rect(-160.0, 450.0, 650.0, 900.0)
