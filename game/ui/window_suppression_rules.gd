## 按 16 像素网格比较角色锚点与窗口范围，决定角色隐藏标志（CC4A、CC79）。
class_name WindowSuppressionRules
extends RefCounted

## Fixed CC4A/CC79: compare actor anchors on the window's16px
## grid, set bit10. This is not sprite-rectangle intersection.


static func suppresses(screen_x: int, screen_y: int, window_x: int, window_y: int,
		width: int, height: int, place: int) -> bool:
	var column: int = (screen_x - window_x) & 255
	var row: int = ((screen_y - 1) - (window_y - 2 + (1 if place == 0 else 0))) & 255
	return (column & 15) == 0 and column / 16 < width / 16 \
		and (row & 15) == 0 and row / 16 < height / 16
