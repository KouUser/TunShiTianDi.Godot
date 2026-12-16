extends RefCounted
class_name NativeSmokeDriver

const M_LUO_GATE := "res://game/story/game_luo_gate.gd"
const M_MENUS := "res://game/ui/game_menus.gd"
const M_TRANSITIONS := "res://game/rendering/game_transitions.gd"
const M_SPECIAL_BATTLES_VSD := "res://game/battle/game_special_battles.gd"
const M_ENDING_VSD := "res://game/ending/game_ending.gd"
const M_LEVEL_UP := "res://game/battle/game_level_up.gd"
const M_SURRENDER := "res://game/battle/game_battle_surrender.gd"

# 本模块只消费 None/Closing 两值，常量形态与 restoration 载体一致）。
const FIELD_TALK_PHASE_NONE: int = 0
const FIELD_TALK_PHASE_CLOSING: int = 4

static var _source_confirm_phase: Dictionary = {}
static var _source_confirm_accumulator: Dictionary = {}


static func _rt(module: String, function: String, args: Array) -> Variant:
	if not ResourceLoader.exists(module):
		push_error("SD-D 跨批目标未落地: " + module)
		return null
	var script: GDScript = load(module)
	if script == null or not script.has_method(function):
		push_error("SD-D 跨批目标缺失: " + module + " :: " + function + "()")
		return null
	return script.callv(function, args)


static func _phase(app) -> int:
	return int(_source_confirm_phase.get(app.get_instance_id(), -1))


static func _set_phase(app, value: int) -> void:
	app.dialogue_input_filter = sample_validation_source_confirm_buttons if value >= 0 else Callable()
	if value >= 0:
		_source_confirm_phase[app.get_instance_id()] = value
	else:
		_source_confirm_phase.erase(app.get_instance_id())


static func _reset_confirm(app) -> void:
	_set_phase(app, -1)
	_source_confirm_accumulator[app.get_instance_id()] = 0.0


static func validation_end_dialogue_confirm(app) -> void:
	_reset_confirm(app)



static func validation_is_world(app) -> bool:                              # L633
	return app.mode == ScreenMode.WORLD


static func validation_is_menu(app) -> bool:                               # L634
	return app.mode == ScreenMode.MENU or (app.mode == ScreenMode.BATTLE \
		and app.battle_controller != null and app.battle_controller.is_command)


static func validation_is_dialogue(app) -> bool:                           # L635-638
	return app.mode == ScreenMode.DIALOGUE \
		or (app.mode == ScreenMode.WAITING and app.field_talk_phase != FIELD_TALK_PHASE_NONE) \
		or (app.mode == ScreenMode.TRANSITION and app.field_talk_phase == FIELD_TALK_PHASE_CLOSING) \
		or (app.mode == ScreenMode.BATTLE and app.battle_controller != null \
			and app.battle_controller.is_message)


static func validation_is_moving(app) -> bool:                             # L639
	return app.moving


static func validation_is_transition(app) -> bool:                         # L640
	return app.mode == ScreenMode.TRANSITION



static func validation_transition_stage(app) -> int:                       # L641
	return -1 if app.visual_stages == null else app.visual_stage_index


static func validation_transition_stage_frame(app) -> int:                  # L642
	return app.visual_stage_frame


static func validation_transition_stage_frames(app) -> int:                 # L643
	return 0 if app.visual_stages == null else app.visual_stages[app.visual_stage_index].frames


static func validation_transition_palette_offset(app) -> int:               # L644
	return 0 if app.visual_stages == null \
		else app.visual_stages[app.visual_stage_index].source_palette_offset


static func validation_transition_brightness(app) -> float:                # L645
	return 0.0 if validation_transition_is_black(app) else float(app.transition_brightness)


static func validation_transition_subframe(app) -> float:                  # L646
	return float(app.visual_frame_accumulator)


static func validation_capture_unshaded_transition(app, path: String) -> void:  # L647-651
	var stage = app.visual_stages[app.visual_stage_index]
	var snapshot := GameTransitions.transition_snapshot(app, stage)
	var image := snapshot.frame.texture().get_image()
	if image != null:
		image.save_png(path)


static func validation_transition_encounter_frame(app) -> int:              # L652
	return -1 if app.visual_stages == null \
		else app.visual_stages[app.visual_stage_index].encounter_frame


