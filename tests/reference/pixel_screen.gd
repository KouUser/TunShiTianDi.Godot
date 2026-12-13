extends RefCounted
class_name PixelScreen

const WIDTH: int = 256
const HEIGHT: int = 240
# Low6 bits are the NES colour. Original sidecars already use bit80
# for BG CHR1800..1FFF; keep a separate bit for visible sprite pixels.
const SPRITE_PIXEL_FLAG: int = 0x40

var canvas_width: int = WIDTH
var center_offset_x: int = 0
var pixels: Array[Color] = []
var upload: Array[Color] = []
var palette_indices: Array[int] = []
var frozen_text_owners = null
var frozen_text_labels: Array[PixelDrawCommand] = []
var capture_frozen_text: bool = false
var snapshot_window_appearance: Callable = Callable()
var commands: Array[PixelDrawCommand] = []
var windows: Array[WindowEntry] = []

# Native scene/UI views consume commands directly. Full software pixels
# are retained only for explicit oracle captures and frozen transitions.
var rasterize: bool = true
## 过渡像素面标志：ReplacePixels 置位、Clear 复位；视图据此走纹理通道（见
var pixel_face: bool = false
## 复用判据，由 game_transitions._CaptureVisualCore 维护（同键跳过重栅）。
var raster_cache_key: String = ""
## 最近一次 Clear 的颜色（快照光栅底色；RENDERCAP 面维持透明底不变）。
var clear_base_color: Color = Color8(0, 0, 0, 0)
var draw_layer: String = "Menu"
# 原 Unity `new Texture2D(...)` + Point/Clamp：RENDER-CAP 批由 CPU 光栅接管 ——
# 屏内呈现仍由 PixelScreenView 直接按命令绘制，不读该字段）。本工程
var texture: Texture2D = null
## RENDER-CAP：最近一次 RasterizeToImage 中 Font-bearing Text 命令的 bbox 清单
var text_placeholders: Array[Rect2i] = []

class WindowEntry:
	var bounds: Rect2i
	var layer: String
	func _init(bounds: Rect2i, layer: String) -> void:
		self.bounds = bounds
		self.layer = layer


## Color 按不可变约定使用（唯一原地改色点 ApplyBrightness 先 clone 再换槽，
static var _shared_zero_color32: Color = Color(0, 0, 0, 0)
static func new_color32_array(count: int) -> Array[Color]:
	var arr: Array[Color] = []
	arr.resize(count)
	arr.fill(_shared_zero_color32)
	return arr

func _init(canvas_width: int = WIDTH, center_coordinates: bool = false) -> void:
	self.canvas_width = maxi(WIDTH, canvas_width)
	center_offset_x = (self.canvas_width - WIDTH) / 2 if center_coordinates else 0
	pixels = new_color32_array(self.canvas_width * HEIGHT)
	upload = new_color32_array(self.canvas_width * HEIGHT)
	palette_indices = []
	palette_indices.resize(pixels.size())
	palette_indices.fill(0)

func clear(color: Color) -> void:
	commands.clear()
	windows.clear()
	draw_layer = "Menu"
	pixel_face = false
	clear_base_color = color
	if not rasterize:       # GPU 画布内容一部分，Rasterize=false 也要记录）
		return
	if capture_frozen_text:
		if frozen_text_owners == null:
			frozen_text_owners = []
			frozen_text_owners.resize(pixels.size())
		frozen_text_owners.fill(0)
		frozen_text_labels.clear()
	var index := PaletteDisplay.index(color)
	for i in pixels.size():
		pixels[i] = color
		palette_indices[i] = index

func fill(x: int, y: int, w: int, h: int, color: Color) -> void:
	fill2(x, y, w, h, color, false)

