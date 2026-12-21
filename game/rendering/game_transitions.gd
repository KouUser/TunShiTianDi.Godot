extends RefCounted
class_name GameTransitions

class VisualSnapshot extends RefCounted:
	var frame: SceneCapture
	var actors: SceneCapture
	var panorama: SceneCapture
	var scroll := 0
	var width: int = 0
	var world_art := false


class VisualStage extends RefCounted:
	var frames: int = 1
	var encounter_frame: int = -1
	var after: bool = false
	var black: bool = false
	var sima_thunder: bool = false
	var field_backdrop_code: int = -1
	var field_redraw_bottom_rows: int = -1
	var source_chr_wipe: bool = false
	var fade: ScreenFade = ScreenFade.new(0, 0, false)
	var source_palette_offset: int = 0
	var source_field_window_rows: int = -1
	var enter: Callable = Callable()


static func transition_snapshot(app, stage) -> VisualSnapshot:
	return app.visual_after if stage.after else (
		app.visual_background if stage.encounter_frame >= TransitionRules.ENCOUNTER_WIPE_START_FRAME else app.visual_before)


static func frozen_field_visible(app) -> bool:
	return app.visual_stages != null \
		and transition_snapshot(app, app.visual_stages[app.visual_stage_index]).world_art


static func transition_brightness(app) -> float:
	if app.visual_stages == null:
		return 1.0
	return app.visual_stages[app.visual_stage_index].fade.brightness_at(
		app.visual_stage_frame + app.visual_frame_accumulator)


static func wide_canvas_width(app) -> int:
	if app.visual_stages != null and app.visual_before != null:
		return app.visual_before.width
	return window_canvas_width()


## 世界宽度与画布变换共用同一视口尺寸。
static func window_canvas_width() -> int:
	var window := GameDisplay.render_size()
	var screen_width := int(window.x)
	var screen_height := int(window.y)
	if screen_width <= 0 or screen_height <= 0:
		screen_width = GameDisplay.WINDOWED_WIDTH
		screen_height = GameDisplay.WINDOWED_HEIGHT
	var frame := GameDisplay.frame_rect(screen_width, screen_height)
	var scale: float = frame.size.y / GameDisplay.LOGICAL_HEIGHT
	return GameDisplay.LOGICAL_WIDTH + 2 * ceili(maxf(0.0, (screen_width / scale - GameDisplay.LOGICAL_WIDTH) / 2.0))


static func compose_actors(background: VisualSnapshot, actors: VisualSnapshot, shift := 0) -> VisualSnapshot:
	var result := VisualSnapshot.new()
	result.width = background.width
	result.world_art = background.world_art
	result.frame = background.frame
	result.actors = actors.frame
	result.scroll = shift
	return result


static func capture_visual(app, content_mode: int, retain_window_appearance: bool = false, capture_battle_flash: bool = false) -> VisualSnapshot:
	var previous = app.mode
	app.mode = content_mode
	var surface := VisualSnapshot.new()
	surface.width = wide_canvas_width(app)
	surface.world_art = app.uses_extended_world()
	surface.frame = SceneCapture.new(app, surface.width)
	surface.frame.render_game(app, retain_window_appearance)
	if capture_battle_flash and app.uses_battle_backdrop():
		surface.panorama = SceneCapture.new(app, surface.width)
		surface.panorama.render_game(app, false, true)
	app.mode = previous
	return surface


static func capture_transition_destination(app, content_mode: int) -> void:
	app.visual_after = capture_visual(app, content_mode)
	if app.visual_stages != null and app.visual_stages[app.visual_stage_index].field_redraw_bottom_rows >= 0:
		app.redraw_after_background = capture_field_background(app, content_mode)
		app.redraw_after_actors = capture_field_actors(app, null, null, app.visual_after.width)


