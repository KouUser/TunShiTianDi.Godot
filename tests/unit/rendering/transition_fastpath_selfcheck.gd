extends SceneTree
## 通过实际转场验证快照只构建一次、图层复用、宽屏相机，以及转场结束时释放视口。

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _run() -> void:
	var app: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	app.begin_new_game()
	app.return_to_world()
	app.render_frame()
	var layer := app.transition_scene
	var initial_count := layer.get_child_count()
	var width := app.world_scene.canvas_width()
	var material: ShaderMaterial = layer.get_node("Image").material
	for actor_wipe in [false, true]:
		var stages: Array = []
		for n in TransitionRules.ENCOUNTER_FRAMES:
			var item := GameTransitions.VisualStage.new()
			item.encounter_frame = n
			item.source_chr_wipe = actor_wipe
			stages.append(item)
		app.begin_visual_transition(stages, app.return_to_world, true)
		var before: int = app.visual_before.frame.viewport.get_instance_id()
		var background: int = app.visual_background.frame.viewport.get_instance_id()
		_check(app.visual_before.width == width and app.visual_background.width == width, "World width")
		_check(app.visual_before.frame.viewport.render_target_update_mode == SubViewport.UPDATE_ONCE, "One draw")
		_check(app.visual_background.frame.viewport.get_child(1) is WorldScene, "Shared world scene")
		_check((app.visual_before.actors != null) == actor_wipe, "Separate actor layer")
		var count := layer.get_child_count()
		for frame in TransitionRules.ENCOUNTER_FRAMES:
			app.render_frame()
			_check(app.visual_stage_index == frame, "Frame %d" % frame)
			_check(material.get_shader_parameter("black") == (not TransitionRules.encounter_rendering_enabled(frame)),
					"Blink %d" % frame)
			_check(material.get_shader_parameter("wipe") == (frame >= 30), "Wipe %d" % frame)
			_check(material.get_shader_parameter("canvas_width") == width, "Full width")
			_check(layer.get_child_count() == count, "No viewport created during playback")
			_check(app.visual_before.frame.viewport.get_instance_id() == before and
					app.visual_background.frame.viewport.get_instance_id() == background, "Frozen viewport identity")
			if frame >= 30:
				var masks: PackedInt32Array = material.get_shader_parameter("row_masks")
				for y in 8:
					_check(masks[y] == TransitionRules.encounter_pattern_row_keep_mask(frame, y), "Row mask")
			GameTransitions.update_visual_transition(app, 1.0 / 60.0)
		_check(app.mode == ScreenMode.WORLD and not layer.visible, "Returned to world")
		_check(app.visual_before == null and app.visual_background == null and app.visual_after == null, "Released captures")
		await process_frame
		await process_frame
		_check(layer.get_child_count() == initial_count, "No retained viewport")
	app.queue_free()
	await process_frame
	print("SMOKE TRANSITION CAPTURE ", "OK" if failures == 0 else "FAILED", " checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
