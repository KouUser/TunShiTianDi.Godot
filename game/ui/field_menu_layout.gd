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
	get:
		var area := rect(SIDEBAR_LEFT, 450, SIDEBAR_WIDTH, COMMAND_HEIGHT)
		if inventory_body.has_area():
			area.position.y = inventory_body.position.y
			var height := inventory_details.end.y - area.position.y - pixels(COLUMN_GAP)
			area.size.y = roundi(height * 7.0 / 11.0)
		return area

var resources: Rect2i:
	get:
		var area := rect(SIDEBAR_LEFT, 450 - COMMAND_HEIGHT - COLUMN_GAP,
				SIDEBAR_WIDTH, 900 - COMMAND_HEIGHT - COLUMN_GAP)
		if inventory_body.has_area():
			area.position.y = commands.end.y + pixels(COLUMN_GAP)
			area.end.y = inventory_details.end.y
		return area


var skill_details: Rect2i:
	get:
		var area := overview
		var height := 2 * pixels(100)
		return Rect2i(area.position.x, area.end.y - height, area.size.x, height)


var skill_list: Rect2i:
	get: return overview.grow_individual(0, 0, 0, -skill_details.size.y - pixels(COLUMN_GAP))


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
	get:
		var area := inventory_body if inventory_body.has_area() else overview
		area.end.x = inventory.position.x - (pixels(COLUMN_GAP) if inventory_body.has_area() else 0)
		return area

var inventory: Rect2i:
	get:
		var area := inventory_body if inventory_body.has_area() else overview
		return Rect2i(area.get_center().x, area.position.y, (area.size.x + 1) >> 1, area.size.y)


var gear_officer: Rect2i
var gear_face: Rect2i
var spare_gear: Rect2i
var worn_gear: Rect2i
var gear_stats: Rect2i
var inventory_body: Rect2i
var inventory_details: Rect2i


## 物品和装备页共用单行说明框。按头像和列表行高确定总高度，右栏随之居中。
func fit_inventory() -> void:
	var area := overview
	var gap := pixels(COLUMN_GAP)
	var spare_width := maxi(56, pixels(318))
	var worn_width := maxi(68, pixels(360))
	var profile_width := area.size.x - spare_width - gap - worn_width
	# 保持原头像上限，留出五位兵力和军师星号的空间。小窗改为上下排。
	var face_size := mini(pixels(254), profile_width - pixels(104) - 46)
	if face_size < 38 or profile_width < 102:
		face_size = pixels(168)
	var top := maxi(66, face_size + 2 * pixels(42))
	var stats := maxi(30, pixels(166))
	var footer := maxi(16, pixels(88))
	var y := area.get_center().y - ((top + stats + footer + 2 * gap) >> 1)
	gear_officer = Rect2i(area.position.x, y, profile_width + worn_width, top)
	worn_gear = Rect2i(gear_officer.end.x - worn_width, y, worn_width, top)
	spare_gear = Rect2i(area.end.x - spare_width, y, spare_width, top)
	gear_stats = Rect2i(area.position.x, y + top + gap, area.size.x, stats)
	inventory_body = Rect2i(area.position.x, y, area.size.x, gear_stats.end.y - y)
	inventory_details = Rect2i(area.position.x, inventory_body.end.y + gap, area.size.x, footer)
	var inset := pixels(34) if face_size < 38 else (top - face_size) >> 1
	gear_face = Rect2i(area.position.x + inset, y + inset, face_size, face_size)
