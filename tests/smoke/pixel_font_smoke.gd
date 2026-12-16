extends SceneTree
## 窗口实测。回读整块文字，检查每个点阵格内的像素是否完全一致。
const V = preload("res://tests/smoke/native_smoke_validation.gd")
var app: GameApplication
var errors := 0
var output := "user://PixelFont"


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, msg: String) -> void:
	if not ok:
		printerr("FAIL ", msg)
		errors += 1


func _label(parent: Node, caption: String) -> Label:
	for node in parent.find_children("*", "Label", true, false):
		if node.is_visible_in_tree() and node.text == caption:
			return node
	return null


func _capture(tag: String) -> Image:
	app.render_frame()
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	check(image.save_png(output.path_join(tag + ".png")) == OK, "save " + tag)
	return image


func _check_dots(frame: Image, filtered: Image, label: Label) -> void:
	var dot := roundi(app.world_scene.scale.x)
	check(frame.get_size() == filtered.get_size(), "CRT keeps viewport size")
	check(label.scale.is_equal_approx(app.world_scene.scale), "text and world scale")
	var point := Vector2i(label.global_position.round())
	if root.snap_2d_transforms_to_pixel:
		# 触屏 1080p 下菜单原点和文字都可能落在半像素上。渲染时父子变换分别取整。
		point = Vector2i(label.get_parent().global_position.round() + label.position.round())
	var grid := label.get_theme_font_size(&"font_size")
	var font := label.get_theme_font(&"font")
	var width := roundi(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, grid).x)
	var colors := {}
	var mixed := 0
	var changed := 0
	var shifted := 0
	for y in grid:
		for x in width:
			var at := point + Vector2i(x, y) * dot
			var color := frame.get_pixelv(at)
			colors[color] = true
			for j in dot:
				for i in dot:
					var pixel := at + Vector2i(i, j)
					if frame.get_pixelv(pixel) != color:
						mixed += 1
					# CRT 使同一点阵格内的亮度有变化，但每个像素仍应属于原来的笔画或底色。
					var after := filtered.get_pixelv(pixel)
					if (after.get_luminance() > 0.5) != (color.get_luminance() > 0.5):
						shifted += 1
					if color.get_luminance() > 0.5 and after.get_luminance() < 0.95:
						changed += 1
	print("grid ", frame.get_size(), " dot=", dot, " cells=", width * grid,
			" colors=", colors.size(), " mixed=", mixed)
	check(colors.size() == 2 and mixed == 0, "opaque text, nearest sampling")
	check(changed > 0 and shifted == 0, "CRT scanlines visible without moving text pixels")


func _open_display() -> void:
	app.show_field_command_menu(GameMenus.FieldCommand.SETTINGS)
	GameMenus.show_field_settings(app)
	var menu: MenuPanel = app.menu
	menu.selection = menu.entries.find_custom(func(item): return item.menu_label == "画面设置")
	check(menu.selection >= 0, "display submenu present")
	if menu.selection >= 0:
		menu.entries[menu.selection].selected.call()


func _font_option(enabled: bool) -> void:
	_open_display()
	var row: int = app.menu.entries.find_custom(func(item): return item is FieldSettings.Option and item.caption == "像素字体")
	check(row >= 0, "pixel font option present")
	if row < 0:
		return
	app.menu.selection = row
	var entry = app.menu.entries[row]
	check(entry.adjust(1 if enabled else -1), "font toggle changes")
	check(GameplaySettings.pixel_font() == enabled and entry.value_text == ("开启" if enabled else "关闭"),
			"font setting value")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Requires a display")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var at := args.find("--native-output")
	if at >= 0 and at + 1 < args.size():
		output = args[at + 1]
	DirAccess.make_dir_recursive_absolute(output)
	GameplaySettings.settings_path = output.path_join("settings.json")
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	check(GameplaySettings.pixel_font(), "pixel font is the default")
	# 调整字体会重读独立配置，不能沿用上次截图时留下的滤镜开关。
	GameplaySettings.set_crt_filter(false)
	GameplaySettings.set_pixel_font(false)
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	app.ui_scene.frozen = true
	app.begin_new_game()
	V.validation_teleport(app, 386, 387, 0x7F, 2)
	root.mode = Window.MODE_WINDOWED
	for size in [Vector2i(1024, 960), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = size
		for i in 4:
			await process_frame
		check(root.size == size, "window size " + str(size))
		var prefix := str(size.x) + "-"
		_open_display()
		await _capture(prefix + "normal")
		_font_option(true)
		var crt_row: int = app.menu.entries.find_custom(func(item):
			return item is FieldSettings.Option and item.caption == "CRT滤镜")
		check(crt_row >= 0, "CRT menu")
		if crt_row < 0:
			quit(1)
			return
		var crt: FieldSettings.Option = app.menu.entries[crt_row]
		var shot := await _capture(prefix + "settings")
		check(not app.crt_layer.visible and crt.value_text == "关闭", "unfiltered image")
		crt.adjust(1)
		var filtered := await _capture(prefix + "settings-crt")
		check(app.crt_layer.visible and crt.value_text == "开启", "filtered image")
		crt.adjust(-1)
		var label := _label(app.ui_scene, "像素字体")
		check(label != null, "pixel font menu")
		if label != null:
			_check_dots(shot, filtered, label)
		GameMenus.show_commands(app)
		await _capture(prefix + "menu")
		app.return_to_world()
		app.say("黄巾贼正攻打青州，我们兄弟三人这就赶去救援！\n二弟、三弟，先在楼桑村准备好兵粮和装备。", 166, Callable())
		app.dialogue.complete_typing_for_validation()
		await _capture(prefix + "dialogue")
		for portrait in [true, false]:
			app.dialogue.portrait = portrait
			app.dialogue.current = "一二三四五六七八九十".repeat(3).left(24 if portrait else 30)
			app.dialogue.complete_typing_for_validation()
			var body: String = app.dialogue.current
			await _capture(prefix + ("portrait" if portrait else "narration"))
			var line := _label(app.ui_scene, body)
			check(line != null, "full line")
			if line != null:
				var edge := line.global_position.x + body.length() * line.get_theme_font_size("font_size") * line.scale.x
				var frame := DialoguePanel.field_frame(app.ui_scene.canvas_width)
				check(edge <= root.size.x * 0.5 + (frame.end.x - 128) * app.ui_scene.ratio, "dialogue width")
		app.dialogue = null
		app.return_to_world()
		_font_option(false)
		await _capture(prefix + "restored")
		var normal := _label(app.ui_scene, "像素字体")
		check(normal != null and normal.get_theme_font("font") == UiSkin.FONT and normal.scale == Vector2.ONE,
				"normal font and scale")
		app.return_to_world()

	GameplaySettings.settings.pixel_font = true
	app.set_process(true)
	GameBattle.start_fixed_battle(app, 0)
	for i in 900:
		if V.validation_has_battle(app) and V.validation_battle_phase(app) == BattlePhase.FIRST_COMMAND:
			break
		if V.validation_is_dialogue(app):
			V.validation_confirm(app)
		await process_frame
	check(V.validation_battle_phase(app) == BattlePhase.FIRST_COMMAND, "battle menu")
	app.set_process(false)
	await _capture("battle")
	var officer := _label(app.battle_scene, "刘备")
	check(officer != null and officer.get_global_transform().get_scale().is_equal_approx(
			Vector2.ONE * GameDisplay.art_scale(app.ui_scene.ratio)), "battle unit readout")
	print("Pixel font errors=", errors)
	quit(0 if errors == 0 else 1)
