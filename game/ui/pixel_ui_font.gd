class_name PixelUiFont
extends RefCounted
## 字形只在设计字号下栅格化。每个点和场景原像素共用倍率与取整基准。

const SMALL: FontFile = preload("res://assets/ui/pixel/grid_8.otf")
const MEDIUM: FontFile = preload("res://assets/ui/pixel/grid_10.otf")
const LARGE: FontFile = preload("res://assets/ui/pixel/grid_12.otf")


static func grid_size(height: float) -> int:
	if height >= 11.0:
		return 12
	return 10 if height >= 9.0 else 8


## 每个全角字占用的逻辑宽度。与 HudSection 的实际字号取整一致。
static func full_width(points: int) -> float:
	var view := GameDisplay.render_size()
	var ratio := GameDisplay.frame_rect(view.x, view.y).size.y / GameDisplay.LOGICAL_HEIGHT
	var dot := GameDisplay.art_scale(ratio)
	return grid_size(roundi(points * ratio) / dot) * dot / ratio


static func font_for(grid: int) -> FontFile:
	match grid:
		12: return LARGE
		10: return MEDIUM
	return SMALL


## bounds 是逻辑坐标。正常 UI 与战斗读数的父节点均以窗口像素为单位。
static func layout(node: Label, caption: String, bounds: Rect2, ratio: float,
		requested_px: float, align: Vector2) -> void:
	var dot := GameDisplay.art_scale(ratio)
	var box := Rect2(bounds.position * ratio, bounds.size * ratio)
	var grid := grid_size(requested_px / dot)
	var font := font_for(grid)
	var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, grid).x
	while grid > 8 and width * dot > box.size.x + 0.01:
		grid -= 2
		font = font_for(grid)
		width = font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, grid).x

	# 以场景中心为原点对齐整格，避免居中、右对齐或窗口变宽时产生半格偏移。
	var center: Vector2 = Vector2(GameDisplay.render_size()) * 0.5 - node.get_parent().global_position
	var extent := Vector2(width, grid)
	var origin := box.position + (box.size - extent * dot) * align
	UiSkin.apply_label_font(node, font, grid)
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	node.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	node.scale = Vector2.ONE * dot
	node.position = center + ((origin - center) / dot).round() * dot
	node.size = extent.max(box.size / dot)
	node.text = caption


static func restore(node: Label) -> void:
	if node.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
		return
	if node.get_theme_font(&"font") not in [SMALL, MEDIUM, LARGE]:
		return
	node.scale = Vector2.ONE
	node.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
	node.remove_theme_font_override(&"font")