static func validation_transition_is_black(app) -> bool:                    # L653
	return app.visual_stages != null and app.visual_stages[app.visual_stage_index].black


static func validation_transition_stage_start(app) -> int:                  # L654-657
	var frame: int = 0
	if app.visual_stages != null:
		for i in app.visual_stage_index:
			frame += app.visual_stages[i].frames
	return frame


static func validation_visual_frame(app) -> int:                           # L658
	return validation_transition_stage_start(app) + app.visual_stage_frame


static func validation_current_frame_is_black(app) -> bool:                  # L659-664
	var image: Image = app.get_viewport().get_texture().get_image()
	if image == null:
		return false
	image.convert(Image.FORMAT_RGB8)
	return image.get_data().count(0) == image.get_width() * image.get_height() * 3


static func validation_living_party_full(app) -> bool:                      # L665
	for member in app.state.party:
		if not (member.soldiers <= 0 or member.soldiers == member.maximum_soldiers):
			return false
	return true


static func validation_dialogue_current(app) -> String:                    # L666
	return "" if app.dialogue == null else String(app.dialogue.current)


static func validation_deployed_ids(app) -> Array:                         # L667
	var ids: Array = []
	for member in app.state.active_party():
		ids.append(member.id)
	return ids


static func validation_actual_battle_ids(app) -> Array:                     # L668-670
	var ids: Array = []
	if app.battle != null:
		for unit in app.battle.allies:
			ids.append(unit.id)
	return ids


static func validation_leave_fixture_battle(app) -> void:                   # L671-672
	_reset_confirm(app)
	_rt(M_SPECIAL_BATTLES_VSD, "cancel_special_battle", [app])
	_rt(M_ENDING_VSD, "cancel_ending", [app])
	app.battle = null
	app.battle_controller = null
	app.battle_menu_active = false
	app.menu = null
	app.dialogue = null
	app.story_queue.clear()
	app.story_actions_completed = Callable()
	app.return_to_world()


static func validation_use_fixture_state(app, fixture) -> bool:
	if validation_is_transition(app) or app.battle != null:
		push_error("InvalidOperationException: Fixture replacement requires a settled field.")
		return false
	_reset_confirm(app)
	app.cancel_records()
	_rt(M_SPECIAL_BATTLES_VSD, "cancel_special_battle", [app])
	_rt(M_ENDING_VSD, "cancel_ending", [app])
	var saved_trail = fixture.world_trail
	app.state = fixture
	app.campaign = CampaignRuntime.new(app.database)
	app.story_queue.clear()
	app.story_actions_completed = Callable()
	app.menu = null
	app.dialogue = null
	app.speaker_id = -1
	app.talking_npc_local_x = null
	app.reset_world_visuals()
	app.state.world_trail = saved_trail
	app.party_trail.attach(app.state)
	app.return_to_world()
	return true


static func validation_fixture_scene(app, x: int, y: int, place: int, direction: int, spread: bool) -> void:  # L684-685
	app.state.x = x
	app.state.y = y
	app.state.place = place
	app.state.direction = direction
	app.reset_world_visuals(spread)
	app.return_to_world()


static func validation_map_sprite_matches(app, slot: int, id: int) -> bool:  # L686-690
	var party: Array = app.state.map_party_ids()
	return slot >= 0 and slot < party.size() and party[slot] == id \
		and validation_party_cell_matches(app, slot, party)


static func validation_hidden_map_slot_matches_background(app, slot: int) -> bool:  # L691-695
	var party: Array = app.state.map_party_ids()
	return slot >= party.size() and slot < PartyTrail.VISIBLE_SLOTS \
		and validation_party_cell_matches(app, slot, party)


static func validation_party_cell_matches(app, slot: int, party: Array) -> bool:  # L696-718
	app.render_frame()
	var expected := PixelScreen.new()
	expected.clear(Color8(0, 0, 0, 255))
	CanvasReference.draw_world(app.world_view, expected, app.state, app.visual_x, app.visual_y, app.clock, 1.0, false, false)
	# The leader draws last. A surviving neighbour's one-pixel outline may cross a cell edge.
	for i in range(party.size() - 1, -1, -1):
		var pos: Vector2i = _cell(app, i)
		app.art.world_character(expected, party[i], app.party_trail.direction(app.state, i),
				app.party_trail.animation(i), pos.x, pos.y)
	var cell: Vector2i = _cell(app, slot)
	var same: bool = validation_same_rect(CanvasReference.of(app).render(app).copy_top_left_pixels(),
			expected.copy_top_left_pixels(), cell.x, cell.y, 16, 16)
	expected.dispose()
	return same