## 命名 Fill2；公共 4+1 参版委托到此（调用点转换规则：Fill(a,b,c,d,e,true)→Fill2(...,true)）。
func fill2(x: int, y: int, w: int, h: int, color: Color, covers_earlier_window: bool) -> void:
	x += center_offset_x
	var left := maxi(0, x)
	var top := maxi(0, y)
	var right := mini(canvas_width, x + w)
	var bottom := mini(HEIGHT, y + h)
	if right <= left or bottom <= top:
		return
	var window := window_at(x, y, w, h)
	var command := PixelDrawCommand.new()
	command.x = left
	command.y = top
	command.width = right - left
	command.height = bottom - top
	command.color = color
	command.layer = draw_layer
	command.window_bounds = window
	command.covers_earlier_window = covers_earlier_window
	commands.append(command)
	if not rasterize:
		return
	if not covers_earlier_window:
		color = snapshot_tint(color, window)
	var index := PaletteDisplay.index(color) | (SPRITE_PIXEL_FLAG if draw_layer == "Actor" else 0)
	for yy in range(top, bottom):
		for xx in range(left, right):
			var at := yy * canvas_width + xx
			var visible := color if color.a8 == 255 else blend_over(pixels[at], color, color.a8)
			pixels[at] = visible
			palette_indices[at] = index if color.a8 == 255 else PaletteDisplay.index(visible)
			if capture_frozen_text:
				frozen_text_owners[at] = 0

func window_backdrop(x: int, y: int, width: int, height: int, surface: Variant = null) -> void:
	var bounds := Rect2i(x + center_offset_x, y, width, height)
	windows.append(WindowEntry.new(bounds, draw_layer))
	var ink: Color = surface if surface != null else RpgPanelStyle.surface
	fill(x, y, width, height, ink)
	# A popup must cover the old lettering where the two windows overlap.
	var solid_ink := Color8(ink.r8, ink.g8, ink.b8, 255)
	for i in windows.size() - 1:
		var under := windows[i].bounds
		var left := maxi(bounds.position.x, under.position.x)
		var top := maxi(y, under.position.y)
		var right := mini(bounds.end.x, under.end.x)
		var bottom := mini(bounds.end.y, under.end.y)
		if left < right and top < bottom:
			fill2(left - center_offset_x, top, right - left, bottom - top, solid_ink, true)

func window_at(x: int, y: int, width: int, height: int) -> Rect2i:
	if windows.is_empty():
		return Rect2i()
	# The title and SP badge straddle the top edge by a few pixels.
	var area := Rect2i(x, y, width, height)
	for i in range(windows.size() - 1, -1, -1):
		var window := windows[i]
		if window.layer != draw_layer:
			continue
		var bounds := window.bounds
		if area.position.x >= bounds.position.x and area.end.x <= bounds.end.x and \
			area.position.y >= bounds.position.y - 4 and area.end.y <= bounds.end.y:
			return bounds
	return Rect2i()

func snapshot_tint(color: Color, window: Rect2i) -> Color:
	var result := color
	if window.size.x > 0 and snapshot_window_appearance.is_valid():
		result.a8 = roundi(result.a8 * float(snapshot_window_appearance.call(window))) & 0xFF
	return result

func box(x: int, y: int, w: int, h: int) -> void:
	RpgPanelStyle.frame(self, x, y, w, h)

## 完整重载命名 DrawTextAligned（GDScript 不能同名重载，转换规则见文件头）。
func draw_text(text: String, x: int, y: int, width: int, height: int, font_size: int, color: Color, align_right: bool = false) -> void:
	draw_text_aligned(text, x, y, width, height, font_size, color, null,
		HORIZONTAL_ALIGNMENT_RIGHT if align_right else HORIZONTAL_ALIGNMENT_LEFT)

func draw_text_aligned(text: String, x: int, y: int, width: int, height: int, font_size: int, color: Color, font: Font, horizontal: HorizontalAlignment, vertical: VerticalAlignment = VERTICAL_ALIGNMENT_TOP) -> void:
	x += center_offset_x
	if text.strip_edges() == "" or x >= canvas_width or y >= HEIGHT or x + width <= 0 or y + height <= 0:
		return
	var command := PixelDrawCommand.new()
	command.text = text
	command.x = x
	command.y = y
	command.width = width
	command.height = height
	command.font_size = font_size
	command.color = color  # 核查点 5：命令自持一份
	command.layer = draw_layer
	command.text_font = font
	command.horizontal = horizontal
	command.vertical = vertical
	command.window_bounds = window_at(x, y, width, height)
	commands.append(command)
	if not rasterize:
		return
	if not capture_frozen_text:
		SongUiFont.rasterize_snapshot(self, command)
		return
	var captured := command.clone()
	captured.color = snapshot_tint(color, command.window_bounds)
	frozen_text_labels.append(captured)
	var outline_padding := 1 if command.layer == BattleView.ARMY_READOUT_LAYER else 0
	var left := maxi(0, x - outline_padding)
	var right := mini(canvas_width, x + width + outline_padding)
	var top := maxi(0, y - outline_padding)
	var bottom := mini(HEIGHT, y + height + outline_padding)
	for yy in range(top, bottom):
		for xx in range(left, right):
			frozen_text_owners[yy * canvas_width + xx] = frozen_text_labels.size()