static func capture_field_background(app, content_mode: int, retain_window_appearance: bool = false) -> VisualSnapshot:
	var previous: bool = app.capture_world_background_only
	app.capture_world_background_only = true
	var result := capture_visual(app, content_mode, retain_window_appearance)
	app.capture_world_background_only = previous
	return result


static func capture_field_actors(app, window, additional_window, width: int) -> VisualSnapshot:
	return capture_field_actors_with_third(app, window, additional_window, null, width)


static func capture_field_actors_with_third(app, window, additional_window, third_window, width: int) -> VisualSnapshot:
	var previous = app.world_view.actor_window_bounds
	var previous_additional = app.world_view.additional_actor_window_bounds
	var previous_third = app.world_view.third_actor_window_bounds
	var previous_dialogue = app.world_view.field_dialogue_window_bounds
	var previous_portrait = app.world_view.field_dialogue_portrait_bounds
	var frame := DialoguePanel.field_frame(width)
	var keeps_dialogue: bool = (window != null and window == frame) \
		or (additional_window != null and additional_window == frame) \
		or (third_window != null and third_window == frame)
	app.world_view.actor_window_bounds = window
	app.world_view.additional_actor_window_bounds = additional_window
	app.world_view.third_actor_window_bounds = third_window
	app.world_view.field_dialogue_window_bounds = frame if keeps_dialogue else null
	var portrait = null
	if keeps_dialogue:
		var presented = app.presented_field_dialogue()
		portrait = presented.field_portrait_bounds if presented != null else previous_portrait
		if portrait == null:
			portrait = previous_portrait
	app.world_view.field_dialogue_portrait_bounds = portrait
	var result := VisualSnapshot.new()
	result.width = width
	result.frame = SceneCapture.new(app, width, true)
	result.frame.render_actors(app)
	app.world_view.actor_window_bounds = previous
	app.world_view.additional_actor_window_bounds = previous_additional
	app.world_view.third_actor_window_bounds = previous_third
	app.world_view.field_dialogue_window_bounds = previous_dialogue
	app.world_view.field_dialogue_portrait_bounds = previous_portrait
	return result


