extends SceneTree

var failures := 0

func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		push_error("FAIL: " + label)

func _initialize() -> void:
	# ---- shim 数值/值类型语义 ----
	_check(roundi(-2.5) == -3 and roundi(2.5) == 3
		and roundi(0.5) == 1 and roundi(-0.5) == -1,
		"roundi 四舍五入远离零")
	_check(floori(-1.5) == -2 and ceili(-1.5) == -1, "Floor/CeilToInt")
	_check(clampf(2.0, 0.0, 1.0) == 1.0 and clampf(-1.0, 0.0, 1.0) == 0.0, "clampf 钳制 0..1")
	_check(lerpf(0.0, 10.0, clampf(2.0, 0.0, 1.0)) == 10.0 and lerpf(0.0, 10.0, clampf(0.25, 0.0, 1.0)) == 2.5, "lerpf+clampf 钳制 t")
	var ca := Color8(1, 2, 3, 4)
	var cb := ca
	cb.r8 = 9
	_check(ca.r8 == 1 and cb.r8 == 9 and ca.is_equal_approx(Color8(1, 2, 3, 4)) and not ca.is_equal_approx(cb),
		"Color clone/Equals 值语义")
	_check(ca == Color(1.0 / 255.0, 2.0 / 255.0, 3.0 / 255.0, 4.0 / 255.0), "Color.to_color")
	var ri := Rect2i(4, 6, 10, 8)
	_check(ri.position.x == 4 and ri.end.x == 14 and ri.position.y == 6 and ri.end.y == 14, "Rect2i xMin/xMax/yMin/yMax")
	ri.end = Vector2i(20, ri.end.y)
	_check(ri.position.x == 4 and ri.size.x == 16, "Rect2i xMax setter")
	_check(ScreenFade.tint(0.5).r8 == 128 and ScreenFade.tint(2.0).r8 == 255, "ScreenFade.Tint")

	# ---- 调色板（PixelScreen oracle 路径依赖）----
	_check(PaletteDisplay.index(Color8(255, 255, 255, 255)) == 0x20,
		"palette.json 加载（白 → 0x20）")

	# ---- PixelScreen 命令流：Clear + 3 命令 + Present ----
	var screen := PixelScreen.new()
	var black := Color8(0, 0, 0, 255)
	screen.clear(black)
	_check(screen.commands.size() == 0 and screen.draw_layer == "Menu", "Clear：0 命令、DrawLayer=Menu")
	screen.fill(10, 10, 20, 5, Color8(29, 30, 28, 255))
	screen.window_backdrop(40, 20, 100, 50)
	screen.draw_text("ABC", 44, 24, 40, 8, 8, Color8(255, 255, 255, 255))
	_check(screen.commands.size() == 3, "Fill+WindowBackdrop+DrawText → Commands.size()==3")
	screen.present()
	_check(screen.commands.size() == 3, "Present 后 Commands.size() 仍为 3")
	var fill_cmd: PixelDrawCommand = screen.commands[0]
	var backdrop_cmd: PixelDrawCommand = screen.commands[1]
	var text_cmd: PixelDrawCommand = screen.commands[2]
	_check(fill_cmd.x == 10 and fill_cmd.y == 10 and fill_cmd.width == 20 and fill_cmd.height == 5
		and fill_cmd.layer == "Menu" and fill_cmd.color.is_equal_approx(Color8(29, 30, 28, 255)),
		"Fill 命令字段")
	_check(backdrop_cmd.width == 100 and backdrop_cmd.window_bounds.size.x == 100
		and backdrop_cmd.window_bounds.position.x == 40, "WindowBackdrop 命令 + WindowBounds")
	_check(text_cmd.text == "ABC" and text_cmd.font_size == 8 and text_cmd.horizontal == HORIZONTAL_ALIGNMENT_LEFT and text_cmd.vertical == VERTICAL_ALIGNMENT_TOP
		and text_cmd.color.is_equal_approx(Color8(255, 255, 255, 255)), "DrawText 命令字段")
	var wide := PixelScreen.new(320, true)
	wide.clear(black)
	wide.fill(0, 0, 4, 4, black)
	var wide_cmd: PixelDrawCommand = wide.commands[0]
	_check(wide_cmd.x == 32 and wide.canvas_width == 320, "centerCoordinates：X += (320-256)/2 = 32")

	# ---- CaptureFrozenText / CopyFrozenText（值拷贝语义核查点）----
	var cap := PixelScreen.new()
	cap.capture_frozen_text = true
	cap.clear(black)
	cap.draw_text("X", 2, 2, 8, 8, 8, Color8(255, 255, 255, 255))
	var snap := cap.copy_frozen_text()
	_check(snap != null and snap.labels.size() == 1 and snap.canvas_width == PixelScreen.WIDTH,
		"CopyFrozenText：1 label、CanvasWidth=256")
	var list_text: PixelDrawCommand = cap.commands[0]
	var snap_text: PixelDrawCommand = snap.labels[0]
	snap_text.frozen_text_owner = 7  # 模拟 FrozenTextFrame.Append 改副本
	_check(list_text.frozen_text_owner == 0 and snap_text.frozen_text_owner == 7,
		"快照 Labels 独立拷贝（改快照不影响命令列表）")

	var view: WorldScene = load("res://game/world/world.tscn").instantiate()
	view.set_brightness(0.5)
	_check(view.modulate == Color(0.5, 0.5, 0.5, 1.0), "set_brightness → modulate")
	view.free()

	# 原图自带的黑色要保留，透明区域不能长出额外的边。
	var pixels := PixelImage.transparent_pixels(16 * 16)
	pixels[2 * 16 + 7] = Color.BLACK
	pixels[3 * 16 + 6] = Color.WHITE
	var pose := PixelImage.from_sprite_pixels(16, 16, pixels)
	var image := pose.source_texture.get_image()
	_check(image.get_size() == Vector2i(16, 16) and image.get_pixel(7, 2) == Color.BLACK
		and image.get_pixel(7, 3).a8 == 0, "原生帧保留原黑色与邻接透明像素")
	var actors := BattleCharacterArt.new(RomDatabase.load_data())
	var fallen := actors.fallen_frame(pose)
	var expected := PixelImage.transparent_pixels(16 * 16)
	expected[15 * 16 + 13] = Color.BLACK
	expected[14 * 16 + 12] = Color.WHITE
	_check(fallen.width == 16 and fallen.height == 16 and fallen.pixels == expected,
		"倒地帧顺时针旋转并对齐基线，无额外像素")

	print("RENDER SMOKE " + ("OK" if failures == 0 else "FAILED failures=" + str(failures)))
	quit(0 if failures == 0 else 1)
