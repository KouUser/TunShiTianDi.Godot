extends SceneTree
## 标题脚本独立驱动 Godot 节点。用原始帧表的输出核对所有扫描阶段和介绍页。
var failures := 0
var checks := 0


func _ok(pass_check: bool, message: String) -> void:
	checks += 1
	if not pass_check:
		failures += 1
		printerr("FAIL ", message)


func _structural_frames(attract_start: int) -> Array:
	return [
		[0, 0, 0, "黑场0"], [10, 0, 0, "黑场10"],
		[20, 0, 1, "扫描20"], [60, 0, 1, "扫描60"], [100, 0, 1, "扫描100"],
		[140, 0, 1, "扫描淡出140"], [147, 0, 1, "扫描147"],
		[148, 1, 1, "logo148"], [187, 1, 1, "logo187"], [200, 1, 1, "caption200"],
		[227, 1, 1, "logo227"], [228, 1, 1, "静置标题228"], [400, 1, 1, "静置标题400"],
		[attract_start - 1, 1, 1, "静置标题末帧2205"],
		# 注意 Draw 的 `frame <= attractStartFrame` 边界：attract_start(2206) 仍是静置全卡页。
		[attract_start, 1, 1, "静置全卡2206"], [attract_start + 1, 0, 1, "attract全卡页2207"],
		[attract_start + 294, 1, 1, "attract文字2500"], [3020, 1, 1, "全卡淡出3020"],
		[3230, 0, 0, "g0未display空帧"], [3240, 0, 1, "g0头像滑入3240"],
		[4200, 1, 1, "g0头像+文字4200"], [5400, 1, 1, "g1头像+文字5400"],
		[6030, 0, 1, "g2头像6030"], [8900, 1, 1, "g4头像+文字8900"],
		[9500, 0, 0, "g5空页9500"], [9800, 1, 0, "g5纯文字9800"],
		[10800, 1, 0, "终局淡出10800"], [10827, 1, 0, "末帧10827"],
	]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# 下方基准使用思源宋体的连续坐标。点阵字的整格对齐由 pixel_font_smoke 检查。
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	GameplaySettings.settings.pixel_font = false
	var app: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	_ok(app.records_active and app.menu is RecordPanel, "启动直接进入主界面")
	GameOpening.validation_restart_original_title(app, true)
	var view: TitleView = app.title_view
	_check_font(app)
	var source := PixelScreen.new()
	source.rasterize = false
	var frames := _structural_frames(view.data.attract_start_frame)
	for i in 32:
		frames.append([20 + i * 4, -1, -1, "scan" + str(i)])
	# 逆序返回标题和滑入中段，检查多页切换是否残留旧字或头像。
	for frame in [10827, 300, 4590, 5420, 7510, 9820, 3235, 3242, 4590, 300, 0]:
		frames.append([frame, -1, -1, "return" + str(frame)])
	for spec in frames:
		var frame: int = spec[0]
		var tag: String = spec[3]
		app.title_clock.frame = frame
		app.title_accumulator = 0.25
		app.render_frame()
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
		var scene := app.title_scene
		_ok(scene.is_visible_in_tree() and not app.ui_scene.visible, tag + " 标题场景唯一")
		_ok(not app.ui_scene.visible and not app.world_scene.visible \
				and not app.has_node("UiLayer"), tag + " 不向旧画布提交命令")
		source.clear(Color8(0, 0, 0, 255))
		CanvasReference.draw_title(view, source, frame, 0.25)
		var texts := []
		var images := []
		for command in source.commands:
			if not command.text.is_empty():
				texts.append(command)
			elif command.texture != null:
				images.append(command)
		var labels := []
		for node in scene.find_children("*", "Label", true, false):
			if node.is_visible_in_tree():
				labels.append(node)
		var sprites := []
		for node in scene.find_children("*", "Sprite2D", true, false):
			if node.is_visible_in_tree():
				sprites.append(node)
		_ok(labels.size() == texts.size(), tag + " 可见字数 %d/%d" % [labels.size(),texts.size()])
		var ratio: float = scene.get_node("Art").scale.x
		for i in mini(labels.size(), texts.size()):
			var label: Label = labels[i]
			var command = texts[i]
			_ok(label.text == command.text, tag + " 内容 " + str(i))
			var fs := maxi(1, roundi(command.font_size * ratio))
			_ok(label.get_theme_font_size(&"font_size") == fs, tag + " 字号 " + str(i))
			var pos := Vector2(command.x,command.y) * ratio
			if command.horizontal == HORIZONTAL_ALIGNMENT_CENTER and command.vertical == VERTICAL_ALIGNMENT_CENTER:
				var font := label.get_theme_font(&"font")
				var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				pos += Vector2(command.width * ratio - width, (command.height - command.font_size) * ratio) * 0.5
			_ok(label.position.distance_to(pos) < 0.01, tag + " 位置 %d %s / %s scale=%s" % [i, label.position, pos, ratio])
			var color: Color = label.modulate * label.get_parent().modulate
			_ok(color.to_rgba32() == command.color.to_rgba32(), tag + " 字色 " + str(i))
		if frame >= 148 and images.size() == 1 and images[0].width == 240 and images[0].height == 88:
			_ok(sprites.size() == 2 and sprites[0].region_rect == Rect2(8,8,240,72) \
					and sprites[1].region_rect == Rect2(8,80,240,16), tag + " 两段图案拼合完整")
		else:
			_ok(sprites.size() == images.size(), tag + " 精灵数量")
			for i in mini(sprites.size(), images.size()):
				var sprite: Sprite2D = sprites[i]
				var c = images[i]
				_ok(sprite.texture == c.texture and sprite.region_rect == Rect2(c.source_x, c.source_y, c.width, c.height) \
						and sprite.position == Vector2(c.x, c.y) and sprite.flip_h == c.flip_x,
						tag + " 图案裁剪与位置 " + str(i))
				var color: Color = sprite.modulate * sprite.get_parent().modulate
				_ok(color.to_rgba32() == c.color.to_rgba32(), tag + " 图案亮度 " + str(i))
	app.show_records()
	app.render_frame()
	_ok(not app.title_scene.visible and app.ui_scene.visible, "存档界面不残留标题")
	source.dispose()
	app.queue_free()
	await process_frame
	print("SMOKE native_title ", "OK" if failures == 0 else "FAILED", " CHECKS=", checks, " FAILS=", failures)
	quit(0 if failures == 0 else 1)