static func begin_visual_transition(app, stages: Array, completed: Callable,
		background_snapshot := false, initial: VisualSnapshot = null) -> void:
	if app.mode == ScreenMode.TRANSITION:
		push_error("A native visual transition is already running.")
		return
	var redraw := _has_redraw(stages)
	# PumpActions selects World before dispatch. The completed field
	# window remains on screen until CDDF actually overwrites it.
	if redraw and app.dialogue != null:
		app.mode = ScreenMode.DIALOGUE
	app.redraw_before_background = null
	app.redraw_after_background = null
	app.redraw_before_actors = null
	app.redraw_after_actors = null
	app.visual_before = initial if initial != null else capture_visual(app, app.mode, true, _has_sima_thunder(stages))
	app.visual_after = app.visual_before
	if redraw:
		var window = app.dialogue.actor_window_bounds if (app.mode == ScreenMode.DIALOGUE and app.dialogue != null) else null
		var additional_window = app.menu.actor_window_bounds if (app.menu != null and app.menu.retain_during_dialogue and app.menu.fc_layout) else null
		app.redraw_before_background = capture_field_background(app, app.mode, true)
		if app.is_kong_ming_ui_visible():
			app.apply_kong_ming_window_bounds()
			app.redraw_before_actors = capture_field_actors_with_third(app, app.world_view.actor_window_bounds, app.world_view.additional_actor_window_bounds, app.world_view.third_actor_window_bounds, app.visual_before.width)
		elif app.is_zhou_cang_ui_visible():
			app.apply_zhou_cang_window_bounds()
			app.redraw_before_actors = capture_field_actors(app, app.world_view.actor_window_bounds, app.world_view.additional_actor_window_bounds, app.visual_before.width)
		elif app.is_guan_zhang_ui_visible():
			app.apply_guan_zhang_window_bounds()
			app.redraw_before_actors = capture_field_actors_with_third(app, app.world_view.actor_window_bounds, app.world_view.additional_actor_window_bounds, app.world_view.third_actor_window_bounds, app.visual_before.width)
		elif app.is_shop_ui_visible():
			app.apply_shop_window_bounds()
			app.redraw_before_actors = capture_field_actors_with_third(app, app.world_view.actor_window_bounds, app.world_view.additional_actor_window_bounds, app.world_view.third_actor_window_bounds, app.visual_before.width)
		elif app.is_field_talk_ui_visible():
			app.apply_field_talk_window_bounds()
			app.redraw_before_actors = capture_field_actors_with_third(app, app.world_view.actor_window_bounds, app.world_view.additional_actor_window_bounds, app.world_view.third_actor_window_bounds, app.visual_before.width)
		elif app.is_flood_ui_visible() or app.source_npc_motion_keeps_windows:
			app.apply_flood_window_bounds()
			app.redraw_before_actors = capture_field_actors_with_third(app, app.world_view.actor_window_bounds, app.world_view.additional_actor_window_bounds, app.world_view.third_actor_window_bounds, app.visual_before.width)
		elif app.is_field_quake_ui_visible():
			app.apply_field_quake_window_bounds()
			app.redraw_before_actors = capture_field_actors(app, app.world_view.actor_window_bounds, app.world_view.additional_actor_window_bounds, app.visual_before.width)
		else:
			app.redraw_before_actors = capture_field_actors(app, window, additional_window, app.visual_before.width)
	if background_snapshot:
		var bg := VisualSnapshot.new()
		bg.width = app.visual_before.width
		bg.world_art = true
		bg.frame = SceneCapture.new(app, bg.width)
		bg.frame.render_world(app, false)
		app.visual_background = bg
		for step in stages:
			if step.source_chr_wipe:
				var actors := capture_field_actors(app, app.world_view.actor_window_bounds,
						app.world_view.additional_actor_window_bounds, bg.width)
				app.visual_before = compose_actors(bg, actors)
				break
	else:
		app.visual_background = app.visual_before
	@warning_ignore("integer_division")
	var padding: int = (app.visual_before.width - 256) / 2
	app.transition_camera_x = roundi(app.visual_x - WorldVisualRules.CAMERA_ANCHOR_X) - padding
	app.transition_camera_y = roundi(app.visual_y - WorldVisualRules.CAMERA_ANCHOR_Y)
	app.visual_stages = stages
	app.visual_completed = completed
	app.visual_stage_index = 0
	app.visual_stage_frame = 0
	app.visual_frame_accumulator = 0.0
	app.mode = ScreenMode.TRANSITION
	if not stages.is_empty() and stages[0].enter.is_valid():
		stages[0].enter.call()
	app.mode = ScreenMode.TRANSITION


static func _has_redraw(stages: Array) -> bool:
	for stage in stages:
		if stage.field_redraw_bottom_rows >= 0:
			return true
	return false


static func _has_sima_thunder(stages: Array) -> bool:
	for stage in stages:
		if stage.sima_thunder:
			return true
	return false


static func update_visual_transition(app, delta_time: float) -> void:
	app.visual_frame_accumulator += minf(0.25, delta_time) * 60.0
	while app.visual_stages != null and app.visual_frame_accumulator >= 1.0:
		app.visual_frame_accumulator -= 1.0
		app.visual_stage_frame += 1
		if app.visual_stage_frame < app.visual_stages[app.visual_stage_index].frames:
			continue
		app.visual_stage_frame = 0
		app.visual_stage_index += 1
		if app.visual_stage_index == app.visual_stages.size():
			app.visual_stages = null
			app.visual_before = null
			app.visual_after = null
			app.visual_background = null
			app.redraw_before_background = null
			app.redraw_after_background = null
			app.redraw_before_actors = null
			app.redraw_after_actors = null
			if app.transition_scene != null:
				app.transition_scene.transition_off()
			app.transition_music_held = false
			var completed: Callable = app.visual_completed
			app.visual_completed = Callable()
			if completed.is_valid():
				completed.call()
			return
		var enter: Callable = app.visual_stages[app.visual_stage_index].enter
		if enter.is_valid():
			enter.call()
		app.mode = ScreenMode.TRANSITION


