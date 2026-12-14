extends RefCounted
class_name GameSpecialBattles

const M_BATTLE := "res://game/battle/game_battle.gd"
const M_BATTLE_SURRENDER := "res://game/battle/game_battle_surrender.gd"
const M_LEVEL_UP := "res://game/battle/game_level_up.gd"
const M_YUAN_SHANG := "res://game/story/game_yuan_shang17.gd"
const M_KONG_MING := "res://game/story/game_kong_ming.gd"
const M_ZHOU_CANG := "res://game/story/game_zhou_cang.gd"
const M_SPECIAL_RECOVERY := "res://game/story/game_special_recovery.gd"
const M_FIELD_REDRAW := "res://game/world/game_field_redraw.gd"
const M_TRANSITIONS := "res://game/rendering/game_transitions.gd"

const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait
const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags

enum SimaPhase { MESSAGE, DELAY, COUNTERSPELL }

# Original D456 waits for held A/B and ten more frames. D44C waits
# for a fresh A/B edge. Lines without either call return after typing.
const SIMA_LINES: Array = [0x2BF, 0x2C0, 0x2C1, 0x2C2, 0x2C3, 0x2C2, 0x2C4, 0x2C2,
		0x2C5, 0x2C6, 0x2C2, 0x2C7, 0x2C8]
const SIMA_LINE_SIDES: Array = [0, 1, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 0]
# 0=automatic final page; 1=D456; 2=D44C.
const SIMA_LINE_WAITS: Array = [1, 0, 1, 1, 0, 1, 0, 1, 1, 1, 1, 2, 2]


## BattleMusicForPresentation 经 _RtCall 调入，默认 -1）。
static func battle_music_for_presentation(app) -> int:
	# 战斗对象在结算结束前仍要绘制，胜利曲和升级曲播完后不再续播战斗曲。
	if app.battle_controller != null and app.battle_controller.presentation.victory_announced:
		return -1
	return app.sima_music if app.sima_music_held \
			else BattleOpeningRules.music_id(app.battle_id, app.battle.enemies[0].id)


static func cancel_special_battle(app) -> void:
	app.cancel_lu_bu_departure()
	app.cancel_guan_zhang_departure()
	app.cancel_field_quake()
	app.cancel_source_npc_motion()
	app.cancel_flood_plan()
	app.cancel_field_talk()
	load(M_KONG_MING).cancel_original_kong_ming(app)
	load(M_ZHOU_CANG).cancel_original_zhou_cang(app)
	app.cancel_bohai_bridge_pass()
	load(M_LEVEL_UP).cancel_original_level_ups(app)
	app.cancel_records()
	load(M_BATTLE_SURRENDER).cancel_battle_surrender(app)
	load(M_YUAN_SHANG).cancel_yuan_shang_scene(app)
	app.field_key_wait_completed = Callable()
	app.sima_script_active = false
	app.sima_music_held = false
	app.sima_message_direction_confirm = false
	app.sima_reference_message = false
	app.sima_music = -1
	app.sima_dialogue_id = -1
	app.sima_line = 0
	app.sima_pending_presses = 0
	app.sima_delay_frames = 0
	app.sima_previous_held_buttons = 0
	app.sima_frame_accumulator = 0.0
	app.sima_counterspell = null
	app.sima_delay_completed = Callable()
	app.sima_counterspell_completed = Callable()
	if app.battle_controller != null:
		app.battle_controller.presentation.retained_portrait_id = -1


static func hold_sima_opening_music(app) -> void:
	app.sima_music_held = true
	app.sima_music = -1
	app.audio_player.stop_music()


static func reveal_sima_battle_army(app, completed: Callable) -> void:
	load(M_TRANSITIONS).start_battle_army_reveal(app, func() -> void:
		app.sima_script_active = false
		app.sima_music_held = false
		app.sima_dialogue_id = -1
		app.battle_controller.presentation.retained_portrait_id = -1
		app.audio_player.track(BattleOpeningRules.music_id(
				app.battle_id, app.battle.enemies[0].id))
		if completed.is_valid():
			completed.call())


static func start_sima_retry_input(app, completed: Callable) -> void:
	app.sima_script_active = true
	app.sima_counterspell_completed = completed
	app.sima_portrait_side = 1
	# The typed caller has already completed D456's ten frames.
	var initialize := func() -> void:
		app.sima_counterspell = SimaCounterspell.new()
		app.sima_phase = SimaPhase.COUNTERSPELL
		app.sima_pending_presses = 0
		app.sima_frame_accumulator = 0.0
		var view = app.battle_controller.presentation
		view.phase = BattlePhase.FIELD
		view.message = ""
		view.hide_army = true
		view.retained_portrait_id = 0x88
		view.retained_portrait_side = 1
	if app.sima_reference_message:
		initialize.call()
	else:
		begin_sima_delay(app, 10, initialize)