static func _cell(app, index: int) -> Vector2i:
	var p: Vector2 = app.party_trail.pixel_position(app.state, index, 1.0)
	return Vector2i(roundi(p.x - app.visual_x) + WorldVisualRules.CAMERA_ANCHOR_X,
			roundi(p.y - app.visual_y) + WorldVisualRules.CAMERA_ANCHOR_Y \
			+ WorldVisualRules.SPRITE_Y_OFFSET)



static func validation_opening_oath_scene(app) -> bool:                     # L719
	return app.opening_oath_scene and app.art.opening_oath != null \
		and app.art.opening_oath.width == 256 and app.art.opening_oath.height == 240


static func validation_extended_canvas_width(app) -> int:
	return app.world_scene.canvas_width() if app.uses_extended_world() else 0


static func validation_menu_count(app) -> int:                             # L721
	return 0 if app.menu == null else app.menu.entries.size()


static func validation_menu_selection(app) -> int:                         # L722
	return -1 if app.menu == null else app.menu.selection


static func validation_menu_labels(app) -> String:                         # L739-742
	if app.menu == null:
		return ""
	var labels: Array = []
	for entry in app.menu.entries:
		labels.append(entry.menu_label)
	return "|".join(labels)


static func validation_menu_back(app) -> void:                             # L743
	if app.menu != null and app.menu.back.is_valid():
		app.menu.back.call()


static func validation_visual_y(app) -> float:                             # L744
	return float(app.visual_y)


static func validation_party_pixel_y(app, slot: int) -> float:              # L745
	return float(app.party_trail.pixel_position(app.state, slot,
			minf(1.0, maxf(0.0, float(app.movement))) if app.moving else 1.0).y)


static func validation_has_battle(app) -> bool:                            # L746
	return app.battle != null


static func validation_category(app) -> int:                              # L747
	return app.navigation.category(app.state.place)


static func validation_can_enter(app, x: int, y: int) -> bool:             # L748
	return app.navigation.can_enter(app.state, x, y)


static func validation_npc_actor(app, place: int, slot: int):              # L749
	return app.world_actors.get_actor(place, slot)


static func validation_npc_at(app, x: int, y: int):                        # L750
	return app.world_actors.npc_at(app.state.place, x, y)



## 在原有按键采样点执行一次松开、按下、松开的完整确认输入。
static func sample_validation_source_confirm_buttons(app, held: int) -> int:
	if _phase(app) < 0:
		return held
	# Directed convenience input, consumed by normal Update. Release,
	# press and release each last a complete source tick, so this does
	# not bypass printing or the source's ten locked D456 frames.
	var result: int = 0x80 if _phase(app) == 1 else 0
	var key: int = app.get_instance_id()
	var accumulator: float = float(_source_confirm_accumulator.get(key, 0.0)) \
		+ minf(0.25, maxf(0.0, float(app.frame_elapsed))) * 60.0
	if accumulator >= 1.0:
		accumulator -= 1.0
		var phase: int = _phase(app) + 1
		if phase >= 3:
			phase = -1
		_set_phase(app, phase)
	_source_confirm_accumulator[key] = accumulator
	return result


