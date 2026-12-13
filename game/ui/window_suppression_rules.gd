## 窗口期角色隐藏（Fixed CC4A/CC79：窗口 16px 网格锚点比较，置位 bit10；
## 不是 sprite 矩形求交）。
##
##   负差值 wrap 行为相同。
##   （column/row 经 &255 恒 ≥0；width/height 为窗口像素尺寸，ROM 常量恒正，
##   若未来出现负值需复核，现无此路径）。
## - 无 out/ref、无集合、无静态状态。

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
