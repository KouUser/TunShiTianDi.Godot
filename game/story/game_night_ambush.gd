extends RefCounted
class_name GameNightAmbush

const M_DIALOGUE := "res://game/ui/game_dialogue.gd"
const M_FIELD_TALK := "res://game/ui/game_field_talk.gd"
const M_FIELD_REDRAW := "res://game/world/game_field_redraw.gd"
const M_TRANSITIONS := "res://game/rendering/game_transitions.gd"

const NightAmbushRulesScript := preload("res://game/story/night_ambush_rules.gd")


##    PumpActions 已按此签名接线）。
static func start_night_rest(app) -> void:
	# CDDF redraws the map; it does not redeploy the cached actors.
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var transitions = load(M_TRANSITIONS)
	var stages: Array = []
	load(M_FIELD_REDRAW).add_source_field_redraw_stages(app, stages)
	var row0: Callable = stages[0].enter
	stages[0].enter = func() -> void:
		load(M_FIELD_TALK).forget_field_talk_windows(app)
		if row0.is_valid():
			row0.call()
	transitions.add_screen_fade(app, stages, true, true, NightAmbushRulesScript.FADE_STEP_FRAMES)
	var stage1 = transitions.VisualStage.new()
	stage1.frames = NightAmbushRulesScript.FIRST_BLACK_WAIT
	stage1.black = true
	stages.append(stage1)
	var stage2 = transitions.VisualStage.new()
	stage2.frames = NightAmbushRulesScript.SECOND_BLACK_WAIT
	stage2.black = true
	stages.append(stage2)
	for i in range(NightAmbushRulesScript.EFFECT_REPEATS):
		var effect_stage = transitions.VisualStage.new()
		effect_stage.frames = NightAmbushRulesScript.EFFECT_WAIT
		effect_stage.black = true
		effect_stage.enter = func() -> void: app.audio_player.effect(NightAmbushRulesScript.EFFECT)
		stages.append(effect_stage)
	transitions.add_screen_fade(app, stages, false, true, NightAmbushRulesScript.FADE_STEP_FRAMES,
		func() -> void:
			NightAmbushRulesScript.quarter_physical_slots(app.state)
			transitions.capture_transition_destination(app, ScreenMode.WORLD))
	var window_stage = transitions.VisualStage.new()
	window_stage.frames = NightAmbushRulesScript.WINDOW_PREPARATION_FRAMES
	window_stage.after = true
	stages.append(window_stage)
	transitions.begin_visual_transition(app, stages, func() -> void: load(M_DIALOGUE).pump_actions(app))


static func start_night_battle_redraw(app) -> void:
	load(M_FIELD_REDRAW).redraw_source_field(app, func() -> void: load(M_DIALOGUE).pump_actions(app))


static func position_night_victory(app) -> void:
	# E8D9 temporarily faces up for E495, deploys F8DC, then restores87.
	var direction: int = app.state.direction
	app.state.x = 488
	app.state.y = 295
	app.state.place = NightAmbushRulesScript.PLACE
	app.state.direction = 0
	load(M_FIELD_TALK).reload_original_field_talk_scene(app, true)
	app.state.direction = direction
	app.return_to_world()  # core 本体方法
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	# AB5C calls CF1F once. This room's measured deployment is21ticks;
	# the ordinary-return loading timing remains a separate concern.
	var transitions = load(M_TRANSITIONS)
	var stages: Array = []
	var black_stage = transitions.VisualStage.new()
	black_stage.frames = TransitionRules.BATTLE_RETURN_BLACK_FRAMES
	black_stage.black = true
	black_stage.enter = func() -> void: transitions.capture_transition_destination(app, ScreenMode.WORLD)
	stages.append(black_stage)
	transitions.add_screen_fade(app, stages, false, true, 3)
	var window_stage = transitions.VisualStage.new()
	window_stage.frames = NightAmbushRulesScript.WINDOW_PREPARATION_FRAMES
	window_stage.after = true
	stages.append(window_stage)
	transitions.begin_visual_transition(app, stages, func() -> void: load(M_DIALOGUE).pump_actions(app))


static func start_night_victory_step(app) -> void:
	# AB67 writes cached textA3 and clears its one-time bit before9DC6.
	# Story0E is written after movement; the current deployment stays.
	app.world_actors.retain_interaction(NightAmbushRulesScript.PLACE,
		NightAmbushRulesScript.NPC_SLOT, NightAmbushRulesScript.VICTORY_DIALOGUE)
	var actor = app.world_actors.get_actor(NightAmbushRulesScript.PLACE,
		NightAmbushRulesScript.NPC_SLOT)
	if not NpcMotionRules.begin_scripted_horizontal(actor, 1):
		push_error("InvalidOperationException: The night victory requires Zhao Fan's deployed actor.")
		return
	app.wait_remaining = float(NightAmbushRulesScript.SCRIPTED_STEP_FRAMES) / 60.0
	app.wait_interrupt = 0
	app.wait_complete = 0
	app.mode = ScreenMode.WAITING