func copy_frozen_text() -> FrozenTextSnapshot:
	if frozen_text_labels.is_empty():
		return null
	var labels: Array = []
	labels.resize(frozen_text_labels.size())
	for i in frozen_text_labels.size():
		labels[i] = frozen_text_labels[i].clone()
	return FrozenTextSnapshot.new(labels, frozen_text_owners.duplicate())

func blend_text_pixel(x: int, y: int, color: Color, coverage: int) -> void:
	if x < 0 or x >= canvas_width or y < 0 or y >= HEIGHT:  # 核查点 12：(uint) 检查
		return
	var at := y * canvas_width + x
	var alpha := coverage * color.a8 / 255
	pixels[at] = blend_over(pixels[at], color, alpha)
	if alpha >= 128:
		palette_indices[at] = PaletteDisplay.index(color)

static func blend_over(underlying: Color, color: Color, alpha: int) -> Color:
	return Color8(
		(color.r8 * alpha + underlying.r8 * (255 - alpha) + 127) / 255 & 0xFF,
		(color.g8 * alpha + underlying.g8 * (255 - alpha) + 127) / 255 & 0xFF,
		(color.b8 * alpha + underlying.b8 * (255 - alpha) + 127) / 255 & 0xFF,
		(alpha + underlying.a8 * (255 - alpha) / 255) & 0xFF)

func blit(image: PixelImage, sx: int, sy: int, w: int, h: int, dx: int, dy: int, flip_x: bool = false, tint: Variant = null, transpose: bool = false) -> void:
	blit_core(image, sx, sy, w, h, dx, dy, flip_x, tint, transpose)

func blit_ui_sprite(texture: Texture2D, border: int, bounds: Rect2i, tint: Color, window: bool = false, flip_x: bool = false) -> void:
	bounds.position.x += center_offset_x
	if window:
		windows.append(WindowEntry.new(bounds, draw_layer))
	var window_bounds := window_at(bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y)
	var command := PixelDrawCommand.new()
	command.texture = texture
	command.border = border
	command.scaled_sprite = true
	command.sliced_sprite = border > 0
	command.x = bounds.position.x
	command.y = bounds.position.y
	command.width = bounds.size.x
	command.height = bounds.size.y
	command.flip_x = flip_x
	command.color = tint
	command.layer = draw_layer
	command.window_bounds = window_bounds
	commands.append(command)
	if not rasterize:
		return

	tint = snapshot_tint(tint, window_bounds)
	var border_width := (border + 1) >> 1
	var image := RomArt.decode_texture(texture)
	for y in range(maxi(0, bounds.position.y), mini(HEIGHT, bounds.end.y)):
		var source_y := slice_coordinate(y - bounds.position.y, bounds.size.y, image.height, border_width, border)
		for x in range(maxi(0, bounds.position.x), mini(canvas_width, bounds.end.x)):
			var column := bounds.end.x - x - 1 if flip_x else x - bounds.position.x
			var source_x := slice_coordinate(column, bounds.size.x, image.width, border_width, border)
			var color: Color = image.pixels[source_y * image.width + source_x]  # 核查点 4
			var alpha := (color.a8 * tint.a8 + 127) / 255
			if alpha == 0:
				continue
			color.r8 = color.r8 * tint.r8 / 255
			color.g8 = color.g8 * tint.g8 / 255
			color.b8 = color.b8 * tint.b8 / 255
			var at := y * canvas_width + x
			pixels[at] = color if alpha == 255 else blend_over(pixels[at], color, alpha)
			if capture_frozen_text:
				frozen_text_owners[at] = 0
			palette_indices[at] = PaletteDisplay.index(pixels[at])

static func slice_coordinate(position: int, destination_size: int, source_size: int, destination_border: int, source_border: int) -> int:
	destination_border = mini(destination_size / 2, destination_border)
	if position < destination_border:
		return position * source_border / destination_border
	var remaining := destination_size - position - 1
	if remaining < destination_border:
		return source_size - 1 - remaining * source_border / destination_border
	var middle := destination_size - 2 * destination_border
	return source_border + (position - destination_border) * (source_size - 2 * source_border) / middle

