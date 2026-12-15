@tool
class_name TouchOrnament
extends Control
## 只画薄金边、如意云头和回纹。盘面留空，按键和触摸区域分开缩放。

@export var direction_pad := false:
	set(value):
		direction_pad = value
		queue_redraw()

const INK := Color(0.075, 0.05, 0.035, 0.40)
const GOLD := Color(1.0, 0.85, 0.55, 0.62)
const FINE := Color(1.0, 0.85, 0.55, 0.44)
const RADIUS := 174.0
const GAP := PI / 10.0


func _draw() -> void:
	var count := 4 if direction_pad else 2
	var step := TAU / count
	var origin := size * 0.5
	var scale_factor := size.x / 400.0
	var width := 3.4 if direction_pad else 6.5
	for i in count:
		var angle := i * step + (PI * 0.25 if direction_pad else 0.0)
		draw_set_transform(origin, angle, Vector2.ONE * scale_factor)
		var start := -PI * 0.5 + GAP
		var end := -PI * 0.5 + step - GAP
		draw_arc(Vector2.ZERO, RADIUS, start, end, 44, INK, width * 2.15, true)
		draw_arc(Vector2.ZERO, RADIUS, start, end, 44, GOLD, width, true)
		draw_arc(Vector2.ZERO, RADIUS - 11, start + 0.025, end - 0.025, 44, FINE, width * 0.58, true)
		_cloud(width)
		if direction_pad:
			draw_set_transform(origin, angle + step * 0.5, Vector2.ONE * scale_factor)
			_fret()
	draw_set_transform(Vector2.ZERO)


func _stroke(line: PackedVector2Array, width: float) -> void:
	draw_polyline(line, INK, width * 2.0, true)
	draw_polyline(line, GOLD, width, true)


## 对称卷云，云尾与外圈相接。
func _cloud(width: float) -> void:
	for side in [-1.0, 1.0]:
		var line := PackedVector2Array([Vector2(0, -191)])
		_curve(line, Vector2(17, -191), Vector2(20, -174), Vector2(12, -165))
		_curve(line, Vector2(10, -150), Vector2(34, -146), Vector2(35, -160))
		_curve(line, Vector2(36, -170), Vector2(20, -171), Vector2(24, -161))
		var tail := PackedVector2Array([Vector2(16, -178)])
		_curve(tail, Vector2(42, -191), Vector2(40, -165), Vector2(54, -165.5))
		for points in [line, tail]:
			for k in points.size():
				points[k].x *= side
			_stroke(points, width)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -182), Vector2(6, -174),
			Vector2(0, -164), Vector2(-6, -174)]), GOLD)


static func _curve(line: PackedVector2Array, a: Vector2, b: Vector2, end: Vector2) -> void:
	var start := line[-1]
	for n in range(1, 11):
		line.append(start.bezier_interpolate(a, b, end, n / 10.0))


func _fret() -> void:
	_stroke(PackedVector2Array([Vector2(-35, -160), Vector2(-35, -150), Vector2(-14, -150),
			Vector2(-14, -164), Vector2(-26, -164), Vector2(-26, -157)]), 3.0)
	_stroke(PackedVector2Array([Vector2(35, -160), Vector2(35, -150), Vector2(14, -150),
			Vector2(14, -164), Vector2(26, -164), Vector2(26, -157)]), 3.0)
	_stroke(PackedVector2Array([Vector2(0, -180), Vector2(9, -169), Vector2(0, -158),
			Vector2(-9, -169), Vector2(0, -180)]), 3.2)
