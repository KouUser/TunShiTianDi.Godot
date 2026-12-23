extends RefCounted
class_name GameEnding


static func ending_stage(app):
	return app.ending_data.stages[app.ending_stage_index]


static func ending_shows_world(app) -> bool:
	return app.ending_active and (ending_stage(app).content == "Prelude" or ending_stage(app).content == "Map")


static func ending_music_override(app) -> int:
	return app.ending_music


static func begin_original_ending(app) -> void:
	if not app.database.has_reference_ending_tail:
		app.pump_actions()
		return
	app.ending_data = EndingRules.data()
	if app.ending_logo_card == null:
		const ENDING_LOGO_PATH = "res://assets/resources/Rom/Ending/card_8"
		var texture: Texture2D = load(ENDING_LOGO_PATH + ".png")
		var indices_bytes: PackedByteArray = FileAccess.get_file_as_bytes(ENDING_LOGO_PATH + ".bytes")
		if texture == null or indices_bytes.is_empty():
			push_error("Missing ending logo: " + ENDING_LOGO_PATH)
			return
		app.ending_logo_card = RomArt.decode_texture(texture, indices_bytes)
	app.ending_prelude_dialogue = app.dialogue
	app.ending_prelude_menu = app.menu
	app.menu = null
	app.dialogue = null
	app.statistics_back = Callable()
	app.battle = null
	app.battle_controller = null
	app.battle_menu_active = false
	app.story_queue.clear()
	app.story_actions_completed = Callable()
	app.cancel_search()
	app.moving = false
	app.ending_render_state = SaveStore._from_dict(SaveStore._to_dict(app.state))
	app.ending_music = app.audio_player.current_music
	app.ending_frame = 0
	app.ending_stage_index = 0
	app.ending_stage_frame = 0
	app.ending_scene_index = -1
	app.ending_accumulator = 0
	app.ending_stage_entries.clear()
	app.ending_active = true
	app.mode = ScreenMode.ENDING
	enter_ending_stage(app)


static func cancel_ending(app) -> void:
	app.ending_active = false
	app.ending_data = null
	app.ending_render_state = null
	app.ending_poses = null
	app.ending_prelude_dialogue = null
	app.ending_prelude_menu = null
	app.ending_frame = 0
	app.ending_stage_index = 0
	app.ending_stage_frame = 0
	app.ending_scene_index = -1
	app.ending_accumulator = 0


## 默认逐帧播放原时间轴。游戏可缩短片尾曲前的静默段，曲中卡面仍按原帧号对齐。
static func update_ending(app, delta_time: float, silent_wait_frames: int = -1) -> void:
	if not app.ending_active:
		return
	app.ending_accumulator += minf(0.25, delta_time) * 60.0
	while app.ending_accumulator >= 1.0:
		app.ending_accumulator -= 1.0
		app.ending_frame += 1
		app.ending_stage_frame += 1
		if ending_stage(app).frames == 0:
			# 最后一张卡面停留四秒，或按确认键提前进入选档。
			var confirm: bool = (app.fresh_dialogue_buttons & (GameApplication.CONFIRM_BUTTON | GameApplication.START_BUTTON)) != 0
			if app.ending_stage_frame >= 240 or (app.ending_stage_frame >= 120 and confirm):
				cancel_ending(app)
				GameProgression.unlock_postgame(app)
				TimeRift.home(app.state)
				app.party_trail.reset(app.state)
				GameRecords.open_clear_save(app)
				return
			continue
		if app.ending_stage_frame < ending_stage(app).frames:
			continue
		app.ending_stage_frame = 0
		app.ending_stage_index += 1
		enter_ending_stage(app)
		var stage = ending_stage(app)
		if silent_wait_frames > 0 and stage.key == "TailBlackWait":
			var skip := maxi(0, stage.frames - silent_wait_frames)
			app.ending_stage_frame += skip
			app.ending_frame += skip


static func enter_ending_stage(app) -> void:
	var stage = ending_stage(app)
	app.ending_stage_entries.append(stage.key)
	if stage.music != -2:
		app.ending_music = stage.music
		if app.ending_music < 0:
			app.audio_player.stop_music()
		else:
			app.audio_player.track(app.ending_music)
	if stage.key == "Map0Load":
		#9C73..9C82: phase8,6719 bit01,generalD5=80; after switching
		#to bank0D,9C8B calls9CBE with10 to CLEAR the joined story bit.
		app.state.story_phase = 8
		app.state.set_flag(0x671901, true)
		app.state.set_flag(CampaignContracts.CampaignFlags.place_changed(0x19), true)
		app.state.set_officer_status(OfficerStatus.Id.ZHUGE_LIANG, OfficerStatus.STATIONED)
		app.state.set_flag(CampaignContracts.CampaignFlags.story_bit(0x10), false)
		app.ending_render_state.story_phase = 8
		app.ending_render_state.set_flag(0x671901, true)
		app.ending_render_state.set_flag(CampaignContracts.CampaignFlags.place_changed(0x19), true)
		app.ending_render_state.set_flag(CampaignContracts.CampaignFlags.story_bit(0x10), false)
	if stage.scene >= 0 and stage.scene != app.ending_scene_index:
		app.ending_scene_index = stage.scene
		var scene = app.ending_data.maps[app.ending_scene_index]
		app.ending_render_state.x = scene.x
		app.ending_render_state.y = scene.y
		app.ending_render_state.place = scene.place
		app.ending_render_state.direction = scene.direction
		var visible: Array = []
		for pose in scene.actors:
			var general: int = 0x80 if pose.general_id == 0xD5 \
				else app.state.general_state(pose.general_id, app.database.character(pose.general_id))
			if EndingRules.actor_visible(scene.index, pose.source_index,
					app.state.flag(CampaignContracts.CampaignFlags.story_bit(0x10)), general):
				visible.append(pose)
		app.ending_poses = visible


