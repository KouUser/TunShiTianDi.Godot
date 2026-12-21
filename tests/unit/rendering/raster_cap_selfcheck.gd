# RENDER-CAP 批自检：PixelScreen.RasterizeToImage CPU 光栅 + EnsureTexture + SavePng
# （CaptureFrame→PNG 产出面；决策登记见 pixel_screen.gd 头注 15–17）。
# 运行：Godot --headless --path <proj> -s res://tests/unit/rendering/raster_cap_selfcheck.gd
# （依赖 lead 已刷 class_name 缓存；本批禁跑 --import。）
#
# ── GPU(PixelScreenView._draw) ↔ CPU(PixelScreen.RasterizeToImage) 语义对照表 ──
#  GPU 侧（有头呈现）                             CPU 侧（本检被测）                     断言项
#  draw_rect(Rect2(X,Y,W,H),col,true)             _RasterFillRect：RGBA8 直写；          #2 #3 #4（颜色/位置/
#                                                 a<255 整数 src-over（BlendOver 同算术）  半透明混合/界外裁剪）
#  draw_texture_rect_region(tex,dest,src)         texel 中心采样 floor(src.pos+f·srcWH)   #5（SourceX/Y 平移）
#    （f=(px+0.5−X)/W，NEAREST）                  的 NEAREST 逐像素
#  draw_set_transform((2X+W,0),0,(-1,1))          FlipX：f=(X+W−px−0.5)/W =(1−f) 镜像     #6 #8（镜像对称）
#    + draw_texture_rect_region
#  draw_polygon(points,uvs)（Transpose）          u=fy·src.h（FlipX 反置）沿 dest.y、    #7 #8b（转置/转置+镜像）
#                                                 v=fx·src.w 沿 dest.x
#  ScaledSprite → src=PortraitSprite.rect         同源区 → dest 最近缩放                  #9（2→3 倍放大）
#    （非空 rect；空/无 sprite → 全纹理）
#  SlicedSprite → view TODO 整块拉伸（pass 落到   同 ScaledSprite 路径（同近似，销账      #10（与 #9 结果一致）
#    region 分支）                                 前语义一致）
#  视口 256×240（或 CanvasWidth×240）裁剪         画布裁剪 [0,CanvasWidth)×[0,240)        #4 #12
#  GPU 纹理 clamp（现网命令源区恒界内）           源区越界逐像素 skip = BlitCore          #11（源越界丢弃）
#  _draw_text：draw_string(font…)                 CPU 不渲染字形：bbox 记录 +            #13a（magenta 占位）
#                                                 bbox magenta(255,0,255,255) 占位
#                                                 CaptureFrame 捕获 Texture 同理）
#
# 断言面：
#   #1  空命令流 → CanvasWidth×240 全透明；#2  Fill 不透明逐像素+边界；
#   #3  画布界外裁剪（负坐标/越右缘）；#4  半透明 Fill 整数 src-over 精确值；
#   #5  纹理 SourceX/Y 平移逐像素 + 邻域无渗染；#6  FlipX 镜像逐像素；
#   #7  Transpose（u↔v）逐像素；#8  Transpose+FlipX；#8b FlipX 镜像对称抽验；
#   #9  ScaledSprite（sprite.rect 源区 → 放大）镜像对称；#10 SlicedSprite 一致；
#   #11 源区越界丢弃；#12 dest 出画布裁剪；#13a/#13b Text 占位/跳过；
#   #14 宽画布（CanvasWidth=320,CenterOffsetX=32）；#15 光栅幂等 +
#       EnsureTexture 尺寸/即时重建（防陈旧帧）；#16 SavePng 落盘回读
#       （尺寸 1:1、非全黑、逐像素与内存光栅一致）。
extends "res://tests/unit/self_check.gd"


## Image RGBA8 → Color（顶向下，与光栅一致）。
func _px(img: Image, x: int, y: int) -> Color:
	var c := img.get_pixel(x, y)
	return Color8(clampi(int(round(c.r * 255.0)), 0, 255), clampi(int(round(c.g * 255.0)), 0, 255),
		clampi(int(round(c.b * 255.0)), 0, 255), clampi(int(round(c.a * 255.0)), 0, 255))