## 直接检查随包 FontFile 的 RID，系统字体回退不能掩盖字库缺失。
func _check_font(app: GameApplication) -> void:
	var font := app.title_scene.get_node("Introduction").get_theme_font(&"font") as FontFile
	_ok(font != null and font == UiSkin.FONT, "开场介绍与菜单使用同一字体")
	if font == null:
		return
	var server := TextServerManager.get_primary_interface()
	var rid := font.get_rids()[0]
	var all_chars := app.database.glyphs.duplicate()
	var intro_chars := {}
	var lines := PackedStringArray()
	for code in app.database.reference_characters.values():
		all_chars[code] = true
	for row in app.title_view.data.text_rows:
		var line := ""
		for glyph in row.glyphs:
			if glyph.space:
				line += " "
				continue
			_ok(app.database.reference_characters.has(glyph.code), "开场字码 %04X" % glyph.code)
			var code := app.database.reference_character(glyph.code)
			intro_chars[code] = true
			line += String.chr(code)
		lines.append(line)
	_ok(lines.has("中山靖王刘胜之后") and lines.has("被后世尊为武圣"), "靖、圣的编码和原文")
	var missing := ""
	for code in all_chars:
		if not server.font_has_char(rid, code):
			missing += String.chr(code)
	_ok(missing.is_empty(), "原版、汉化和计策字库缺字 " + missing)
	for code in intro_chars:
		_ok(server.font_get_glyph_index(rid, 42, code, 0) != 0, "开场缺字 " + String.chr(code))
	print("Font coverage: ", lines.size(), " rows, ", intro_chars.size(), " visible characters, ",
			all_chars.size(), " combined, missing ", missing.length())