static func begin_sima_delay(app, frames: int, completed: Callable) -> void:
	app.sima_phase = SimaPhase.DELAY
	app.sima_delay_frames = frames
	app.sima_frame_accumulator = 0.0
	app.sima_delay_completed = completed


static func read_sima_held_buttons(app) -> int:
	# Use the same sampled NES controller as the field and menus.
	# START/SELECT remain distinct from A/B in the counterspell.
	return app.held_dialogue_buttons


static func read_sima_new_buttons(app) -> int:
	var held: int = read_sima_held_buttons(app)
	var pressed: int = (held ^ app.sima_previous_held_buttons) & held
	app.sima_previous_held_buttons = held
	return pressed


static func update_special_battle(app, delta_time: float) -> bool:
	if load(M_LEVEL_UP).update_original_level_ups(app, delta_time):
		return true
	if load(M_BATTLE_SURRENDER).update_battle_surrender(app, delta_time):
		return true
	if load(M_YUAN_SHANG).update_yuan_shang_scene(app, delta_time):
		return true
	if not app.sima_script_active:
		return false
	var newly_pressed: int = read_sima_new_buttons(app)
	if app.sima_phase == SimaPhase.MESSAGE:
		var held: bool = (app.held_dialogue_buttons & DialogueWaitRulesScript.AB_MASK) != 0
		var presentation = app.battle_controller.presentation
		var direction_confirm: bool = app.sima_message_direction_confirm \
				and presentation.message != "" \
				and presentation.revealed_characters >= presentation.message.length() \
				and (newly_pressed & 15) != 0
		app.battle_controller.tick_with_source_buttons(delta_time, -1,
				(newly_pressed & 0x80) != 0 or direction_confirm, (newly_pressed & 0x40) != 0,
				held, newly_pressed, app.held_dialogue_buttons)
		return true
	tick_sima_frames(app, delta_time, newly_pressed)
	return true


static func tick_sima_frames(app, delta_time: float, newly_pressed: int) -> void:
	if app.sima_phase == SimaPhase.COUNTERSPELL:
		app.sima_pending_presses |= newly_pressed
	# 反计的 256 帧窗口和台词等待都按 60 Hz 计时，不能把一秒内的方向键合成一次输入。
	app.sima_frame_accumulator += minf(0.25, delta_time) * 60.0
	while app.sima_script_active and app.mode != ScreenMode.TRANSITION \
			and app.sima_frame_accumulator >= 1:
		app.sima_frame_accumulator -= 1.0
		if app.sima_phase == SimaPhase.DELAY:
			app.sima_delay_frames -= 1
			if app.sima_delay_frames > 0:
				continue
			var next: Callable = app.sima_delay_completed
			app.sima_delay_completed = Callable()
			if next.is_valid():
				next.call()
			return
		if app.sima_phase != SimaPhase.COUNTERSPELL:
			return
		var result: int = app.sima_counterspell.tick(app.sima_pending_presses)
		app.sima_pending_presses = 0
		if result == SimaCounterspell.SimaInputResult.WAITING:
			continue
		app.sima_phase = SimaPhase.MESSAGE
		if result == SimaCounterspell.SimaInputResult.SUCCEEDED:
			var retry_next: Callable = app.sima_counterspell_completed
			app.sima_counterspell_completed = Callable()
			show_sima_text(app, 0x2D2, 0x88, 1, 3,
					func() -> void: reveal_sima_battle_army(app, retry_next))
		else:
			start_sima_thunder(app, false)
		return


static func start_sima_betrayal(app) -> void:
	cancel_special_battle(app)
	app.sima_script_active = true
	app.sima_phase = SimaPhase.MESSAGE
	app.sima_line = 0
	app.state.set_flag(SiegeRules.ownership_flag(0x3D), true)
	app.state.set_flag(SiegeRules.ownership_flag(0x4E), false)
	if not app.state.defeated_battles.has(0x3D):
		app.state.defeated_battles.append(0x3D)
	play_sima_betrayal_line(app)


static func play_sima_betrayal_line(app) -> void:
	var id: int = int(SIMA_LINES[app.sima_line])
	var side: int = int(SIMA_LINE_SIDES[app.sima_line])
	var wait: int = int(SIMA_LINE_WAITS[app.sima_line])
	var speaker: int = -1 if app.sima_line == 0 else (0x71 if side == 1 else 0x88)
	if id == 0x2C2:
		app.audio_player.effect(3)
	var completed := func() -> void:
		var next := func() -> void:
			if app.sima_line == 0:
				fade_to_sima_betrayal(app)
				return
			app.sima_line += 1
			if app.sima_line == SIMA_LINES.size():
				start_sima_thunder(app, true)
				return
			play_sima_betrayal_line(app)
		if wait == 1 and not app.sima_reference_message:
			begin_sima_delay(app, 10, next)
		else:
			next.call()
	show_sima_text(app, id, speaker, side, wait, completed)