func blit_core(image: PixelImage, sx: int, sy: int, w: int, h: int, dx: int, dy: int, flip_x: bool,
	tint: Variant, transpose: bool) -> void:
	if image == null:
		return
	dx += center_offset_x
	var window := window_at(dx, dy, w, h)
	var command := PixelDrawCommand.new()
	command.texture = image.source_texture
	command.source_x = sx
	command.source_y = sy
	command.width = w
	command.height = h
	command.x = dx
	command.y = dy
	command.flip_x = flip_x
	command.transpose = transpose
	command.color = (tint if tint != null else Color8(255, 255, 255, 255))
	command.layer = draw_layer
	command.window_bounds = window
	commands.append(command)
	if not rasterize:
		return
	var appearance := snapshot_tint(Color8(255, 255, 255, 255), window).a8
	var sprite_flag := SPRITE_PIXEL_FLAG if draw_layer == "Actor" else 0
	for yy in h:
		var py := dy + yy
		if py < 0 or py >= HEIGHT:
			continue
		for xx in w:
			var px := dx + xx
			var column := yy if transpose else xx
			var source_x := sx + ((h if transpose else w) - column - 1 if flip_x else column)
			var source_y := sy + (xx if transpose else yy)
			if px < 0 or px >= canvas_width or source_x < 0 or source_x >= image.width or source_y < 0 or source_y >= image.height:
				continue
			var color: Color = image.pixels[source_y * image.width + source_x]  # 核查点 4
			if color.a8 == 0:
				continue
			if tint != null:
				var t: Color = tint
				color = Color8(color.r8 * t.r8 / 255, color.g8 * t.g8 / 255, color.b8 * t.b8 / 255, color.a8)
			var at := py * canvas_width + px
			if appearance != 255:
				color = blend_over(pixels[at], color, color.a8 * appearance / 255)
			pixels[at] = color
			if capture_frozen_text:
				frozen_text_owners[at] = 0
			var original_color: bool = tint == null or (tint.r8 == 255 and tint.g8 == 255 and tint.b8 == 255)
			var source_code: int = 0 if image.palette_indices == null else image.palette_indices[source_y * image.width + source_x]
			palette_indices[at] = source_code if image.palette_indices != null and original_color and appearance == 255 else (PaletteDisplay.index(color) | (source_code & 0x80)) & 0xFF
			palette_indices[at] |= sprite_flag

func apply_brightness(brightness: float) -> void:
	var level := ScreenFade.tint(brightness).r8
	if level == 255:
		return
	for i in pixels.size():
		var c := pixels[i]
		pixels[i] = Color8((c.r8 * level + 127) / 255 & 0xFF, (c.g8 * level + 127) / 255 & 0xFF,
			(c.b8 * level + 127) / 255 & 0xFF, c.a8)
	# Palette sidecars describe the source art for wipes and sprite masks.

func present() -> void:
	if not rasterize:
		return
	for y in HEIGHT:
		for x in canvas_width:
			upload[(HEIGHT - y - 1) * canvas_width + x] = pixels[y * canvas_width + x]
	# Godot 渲染层接管：由 ImageTexture.update(Image.create_from_data(...)) 或
	# PixelScreenView 直接按命令列表绘制（后者为 native 主路径）。

func copy_top_left_pixels() -> Array[Color]:
	# 不可变约定使用（全工程唯一原地改色点 pixel_screen.gd L339 已先 .clone()
	# 本地副本），故浅拷贝数组即语义等价，2M 级捕获从逐元素 clone 降为 native
	# 不可变约定使用（全工程唯一原地改色点 pixel_screen.gd L339 已先 .clone()
	# 本地副本），故浅拷贝数组即语义等价，2M 级捕获从逐元素 clone 降为 native
	return pixels.duplicate()

func copy_palette_indices() -> Array[int]:
	return palette_indices.duplicate()

func replace_pixels(source: Array, indices: Array) -> void:
	if source == null or indices == null or source.size() != pixels.size() or indices.size() != pixels.size():
		push_error("Replacement pixel buffers must match the canvas.")
		return
	for i in pixels.size():
		pixels[i] = source[i]
		palette_indices[i] = int(indices[i]) & 0xFF
	# 过渡帧合成产物只存在于像素面（命令面陈旧）：置位让视图切纹理通道
	# Color 对象不可变约定（唯一原地改色点 L339 先 clone）→ 直传引用
	pixel_face = true
	_face_dirty = true


