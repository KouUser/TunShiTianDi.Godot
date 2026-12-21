extends Node2D
class_name TransitionScene

var _active := false


func _ready() -> void:
	hide()


func is_presenting() -> bool:
	return _active


func set_brightness(value: float) -> void:
	var b := clampf(value, 0.0, 1.0)
	modulate = Color(b, b, b, 1.0)


## 收起画面时断开材质对快照的引用，允许释放视口。
func transition_off() -> void:
	if _active:
		var material: ShaderMaterial = $Image.material
		for param in ["source_frame", "actor_layer", "restored_frame", "flash_reference"]:
			material.set_shader_parameter(param, null)
	_active = false
	visible = false


func present_frame(app: GameApplication, stage, snapshot) -> void:
	var image: ColorRect = $Image
	var shader: ShaderMaterial = image.material
	var width: int = snapshot.width
	var source: SceneCapture = snapshot.frame
	var actors: SceneCapture = snapshot.actors
	var restored: SceneCapture
	var redraw: int = stage.field_redraw_bottom_rows
	if redraw >= 0:
		source = app.redraw_before_background.frame
		restored = app.redraw_after_background.frame if app.redraw_after_background != null else source
		var final_row: bool = redraw == 15 and app.visual_stage_frame == 1
		var sprite_frame = app.redraw_after_actors if final_row else app.redraw_before_actors
		if sprite_frame != null:
			actors = sprite_frame.frame
	var encounter: int = stage.encounter_frame
	var hidden: bool = stage.black or (encounter >= 0 and not TransitionRules.encounter_rendering_enabled(encounter))
	var wipe := encounter >= TransitionRules.ENCOUNTER_WIPE_START_FRAME
	var masks := PackedInt32Array()
	if wipe:
		for row in 8:
			masks.append(TransitionRules.encounter_pattern_row_keep_mask(encounter, row))
		shader.set_shader_parameter("row_masks", masks)
	shader.set_shader_parameter("canvas_width", width)
	shader.set_shader_parameter("source_frame", source.texture())
	shader.set_shader_parameter("actor_layer", actors.texture() if actors != null else null)
	shader.set_shader_parameter("has_actors", actors != null)
	shader.set_shader_parameter("restored_frame", restored.texture() if restored != null else null)
	shader.set_shader_parameter("flash_reference", snapshot.panorama.texture() if snapshot.panorama != null else null)
	shader.set_shader_parameter("has_reference", snapshot.panorama != null)
	var thunder_phase := -1.0
	if stage.sima_thunder:
		thunder_phase = 2.0 * (app.visual_stage_frame + app.visual_frame_accumulator) / stage.frames
	shader.set_shader_parameter("thunder_phase", thunder_phase)
	shader.set_shader_parameter("black", hidden)
	shader.set_shader_parameter("wipe", wipe)
	shader.set_shader_parameter("actor_wipe", stage.source_chr_wipe)
	shader.set_shader_parameter("camera_cell", Vector2i(app.transition_camera_x, app.transition_camera_y))
	shader.set_shader_parameter("scroll", snapshot.scroll)
	shader.set_shader_parameter("redraw_top", 240 - redraw * 16)
	var backdrop := Color.TRANSPARENT
	if stage.field_backdrop_code >= 0:
		backdrop = PaletteDisplay.color(stage.field_backdrop_code)
	shader.set_shader_parameter("backdrop", backdrop)
	$Reveal.visible = stage.source_field_window_rows >= 0
	if $Reveal.visible:
		var bounds := DialoguePanel.field_frame(width)
		$Reveal.position = Vector2(bounds.position.x + ((width - 256) >> 1), bounds.position.y)
		$Reveal.size = Vector2(bounds.size.x, floori(bounds.size.y * stage.source_field_window_rows / 5.0))
		$Reveal/DialoguePanel.size = Vector2(bounds.size.x, bounds.size.y) / $Reveal/DialoguePanel.scale
	image.size = Vector2(width, 240)
	GameDisplay.apply_canvas_layout(self, width)
	image.show()
	show()
	_active = true
