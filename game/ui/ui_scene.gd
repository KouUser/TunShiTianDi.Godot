class_name UiScene
extends Node2D
## 文字、边框和图像直接更新各场景的 Control。所有控件使用同一逻辑坐标和字体。
## 保留窗口出现时间，子控件与所在窗口一起淡入，嵌套的遮挡区域保持不透明。

const HEIGHT := 240
const WINDOW_ENTRANCE := 0.16

@export_enum("Menu", "DialogueBox", "Shop", "Records", "OfficerSheet", "BattleHud", "EventWindows")
var preview_page := "Menu"

var canvas_width := 256
var center_offset_x := 0
var ratio := 1.0
var draw_layer := "Menu"
var active := false
var frozen := false
var battle_scene: BattleScene
var section: HudSection
var _time := 0.0
var _previous := {}
var _windows := {}
var _window_layers: Array[WindowLayer] = []
var _window_count := 0
var _fading := false
var _sections: Dictionary[StringName, HudSection] = {}
var _used: Array[HudSection] = []
var _last_used: Array[HudSection] = []
var _regions: Dictionary = {}
var _order := 0


## 同一窗口中的文字、图像和边框共用一份淡入进度。
class WindowLayer extends RefCounted:
	var bounds: Rect2i
	var content: Rect2i
	var layer: String
	var opacity: float


func _ready() -> void:
	for page in get_children():
		if page is HudSection:
			_sections[page.name] = page
			page.hide()
	if get_tree().current_scene == self:
		(get_node(preview_page) as HudSection).preview()


func set_native_active(value: bool) -> void:
	active = value
	visible = value


func begin(width: int, page: StringName, battle: BattleScene = null) -> void:
	canvas_width = width
	center_offset_x = (width - 256) >> 1
	var view := GameDisplay.render_size()
	var frame := GameDisplay.frame_rect(view.x, view.y)
	ratio = frame.size.y / HEIGHT
	position = Vector2((view.x - width * ratio) * 0.5, frame.position.y)
	battle_scene = battle
	if battle != null:
		battle.begin(position, ratio, width)
	_time = Time.get_ticks_msec() / 1000.0
	var spare := _previous
	_previous = _windows
	_windows = spare
	_windows.clear()
	_window_count = 0
	_fading = false
	_order = 0
	draw_layer = "Menu"
	use_section(page)


func use_section(page: StringName) -> void:
	section = _sections[page]
	# 同一帧可能从菜单切到对话框再切回来，不能重置已经使用的控件。
	if section not in _used:
		_used.append(section)
		section.begin(ratio)


func finish() -> void:
	for item in _last_used:
		if item not in _used:
			item.hide()
	for item in _used:
		item.finish()
	var spare := _last_used
	_last_used = _used
	_used = spare
	_used.clear()
	if battle_scene != null:
		battle_scene.finish()


func next_order() -> int:
	_order += 1
	return _order


func clear(_ink: Color) -> void:
	# 游戏的全屏底色由主场景的 Background 负责。
	draw_layer = "Menu"


func _register_window(bounds: Rect2i) -> void:
	if _window_count == _window_layers.size():
		_window_layers.append(WindowLayer.new())
	var window := _window_layers[_window_count]
	_window_count += 1
	_windows[bounds] = _previous.get(bounds, _time)
	window.bounds = bounds
	window.content = bounds.grow_side(SIDE_TOP, 4)
	window.layer = draw_layer
	window.opacity = _opacity(bounds)
	_fading = _fading or window.opacity < 1.0


func last_window_appearance(window: Rect2i) -> float:
	return _opacity(window)


func _opacity(bounds: Rect2i) -> float:
	if frozen or not _windows.has(bounds):
		return 1.0
	return smoothstep(0.0, WINDOW_ENTRANCE, _time - float(_windows[bounds]))


func _tint(color: Color, box: Rect2i) -> Color:
	if not _fading:
		return color
	for i in range(_window_count - 1, -1, -1):
		var window := _window_layers[i]
		if window.layer == draw_layer and window.content.encloses(box):
			color.a8 = roundi(color.a8 * window.opacity)
			break
	return color