static func validation_confirm(app) -> void:                              # L768-817
	# 升级序列只处理级间确认。报告内部的翻页仍由下方的战报或野外对话处理。
	if app.level_up_sequence != null and not app.level_up_message:
		# This directed API supplies AB; normal Update owns printing
		# and the ten D456 frames, including field-level continuations.
		var held: int = app.held_dialogue_buttons
		var fresh: int = app.fresh_dialogue_buttons
		app.held_dialogue_buttons = 0x80
		app.fresh_dialogue_buttons = 0x80
		_rt(M_LEVEL_UP, "update_original_level_ups", [app, 0.0])
		app.held_dialogue_buttons = held
		app.fresh_dialogue_buttons = fresh
		return
	if app.mode == ScreenMode.TRANSITION and app.field_talk_phase == FIELD_TALK_PHASE_CLOSING:
		return
	if (app.mode == ScreenMode.DIALOGUE and app.dialogue != null \
			and app.dialogue.has_source_page_controls) \
			or (app.mode == ScreenMode.WAITING and app.field_talk_phase != FIELD_TALK_PHASE_NONE):
		if _phase(app) < 0:
			_set_phase(app, 0)
			_source_confirm_accumulator[app.get_instance_id()] = 0.0
		return
	if app.mode == ScreenMode.DIALOGUE:
		app.dialogue.complete_typing_for_validation()
		app.dialogue.continue_page()
	elif app.mode == ScreenMode.BATTLE:
		if app.source_aftermath_message or app.surrender_active:
			# This existing directed smoke API supplies an AB press;
			# actual Update still owns typing and the ten source ticks.
			# Do not ContinueMessage past an automatic page or CF wait.
			var held2: int = app.held_dialogue_buttons
			var fresh2: int = app.fresh_dialogue_buttons
			app.held_dialogue_buttons = 0x80
			app.fresh_dialogue_buttons = 0x80
			_rt(M_SURRENDER, "update_battle_surrender", [app, 0.0])
			app.held_dialogue_buttons = held2
			app.fresh_dialogue_buttons = fresh2
		elif app.battle_controller != null and (app.battle_controller.uses_reference_message \
				or app.battle_controller.presentation.source_held_confirmation):
			# Source messages ignore direct ContinueMessage. Supply the existing
			# release/A/release diagnostic pulse; normal Update owns typing and waits.
			if _phase(app) < 0:
				_set_phase(app, 0)
				_source_confirm_accumulator[app.get_instance_id()] = 0.0
		elif app.battle_controller != null:
			app.battle_controller.continue_message()


static func validation_commands(app) -> void:                             # L818
	_rt(M_MENUS, "show_commands", [app])


## GDScript 无 try/finally：finally 体在末尾显式执行（与 SD-C 载体决策一致；
static func validation_press_mapped_button(app, button: int) -> void:
	var previous: int = int(app.validation_dialogue_buttons)
	dialogue_buttons(app, 0)
	await app.get_tree().process_frame
	dialogue_buttons(app, button)
	var started: float = Time.get_ticks_msec() / 1000.0
	while Time.get_ticks_msec() / 1000.0 - started < 1.0 / 30.0:
		await app.get_tree().process_frame
	dialogue_buttons(app, 0)
	await app.get_tree().process_frame
	dialogue_buttons(app, previous)


static func dialogue_buttons(app, held: int) -> void:
	_rt(M_LUO_GATE, "validation_dialogue_buttons", [app, held])


static func validation_world(app) -> void:                                # L835
	_reset_confirm(app)
	app.return_to_world()


static func validation_select_label(app, label: String) -> bool:
	var index: int = -1
	if app.menu != null:
		for i in app.menu.entries.size():
			if app.menu.entries[i].menu_label == label:
				index = i
				break
	if index < 0:
		push_error("InvalidOperationException: Menu entry missing: " + label \
			+ " in " + validation_menu_labels(app))
		return false
	return validation_select(app, index)


static func validation_select(app, index: int) -> bool:
	if app.menu == null or app.mode != ScreenMode.MENU or index < 0 \
			or index >= app.menu.entries.size():
		push_error("InvalidOperationException: No selectable native menu entry " + str(index))
		return false
	app.menu.entries[index].selected.call()
	return true


static func validation_auto_battle(app) -> void:                           # L847
	if app.battle_controller != null:
		app.battle_controller.begin_total_attack()


static func validation_battle_input(app, direction: int, confirm: bool, cancel: bool) -> void:  # L848
	if app.battle_controller != null:
		app.battle_controller.tick(0, direction, confirm, cancel, false)


static func validation_battle_phase(app) -> int:                           # L849
	return BattlePhase.FIELD if app.battle_controller == null \
		else app.battle_controller.presentation.phase


static func validation_total_attack(app) -> bool:                          # L850
	return app.battle_controller != null and app.battle_controller.total_attack


static func validation_battle_round(app) -> int:                           # L851
	return 0 if app.battle == null else app.battle.round_number


static func validation_sound_count(app, id: int) -> int:                   # L852
	return app.audio_player.effect_count(id)


static func validation_true_color_assets(app) -> int:                       # L853
	return app.art.true_color_asset_count



static func validation_same_pixel(a: Color, b: Color) -> bool:         # L854
	return a.r8 == b.r8 and a.g8 == b.g8 and a.b8 == b.b8 and a.a8 == b.a8


