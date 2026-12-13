extends RefCounted
class_name GameFieldQuake

enum FieldQuakePhase { NONE, FRESH_AB, REDRAW, QUAKE, CLOSING }


# Powder and silver key share D44C/CDDF ownership. Only powder
# enters the earthquake; silver preserves the same NPC deployment.
static func owns_original_field_quake(app) -> bool:
	return app.field_quake_owner != null and app.state == app.field_quake_owner \
		and app.campaign == app.field_quake_campaign \
		and app.world_actors == app.field_quake_actors \
		and app.state.place == app.field_quake_place


static func start_original_field_quake(app, action) -> void:
	cancel_field_quake(app)
	app.field_quake_owner = app.state
	app.field_quake_campaign = app.campaign
	app.field_quake_actors = app.world_actors
	app.field_quake_place = app.state.place
	app.field_quake_variant = action.id
	app.field_quake_menu = app.menu
	app.field_quake_phase = FieldQuakePhase.FRESH_AB
	app.mode = ScreenMode.WAITING


static func start_original_silver_key(app, action) -> void:
	start_original_field_quake(app, action)
	app.field_quake_silver_key = true
	app.field_quake_item_physical = action.x
	app.field_quake_item_index = action.y


static func update_original_field_quake(app) -> bool:
	if app.field_quake_phase == FieldQuakePhase.NONE:
		return false
	if not owns_original_field_quake(app):
		cancel_field_quake(app)
		return false
	if app.field_quake_phase != FieldQuakePhase.FRESH_AB:
		return false
	if (app.fresh_dialogue_buttons & 0xC0) == 0:
		return true
	begin_confirmed_field_quake(app)
	return true


## ③源图重绘收尾。8B1E 在 8B29 前提交 6575；F1CD 前源 nametable 仍是旧图，
## 故地震期间保留旧背景。
static func begin_confirmed_field_quake(app) -> void:
	app.field_quake_phase = FieldQuakePhase.REDRAW
	var generation: int = app.field_quake_generation
	var redraw_completed := func() -> void:
		if generation != app.field_quake_generation or not owns_original_field_quake(app):
			return
		app.mode = ScreenMode.WORLD
		if app.field_quake_silver_key:
			finish_original_silver_key(app, generation)
			return
		# 8B1E commits6575 before8B29. The source nametable still
		# holds the old map until F1CD; retain that background here.
		var old_map = app.capture_field_background(ScreenMode.WORLD)
		var variant: int = (app.state.map_variants[app.field_quake_variant] + 1) & 255
		app.state.map_variants[app.field_quake_variant] = variant
		app.state.set_flag(CampaignContracts.CampaignFlags.map_variant(app.field_quake_variant), variant != 0)
		app.field_quake_phase = FieldQuakePhase.QUAKE
		app.field_quake_transition_completed = func() -> void:
			if generation != app.field_quake_generation or not owns_original_field_quake(app):
				return
			app.field_quake_phase = FieldQuakePhase.CLOSING
			app.mode = ScreenMode.WORLD
			app.field_quake_transition_completed = func() -> void:
				if generation != app.field_quake_generation or not owns_original_field_quake(app):
					return
				release_original_field_quake(app)
				app.pump_actions()
			app.redraw_source_field(app.field_quake_transition_completed)
		var owns := func() -> bool:
			return generation == app.field_quake_generation and owns_original_field_quake(app)
		begin_original_field_earthquake(app, owns, app.field_quake_transition_completed, old_map)
	app.field_quake_transition_completed = redraw_completed
	var prepare := func(stages) -> void:
		var enter = stages[0].enter
		stages[0].enter = func() -> void:
			if generation != app.field_quake_generation or not owns_original_field_quake(app):
				return
			app.field_quake_menu = null
			# D44C clears only its held field menu. Later cave/door redraws
			# may legitimately use one of the 10 talk-window rows, especially
			# when the source cave entrance already consumed row0.
			app.forget_field_talk_windows()
			if enter != null and enter.is_valid():
				enter.call()
	app.redraw_source_field_prepared(app.field_quake_transition_completed, prepare)


