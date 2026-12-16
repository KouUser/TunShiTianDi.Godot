# 实际窗口验证。需要桌面和可回读的渲染器。
# Godot --path . -s res://tests/smoke/native_display_smoke.gd
extends SceneTree

const Validation := preload("res://tests/smoke/native_smoke_validation.gd")
const MAX_SETTLE_FRAMES: int = 30


func _mode_name(mode: int) -> String:
	match mode:
		DisplayServer.WINDOW_MODE_WINDOWED: return "Windowed"
		DisplayServer.WINDOW_MODE_MINIMIZED: return "Minimized"
		DisplayServer.WINDOW_MODE_MAXIMIZED: return "MaximizedWindow"
		DisplayServer.WINDOW_MODE_FULLSCREEN: return "FullScreenWindow"
		DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN: return "ExclusiveFullScreen"
		_: return "Unknown(%d)" % mode


func _native_output() -> String:
	var args: Array = OS.get_cmdline_user_args()
	var index: int = args.find("--native-output")
	if index >= 0 and index + 1 < args.size():
		return String(args[index + 1])
	return "user://DisplayVerification"


func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("Unable to write " + path)
		return
	f.store_string(text)
	f.close()


var _fails: int = 0


func _ok(cond: bool, label: String) -> void:
	if cond:
		print("  ok  ", label)
	else:
		_fails += 1
		push_error("  FAIL " + label)


func _initialize() -> void:
	print("── SD-A native display smoke（NativeDisplaySmoke.cs 移植）──")
	var app: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	for i in MAX_SETTLE_FRAMES:
		await process_frame

	app.set_process(false)
	_ok(app.records_active and app.menu is RecordPanel, "boot directly to main menu")
	GameOpening.validation_restart_original_title(app, true)
	app.title_clock.frame = 300
	var output: String = _native_output()
	DirAccess.make_dir_recursive_absolute(output)

	var window_size: Vector2i = DisplayServer.window_get_size()   # Screen.width/height
	var desktop_size: Vector2i = DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())  # Display.main.systemWidth/Height
	var window_mode: int = DisplayServer.window_get_mode()
	var vsync := DisplayServer.window_get_vsync_mode()
	_ok(vsync == DisplayServer.VSYNC_ENABLED, "fullscreen VSync enabled")
	var fullscreen: bool = window_mode == DisplayServer.WINDOW_MODE_FULLSCREEN
	var viewport: Rect2 = GameDisplay.frame_rect(window_size.x, window_size.y)
	var passed: bool = fullscreen \
		and window_mode == DisplayServer.WINDOW_MODE_FULLSCREEN \
		and window_size.x == desktop_size.x and window_size.y == desktop_size.y \
		and (absf(viewport.size.y - float(window_size.y)) < 0.5 \
			or absf(viewport.size.x - float(window_size.x)) < 0.5)

	await _present(app)
	var photo := root.get_texture().get_image()
	_ok(photo.get_size() == window_size and window_size == desktop_size, "desktop-sized viewport readback")
	_ok(photo.save_png(output.path_join("fullscreen.png")) == OK, "save real fullscreen capture")
	await _verify_text(app, output, 300, photo.get_height() / 2)
	await _verify_text(app, output, 10620, 0)
	app.title_clock.frame = 300

	# 检查再次合成的真实视口，覆盖窗口切换后可能残留的黑帧。
	await _present(app)
	var screen := root.get_texture().get_image()
	_ok(screen.get_size() == window_size, "captured frame uses desktop resolution")
	var screenshot_has_content := false
	for y in range(0, screen.get_height(), 4):
		for x in range(0, screen.get_width(), 4):
			if screen.get_pixel(x, y).v > 0.1:
				screenshot_has_content = true
				break
		if screenshot_has_content:
			break
	await _verify_world(app, output)

	passed = passed and screenshot_has_content and _fails == 0

	var report: Dictionary = {
		"passed": passed,
		"fullscreen": fullscreen,
		"vsyncEnabled": vsync == DisplayServer.VSYNC_ENABLED,
		"screenshotHasContent": screenshot_has_content,
		"mode": _mode_name(window_mode),
		"width": window_size.x,
		"height": window_size.y,
		"desktopWidth": desktop_size.x,
		"desktopHeight": desktop_size.y,
		"viewport": {"x": viewport.position.x, "y": viewport.position.y,
			"width": viewport.size.x, "height": viewport.size.y},
	}
	_write_text(output.path_join("display-smoke.json"), JSON.stringify(report, "\t"))

	_ok(passed, ("Default fullscreen verification (fullscreen=%s mode=%s %dx%d desktop=%dx%d " +
			"viewport=%s content=%s)") % [str(fullscreen), _mode_name(window_mode),
			window_size.x, window_size.y, desktop_size.x, desktop_size.y,
			str(viewport), str(screenshot_has_content)])
	print("Default fullscreen verification: ", passed, " ", window_size.x, "x", window_size.y)
	print("── SD-A display smoke done, fails=", _fails, " ──")
	if _fails == 0:
		print("SMOKE SD-A OK")
	else:
		print("SMOKE SD-A PARTIAL ", _fails)
	quit(0 if _fails == 0 else 1)


func _present(app: GameApplication) -> void:
	app.render_frame()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw


func _has_ink(photo: Image, first_y: int) -> bool:
	for y in range(first_y, photo.get_height(), 4):
		for x in range(0, photo.get_width(), 4):
			if photo.get_pixel(x, y).v > 0.12:
				return true
	return false