static func validation_same_rect(actual: Array, expected: Array, x: int, y: int, width: int, height: int) -> bool:  # L855-860
	for row in range(y, y + height):
		for col in range(x, x + width):
			if not validation_same_pixel(actual[row * PixelScreen.WIDTH + col],
					expected[row * PixelScreen.WIDTH + col]):
				return false
	return true


static func validation_extended_center_matches(app: GameApplication) -> bool:
	if app.mode != ScreenMode.WORLD or not app.world_scene.visible:
		return false
	var reference := CanvasReference.of(app)
	var center := reference.render(app).copy_top_left_pixels()
	var wide := reference.extended_world.copy_top_left_pixels()
	var width := app.world_scene.canvas_width()
	if width != reference.extended_world.canvas_width or width <= 256:
		return false
	var padding := (width - 256) >> 1
	var margin := GameDisplay.art_padding(width, app.ui_scene.ratio)
	if app.world_scene.camera.position.x != roundi(app.visual_x - WorldVisualRules.CAMERA_ANCHOR_X) - padding - margin.x:
		return false
	for y in 240:
		for x in 256:
			if not validation_same_pixel(center[y * 256 + x], wide[y * width + padding + x]):
				return false
	return true


## 只取原逻辑画布，避免扩展视野被缩进旧的 240 行像素基准。
static func world_canvas_image(app: GameApplication) -> Image:
	var image := app.world_scene.viewport.get_texture().get_image()
	if image == null:
		return null
	var width := app.world_scene.canvas_width()
	var margin := GameDisplay.art_padding(width, app.ui_scene.ratio)
	if margin == Vector2i.ZERO:
		return image
	var detail := image.get_height() / (PixelScreen.HEIGHT + 2 * margin.y)
	return image.get_region(Rect2i(margin * detail, Vector2i(width, PixelScreen.HEIGHT) * detail))


static func validation_capture_world_buffer(app: GameApplication, path: String) -> bool:
	if not app.world_scene.visible:
		return false
	var image := world_canvas_image(app)
	if image == null:
		return false
	image.resize(app.world_scene.canvas_width(), 240, Image.INTERPOLATE_NEAREST)
	return image.save_png(path) == OK


# 世界快照取自最终合成前的视口。开启 CRT 时按窗口采样坐标计算预期颜色，
# 保留原来的逐通道容差，避免把扫描线的明暗变化当成场景错位。
static func _crt_sample(color: Color, pixel: Vector2i, size: Vector2i) -> Color:
	var scale := float(size.y) / GameDisplay.LOGICAL_HEIGHT
	var pitch := maxf(2.0, floorf(scale + 0.5))
	var strength := smoothstep(1.0, 3.0, scale)
	var gap := 0.5 + 0.5 * cos(TAU * pixel.y / pitch)
	var scan := 1.0 + 0.19 * (0.25 - gap * gap)
	var d := (Vector2(pixel) + Vector2(0.5, 0.5)) * 2.0 / Vector2(size) - Vector2.ONE
	var edge := 1.0 - 0.035 * (d * d).length_squared()
	for c in 3:
		var grille := 1.0 + 0.035 * (float(c == pixel.x % 3) - 1.0 / 3.0)
		color[c] = minf(1.0, color[c] * lerpf(1.0, scan * grille * edge, strength))
	return color