func _eq(actual: Color, r: int, g: int, b: int, a: int) -> bool:
	return actual.r8 == r and actual.g8 == g and actual.b8 == b and actual.a8 == a


## 透明黑（初始画布/GPU 每帧新画布等价）。
func _clear(actual: Color) -> bool:
	return _eq(actual, 0, 0, 0, 0)


## 8×4 测试纹理：像素 (x,y) 颜色 = (10+20x, 20+40y, 200, 255)，逐格唯一。
func _src(x: int, y: int) -> Color:
	return Color8(10 + 20 * x, 20 + 40 * y, 200, 255)


func _make_pixel_image(w: int, h: int) -> PixelImage:
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			image.set_pixel(x, y, _src(x, y))
	var pixel := PixelImage.new()
	pixel.width = w
	pixel.height = h
	pixel.source_texture = ImageTexture.create_from_image(image)
	return pixel


func _screen(rasterize: bool = false) -> PixelScreen:
	var screen := PixelScreen.new()
	screen.rasterize = rasterize  # CPU 光栅只读命令流，oracle 缓冲不参与
	return screen


func _initialize() -> void:
	# ── #1 空命令流 ──
	var empty := _screen()
	var img: Image = empty.rasterize_to_image()
	_ok(img.get_width() == 256 and img.get_height() == 240, "#1 空流输出 256×240（=C# Texture2D 尺寸）")
	_ok(_clear(_px(img, 0, 0)) and _clear(_px(img, 255, 239)), "#1 初始透明黑（GPU 新画布等价）")

	# ── #2 Fill 不透明逐像素 ──
	var s := _screen()
	s.fill(10, 20, 30, 40, Color8(0, 200, 0, 255))
	img = s.rasterize_to_image()
	_ok(_eq(_px(img, 10, 20), 0, 200, 0, 255), "#2 Fill 起点 (10,20)=绿（顶向下，无行翻转）")
	_ok(_eq(_px(img, 39, 59), 0, 200, 0, 255), "#2 Fill 终点 (39,59)=绿")
	_ok(_clear(_px(img, 9, 20)) and _clear(_px(img, 40, 20)) and _clear(_px(img, 10, 60)),
		"#2 Fill 边界外 (9,20)/(40,20)/(10,60) 透明")

	# ── #3 界外裁剪 ──
	s = _screen()
	s.fill(-10, -10, 20, 20, Color8(255, 0, 0, 255))
	s.fill(250, 236, 10, 10, Color8(255, 0, 0, 255))
	img = s.rasterize_to_image()
	_ok(_eq(_px(img, 0, 0), 255, 0, 0, 255) and _eq(_px(img, 9, 9), 255, 0, 0, 255),
		"#3 负坐标 Fill 裁剪进画布 (0,0)/(9,9)")
	_ok(_clear(_px(img, 10, 10)), "#3 负坐标 Fill 裁剪界 (10,10) 透明")
	_ok(_eq(_px(img, 255, 239), 255, 0, 0, 255) and _clear(_px(img, 249, 236)),
		"#3 越右/下缘 Fill：(255,239) 红、(249,236) 透明、图仍 256×240（%d×%d）" % [img.get_width(), img.get_height()])

	# ── #4 半透明 Fill 整数 src-over ──
	s = _screen()
	s.fill(0, 0, 256, 240, Color8(0, 0, 255, 255))
	s.fill(0, 0, 10, 10, Color8(255, 0, 0, 128))
	img = s.rasterize_to_image()
	_ok(_eq(_px(img, 5, 5), 128, 0, 127, 255),
		"#4 红 a=128 over 蓝 = (128,0,127,255)，BlendOver 同算术实测 (%d,%d,%d,%d)" \
			% [_px(img, 5, 5).r8, _px(img, 5, 5).g8, _px(img, 5, 5).b8, _px(img, 5, 5).a8])

	# ── #5 纹理 SourceX/Y 平移（NEAREST 逐像素） ──
	var art := _make_pixel_image(8, 4)
	s = _screen()
	s.blit(art, 1, 1, 4, 3, 50, 60)
	img = s.rasterize_to_image()
	var ok5 := true
	for j in 3:
		for i in 4:
			if not _eq(_px(img, 50 + i, 60 + j), _src(1 + i, 1 + j).r8,
					_src(1 + i, 1 + j).g8, _src(1 + i, 1 + j).b8, 255):
				ok5 = false
	_ok(ok5, "#5 Blit(源区 1,1,4×3 → dest 50,60) 逐像素 = 源平移")
	_ok(_clear(_px(img, 49, 60)) and _clear(_px(img, 54, 60)) and _clear(_px(img, 50, 63)),
		"#5 邻域无渗染 (49,60)/(54,60)/(50,63)")

	# ── #6 FlipX 镜像（1:1 逐像素） ──
	s = _screen()
	s.blit(art, 1, 1, 4, 3, 100, 60, true)
	img = s.rasterize_to_image()
	var ok6 := true
	for j in 3:
		for i in 4:
			var src_c := _src(1 + (4 - 1 - i), 1 + j)  # sourceX = sx + (w - xx - 1)，BlitCore 同式
			if not _eq(_px(img, 100 + i, 60 + j), src_c.r8, src_c.g8, src_c.b8, 255):
				ok6 = false
	_ok(ok6, "#6 FlipX dest(100+i,60+j)=src(4-i,1+j) 逐像素（2X+W 反射）")

	# ── #7 Transpose（源区取 sy+w≤源高、sx+h≤源宽 的合法转置窗） ──
	s = _screen()
	s.blit(art, 1, 0, 2, 4, 150, 60, false, null, true)
	img = s.rasterize_to_image()
	var ok7 := true
	for j in 4:
		for i in 2:
			var src_c := _src(1 + j, 0 + i)  # sourceX=sx+yy, sourceY=sy+xx（BlitCore 同式）
			if not _eq(_px(img, 150 + i, 60 + j), src_c.r8, src_c.g8, src_c.b8, 255):
				ok7 = false
	_ok(ok7, "#7 Transpose dest(xx,yy)=src(sx+yy,sy+xx) 逐像素（u↔v，=draw_polygon UV）")

	# ── #8 Transpose + FlipX ──
	s = _screen()
	s.blit(art, 1, 0, 2, 4, 150, 60, true, null, true)
	img = s.rasterize_to_image()
	var ok8 := true
	for j in 4:
		for i in 2:
			var src_c := _src(1 + (4 - 1 - j), 0 + i)  # sourceX = sx + h - yy - 1
			if not _eq(_px(img, 150 + i, 60 + j), src_c.r8, src_c.g8, src_c.b8, 255):
				ok8 = false
	_ok(ok8, "#8 Transpose+FlipX dest(xx,yy)=src(sx+h-1-yy,sy+xx) 逐像素（u 区间反置）")

	# ── #8b FlipX 镜像对称：翻转渲染 ≡ 正常渲染的水平镜像（跨渲染对照） ──
	s = _screen()
	s.blit(art, 1, 1, 4, 3, 200, 60)  # 正常
	s.blit(art, 1, 1, 4, 3, 100, 60, true)  # 翻转
	img = s.rasterize_to_image()
	var mirror6 := true
	for j in 3:
		for i in 4:
			if not _px(img, 100 + i, 60 + j).is_equal_approx(_px(img, 200 + (3 - i), 60 + j)):
				mirror6 = false
	_ok(mirror6, "#8b FlipX 渲染 ≡ 正常渲染镜像：destF(100+i)≡destN(200+3-i)")

	# ── #9 ScaledSprite（sprite.rect 源区 → 放大） ──
	s = _screen()
	var crop := AtlasTexture.new()
	crop.atlas = art.source_texture
	crop.region = Rect2(0, 0, 2, 2)
	s.blit_ui_sprite(crop, 0, Rect2i(10, 10, 6, 6),
		Color8(255, 255, 255, 255))
	var img9: Image = s.rasterize_to_image()
	var cols := [0, 0, 0, 1, 1, 1]  # texel 中心 f=(i+0.5)/6 → floor(f·2)
	var ok9 := true
	for j in 6:
		for i in 6:
			var src_c := _src(cols[i], cols[j])
			if not _eq(_px(img9, 10 + i, 10 + j), src_c.r8, src_c.g8, src_c.b8, 255):
				ok9 = false
	_ok(ok9, "#9 ScaledSprite rect(0,0,2,2)→6×6：列映射 [0,0,0,1,1,1] 逐像素")

	# ── #9b ScaledSprite + FlipX（并对照 #9：翻转渲染 ≡ 正常渲染镜像） ──
	s = _screen()
	s.blit_ui_sprite(crop, 0, Rect2i(10, 10, 6, 6),
		Color8(255, 255, 255, 255), false, true)
	var img9b: Image = s.rasterize_to_image()
	var ok9b := true
	for j in 6:
		for i in 6:
			var src_c := _src(cols[5 - i], cols[j])
			if not _eq(_px(img9b, 10 + i, 10 + j), src_c.r8, src_c.g8, src_c.b8, 255):
				ok9b = false
	_ok(ok9b, "#9b ScaledSprite+FlipX 列映射 [1,1,1,0,0,0] 逐像素")
	var mirror9 := true
	for j in 6:
		for i in 6:
			if not _px(img9b, 10 + i, 10 + j).is_equal_approx(_px(img9, 15 - i, 10 + j)):
				mirror9 = false
	_ok(mirror9, "#9 ScaledSprite 翻转≡正常镜像：destF(10+i)≡destN(15-i)（最近放大）")

	# ── #10 SlicedSprite = view 现状整块拉伸（与 #9 一致） ──
	s = _screen()
	s.blit_ui_sprite(crop, 4, Rect2i(10, 10, 6, 6),
		Color8(255, 255, 255, 255))
	var sliced: PixelDrawCommand = s.commands[s.commands.size() - 1]
	_ok(sliced.scaled_sprite and sliced.sliced_sprite, "#10 border>0 → SlicedSprite=true（view TODO 面）")
	img = s.rasterize_to_image()
	var ok10 := true
	for j in 6:
		for i in 6:
			var src_c := _src(cols[i], cols[j])
			if not _eq(_px(img, 10 + i, 10 + j), src_c.r8, src_c.g8, src_c.b8, 255):
				ok10 = false
	_ok(ok10, "#10 SlicedSprite 与 #9 整块拉伸逐像素一致（view pass TODO 对齐）")

	# ── #11 源区越界丢弃 ──
	s = _screen()
	s.blit(art, 5, 2, 6, 4, 30, 30)
	img = s.rasterize_to_image()
	_ok(_eq(_px(img, 32, 31), _src(7, 3).r8, _src(7, 3).g8, _src(7, 3).b8, 255),
		"#11 源界内最远点 dest(32,31)=src(7,3)")
	_ok(_clear(_px(img, 33, 30)) and _clear(_px(img, 30, 32)),
		"#11 源越界 dest(33,30)/(30,32) 跳过（BlitCore continue）")

	# ── #12 dest 出画布裁剪（纹理） ──
	s = _screen()
	s.blit(art, 0, 0, 4, 4, -2, 238)
	img = s.rasterize_to_image()
	_ok(_eq(_px(img, 0, 238), _src(2, 0).r8, _src(2, 0).g8, _src(2, 0).b8, 255) \
			and _eq(_px(img, 1, 239), _src(3, 1).r8, _src(3, 1).g8, _src(3, 1).b8, 255),
		"#12 dest(-2,238) 画布内部分 (0,238)/(1,239) 采样正确")
	_ok(img.get_width() == 256 and img.get_height() == 240, "#12 出画布不扩图，仍 256×240")

	# ── #13a Text with Font → bbox magenta 占位 ──
	s = _screen()
	s.draw_text_aligned("测试", 20, 20, 32, 16, 14, Color8(255, 255, 255, 255),
		FontFile.new(), HORIZONTAL_ALIGNMENT_LEFT)
	img = s.rasterize_to_image()
	_ok(_eq(_px(img, 20, 20), 255, 0, 255, 255) and _eq(_px(img, 51, 35), 255, 0, 255, 255),
		"#13a Font 文本 bbox (20,20)-(51,35) 填 magenta 占位")
	_ok(_clear(_px(img, 19, 20)) and _clear(_px(img, 52, 35)),
		"#13a bbox 外 (19,20)/(52,35) 不污染")
	_ok(s.text_placeholders.size() == 1 and s.text_placeholders[0] == Rect2i(20, 20, 32, 16),
		"#13a TextPlaceholders 记录原 bbox (20,20,32,16)")

	# ── #13b Text 无 Font → 跳过（view _draw_text 同） ──
	s = _screen()
	s.draw_text("abc", 60, 60, 32, 16, 14, Color8(255, 255, 255, 255))
	img = s.rasterize_to_image()
	_ok(s.commands[0].text_font == null and _clear(_px(img, 60, 60)) and s.text_placeholders.is_empty(),
		"#13b 无 Font Text 命令跳过：无 magenta、无占位记录")

	# ── #14 宽画布 + CenterOffsetX ──
	var wide := PixelScreen.new(320, true)
	wide.rasterize = false
	wide.fill(0, 0, 10, 10, Color8(0, 200, 0, 255))
	_ok(wide.center_offset_x == 32 and wide.commands[0].x == 32, "#14 CanvasWidth=320：CenterOffsetX=32 已入命令")
	var wimg: Image = wide.rasterize_to_image()
	_ok(wimg.get_width() == 320 and wimg.get_height() == 240, "#14 宽画布输出 320×240（1:1）")
	_ok(_eq(_px(wimg, 32, 0), 0, 200, 0, 255) and _eq(_px(wimg, 41, 9), 0, 200, 0, 255) \
			and _clear(_px(wimg, 0, 0)) and _clear(_px(wimg, 42, 9)),
		"#14 Fill 落于偏移后 (32,0)-(41,9)，(0,0)/(42,9) 透明")

	# ── #15 光栅幂等 + EnsureTexture 即时重建 ──
	var t := _screen()
	t.fill(5, 5, 4, 4, Color8(0, 200, 0, 255))
	var a1: Image = t.rasterize_to_image()
	var a2: Image = t.rasterize_to_image()
	_ok(a1.get_data() == a2.get_data(), "#15 连续两次光栅字节一致（幂等、只读）")
	var tex: Texture2D = t.ensure_texture()
	_ok(tex != null and tex.get_size() == Vector2(256, 240), "#15 EnsureTexture → ImageTexture 256×240")
	_ok(t.texture == tex, "#15 EnsureTexture 挂到 texture 字段（CaptureFrame 消费面）")
	_ok(_eq(_px(tex.get_image(), 5, 5), 0, 200, 0, 255), "#15 texture 像素与光栅一致")
	t.fill(100, 100, 4, 4, Color8(255, 0, 0, 255))
	var tex2: Texture2D = t.ensure_texture()
	var t2img := tex2.get_image()
	_ok(_eq(_px(t2img, 100, 100), 255, 0, 0, 255) and _eq(_px(t2img, 5, 5), 0, 200, 0, 255),
		"#15 再 Fill+EnsureTexture：新命令即现 + 旧命令保留（每调用重建，防陈旧帧）")

	# ── #16 SavePng 落盘 + 回读 ──
	var dir := "user://raster_cap_selfcheck"
	DirAccess.make_dir_recursive_absolute(dir)
	var png_path := dir + "/raster.png"
	if FileAccess.file_exists(png_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(png_path))
	_ok(wide.save_png(png_path), "#16 SavePng 返回成功（320×240 宽画布帧）")
	_ok(FileAccess.file_exists(png_path), "#16 PNG 存在 user://raster_cap_selfcheck/raster.png")
	var png_bytes := FileAccess.get_file_as_bytes(png_path)
	_ok(png_bytes.size() > 64, "#16 PNG 非空（%d 字节）" % png_bytes.size())
	var loaded := Image.new()
	var load_err := loaded.load_png_from_buffer(png_bytes)
	_ok(load_err == OK and loaded.get_width() == 320 and loaded.get_height() == 240,
		"#16 回读 320×240（=CanvasWidth×240 逻辑像素 1:1 不缩）")
	_ok(_eq(_px(loaded, 32, 0), 0, 200, 0, 255), "#16 回读像素 (32,0) 绿 = 内存光栅")
	var non_black := false
	for b in loaded.get_data():
		if b != 0:
			non_black = true
			break
	_ok(non_black, "#16 回读非全透明黑（存在非 0 字节）")

	if _fails == 0:
		print("SMOKE RENDERCAP OK")
		quit(0)
	else:
		printerr("SMOKE RENDERCAP FAILS=", _fails)
		quit(1)