## 版。前提（过渡管线全部满足）：source 为同尺寸 Array[Color]、indices 为同长
## Array[int] 且值恒 ≤0xFF（NES 调色板索引/精灵位合成，transition 全部写点），
## 故 byte 截断恒等；assign 原地替换内容，外部数组引用不受影响。
func adopt_pixels(source: Array, indices: Array) -> void:
	if source == null or indices == null or source.size() != pixels.size() or indices.size() != pixels.size():
		push_error("Replacement pixel buffers must match the canvas.")
		return
	pixels.assign(source)
	palette_indices.assign(indices)
	pixel_face = true
	_face_dirty = true

## 像素面 → 纹理（视图过渡通道）：pixels[] 左上原点直建 RGBA8 纹理；
var _face_texture: Texture2D = null
var _face_dirty: bool = true
## 里程碑；adopt/replace 自带标记，此 API 供别名写入方使用）。
func mark_face_dirty() -> void:
	_face_dirty = true


func make_pixel_face_texture() -> Texture2D:
	if _face_texture != null and not _face_dirty:
		return _face_texture
	var bytes := PackedByteArray()
	var count := pixels.size()
	# 行带并行（WorkerThreadPool 8 任务）在本 build 实测被任务唤醒开销压垮
	bytes.resize(count * 4)
	var at := 0
	for i in count:
		var c: Color = pixels[i]
		bytes[at] = c.r8
		bytes[at + 1] = c.g8
		bytes[at + 2] = c.b8
		bytes[at + 3] = c.a8
		at += 4
	if _face_texture != null and _face_image != null \
			and _face_image.get_width() == canvas_width \
			and _face_image.get_format() == Image.FORMAT_RGBA8:
		# 过渡帧稳态：同尺寸 RGBA8 → Image 复用 + texture.update（免整纹理重建，
		_face_image.set_data(canvas_width, HEIGHT, false, Image.FORMAT_RGBA8, bytes)
		_face_texture.update(_face_image)
	else:
		_face_image = Image.create_from_data(canvas_width, HEIGHT, false,
				Image.FORMAT_RGBA8, bytes)
		_face_texture = ImageTexture.create_from_image(_face_image)
	_face_dirty = false
	return _face_texture


var _face_image: Image = null

# GPU(pixel_screen_view._draw) ↔ CPU(本区) 语义对照表（简版，全量见
# scripts/platform/raster_cap_selfcheck.gd 头注）：
#  draw_rect(Rect2,col,true)                ↔ _RasterFillRect（RGBA8 直写/src-over）
#  draw_texture_rect_region(tex,dest,src)   ↔ texel 中心 + floor 的 NEAREST 采样
#  draw_set_transform(2X+W,·,scale.x=-1)    ↔ FlipX 采样 fraction f=(X+W−px−0.5)/W
#  draw_polygon(points,uvs)（Transpose）    ↔ u=fy·src.h（FlipX 反置）, v=fx·src.w
#  ScaledSprite→src=PortraitSprite.rect     ↔ 同源区 → 最近缩放
#  SlicedSprite→view 整块拉伸近似（TODO）   ↔ 同 ScaledSprite 路径（同近似）

## 对照表）。输出 CanvasWidth×Height RGBA8，初始透明黑（GPU 等价：每帧新画布）。
func rasterize_to_image() -> Image:
	text_placeholders.clear()
	var count := canvas_width * HEIGHT
	if count > 65536 and not commands.is_empty():
		# 2.6s → 行带零共享投 WorkerThreadPool，见 _RasterizeToImageParallel）。
		return Image.create_from_data(canvas_width, HEIGHT, false, Image.FORMAT_RGBA8,
			_rasterize_to_image_parallel(count, false, PackedByteArray()))
	var bytes := PackedByteArray()
	bytes.resize(count * 4)
	var source_cache := {}  # Texture2D → [Rgba8 bytes, w, h]：每帧每纹理只解码一次
	for c in commands:
		if c.text != "":
			_raster_text_placeholder(bytes, c)
			continue
		if c.texture != null:
			_raster_texture_command(bytes, c, source_cache)
			continue
		if c.width > 0 and c.height > 0:
			_raster_fill_rect(bytes, c.x, c.y, c.width, c.height, c.color)
	return Image.create_from_data(canvas_width, HEIGHT, false, Image.FORMAT_RGBA8, bytes)