static func render_visual_transition(app: GameApplication) -> void:
	if app.visual_stages == null:
		return
	var stage = app.visual_stages[app.visual_stage_index]
	app.transition_scene.present_frame(app, stage, transition_snapshot(app, stage))
	app.transition_scene.set_brightness(transition_brightness(app))


static func add_screen_fade(app, stages: Array, fading_out: bool, after: bool,
		stage_frames: int = 3, enter: Callable = Callable(), update_every_frame: bool = false) -> void:
	var duration: int = stage_frames * 4
	var interval: int = 1 if update_every_frame else stage_frames
	var elapsed: int = 0
	while elapsed < duration:
		var stage := VisualStage.new()
		stage.frames = interval
		stage.after = after
		stage.fade = ScreenFade.new(-elapsed, duration, fading_out)
		@warning_ignore("integer_division")
		stage.source_palette_offset = (elapsed / stage_frames + 1 if fading_out else 3 - elapsed / stage_frames) * 16
		if elapsed == 0 or update_every_frame:
			stage.enter = enter
		stages.append(stage)
		elapsed += interval


## 走到门口、上下楼及地图传送都在本帧落地，下一次呈现直接使用目标地图。
static func start_scene_transition(app, change_scene: Callable, door_sound: bool) -> void:
	if door_sound:
		app.audio_player.stop_music()
		app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.DOOR_TRANSITION))
	change_scene.call()
	app.return_to_world()


## 前后两次推进剧情队列，分别在全黑时换场、在画面恢复后继续对白。
static func start_story_transition(app, pump: Callable) -> void:
	var stages: Array = []
	add_screen_fade(app, stages, true, false)
	var pause := VisualStage.new()
	pause.frames = TransitionRules.STORY_BLACK_FRAMES
	pause.black = true
	pause.enter = func() -> void:
		pump.call()
		capture_transition_destination(app, ScreenMode.WORLD)
	stages.append(pause)
	add_screen_fade(app, stages, false, true)
	begin_visual_transition(app, stages, pump)


static func start_inn_transition(app) -> void:
	var say_inn := func() -> void:
		app.say(app.format_rom_text(app.database.dialogue(0x044), RomTextContext.new()), -1, Callable(app, "pump_actions"))
	# 直调包装（本体无此方法，Callable(app,…) 曾指向不存在成员）。
	start_rest_transition(app, func() -> void: restore_rest_resources(app), say_inn)


static func restore_rest_resources(app) -> void:
	app.state.restore_living_party_soldiers()
	app.state.spent_sp = 0
	app.recalculate_strategy_capacity()


static func start_rest_transition(app, recover: Callable, completed: Callable) -> void:
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var previous_music: int = app.transition_music
	var stages: Array = []
	add_screen_fade(app, stages, true, false)
	# 淡出后立即播放住宿曲，保留原来的 120 帧休息和 20 帧淡入。
	var black_stage := VisualStage.new()
	black_stage.frames = 120
	black_stage.black = true
	black_stage.enter = func() -> void:
		app.menu = null
		app.dialogue = null
		app.transition_music = SoundRules.INN_MUSIC
		app.audio_player.track(app.transition_music)
	stages.append(black_stage)
	var reveal_world := func() -> void:
		recover.call()
		capture_transition_destination(app, ScreenMode.WORLD)
	add_screen_fade(app, stages, false, true, 5, reveal_world)
	var tail := VisualStage.new()
	tail.frames = 5
	tail.after = true
	tail.enter = func() -> void:
		app.transition_music = previous_music
		app.audio_player.track(previous_music)
	stages.append(tail)
	begin_visual_transition(app, stages, completed)


