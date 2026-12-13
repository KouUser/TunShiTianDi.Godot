extends RefCounted
class_name GameLuoGate

const M_FIELD_TALK := "res://game/ui/game_field_talk.gd"
const M_KONG_MING := "res://game/story/game_kong_ming.gd"
const M_ZHOU_CANG := "res://game/story/game_zhou_cang.gd"

const CONFIRM_BUTTON: int = 0x80
const CANCEL_BUTTON: int = 0x40
const START_BUTTON: int = 0x10
const SELECT_BUTTON: int = 0x20


## 读取 Input Map。自动演练可按剧情节拍提供确认输入，游戏本身不加载测试脚本。
static func sample_field_buttons(app, dialogue_filter: Callable = Callable()) -> int:
	var held: int = app.validation_field_buttons if app.validation_field_buttons >= 0 else (
		(FieldInputRules.RIGHT if Input.is_action_pressed("move_right") else 0) |
		(FieldInputRules.LEFT if Input.is_action_pressed("move_left") else 0) |
		(FieldInputRules.DOWN if Input.is_action_pressed("move_down") else 0) |
		(FieldInputRules.UP if Input.is_action_pressed("move_up") else 0))
	var fresh: int = FieldInputRules.new_buttons(app.previous_field_buttons, held)
	app.previous_field_buttons = held
	app.held_field_buttons = held
	var source_buttons: int = app.validation_dialogue_buttons if app.validation_dialogue_buttons >= 0 else held | (
		CONFIRM_BUTTON if Input.is_action_pressed("fc_confirm") else 0) | (
		CANCEL_BUTTON if Input.is_action_pressed("fc_cancel") else 0) | (
		START_BUTTON if Input.is_action_pressed("fc_start") else 0) | (
		SELECT_BUTTON if Input.is_action_pressed("fc_select") else 0)
	var dialogue_held: int = source_buttons
	if dialogue_filter.is_valid():
		dialogue_held = dialogue_filter.call(app, source_buttons)
	app.fresh_dialogue_buttons = (dialogue_held ^ app.previous_dialogue_buttons) & dialogue_held
	app.previous_dialogue_buttons = dialogue_held
	app.held_dialogue_buttons = dialogue_held
	load(M_FIELD_TALK).sample_original_field_talk_buttons(app)
	var kong_ming = load(M_KONG_MING) if ResourceLoader.exists(M_KONG_MING) else null
	if kong_ming != null and kong_ming.has_method("sample_original_kong_ming_source_buttons"):
		kong_ming.sample_original_kong_ming_source_buttons(app, source_buttons)
	var zhou_cang = load(M_ZHOU_CANG) if ResourceLoader.exists(M_ZHOU_CANG) else null
	if zhou_cang != null and zhou_cang.has_method("sample_original_zhou_cang_buttons"):
		zhou_cang.sample_original_zhou_cang_buttons(app, source_buttons)
	# A press released before the next field tick is not replayed later.
	app.pending_field_buttons = ((app.pending_field_buttons | fresh) & held) if app.mode == ScreenMode.WORLD else 0
	return source_buttons


static func consume_field_new_buttons(app) -> int:
	var fresh: int = app.pending_field_buttons
	app.pending_field_buttons = 0
	return fresh


static func poll_original_luo_gate(app, new_buttons: int) -> void:
	if app.state == null or app.mode != ScreenMode.WORLD or app.moving \
			or not app.campaign.poll_luo_gate(app.state, new_buttons):
		return
	# F2EE calls CDDF to rebuild the map; no palette fade or explicit
	# gate sound is requested. The world scene reads the changed
	# variant and the guard deployment reads story15 on this tick.
	app.world_actors.enter_scene(app.state, app.campaign)


# consumer, not direct writes to story flags, map variants or the push counter.

static func validation_field_buttons(app, held_buttons: int) -> void:
	app.validation_field_buttons = -1 if held_buttons < 0 else held_buttons & 15


static func validation_luo_gate_push_count(app) -> int:
	return 0 if app.campaign == null else app.campaign.luo_gate_push_count


static func validation_dialogue_buttons(app, held_buttons: int) -> void:
	app.validation_dialogue_buttons = -1 if held_buttons < 0 else held_buttons & 255