#  快批 CV 直接读旧像素 → redraw 背景全黑（用户所见「过渡黑屏漂浮演员」）。
## magenta 占位仅属 RENDERCAP 产物面）；Actor 层写入位补 SpritePixelFlag
## （对应 oracle BlitCore 0x80 传播，供 sourceChrWipe 擦除判定）。
## 不动 Rasterize/PixelFace/upload/commands。
func rasterize_into_own_pixels() -> void:
	var count := canvas_width * HEIGHT
	# Array.fill 为 native 批操作，替代 411k 字节写 + 103k 次字典查表与
	# Color 构造（实测 220ms → <1ms，产物逐字节相同）。
	if commands.is_empty():
		var base_color := clear_base_color
		var base_idx: int = PaletteDisplay.index(Color8(
				base_color.r8, base_color.g8, base_color.b8, 255)) & 0x7F
		pixels.resize(count)
		palette_indices.resize(count)
		pixels.fill(base_color)
		palette_indices.fill(base_idx)
		return
	var flags := PackedByteArray()
	flags.resize(count)
	var bytes := _rasterize_to_image_parallel(count, true, flags, clear_base_color)
	pixels.resize(count)
	palette_indices.resize(count)
	# 颜色记忆：24bit 键 → 共享 Color 实例与调色板索引（同 key 同色，
	# Color 不可变约定下共享实例与逐格 new 语义等价，同 L439 clone 注）。
	var color_memo := {}
	var base_memo := {}
	for i in count:
		var o := i * 4
		var key := (int(bytes[o]) << 16) | (int(bytes[o + 1]) << 8) | int(bytes[o + 2])
		var col: Color
		if color_memo.has(key):
			col = color_memo[key]
		else:
			col = Color8(bytes[o], bytes[o + 1], bytes[o + 2], bytes[o + 3])
			color_memo[key] = col
		var base: int
		if base_memo.has(key):
			base = int(base_memo[key])
		else:
			base = PaletteDisplay.index(Color8(
				bytes[o], bytes[o + 1], bytes[o + 2], 255)) & 0x7F
			base_memo[key] = base
		pixels[i] = col
		palette_indices[i] = base | (SPRITE_PIXEL_FLAG if flags[i] != 0 else 0)

## 行带并行光栅：命令跨带重叠由带内命令序消解，带间行不相交 → 线程写区不相交；
## 每线程独享带尺寸 PackedByteArray 与 sourceCache（纹理解码只读），主线程
## 阻塞 wait → 全程零跨线程可变共享。TextPlaceholders 主线程按命令序补记，
## 与串行路径逐项一致。逐像素算术与串行路径同一批 helper。
func _rasterize_to_image_parallel(count: int, skip_text: bool, flags: PackedByteArray,
		base_color: Color = Color8(0, 0, 0, 0)) -> PackedByteArray:
	var chunk_rows: int = maxi(16, HEIGHT / 8)
	var tasks: Array[int] = []
	var outs: Array = []
	var bounds: Array[int] = []
	var base_solid: bool = base_color != Color8(0, 0, 0, 0)
	var sources := {}
	for c in commands:
		if c.text == "" and c.texture != null:
			_source_rgba(c.texture, sources)
	var r0 := 0
	while r0 < HEIGHT:
		var r1: int = mini(r0 + chunk_rows, HEIGHT)
		var out := PackedByteArray()
		out.resize((r1 - r0) * canvas_width * 4)
		if base_solid:  # 快照批底色（Clear 色 = GPU 画布内容；主线程填充后分发）
			for j in range(0, out.size(), 4):
				out[j] = base_color.r8
				out[j + 1] = base_color.g8
				out[j + 2] = base_color.b8
				out[j + 3] = base_color.a8
		outs.append(out)
		bounds.append(r0)
		bounds.append(r1)
		tasks.append(WorkerThreadPool.add_task(
			Callable(self, "_raster_rows_into").bind(r0, r1, out, skip_text, flags, sources), false, "raster-rows"))
		r0 = r1
	for t in tasks:
		WorkerThreadPool.wait_for_task_completion(t)
	var merged := PackedByteArray()
	for i in outs.size():
		merged.append_array(outs[i])
		outs[i] = null
	if not skip_text:
		for c in commands:
			if c.text != "" and c.text_font != null:
				text_placeholders.append(Rect2i(c.x, c.y, c.width, c.height))
	return merged

