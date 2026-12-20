extends SceneTree
## 窗口模式逐像素对照场景着色器，逻辑坐标覆盖窄屏、宽屏和负相机位置。
## 无图形设备时验证同一组场景、材质参数和裁剪框。

var app: GameApplication
var target: SubViewport
var scene: TransitionScene
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _ok(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		printerr("FAIL ", message)


func _frame(width: int, color: Color, stripe := false) -> SceneCapture:
	var surface := SceneCapture.new(app, width, true)
	var viewport := surface.viewport
	viewport.size = Vector2i(width, 240)
	viewport.canvas_transform = Transform2D.IDENTITY
	var fill := ColorRect.new()
	fill.color = color
	fill.size = viewport.size
	viewport.add_child(fill)
	if stripe:
		var strip := ColorRect.new()
		strip.color = Color.BLUE
		strip.size = Vector2(width, 8)
		viewport.add_child(strip)
	return surface


func _output(stage: GameTransitions.VisualStage, snap: GameTransitions.VisualSnapshot) -> Image:
	scene.present_frame(app, stage, snap)
	scene.transform = Transform2D.IDENTITY
	_ok(scene.is_presenting() and scene.visible, "Transition scene visible")
	_ok(scene.get_node("Image").size == Vector2(snap.width, 240), "Full logical area")
	if DisplayServer.get_name() == "headless":
		return null
	target.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	return target.get_texture().get_image()


func _compare(picture: Image, stage: GameTransitions.VisualStage, tag: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_ok(picture != null and picture.get_size() == target.size, tag + " viewport")
	if picture == null:
		return
	var width := target.size.x
	var mismatches := 0
	var first := ""
	var frame := stage.encounter_frame
	var enabled := frame < 0 or TransitionRules.encounter_rendering_enabled(frame)
	var arc_pixels := 0
	var backdrop := PaletteDisplay.color(0x16)
	for y in 240:
		var mask := TransitionRules.encounter_pattern_row_keep_mask(frame, y + app.transition_camera_y)
		for x in width:
			var expected := Color.RED
			if not enabled or stage.black:
				expected = Color.BLACK
			elif frame >= 30:
				var keep := (mask & (128 >> ((x + app.transition_camera_x) & 7))) != 0
				if stage.source_chr_wipe:
					expected = Color.GREEN if keep else Color.RED
				elif not keep:
					expected = Color.BLACK
			elif stage.sima_thunder:
				expected = Color.BLACK
			elif stage.field_backdrop_code >= 0:
				expected = backdrop
			elif stage.field_redraw_bottom_rows >= 0:
				expected = Color.BLUE if y >= 240 - 16 * stage.field_redraw_bottom_rows else Color.RED
			elif tag == "scroll":
				expected = Color.BLUE if y >= 3 and y < 11 else Color.RED
			var actual := picture.get_pixel(x, y)
			if stage.sima_thunder and tag != "no-match":
				# 全画幅的底光必须抵达四条边，电弧可以更亮。前景仍按原像素精确比对。
				if actual.r8 > 245 and actual.g8 > 245 and actual.b8 > 245:
					arc_pixels += 1
				if actual.r8 >= 99 and actual.g8 >= 125 and actual.b8 >= 151:
					continue
				expected = Color(0.396, 0.498, 0.6)
			if actual.to_rgba32() != expected.to_rgba32():
				if mismatches == 0:
					first = "(%d,%d) %s expected %s" % [x, y, actual, expected]
				mismatches += 1
	_ok(mismatches == 0, "%s mismatches=%d %s" % [tag, mismatches, first])
	if stage.sima_thunder and tag != "no-match":
		_ok(arc_pixels > 0 and arc_pixels < width * 24, tag + " lightning arcs over visible background")


func _verify(width: int) -> void:
	target.size = Vector2i(width, 240)
	var snapshot := GameTransitions.VisualSnapshot.new()
	snapshot.width = width
	var red := _frame(width, Color.RED)
	var black := _frame(width, Color.BLACK)
	var green := _frame(width, Color.GREEN)
	var blue := _frame(width, Color.BLUE)
	var stripe := _frame(width, Color.RED, true)
	app.transition_camera_x = -9 if width == 256 else 13
	app.transition_camera_y = 17 if width == 256 else -23
	app.redraw_before_background = GameTransitions.VisualSnapshot.new()
	app.redraw_before_background.frame = red
	app.redraw_after_background = GameTransitions.VisualSnapshot.new()
	app.redraw_after_background.frame = blue
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	for tag in ["black", "pass", "flash", "reference", "no-match", "backdrop", "redraw", "scroll"]:
		var stage := GameTransitions.VisualStage.new()
		snapshot.frame = red
		snapshot.panorama = null
		snapshot.scroll = 0
		match tag:
			"black": stage.black = true
			"flash", "reference", "no-match":
				stage.sima_thunder = true
				stage.frames = 40
				snapshot.frame = red if tag == "reference" else black
				snapshot.panorama = null if tag == "flash" else red
			"backdrop":
				snapshot.frame = black
				stage.field_backdrop_code = 0x16
			"redraw": stage.field_redraw_bottom_rows = 9
			"scroll":
				snapshot.frame = stripe
				snapshot.scroll = 3
		_compare(await _output(stage, snapshot), stage, tag)
	snapshot.frame = red
	snapshot.scroll = 0
	for frame in [2, 3, 30, 32, 36, 44, 48, 54, 60]:
		var stage := GameTransitions.VisualStage.new()
		stage.encounter_frame = frame
		_compare(await _output(stage, snapshot), stage, "encounter %d" % frame)
		if frame >= 30:
			snapshot.actors = green
			stage.source_chr_wipe = true
			_compare(await _output(stage, snapshot), stage, "actors %d" % frame)
			snapshot.actors = null
	for rows in 6:
		var panel := GameTransitions.VisualStage.new()
		panel.source_field_window_rows = rows
		await _output(panel, snapshot)
		var clip: Control = scene.get_node("Reveal")
		var bounds := DialoguePanel.field_frame(width)
		_ok(clip.visible and clip.clip_contents and clip.size.y == floori(bounds.size.y * rows / 5.0),
				"Reveal %d" % rows)
	scene.transition_off()
	var shader: ShaderMaterial = scene.get_node("Image").material
	_ok(not scene.visible and not scene.is_presenting(), "Hidden after transition")
	for param in ["source_frame", "restored_frame", "actor_layer", "flash_reference"]:
		_ok(shader.get_shader_parameter(param) == null, "Released " + param)
	app.redraw_before_background = null
	app.redraw_after_background = null


func _start_guarded_stage() -> WeakRef:
	var stage := GameTransitions.VisualStage.new()
	var stages := [stage]
	stage.enter = func() -> void:
		if is_same(app.visual_stages, stages):
			stage.frames = 2
	app.visual_stages = stages
	return weakref(stage)


func _run() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	var previous := _start_guarded_stage()
	app.visual_stages[0].enter.call()
	_ok(previous.get_ref().frames == 2, "Active transition callback")
	var current := _start_guarded_stage()
	_ok(previous.get_ref() == null, "Replaced transition releases callbacks")
	app.visual_stages = null
	_ok(current.get_ref() == null, "Cancelled transition releases callbacks")
	target = SubViewport.new()
	target.disable_3d = true
	target.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(target)
	scene = load("res://game/rendering/transition.tscn").instantiate()
	target.add_child(scene)
	for width in [256, 428, 534]:
		await _verify(width)
	target.queue_free()
	app.queue_free()
	await process_frame
	await process_frame
	print("SMOKE NATIVE-TRANSITION ", "OK" if failures == 0 else "FAILED", " checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