## captureWidth/Height=回读图尺寸；captureTopLeftOrigin=true 时 Godot 顶左原点
static func validation_captured_scene_match(app, captured_pixels: Array,
		capture_width: int, capture_height: int, capture_top_left_origin: bool, reference: Image) -> float:
	var surface: Viewport = app.get_viewport()
	if captured_pixels.is_empty() or surface == null \
			or capture_width != surface.get_texture().get_size().x \
			or capture_height != surface.get_texture().get_size().y \
			or app.mode != ScreenMode.WORLD:
		return 0.0
	if reference == null or reference.is_empty():
		return 0.0
	# 快照在游戏窗口中心对齐，宽屏画布的两侧可能比窗口多出少量像素。
	var offset := (reference.get_size() - Vector2i(capture_width, capture_height)) / 2
	var bounds := Rect2i(Vector2i.ZERO, reference.get_size())
	var scale: float = app.world_scene.scale.x
	var origin := Vector2(capture_width, capture_height) * 0.5 - Vector2(128, 120) * scale
	var matched: int = 0
	var samples: int = 0
	var y: int = 8
	while y < PixelScreen.HEIGHT:
		var x: int = 8
		while x < PixelScreen.WIDTH:
			var px: int = clampi(floori(origin.x + (x + 0.5) * scale),
					0, capture_width - 1)
			var py: int = clampi(floori(origin.y + (y + 0.5) * scale),
					0, capture_height - 1)
			var src_y: int = py if capture_top_left_origin else capture_height - 1 - py
			var actual: Color = captured_pixels[src_y * capture_width + px]
			var sample := Vector2i(px, py) + offset
			if not bounds.has_point(sample):
				return 0.0
			var expected := reference.get_pixelv(sample)
			if GameplaySettings.crt_filter():
				expected = _crt_sample(expected, Vector2i(px, py), Vector2i(capture_width, capture_height))
			if absi(actual.r8 - expected.r8) <= 4 and absi(actual.g8 - expected.g8) <= 4 \
					and absi(actual.b8 - expected.b8) <= 4:
				matched += 1
			samples += 1
			x += 8
		y += 8
	if samples == 0:
		return 0.0
	return float(matched) / float(samples)


static func validation_side_map_block_kinds(app) -> int:                     # L892-904
	if not app.uses_extended_world() or not app.world_scene.visible:
		return 0
	var padding: int = (app.world_scene.canvas_width() - PixelScreen.WIDTH) / 2
	var camera_x: int = roundi(app.visual_x - WorldVisualRules.CAMERA_ANCHOR_X) - padding
	var camera_y: int = roundi(app.visual_y - WorldVisualRules.CAMERA_ANCHOR_Y)
	var blocks: Dictionary = {}
	for py in range(0, PixelScreen.HEIGHT, 8):
		for px in range(0, app.world_scene.canvas_width(), 8):
			if px < padding or px >= padding + PixelScreen.WIDTH:
				blocks[app.database.block_at(
						ViewportRules.floor_divide(camera_x + px, 16),
						ViewportRules.sample_encoded_tile_y(camera_y, py),
						app.navigation.category(app.state.place),
						app.state.map_variants)] = true
	return blocks.size()


static func validation_speed_stat_rendered(app) -> bool:                    # L905-906
	return validation_statistics_speed_matches_field(app)


static func validation_statistics_speed_matches_field(app) -> bool:          # L907-913
	if app.mode != ScreenMode.STATISTICS:
		return false
	var member = app.state.member(app.statistics_officer)
	return member != null and officer_sheet_has_text(app, "速度") \
		and officer_sheet_has_text(app, str(BattleLoadout.from_party(
			app.database, app.state, member).agility))


static func validation_soldier_bar_rendered(app) -> bool:                   # L914-918
	var member = app.state.member(app.statistics_officer)
	return member != null and officer_sheet_has_text(app, "兵力") \
		and officer_sheet_has_text(app, "%d/%d" % [member.soldiers, member.maximum_soldiers])


static func officer_sheet_has_text(app, text: String) -> bool:              # L919-926
	if app.mode != ScreenMode.STATISTICS and not app.viewing_battle_officer():
		return false
	app.render_frame()
	for label in app.ui_scene.find_children("*", "Label", true, false):
		if label.is_visible_in_tree() and label.text == text:
			return true
	return false


static func validation_fixed_victory(app, id: int) -> void:                # L927-932
	for record in app.database.data.battles:
		if record.id == id:
			app.speaker_id = FixedVictoryRules.speaker_id(id, record.general_ids[0])
			break
	app.queue_actions(app.campaign.on_battle_won(id, app.state))


static func validation_teleport(app, x: int, y: int, place: int, direction: int) -> void:  # L933-934
	app.state.x = x
	app.state.y = y
	app.state.place = place
	app.state.direction = direction
	app.reset_world_visuals()
	app.return_to_world()


# CaptureFrame 兜底（SD-B R4）与窗口回读产物共用。
static func write_buffer_png(path: String, pixels: Array, width: int, height: int) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		for x in width:
			var c: Color = pixels[y * width + x]
			image.set_pixel(x, y, c)
	image.save_png(path)


static func _write_png(path: String, pixels: Array, width: int, height: int) -> void:
	write_buffer_png(path, pixels, width, height)