static func ending_visual_x(app) -> float:
	return app.visual_x if app.ending_scene_index < 0 else float(app.ending_data.maps[app.ending_scene_index].x) * 16.0


static func ending_visual_y(app) -> float:
	return app.visual_y if app.ending_scene_index < 0 \
		else ViewportRules.tile_y_to_pixel_y(app.ending_data.maps[app.ending_scene_index].y)


static func ending_water_clock(app) -> float:
	if app.ending_scene_index < 0:
		return app.clock
	var scene = app.ending_data.maps[app.ending_scene_index]
	return (scene.world_clock + app.ending_frame - scene.source_frame) / 60.0


static func collect_ending_actors(app, width: int) -> void:
	app.ending_actors.clear()
	@warning_ignore("integer_division")
	var padding: int = (width - GameDisplay.LOGICAL_WIDTH) / 2
	var camera_x: int = roundi(ending_visual_x(app)) - WorldVisualRules.CAMERA_ANCHOR_X - padding
	var camera_y: int = roundi(ending_visual_y(app)) - WorldVisualRules.CAMERA_ANCHOR_Y
	for i in range(app.ending_poses.size() - 1, -1, -1):
		var pose = app.ending_poses[i]
		var drawn := WorldActorDraw.new()
		drawn.id = pose.general_id
		drawn.direction = pose.direction
		drawn.animation = pose.animation
		drawn.world_position = Vector2(roundi(pose.pixel_x), roundi(pose.pixel_y) + WorldVisualRules.SPRITE_Y_OFFSET)
		drawn.x = int(drawn.world_position.x) - camera_x
		drawn.y = int(drawn.world_position.y) - camera_y
		drawn.flip_x = pose.flip_x
		app.ending_actors.append(drawn)


static func ending_brightness(app) -> float:
	return ending_stage(app).fade.brightness_at(app.ending_frame + app.ending_accumulator)


## 结局沿用世界相机，演员位置由结局帧表指定。
static func render_ending_frame(app) -> void:
	var stage = ending_stage(app)
	var width: int = app.wide_canvas_width()
	if stage.content == "Prelude":
		# 末页对白沿用宫殿的画幅，避免换入片尾时窗口变窄、重新淡入。
		app.ui_scene.begin(GameDisplay.hud_width(width), &"EventWindows")
		if app.ending_prelude_menu != null and app.ending_prelude_menu.retain_during_dialogue:
			app.ending_prelude_menu.draw(app.ui_scene, app.art)
		if app.ending_prelude_dialogue != null:
			app.ending_prelude_dialogue.field_canvas_width = width
			app.ui_scene.draw_layer = "Dialogue"
			app.ending_prelude_dialogue.draw(app.ui_scene, app.art, app.clock)
		app.ui_scene.finish()
	if not stage.black and ending_shows_world(app):
		if stage.content == "Map":
			collect_ending_actors(app, width)
			app.world_scene.render(app.ending_render_state, ending_visual_x(app),
					ending_visual_y(app), ending_water_clock(app), 1.0, false,
					width, true, app.ending_actors, app.ending_render_state.place == 0)
		else:
			app.world_scene.render(app.state, app.visual_x, app.visual_y, app.clock,
					1.0, false, width)
	var brightness := ending_brightness(app)
	var map: bool = ending_shows_world(app) and not stage.black
	app.world_scene.set_native_active(map)
	app.world_scene.set_brightness(brightness)
	app.ending_scene.show_card(stage.card if stage.content == "Card" and not stage.black else -1, brightness)
	var overlay: bool = map and stage.content == "Prelude"
	app.ui_scene.set_native_active(overlay)
	app.ui_scene.modulate = Color(brightness, brightness, brightness, 1.0)


static func validation_ending_active(app) -> bool:
	return app.ending_active


static func validation_ending_frame(app) -> int:
	return app.ending_frame


static func validation_ending_stage(app) -> String:
	return ending_stage(app).key if app.ending_active else ""


static func validation_ending_scene(app) -> int:
	return app.ending_scene_index


static func validation_begin_original_ending(app) -> void:
	begin_original_ending(app)


static func validation_ending_entered_stages(app) -> Array:
	return app.ending_stage_entries


static func validation_ending_deployed_actor_count(app) -> int:
	return 0 if app.ending_poses == null else app.ending_poses.size()


static func validation_ending_actor_deployed(app, general_id: int) -> bool:
	if app.ending_poses != null:
		for pose in app.ending_poses:
			if pose.general_id == general_id:
				return true
	return false


static func validation_ending_native_world(app) -> bool:
	return app.ending_active and app.world_scene.visible and app.world_scene.has_terrain() \
			and app.world_scene.viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED


static func validation_ending_native_actor_count(app) -> int:
	return app.world_scene.visible_actor_count() if validation_ending_native_world(app) else 0


static func validation_ending_native_tile_count(app) -> int:
	return app.world_scene.terrain_cell_count() if validation_ending_native_world(app) else 0


static func validation_ending_frozen_frame(app) -> bool:
	return app.ending_active and app.mode == ScreenMode.TRANSITION and app.transition_scene.is_presenting()


static func validation_ending_actual_music(app) -> int:
	return app.audio_player.current_music


static func validation_ending_final_page_with_held_confirm(app) -> void:
	app.dialogue.complete_typing_for_validation()
	app.tick_field_dialogue(0.0, true)