func window_backdrop(x: int, y: int, width: int, height: int, surface = null) -> void:
	var ink: Color = surface if surface != null else RpgPanelStyle.surface
	var rect := Rect2i(x + center_offset_x, y, width, height)
	_register_window(rect)
	fill(x, y, width, height, ink)
	for i in _window_count - 1:
		var overlap := rect.intersection(_window_layers[i].bounds)
		if overlap.has_area():
			section.bind_fill(overlap, Color8(ink.r8, ink.g8, ink.b8), next_order())


func box(x: int, y: int, width: int, height: int) -> void:
	RpgPanelStyle.frame(self, x, y, width, height)


func fill(x: int, y: int, w: int, h: int, color: Color) -> void:
	var rect := Rect2i(x + center_offset_x, y, w, h)
	# 手机菜单只占中央安全区，后面的地图仍需整屏压暗。
	if GameDisplay.touch_enabled and rect == Rect2i(0, 0, canvas_width, HEIGHT):
		var backdrop := Rect2(-position / ratio, Vector2(GameDisplay.render_size()) / ratio)
		section.bind_fill(backdrop, _tint(color, rect), next_order())
		return
	var clip := rect.intersection(Rect2i(0, 0, canvas_width, HEIGHT))
	if not clip.has_area():
		return
	section.bind_fill(_art_bounds(clip), _tint(color, rect), next_order())


# 目标手势和动作色块与人物共用缩放中心。菜单、头像和文字保留界面尺寸。
func _art_bounds(rect: Rect2i) -> Rect2:
	var bounds := Rect2(rect)
	if battle_scene != null and draw_layer in BattleScene.SPRITE_LAYERS:
		bounds.position = battle_scene.art_position(bounds.position)
		bounds.size *= battle_scene.art_factor
	return bounds


func draw_text(text: String, x: int, y: int, w: int, h: int, points: int, ink: Color, right := false) -> void:
	draw_text_aligned(text, x, y, w, h, points, ink, null, HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT)


func draw_text_aligned(text: String, x: int, y: int, w: int, h: int, points: int,
		ink: Color, font: Font, horizontal: HorizontalAlignment, vertical: VerticalAlignment = VERTICAL_ALIGNMENT_TOP) -> void:
	var rect := Rect2i(x + center_offset_x, y, w, h)
	if text.strip_edges().is_empty() or not rect.intersects(Rect2i(0, 0, canvas_width, HEIGHT)):
		return
	if font == null:
		font = UiSkin.FONT
	section.bind_label(text, font, points, rect, horizontal, vertical, _tint(ink, rect), next_order())


func _region(texture: Texture2D, source: Rect2) -> Texture2D:
	if source == Rect2(Vector2.ZERO, texture.get_size()):
		return texture
	if not _regions.has(texture):
		_regions[texture] = {}
	var regions: Dictionary = _regions[texture]
	if not regions.has(source):
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = source
		regions[source] = atlas
	return regions[source]


func blit_ui_sprite(texture: Texture2D, border: int, bounds: Rect2i, tint: Color,
		window := false, flip_x := false) -> void:
	var rect := Rect2i(bounds.position + Vector2i(center_offset_x, 0), bounds.size)
	if not rect.has_area():
		return
	if window:
		_register_window(rect)
	var color := _tint(tint, rect)
	if border > 0:
		var margin := (border + 1) >> 1
		section.bind_panel(texture, rect, border, margin, color, next_order())
	else:
		section.bind_picture(texture, _art_bounds(rect), flip_x, color, next_order())


func blit(image: PixelImage, sx: int, sy: int, w: int, h: int, x: int, y: int,
		flip := false, tint = null, transpose := false) -> void:
	if image == null or w <= 0 or h <= 0:
		return
	var source := Rect2(sx, sy, w, h)
	var point := Vector2i(x + center_offset_x, y)
	var color: Color = tint if tint != null else Color.WHITE
	if battle_scene != null and battle_scene.accepts(draw_layer):
		battle_scene.place_sprite(draw_layer, image.source_texture, source, point, flip,
				transpose, color, next_order())
		return
	var rect := Rect2i(point, Vector2i(w, h))
	section.bind_picture(_region(image.source_texture, source), rect, flip, _tint(color, rect), next_order())