## 剧情有叠加窗口，或独立地图尚未就绪时，仍需完整的场景快照。
static func _freeze_field(app: GameApplication) -> VisualSnapshot:
	if app.mode != ScreenMode.WORLD or not app.uses_extended_world() \
			or app.world_scene.hd_field == null or app.world_scene.backdrop == null:
		return null
	if app.is_bohai_bridge_ui_visible() or app.is_guan_zhang_ui_visible() \
			or app.is_zhou_cang_ui_visible() or app.is_kong_ming_ui_visible() \
			or app.is_field_quake_ui_visible() or app.is_flood_ui_visible() \
			or app.source_npc_motion_keeps_windows or app.is_field_talk_ui_visible():
		return null
	var source := VisualSnapshot.new()
	source.width = wide_canvas_width(app)
	source.world_art = true
	source.frame = SceneCapture.new(app, source.width)
	source.frame.freeze_world(app)
	return source


static func start_encounter_transition(app, initialize_battle: Callable, opening: Callable, skip_effect: bool, fixed_battle: bool) -> void:
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var stages: Array = []
	var field := _freeze_field(app) if not skip_effect else null
	if not skip_effect:
		app.audio_player.effect(SoundRules.effect(SoundRules.SoundCue.ENCOUNTER_TRANSITION))
		for frame in TransitionRules.ENCOUNTER_FRAMES:
			var encounter_stage := VisualStage.new()
			encounter_stage.encounter_frame = frame
			if field != null and frame == TransitionRules.ENCOUNTER_WIPE_START_FRAME:
				encounter_stage.enter = func() -> void:
					app.visual_background.frame.hide_party(app.world_scene)
			stages.append(encounter_stage)
		if not fixed_battle and field != null:
			# 利用首次闪黑装配节点。战斗数据、乱数和音乐仍到擦除结束才切换。
			stages[2].enter = func() -> void:
				var destination := VisualSnapshot.new()
				destination.width = app.visual_before.width
				destination.frame = SceneCapture.new(app, destination.width)
				destination.frame.prepare_encounter()
				app.visual_after = destination
	var black_stage := VisualStage.new()
	black_stage.frames = 18 if fixed_battle else 12
	black_stage.black = true
	black_stage.enter = func() -> void:
		initialize_battle.call()
		if not fixed_battle:
			if field == null:
				capture_transition_destination(app, ScreenMode.BATTLE)
			else:
				app.visual_after.frame.render_game(app, false)
		app.transition_music = app.battle_music_for_presentation()
	stages.append(black_stage)
	if not fixed_battle:
		add_screen_fade(app, stages, false, true, 5)
	var finish_battle := func() -> void:
		app.mode = ScreenMode.BATTLE
		opening.call()
	begin_visual_transition(app, stages, finish_battle, not skip_effect and field == null, field)


static func start_battle_army_reveal(app, completed: Callable) -> void:
	var stages: Array = []
	var show_army := func() -> void:
		app.battle_controller.presentation.hide_army = false
		app.battle_controller.presentation.phase = BattlePhase.FIELD
		app.battle_controller.presentation.message = ""
		capture_transition_destination(app, ScreenMode.BATTLE)
	add_screen_fade(app, stages, false, true, 10, show_army)
	var finish_reveal := func() -> void:
		app.mode = ScreenMode.BATTLE
		completed.call()
	begin_visual_transition(app, stages, finish_reveal)


static func start_battle_return_transition(app, completed: Callable) -> void:
	app.return_to_world()
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var stages: Array = []
	var black_stage := VisualStage.new()
	black_stage.frames = TransitionRules.BATTLE_RETURN_BLACK_FRAMES
	black_stage.black = true
	stages.append(black_stage)
	add_screen_fade(app, stages, false, true, 3)
	# 黑场期间地图没有变化，淡入直接显示同一份画面。
	begin_visual_transition(app, stages, completed, false, _freeze_field(app))