## FreshFieldButton＝wait 3 的方向键也可确认）。
static func show_sima_text(app, id: int, speaker: int, side: int, wait: int, completed: Callable) -> void:
	app.sima_dialogue_id = id
	app.sima_phase = SimaPhase.MESSAGE
	app.mode = ScreenMode.BATTLE
	app.sima_message_direction_confirm = wait == 3
	app.sima_previous_held_buttons = read_sima_held_buttons(app)
	var view = app.battle_controller.presentation
	view.retained_portrait_id = speaker if view.hide_army else -1
	app.sima_portrait_side = side
	view.retained_portrait_side = side
	var party: Array = app.state.map_party_ids()
	var addressee: int = app.state.formation[0] if party.size() == 0 else int(party[0])
	var context := RomTextContext.new()
	context.actor_id = speaker
	context.target_id = addressee
	context.secondary_id = addressee
	context.speaker_id = speaker
	var caller: int = DialogueWait.AUTOMATIC if wait == 0 \
			else (DialogueWait.HELD_AB_WITH_DELAY if wait == 1
			else (DialogueWait.FRESH_AB if wait == 2
			else DialogueWait.FRESH_FIELD_BUTTON))
	app.sima_reference_message = load(M_BATTLE).show_reference_battle_text(
			app, id, context, speaker, side, caller, completed)


static func fade_to_sima_betrayal(app) -> void:
	var view = app.battle_controller.presentation
	view.phase = BattlePhase.FIELD
	view.message = ""
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var stages: Array = []
	app.add_screen_fade(stages, true, false)
	# Selected new-ROM trace B1E0 clear/load through B1F5 music:
	# twenty frames after the twenty-frame fade, before 2C0 begins.
	var hold := GameTransitions.VisualStage.new()
	hold.frames = 20
	hold.black = true
	hold.enter = func() -> void:
		view.hide_army = true
		view.retained_portrait_id = 0x71
		view.retained_portrait_side = 1
	stages.append(hold)
	app.begin_visual_transition(stages, func() -> void:
		app.mode = ScreenMode.BATTLE
		app.sima_music_held = true
		app.sima_music = 0x25
		app.audio_player.stop_music()
		app.audio_player.track(app.sima_music)
		app.sima_line = 1
		play_sima_betrayal_line(app))


static func start_sima_thunder(app, first_battle: bool) -> void:
	app.audio_player.effect(4)
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var stages: Array = []
	for pair in range(20):
		var flash := GameTransitions.VisualStage.new()
		flash.frames = 1
		flash.sima_white_battle_window = true
		stages.append(flash)
		var gap := GameTransitions.VisualStage.new()
		gap.frames = 1
		stages.append(gap)
	app.begin_visual_transition(stages, func() -> void:
		app.mode = ScreenMode.BATTLE
		show_sima_text(app, 0x2C9, 0x88, 0 if first_battle else 1, 2,
				func() -> void: start_sima_recovery(app)))


static func start_sima_recovery(app) -> void:
	var repeated: bool = app.state.flag(CampaignFlags.story_bit(0x19))
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var stages: Array = []
	app.add_screen_fade(stages, true, false)
	# Unchanged selected-ROM E937/A593 trace: 20-frame fadeout,
	# 32 explicit waits plus 26 map/CHR/OAM load frames, Y3 fadein,
	# then 7 field/window setup frames before the wake text starts.
	var bed := GameTransitions.VisualStage.new()
	bed.frames = 58
	bed.black = true
	bed.enter = func() -> void:
		app.battle = null
		app.battle_controller = null
		app.battle_menu_active = false
		cancel_special_battle(app)
		load(M_SPECIAL_RECOVERY).apply_sima_scripted_recovery(app)
		app.world_actors.begin_sima_bed_scene(app.state)
		if not repeated:
			app.state.set_flag(CampaignFlags.story_bit(0x19), true)
		app.capture_transition_destination(ScreenMode.WORLD)
	stages.append(bed)
	app.add_screen_fade(stages, false, true, 3)
	var setup := GameTransitions.VisualStage.new()
	setup.frames = 7
	setup.after = true
	stages.append(setup)
	app.begin_visual_transition(stages, func() -> void:
		app.mode = ScreenMode.WORLD
		app.sima_dialogue_id = 0x2D1 if repeated else 0x2CA
		app.say(app.format_rom_text(app.database.dialogue(app.sima_dialogue_id), RomTextContext.new()),
				-1, func() -> void:
					app.sima_dialogue_id = -1
					app.redraw_source_field(func() -> void:
						load(M_FIELD_REDRAW).start_source_field_key_wait(app,
								func() -> void: finish_sima_recovery_return(app))),
				false, false, DialogueWait.FRESH_AB))


static func finish_sima_recovery_return(app) -> void:
	app.world_actors.end_sima_bed_scene(app.state)
	GameMarch.recalculate_food_budget(app.state)
	app.world_actors.restore_sima_return_party_flags(app.state)
	app.pump_actions()
