extends RefCounted
class_name GameFieldRedraw

const TRANSITIONS_PATH: String = "res://game/rendering/game_transitions.gd"

static func _transitions():
	return load(TRANSITIONS_PATH)


## 仅用于对话结束。地图仍在窗口下方，直接收起窗口即可，保留剧情的收尾回调。
static func close_instant_dialogue(app, completed: Callable) -> bool:
	if not GameplaySettings.instant_dialogue():
		return false
	app.return_to_world()
	completed.call()
	return true


static func redraw_source_field(app, completed: Callable) -> void:
	redraw_source_field_prepared(app, completed, Callable())


static func redraw_source_field_prepared(app, completed: Callable, prepare: Callable) -> void:
	var transitions = _transitions()
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var stages: Array = []
	add_source_field_redraw_stages(app, stages)
	if prepare.is_valid():
		prepare.call(stages)
	transitions.begin_visual_transition(app, stages, completed)


static func add_source_field_redraw_stages(app, stages: Array) -> void:
	var transitions = _transitions()
	for rows in range(16):
		var stage = transitions.VisualStage.new()
		stage.frames = 1 if rows == 0 else 2
		stage.field_redraw_bottom_rows = rows
		if rows == 0:
			stage.enter = func() -> void:
				app.menu = null
				app.dialogue = null
				app.opening_oath_scene = false
				app.field_key_wait_completed = Callable()
				transitions.capture_transition_destination(app, ScreenMode.WORLD)
		stages.append(stage)


static func start_source_field_key_wait(app, completed: Callable) -> void:
	if not completed.is_valid():
		push_error("ArgumentNullException: completed")
		return
	app.return_to_world()
	app.field_key_wait_completed = completed
	app.mode = ScreenMode.WAITING


static func update_source_field_key_wait(app) -> bool:
	if not app.field_key_wait_completed.is_valid():
		return false
	if (app.fresh_dialogue_buttons & DialogueWaitRules.FIELD_MASK) != 0:
		var completed: Callable = app.field_key_wait_completed
		app.field_key_wait_completed = Callable()
		completed.call()
	return true


static func validation_is_field_key_wait(app) -> bool:
	return app.mode == ScreenMode.WAITING and app.field_key_wait_completed.is_valid()