func _raster_rows_into(r0: int, r1: int, bytes: PackedByteArray,
		skip_text: bool = false, flags: PackedByteArray = PackedByteArray(),
		source_cache: Dictionary = {}) -> void:
	for c in commands:
		if c.text != "":
			if not skip_text and c.text_font != null:
				_raster_fill_rect(bytes, c.x, c.y, c.width, c.height,
					Color8(255, 0, 255, 255), r0, r1, r0)
			continue
		if c.texture != null:
			_raster_texture_command(bytes, c, source_cache, r0, r1, r0, flags)
			continue
		if c.width > 0 and c.height > 0:
			_raster_fill_rect(bytes, c.x, c.y, c.width, c.height, c.color,
				r0, r1, r0, flags, 1 if c.layer == "Actor" else 0)

## “Ensure”语义 = 保证 texture 反映当前命令流，非缓存跳过（命令流每帧重建）。
func ensure_texture() -> Texture2D:
	texture = ImageTexture.create_from_image(rasterize_to_image())
	return texture

func save_png(path: String) -> bool:
	if rasterize_to_image().save_png(path) != OK:
		push_error("SavePng failed: " + path)
		return false
	return true

## CPU 不渲染字形，记录 bbox 并以 magenta 填充画布裁剪后的 bbox 占位。
func _raster_text_placeholder(bytes: PackedByteArray, c: PixelDrawCommand) -> void:
	if c.text_font == null:
		return
	text_placeholders.append(Rect2i(c.x, c.y, c.width, c.height))
	_raster_fill_rect(bytes, c.x, c.y, c.width, c.height, Color8(255, 0, 255, 255))

## view 的 draw_rect(col,true) 对照：不透明直写；半透明 = BlendOver 同算术整数
@warning_ignore("integer_division")
func _raster_fill_rect(bytes: PackedByteArray, x: int, y: int, w: int, h: int, color: Color,
		band_top: int = 0, band_bottom: int = -1, row_offset: int = 0,
		flags: PackedByteArray = PackedByteArray(), actor_flag: int = 0) -> void:
	var bottom_limit: int = band_bottom if band_bottom >= 0 else HEIGHT
	var left := maxi(0, x)
	var top := maxi(band_top, maxi(0, y))
	var right := mini(canvas_width, x + w)
	var bottom := mini(bottom_limit, mini(HEIGHT, y + h))
	if right <= left or bottom <= top:
		return
	var r := color.r8
	var g := color.g8
	var b := color.b8
	var a := color.a8
	var want_flags: bool = actor_flag != 0 and flags.size() != 0
	var stride := canvas_width * 4
	for yy in range(top, bottom):
		var at := (yy - row_offset) * stride + left * 4
		for xx in range(left, right):
			if want_flags:
				flags[(yy - row_offset) * canvas_width + xx] = 1
			if a == 255:
				bytes[at] = r
				bytes[at + 1] = g
				bytes[at + 2] = b
				bytes[at + 3] = 255
			elif a > 0:
				var da := int(bytes[at + 3])
				bytes[at] = (r * a + int(bytes[at]) * (255 - a) + 127) / 255
				bytes[at + 1] = (g * a + int(bytes[at + 1]) * (255 - a) + 127) / 255
				bytes[at + 2] = (b * a + int(bytes[at + 2]) * (255 - a) + 127) / 255
				bytes[at + 3] = (a + da * (255 - a) / 255) & 0xFF
			at += 4