func _verify_text(app: GameApplication, output: String, tick: int, first_y: int) -> void:
	app.title_clock.frame = tick
	await _present(app)
	var photo := root.get_texture().get_image()
	_ok(_has_ink(photo, first_y), "visible text at title frame %d" % tick)
	if first_y == 0:
		photo.save_png(output.path_join("attract.png"))
	var text_layer: Control = app.title_scene.get_node("Headings" if tick == 300 else "Introduction")
	_ok(text_layer.is_visible_in_tree(), "title text layer is active")
	text_layer.hide()
	await RenderingServer.frame_post_draw
	_ok(not _has_ink(root.get_texture().get_image(), first_y),
			"no duplicate text on background at frame %d" % tick)
	text_layer.show()


func _verify_world(app: GameApplication, output: String) -> void:
	GameDisplay.toggle_fullscreen()
	for i in 6:
		await process_frame
	var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var outer := Rect2i(DisplayServer.window_get_position_with_decorations(),
			DisplayServer.window_get_size_with_decorations())
	_ok(area.encloses(outer), "window fits usable screen area")
	app.begin_new_game()
	Validation.validation_teleport(app, 386, 387, 0x7f, 2)
	for size in [Vector2i(768, 720), Vector2i(512, 480), Vector2i.ZERO]:
		if size == Vector2i.ZERO:
			GameDisplay.toggle_fullscreen()
		else:
			DisplayServer.window_set_size(size)
		for i in 6:
			await process_frame
		await _present(app)
		var world := app.world_scene
		var window := DisplayServer.window_get_size()
		_ok(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED,
				"VSync remains enabled at %s" % window)
		var rect := GameDisplay.frame_rect(window.x, window.y)
		var ui_scale := rect.size.y / PixelScreen.HEIGHT
		var display: Sprite2D = world.get_node("Display")
		# Display 显示的是合成后的纹理，底图视口单独保留固定倍率。
		var extent := display.texture.get_size() * display.global_scale
		_ok(world.visible and is_equal_approx(world.scale.x, GameDisplay.art_scale(ui_scale))
				and is_equal_approx(ui_scale, app.ui_scene.ratio)
				and (display.global_position + extent / 2).is_equal_approx(Vector2(window) / 2)
				and extent.y >= rect.size.y - 0.5,
				"map covers frame and UI retains scale at %s" % window)
		if size == Vector2i.ZERO:
			_ok(DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
					and extent.x + 1.0 >= window.x, "fullscreen map spans the desktop")
			root.get_texture().get_image().save_png(output.path_join("world-fullscreen.png"))
	GameMenus.show_commands(app)
	await _present(app)
	var center := Vector2(app.ui_scene.canvas_width, PixelScreen.HEIGHT) * 0.5
	_ok(app.ui_scene.visible and (app.ui_scene.position + center * app.ui_scene.ratio).is_equal_approx(
			Vector2(GameDisplay.render_size()) * 0.5), "first menu stays centered at UI scale")
	await _verify_doors(app, output)


func _verify_doors(app: GameApplication, output: String) -> void:
	# 模拟 7 个 tick 后恰好差一步到门口，随后一帧补算上限 15 个 tick。
	Validation.validation_teleport(app, 456, 24, 5, 2)
	app.held_field_buttons = FieldInputRules.DOWN
	app.move_direction(2)
	app.advance_world_movement(7)
	app.advance_world_movement(15)
	_ok(app.state.place == 127 and app.state.x == 380 and app.state.y == 377 and not app.moving,
			"delayed frame stops on the door landing")
	app.advance_world_movement(1)
	_ok(app.moving and app.state.y == 378, "held direction continues on the next frame")
	app.held_field_buttons = 0

	# 使用真实入口及配对出口。步行到达后应在同一次调用内更新位置、返回栈和相机。
	app.state.returns.clear()
	for hop in [
		["house", 127, 380, 377, 5, 456, 24, 1],
		["village", 5, 456, 25, 127, 380, 377, 0],
		["city", 0, 295, 123, 126, 31, 142, 1],
		["outside-city", 126, 31, 144, 0, 295, 123, 0],
		["fort", 0, 274, 122, 124, 24, 238, 1],
		["outside-fort", 124, 24, 240, 0, 274, 122, 0],
		["cave", 0, 122, 117, 23, 63, 515, 0],
		["outside-cave", 23, 64, 515, 0, 122, 117, 0],
		["stairs", 9, 8, 388, 9, 64, 391, 0],
		["stairs-return", 9, 63, 391, 9, 8, 389, 0],
	]:
		Validation.validation_teleport(app, hop[2], hop[3], hop[1], 2)
		var behavior := app.database.behavior_at(hop[2], hop[3], app.navigation.category(hop[1]),
				app.state.map_variants, hop[1])
		app.complete_world_step_scene(behavior)
		_ok(app.mode == ScreenMode.WORLD and app.visual_stages == null and not app.moving
				and app.state.place == hop[4] and app.state.x == hop[5] and app.state.y == hop[6]
				and app.state.returns.size() == hop[7] and app.visual_x == hop[5] * 16
				and app.visual_y == ViewportRules.tile_y_to_pixel_y(hop[6]),
				"immediate arrival at " + hop[0])
		app.render_frame()
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_ok(app.world_scene.visible and _has_ink(image, 0), "first frame visible at " + hop[0])
		image.save_png(output.path_join(hop[0] + ".png"))
