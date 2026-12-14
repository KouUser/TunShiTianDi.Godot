class_name HdLighting
extends Node
## 只在切换区域时选择环境光。灯的位置固定在实际的烛台、火把和窗洞上。

enum Mood { DAY, HOME, CAVERN, COURT, CELL, TENT, RUIN }
const FIRE := Color(1.0, 0.54, 0.17)
const WINDOW := Color(0.47, 0.76, 1.0)

var mood := Mood.DAY
var _used := 0
var _base: Vector2
var _sources := PackedVector4Array()
var _colors := PackedVector3Array()


func configure(layout: PlaceTerrain, base: Vector2, area: Rect2i, blocks: Dictionary[Vector2i, int],
		material: ShaderMaterial) -> void:
	_sources.resize(16)
	_colors.resize(16)
	_base = base
	_used = 0
	mood = Mood.DAY
	var page := _current_page(layout, area)
	if layout.place_id == 17 or layout.category == 2:
		mood = Mood.CAVERN
		for tile in _torch_cells(page):
			if blocks.get(tile, 0) in HdTerrain.CAVE_FLOOR:
				_lamp(tile, FIRE, 3.9, 4.6)
	elif layout.category == 1:
		mood = Mood.HOME
		# 室内地板反射窗外的日光，桌案旁加一束暖光。
		for tile in blocks:
			if blocks[tile] in [0x0a, 0x22]:
				_lamp(tile, Color(1, 0.70, 0.34), 2.2, 4.4)
	elif layout.category == 3:
		if page != layout.pages[0]:
			mood = Mood.CELL
			var first := page.baked.find(0x39)
			if first >= 0:
				var window := page.bounds.position + Vector2i(3, first / page.bounds.size.x - 1)
				_lamp(window, WINDOW, 3.5, 4.0)
				_lamp(window + Vector2i(4, 0), WINDOW, 3.5, 4.0)
		else:
			mood = Mood.COURT
			for tile in blocks:
				if HdTerrain.is_brazier(tile, blocks):
					_lamp(tile, FIRE, 2.6, 4.3)
	elif layout.category == 4 and layout.place_id in TerrainPage.TENT_ROOMS:
		mood = Mood.TENT
		for tile in blocks:
			if blocks[tile] in [0x1e, 0x64]:
				_lamp(tile, FIRE, 2.8, 5.0)
	elif layout.category == 6:
		mood = Mood.RUIN
	material.set_shader_parameter("mood", mood)
	var tint: Color = [Color(1, 0.898, 0.743), Color(1, 0.79, 0.62), Color(0.57, 0.73, 1),
		Color(1, 0.85, 0.75), Color(0.45, 0.60, 0.82), Color(1, 0.72, 0.50), Color(1, 0.69, 0.50)][mood]
	var energy: float = [1.29, 0.99, 0.44, 1.06, 0.50, 0.96, 1.15][mood]
	var shade: float = [0.82, 0.42, 0.52, 0.46, 0.40, 0.50, 0.76][mood]
	var linear := tint.srgb_to_linear()
	material.set_shader_parameter("sunlight", Vector3(linear.r, linear.g, linear.b) * energy)
	material.set_shader_parameter("shadow_opacity", shade)
	material.set_shader_parameter("lamp_count", _used)
	if _used > 0:
		material.set_shader_parameter("lamps", _sources)
		material.set_shader_parameter("lamp_colors", _colors)


func _current_page(layout: PlaceTerrain, area: Rect2i) -> TerrainPage:
	for page in layout.pages:
		if page.bounds.has_point(area.get_center()):
			return page
	return layout.pages[0]


func _lamp(tile: Vector2i, tint: Color, energy: float, radius: float) -> void:
	if _used >= _sources.size():
		return
	var pos := Vector2(tile) - _base + Vector2(0.5, 0.44)
	var linear := tint.srgb_to_linear()
	_sources[_used] = Vector4(pos.x, pos.y, energy, radius)
	_colors[_used] = Vector3(linear.r, linear.g, linear.b)
	_used += 1


## 和地图烘焙共用同一套火把定位规则，避开窄道、箱子和梯口。
static func _torch_cells(page: TerrainPage) -> Array[Vector2i]:
	if page.has_meta(&"torch_cells"):
		return page.get_meta(&"torch_cells")
	var cells := torch_positions(page.baked, page.bounds.size)
	for i in cells.size():
		cells[i] += page.bounds.position
	page.set_meta(&"torch_cells", cells)
	return cells


static func torch_positions(ids: PackedByteArray, size: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var w := size.x
	for y in range(1, size.y - 2):
		var x := 0
		while x < w:
			if ids[y * w + x] not in HdTerrain.CAVE_FLOOR:
				x += 1
				continue
			var start := x
			while x < w and ids[y * w + x] in HdTerrain.CAVE_FLOOR:
				x += 1
			for col in range(start + 2, x - 2, 8):
				var i := y * w + col
				var clear := ids[i + 2 * w] in HdTerrain.CAVE_FLOOR
				for dx in range(-1, 2):
					clear = clear and ids[i - w + dx] in HdTerrain.CAVE_STONE \
						and ids[i + w + dx] in HdTerrain.CAVE_FLOOR
				if clear:
					result.append(Vector2i(col, y))
	return result
