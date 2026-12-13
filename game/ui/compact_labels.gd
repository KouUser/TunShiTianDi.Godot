extends RefCounted
class_name CompactLabels

const STATISTICS_SP_X: int = 80
const STATISTICS_SP_Y: int = 112
const STATISTICS_SOLDIER_X: int = 80
const STATISTICS_SOLDIER_Y: int = 128
const STATUS_SP_X: int = 184
const STATUS_SP_Y: int = 160
const STATUS_MSP_X: int = 184
const STATUS_MSP_Y: int = 176
const SP_WIDTH: int = 16
const MSP_WIDTH: int = 24
const HEIGHT: int = 8

const M: Array = [0x00, 0x42, 0x66, 0x5A, 0x42, 0x42, 0x42, 0x42]
const S: Array = [0x00, 0x1C, 0x22, 0x20, 0x1C, 0x02, 0x22, 0x1C]
const P: Array = [0x00, 0x3C, 0x22, 0x22, 0x22, 0x3C, 0x20, 0x20]
const SOLDIER: Array = [0x08, 0x10, 0x7E, 0x24, 0x24, 0xFF, 0x24, 0x42]


static func draw_sp(screen, x: int, y: int, tint: Variant = null) -> void:
	draw_glyph(screen, 0xF6, x, y, tint)
	draw_glyph(screen, 0xF7, x + 8, y, tint)


static func draw_sp_in_border(screen, art, x: int, y: int, width: int, points: int) -> void:
	var value := str(points)
	var label_width: int = SP_WIDTH + 8 + int(art.measure(value))
	@warning_ignore("integer_division")
	var label_x := x + (width - label_width) / 2
	screen.fill(label_x - 4, y - 3, label_width + 8, HEIGHT, Color8(0, 0, 0, 255))
	draw_sp(screen, label_x, y - 3)
	art.number(screen, value, label_x + SP_WIDTH + 8, y - 3, Color8(248, 248, 248, 255))


static func draw_msp(screen, x: int, y: int, tint: Variant = null) -> void:
	draw_glyph(screen, 0xF5, x, y, tint)
	draw_sp(screen, x + 8, y, tint)


static func draw_soldier(screen, x: int, y: int, tint: Variant = null) -> void:
	draw_glyph(screen, 0x7F, x, y, tint)


static func draw_glyph(screen, encoded_tile: int, x: int, y: int, tint: Variant = null) -> void:
	if screen == null:
		push_error("ArgumentNullException: screen")
		return
	var color: Color = tint if tint != null else Color8(248, 248, 248, 255)
	var text := ""
	match encoded_tile:
		0xF5: text = "M"
		0xF6: text = "S"
		0xF7: text = "P"
		0x7F: text = "兵"
		_:
			push_error("ArgumentOutOfRangeException: encodedTile")
			return
	screen.draw_text(text, x, y - 1, 8, 10, UiSkin.COMPACT_SIZE, color)


## A copy of the original NES two-plane 16-byte pattern.
static func chr_pattern(encoded_tile: int) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(16)
	var rows = CompactLabels.rows(encoded_tile)
	if rows == null:
		return PackedByteArray()
	for i in 8:
		result[i] = rows[i] & 0xFF
	return result


static func rows(tile: int):
	match tile:
		0xF5: return M
		0xF6: return S
		0xF7: return P
		0x7F: return SOLDIER
		_:
			push_error("ArgumentOutOfRangeException: tile")
			return null
