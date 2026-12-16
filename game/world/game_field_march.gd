extends RefCounted
class_name GameFieldMarch


## 再结算效果。
static func process_march_at_fourteen_pixels(app) -> bool:
	app.march_fourteen_handled = true
	# 暂停扣粮计数和饥饿减员。行军道具、毒地伤害和战利品照常结算。
	if GameplaySettings.no_food_consumption():
		return process_march_effects_at_fourteen_pixels(app)
	var food = GameMarch.tick_food_at_fourteen_pixels(app.state, app.navigation.category(app.state.place))
	if food.starvation:
		var completed := func(_returned_y) -> void:
			app.return_to_world()
			process_march_effects_at_fourteen_pixels(app)
		start_original_field_attrition(app, completed)
		return true
	return process_march_effects_at_fourteen_pixels(app)


static func process_march_effects_at_fourteen_pixels(app) -> bool:
	var effects = GameMarch.tick_effects_at_fourteen_pixels(app.state)
	if not effects.speed_expired:
		return false
	show_march_effect_expired(app, FieldResourceRules.SPEED_ITEM, app.return_to_world)
	return true


static func show_march_effect_expired(app, item: int, completed: Callable) -> void:
	app.current_item = item
	var message: String
	if item == FieldResourceRules.SMOKE_ITEM and app.state.smoke_from_tactic:
		app.state.smoke_from_tactic = false
		message = app.database.tactic(SanguowaiTactics.SMOKE).name + "效果消失了"
	else:
		var context := RomTextContext.new()
		context.item_id = item
		message = app.format_rom_text(
			app.database.dialogue(FieldResourceRules.EFFECT_EXPIRED_DIALOGUE), context)
	var redraw := func() -> void: app.redraw_source_field(completed)
	app.say(message, -1, redraw, false, false,
		DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON)


## 精灵黑描边保留自身调色板。
static func start_original_field_attrition(app, completed: Callable) -> void:
	# E55A changes only the universal BG entry:25 for one display
	# frame, then0F. Sprite black outlines retain their own palette.
	var flash := GameTransitions.VisualStage.new()
	flash.frames = 1
	flash.field_backdrop_code = 0x25
	var restore := GameTransitions.VisualStage.new()
	restore.frames = 1
	restore.field_backdrop_code = 0x0F
	var stages: Array = [flash, restore]
	var done := func() -> void:
		app.return_to_world()
		continue_original_field_attrition(app, 6, 7, completed)
	app.begin_visual_transition(stages, done)


## 台词并转败走恢复），returnedY=0x20；存活扣兵继续下一槽。
static func continue_original_field_attrition(app, slot: int, returned_y: int, completed: Callable) -> void:
	var current_slot: int = slot
	var current_y: int = returned_y
	while current_slot >= 0:
		var member = app.state.member_at_physical_slot(current_slot)
		if member == null or not app.state.is_alive(member):
			current_slot -= 1
			continue
		var damage = GameMarch.apply_attrition_to_physical_slot(app.state, current_slot)
		current_y = 0x20 if damage.died else current_slot * 4
		if not damage.died:
			current_slot -= 1
			continue
		GameProgression.recalculate_strategy_capacity(app)
		var next_slot: int = current_slot - 1
		var next_y: int = current_y
		var defeated: bool = GameMarch.is_party_defeated(app.state)
		var after_death := func() -> void:
			app.return_to_world()
			if defeated:
				var defeat_context := RomTextContext.new()
				app.say(app.format_rom_text(
						app.database.dialogue(FieldResourceRules.PARTY_DEFEATED_DIALOGUE),
						defeat_context),
					-1, func() -> void: start_field_defeat_recovery(app), false, false,
					DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON)
			else:
				continue_original_field_attrition(app, next_slot, next_y, completed)
		var context := RomTextContext.new()
		context.actor_id = member.id
		context.target_id = member.id
		context.secondary_id = member.id
		app.say(app.format_rom_text(
				app.database.dialogue(FieldResourceRules.OFFICER_DIED_DIALOGUE), context),
			-1, after_death, false, false,
			DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY if defeated \
				else DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON)
		return
	app.return_to_world()
	completed.call(current_y)


static func start_field_defeat_recovery(app) -> void:
	app.moving = false
	if app.state.rift_stage > 0:
		TimeRift.return_home(app, false)
		return
	app.march_fourteen_handled = false
	app.march_step_behavior = -1
	app.battle_defeat_key_wait = false
	if app.battle_controller != null:
		app.battle_controller.presentation.phase = BattlePhase.FIELD
		app.battle_controller.presentation.retain_command_menu = false
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	var stages: Array = []  # D442 was the caller's fresh-key wait, not a fixed close animation.
	app.add_screen_fade(stages, true, false, 10)  # E5C7: C522 Y0A.
	var blackout := GameTransitions.VisualStage.new()
	blackout.frames = 22
	blackout.black = true
	blackout.enter = func() -> void:
		apply_ordinary_defeat_recovery(app)
		app.capture_transition_destination(ScreenMode.WORLD)
	stages.append(blackout)
	app.add_screen_fade(stages, false, true, 3)
	var after_stage := GameTransitions.VisualStage.new()
	after_stage.frames = 6
	after_stage.after = true
	stages.append(after_stage)
	var done := func() -> void:
		app.return_to_world()
		var dialogue_id: int = 0xD3 if app.state.place == 5 else 0xD4
		var redraw := func() -> void: app.redraw_source_field(app.return_to_world)
		app.say(app.format_rom_text(app.database.dialogue(dialogue_id),
			app.create_rom_dialogue_context(dialogue_id)), -1, redraw, false, false,
			DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON)
	app.begin_visual_transition(stages, done)


## 回城栈重写（世界+城镇两级），败走目的地按朝廷/徐州继承查表。
## 普通败走跳过 A548/A54C：保留最后的粮食预算。
static func apply_ordinary_defeat_recovery(app) -> void:
	GameMarch.clear_effects(app.state)
	app.state.clear_map_formation()
	for member in app.state.party:
		var alive: bool = app.state.is_alive(member)
		member.soldiers = BattleAftermath.soldiers_after_defeat(
			member.id, member.soldiers, member.maximum_soldiers)
		member.zero_soldier_alive = member.soldiers == 0 and \
			(alive or BattleAftermath.revives_on_defeat(member.id))
	var destination = BattleOpeningRules.DefeatDestination.resolve(
		CampaignRuntime.current_court(app.state),
		app.state.flag(CampaignContracts.CampaignFlags.story_bit(0)))
	app.state.returns.clear()
	var world_return := GameState.WorldReturn.new()
	world_return.place = 0
	world_return.x = destination.world_x
	world_return.y = destination.world_y
	world_return.direction = 2
	app.state.returns.append(world_return)
	var town_return := GameState.WorldReturn.new()
	town_return.place = destination.town_place
	town_return.x = destination.town_x
	town_return.y = destination.town_y
	town_return.direction = 2
	app.state.returns.append(town_return)
	app.state.place = destination.place
	app.state.x = destination.x
	app.state.y = destination.y
	app.state.direction = 0
	app.menu = null
	app.dialogue = null
	app.battle = null
	app.battle_controller = null
	app.battle_menu_active = false
	app.story_queue.clear()
	app.story_actions_completed = Callable()
	app.reset_world_visuals(true)
	# Ordinary defeat skips A548/A54C: preserve the last food budget.