## view._draw_texture 逐分支对照（守卫顺序一致：dest→tex size→src→src size）。
## 采样 = GPU 光栅器 texel 中心约定：fraction f=(px+0.5−X)/W，NEAREST →
## floor(src.pos + f·src.size)；FlipX 经 x'=2X+W−x 反射 → f=(X+W−px−0.5)/W；
## Transpose 按 view draw_polygon UV：u 沿 dest.y 跨 src.h（FlipX 反置 u 区间）、
## v 沿 dest.x 跨 src.w。与 oracle BlitCore 的 sourceX/sourceY 整数映射在非缩放
## 命令上逐像素相等（texel 中心 +0.5 落在同格）。modulate=tint：整数乘除（15c）。
@warning_ignore("integer_division")
func _raster_texture_command(bytes: PackedByteArray, c: PixelDrawCommand, source_cache: Dictionary,
		band_top: int = 0, band_bottom: int = -1, row_offset: int = 0,
		flags: PackedByteArray = PackedByteArray()) -> void:
	if c.width <= 0 or c.height <= 0:
		return
	var tex_size := c.texture.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var src := Rect2(Vector2.ZERO, tex_size)
	if not c.scaled_sprite:
		src = Rect2(float(c.source_x), float(c.source_y), float(c.width), float(c.height))
	if src.size.x <= 0.0 or src.size.y <= 0.0:
		return
	var entry: Array = _source_rgba(c.texture, source_cache)
	var data: PackedByteArray = entry[0]
	if data.is_empty():
		return  # 无可读像素（理论不可达：命令纹理均来自 Image/解码纹理）
	var source_w: int = entry[1]
	var source_h: int = entry[2]
	var col_r := c.color.r8
	var col_g := c.color.g8
	var col_b := c.color.b8
	var col_a := c.color.a8
	var left := maxi(0, c.x)
	var top := maxi(band_top, maxi(0, c.y))
	var right := mini(canvas_width, c.x + c.width)
	var bottom_limit: int = band_bottom if band_bottom >= 0 else HEIGHT
	var bottom := mini(bottom_limit, mini(HEIGHT, c.y + c.height))
	var stride := canvas_width * 4
	var dest_w := float(c.width)
	var dest_h := float(c.height)
	var origin_x := float(c.x)
	var origin_y := float(c.y)
	var want_flags: bool = flags.size() != 0 and c.layer == "Actor"
	for y in range(top, bottom):
		var fy := (float(y) + 0.5 - origin_y) / dest_h
		var row_base := (y - row_offset) * stride
		for x in range(left, right):
			var fx := (float(x) + 0.5 - origin_x) / dest_w
			var sample_x: float
			var sample_y: float
			if c.transpose:
				sample_x = src.position.x + ((1.0 - fy) * src.size.y if c.flip_x else fy * src.size.y)
				sample_y = src.position.y + fx * src.size.x
			elif c.flip_x:
				sample_x = src.position.x + (1.0 - fx) * src.size.x
				sample_y = src.position.y + fy * src.size.y
			else:
				sample_x = src.position.x + fx * src.size.x
				sample_y = src.position.y + fy * src.size.y
			var sx := int(floor(sample_x))
			var sy := int(floor(sample_y))
			if sx < 0 or sy < 0 or sx >= source_w or sy >= source_h:
				continue
			var s_at := (sy * source_w + sx) * 4
			var alpha := (int(data[s_at + 3]) * col_a + 127) / 255
			if alpha == 0:
				continue
			var r := int(data[s_at]) * col_r / 255
			var g := int(data[s_at + 1]) * col_g / 255
			var b := int(data[s_at + 2]) * col_b / 255
			var at := row_base + x * 4
			if want_flags:
				flags[(y - row_offset) * canvas_width + x] = 1
			if alpha == 255:
				bytes[at] = r
				bytes[at + 1] = g
				bytes[at + 2] = b
				bytes[at + 3] = 255
			else:
				var da := int(bytes[at + 3])
				bytes[at] = (r * alpha + int(bytes[at]) * (255 - alpha) + 127) / 255
				bytes[at + 1] = (g * alpha + int(bytes[at + 1]) * (255 - alpha) + 127) / 255
				bytes[at + 2] = (b * alpha + int(bytes[at + 2]) * (255 - alpha) + 127) / 255
				bytes[at + 3] = (alpha + da * (255 - alpha) / 255) & 0xFF

## 取纹理 RGBA8 字节与尺寸并按 sourceCache 复用（同帧多命令共享；无 mipmap
## 假设成立：ROM 解码纹理与 PNG 导入纹理均无 mip）。Image 尺寸为准（与
## tex.get_size() 理论一致，越界防御用 Image 实际尺寸索引）。
func _source_rgba(tex: Texture2D, source_cache: Dictionary) -> Array:
	if source_cache.has(tex):
		return source_cache[tex]
	var data := PackedByteArray()
	var source_w := int(tex.get_size().x)
	var source_h := int(tex.get_size().y)
	var image := tex.get_image()
	if image != null and not image.is_empty():
		if image.get_format() != Image.FORMAT_RGBA8:
			image.convert(Image.FORMAT_RGBA8)
		data = image.get_data()
		source_w = image.get_width()
		source_h = image.get_height()
	var entry: Array = [data, source_w, source_h]
	source_cache[tex] = entry
	return entry

func dispose() -> void:
	texture = null
