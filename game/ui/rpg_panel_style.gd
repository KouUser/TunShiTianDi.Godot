extends RefCounted
class_name RpgPanelStyle

static var surface: Color = Color8(29, 30, 28, 234)
static var rim: Color = Color8(199, 194, 176, 255)
static var lower_rim: Color = Color8(119, 116, 103, 255)
static var accent: Color = Color8(235, 203, 134, 255)
static var selection: Color = Color8(71, 61, 42, 255)

static func frame(screen, x: int, y: int, width: int, height: int, padding: int = 0) -> void:
	screen.window_backdrop(x - padding, y - padding, width + 2 * padding, height + 2 * padding)
	screen.fill(x + 1, y, width - 2, 1, rim)
	screen.fill(x, y + 1, 1, height - 2, rim)
	screen.fill(x + width - 1, y + 1, 1, height - 2, lower_rim)
	screen.fill(x + 1, y + height - 1, width - 2, 1, lower_rim)

static func focus(screen, x: int, y: int, width: int, height: int) -> void:
	screen.fill(x, y, width, height, selection)
	screen.fill(x, y + 2, 1, height - 4, accent)