## 删包（物理槽+格索引+原始字节 0x18）、保留张角 interaction 0x2A8、城字节+1、
## 0x28 槽变体+1。
static func finish_original_silver_key(app, generation: int) -> void:
	app.field_quake_phase = FieldQuakePhase.CLOSING
	app.field_quake_transition_completed = func() -> void:
		if generation != app.field_quake_generation or not owns_original_field_quake(app):
			return
		release_original_field_quake(app)
		app.pump_actions()
	var prepare := func(stages) -> void:
		var enter = stages[0].enter
		stages[0].enter = func() -> void:
			if generation != app.field_quake_generation or not owns_original_field_quake(app):
				return
			increment_original_field_item_variant(app, 0x0D)
			increment_original_field_item_variant(app, 6)
			if not app.state.remove_physical_item_at(app.field_quake_item_physical, app.field_quake_item_index, 0x18):
				push_error("The selected silver key bag entry changed during its source wait.")
				return
			app.world_actors.retain_interaction(0x68, 0, 0x2A8)
			NightAmbushRules.increment_city_byte(app.state, 0x68)
			increment_original_field_item_variant(app, 0x28)
			if enter != null and enter.is_valid():
				enter.call()
	app.redraw_source_field_prepared(app.field_quake_transition_completed, prepare)


static func increment_original_field_item_variant(app, slot: int) -> void:
	var variant: int = (app.state.map_variants[slot] + 1) & 255
	app.state.map_variants[slot] = variant
	app.state.set_flag(CampaignContracts.CampaignFlags.map_variant(slot), variant != 0)


## 背景行采样 + 演员合成整体冻结进 visualAfter（D45B 后无源纵向补偿）。
static func begin_original_field_earthquake(app, owns: Callable, completed: Callable, frozen_background = null) -> void:
	var content: int = ScreenMode.DIALOGUE if app.dialogue != null else ScreenMode.WORLD
	var background = frozen_background if frozen_background != null else app.capture_field_background(content)
	var first = app.world_view.actor_window_bounds
	var second = app.world_view.additional_actor_window_bounds
	var third = app.world_view.third_actor_window_bounds
	var offset: int = 0
	var vertical: Array = [-3, 6, -9, 6]
	var stages: Array = []
	for frame in range(32):
		if (frame & 3) == 0:
			offset += vertical[(frame >> 2) & 3]
		var current_offset: int = offset
		var stage := GameTransitions.VisualStage.new()
		stage.frames = 1
		stage.after = true
		stage.field_backdrop_code = 0x25 if (frame & 1) == 0 else 0x0F
		stage.enter = func() -> void:
			if not owns.call():
				return
			app.tick_source_npc_idle_gait(null)
			var actors = capture_earthquake_actors(app, first, second, third, background.width, current_offset)
			app.visual_after = GameTransitions.compose_actors(background, actors, current_offset)
		stages.append(stage)
	app.audio_player.effect(0x13)
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	app.begin_visual_transition(stages, completed)


static func capture_earthquake_actors(app, first, second, third, width: int, offset: int):
	var previous: int = app.world_view.actor_screen_offset_y
	app.world_view.actor_screen_offset_y = offset
	var result = app.capture_field_actors_with_third(first, second, third, width)
	app.world_view.actor_screen_offset_y = previous
	return result


static func is_field_quake_ui_visible(app) -> bool:
	return owns_original_field_quake(app) and (app.field_quake_phase == FieldQuakePhase.FRESH_AB \
		or app.field_quake_phase == FieldQuakePhase.REDRAW and app.field_quake_menu != null)


static func draw_original_field_quake_ui(app, target) -> void:
	if app.field_quake_menu != null:
		app.field_quake_menu.draw(target, app.art)
	if app.dialogue != null:
		app.dialogue.draw(target, app.art, app.clock)


## 背景把窗口抹掉。
static func apply_field_quake_window_bounds(app) -> void:
	if not is_field_quake_ui_visible(app):
		return
	# D452/D561 redraws erase the nametable before drawing actors. During an
	# earthquake/menu wait, supply the same menu and dialogue windows used by
	# the ordinary redraw so their background is not overwritten.
	app.world_view.actor_window_bounds = null if app.field_quake_menu == null else app.field_quake_menu.actor_window_bounds
	app.world_view.additional_actor_window_bounds = null if app.dialogue == null else app.dialogue.actor_window_bounds


static func release_original_field_quake(app) -> void:
	app.field_quake_owner = null
	app.field_quake_campaign = null
	app.field_quake_actors = null
	app.field_quake_menu = null
	app.field_quake_phase = FieldQuakePhase.NONE
	app.field_quake_transition_completed = null
	app.field_quake_silver_key = false
	app.field_quake_item_physical = -1
	app.field_quake_item_index = -1


static func cancel_field_quake(app) -> void:
	if app.field_quake_transition_completed != null and app.visual_completed != null \
			and app.visual_completed == app.field_quake_transition_completed:
		app.visual_stages = null
		app.visual_completed = null
		app.transition_music_held = false
		if app.mode == ScreenMode.TRANSITION:
			app.mode = ScreenMode.WORLD
	app.field_quake_generation += 1
	release_original_field_quake(app)
