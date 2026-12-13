extends RefCounted
class_name PixelDrawCommand

## Godot 图集/解码纹理；null 表示纯色矩形或文本命令（原 Unity Texture2D 字段，
var texture: Texture2D = null
var border := 0
var text: String = ""
var text_font: Font = null
## TextAnchor 枚举值（int）。
var horizontal: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT
var vertical: VerticalAlignment = VERTICAL_ALIGNMENT_TOP
var scaled_sprite: bool = false
var sliced_sprite: bool = false
var font_size: int = 0
var frozen_text_owner: int = 0
## 所属窗口边界（值类型语义 → 独立实例）。
var window_bounds: Rect2i = Rect2i()
var covers_earlier_window: bool = false
var source_x: int = 0
var source_y: int = 0
var width: int = 0
var height: int = 0
var x: int = 0
var y: int = 0
var flip_x: bool = false
var transpose: bool = false
var color: Color = Color(0, 0, 0, 0)
var layer: String = ""

func clone() -> PixelDrawCommand:
	var c := PixelDrawCommand.new()
	c.texture = texture
	c.border = border
	c.text = text
	c.text_font = text_font
	c.horizontal = horizontal
	c.vertical = vertical
	c.scaled_sprite = scaled_sprite
	c.sliced_sprite = sliced_sprite
	c.font_size = font_size
	c.frozen_text_owner = frozen_text_owner
	c.window_bounds = window_bounds
	c.covers_earlier_window = covers_earlier_window
	c.source_x = source_x
	c.source_y = source_y
	c.width = width
	c.height = height
	c.x = x
	c.y = y
	c.flip_x = flip_x
	c.transpose = transpose
	c.color = color
	c.layer = layer
	return c
