extends RefCounted
class_name GameScriptedNpcMotion

enum SourceNpcMotionPhase { NONE, FRESH_AB, REDRAW, MOVING }


## 9D26 keeps screen bytes independent of logical tiles and checks the
## final screen target before committing the next16px world step.
class SourceNpcMotion extends RefCounted:
	var x: int = 0
	var y: int = 0
	var screen_x: int = 0
	var screen_y: int = 0
	var presented_x: int = 0
	var presented_y: int = 0
	var presented_direction: int = 0
	var presented_counter: int = 0
	var complete: bool = false
	var direction: int = 0
	var target: int = 0
	var player_x: int = 0
	var player_y: int = 0
	var old_direction: int = 0
	var old_counter: int = 0
	var steps: int = 0
	var counter: int = 0
	var first: bool = true

	func _init(actor, sx: int, sy: int, nes_direction: int, screen_target: int, owner) -> void:
		x = actor.x
		y = actor.y
		screen_x = sx & 255
		screen_y = sy & 255
		direction = nes_direction & 3
		target = screen_target & 255
		player_x = owner.x
		player_y = ViewportRules.encoded_tile_y_to_continuous_tile_y(owner.y)
		old_direction = YuanShangRules.to_nes_direction(actor.direction)
		old_counter = actor.animation_counter

	func tick() -> void:
		if complete:
			return
		if steps == 8:
			var axis: int = screen_y if direction < 2 else screen_x
			var cy: int = ViewportRules.encoded_tile_y_to_continuous_tile_y(y)
			# F7AE updates0500.01 from these source world bounds.
			var outside: bool = x < player_x - 9 or x > player_x + 8 or cy < player_y - 8 or cy > player_y + 8
			if axis == target or outside:
				complete = true
				return
			if direction < 2:
				y = ViewportRules.offset_tile_y(y, -1 if direction == 0 else 1)
			else:
				x += -1 if direction == 2 else 1
			steps = 0
		presented_x = screen_x
		presented_y = screen_y
		presented_direction = old_direction if first else direction
		presented_counter = old_counter if first else counter
		first = false
		var delta: int = -2 if (direction & 1) == 0 else 2
		if direction < 2:
			screen_y = (screen_y + delta) & 255
		else:
			screen_x = (screen_x + delta) & 255
		counter = WorldVisualRules.advance_gait(counter, true)
		steps += 1


static func owns_source_npc_motion(app) -> bool:
	return app.source_npc_motion_owner != null and app.state == app.source_npc_motion_owner \
			and app.world_actors == app.source_npc_motion_actors \
			and app.state.place == app.source_npc_motion_actor.place \
			and app.world_actors.get_actor(app.state.place, app.source_npc_motion_actor.slot) == app.source_npc_motion_actor


static func start_original_npc_exit(app, action) -> void:
	var actor = app.world_actors.get_actor(action.place, action.id)
	if actor == null:
		push_error("InvalidOperationException: The source NPC exit requires its deployed actor.")
		return
	var route: NpcExitRoute
	if app.world_actors is WorldActors:
		route = NpcExitRoute.plan(app.world_actors, actor, WorldTransitionRules.from_nes_direction(action.value))
	var departed := func() -> void:
		app.world_actors.hide_actor(actor.place, actor.slot)
		app.pump_actions()
	begin_source_npc_motion(app, actor, action.value, action.x, true, departed, route)


## 退场沿地图走。殿前奏报等指定屏幕站位的演出保留原坐标和时序。
static func begin_source_npc_motion(app, actor, nes_direction: int, target: int, fresh_ab: bool,
		completed: Callable, route: NpcExitRoute = null) -> void:
	cancel_source_npc_motion(app)
	if route != null:
		actor.screen_position_override = false
		app.source_npc_motion = route
	else:
		var sx: int = actor.screen_x if actor.screen_position_override \
				else _round(actor.pixel_x - app.visual_x + WorldVisualRules.CAMERA_ANCHOR_X)
		var sy: int = actor.screen_y - 1 if actor.screen_position_override \
				else _round(actor.pixel_y - app.visual_y + WorldVisualRules.CAMERA_ANCHOR_Y + WorldVisualRules.SPRITE_Y_OFFSET) - 1
		if actor.screen_position_override and actor.screen_tracks_camera:
			sx -= _round(app.visual_x - actor.screen_camera_x)
			sy -= _round(app.visual_y - actor.screen_camera_y)
		app.source_npc_motion = SourceNpcMotion.new(actor, sx, sy, nes_direction, target, app.state)
	app.source_npc_motion_owner = app.state
	app.source_npc_motion_actors = app.world_actors
	app.source_npc_motion_actor = actor
	app.source_npc_motion_completed = completed
	app.source_npc_motion_pending = 0
	app.source_npc_motion_accumulator = 0
	app.source_npc_motion_phase = SourceNpcMotionPhase.FRESH_AB if fresh_ab else SourceNpcMotionPhase.MOVING
	actor.scripted = false
	actor.flags &= ~0x20
	actor.screen_tracks_camera = false
	app.mode = ScreenMode.WAITING


static func source_npc_motion_keeps_windows(app) -> bool:
	return owns_source_npc_motion(app) and app.source_npc_motion_phase == SourceNpcMotionPhase.FRESH_AB


static func update_source_npc_motion(app, delta_time: float) -> bool:
	if app.source_npc_motion_phase == SourceNpcMotionPhase.NONE:
		return false
	if not owns_source_npc_motion(app):
		cancel_source_npc_motion(app)
		return false
	if app.source_npc_motion_phase == SourceNpcMotionPhase.FRESH_AB:
		app.source_npc_motion_pending = (app.source_npc_motion_pending | app.fresh_dialogue_buttons) \
				& app.held_dialogue_buttons & 0xC0
	else:
		app.source_npc_motion_pending = 0
	app.source_npc_motion_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	while app.source_npc_motion_accumulator >= 1.0 and app.source_npc_motion_phase != SourceNpcMotionPhase.NONE:
		app.source_npc_motion_accumulator -= 1.0
		if app.source_npc_motion_phase == SourceNpcMotionPhase.FRESH_AB:
			tick_source_npc_idle_gait(app, null)
			if app.source_npc_motion_pending == 0:
				continue
			app.source_npc_motion_pending = 0
			app.source_npc_motion_phase = SourceNpcMotionPhase.REDRAW
			var generation: int = app.source_npc_motion_generation
			app.source_npc_motion_redraw_completed = func() -> void:
				if generation != app.source_npc_motion_generation or not owns_source_npc_motion(app):
					return
				app.source_npc_motion_phase = SourceNpcMotionPhase.MOVING
				app.source_npc_motion_accumulator = 0
				app.mode = ScreenMode.WAITING
			app.redraw_source_field_prepared(app.source_npc_motion_redraw_completed, func(stages) -> void:
				var enter: Callable = stages[0].enter
				stages[0].enter = func() -> void:
					if generation != app.source_npc_motion_generation or not owns_source_npc_motion(app):
						return
					app.forget_field_talk_windows()
					if enter.is_valid():
						enter.call()
			)
			return true
		if app.source_npc_motion_phase != SourceNpcMotionPhase.MOVING:
			return true
		tick_source_npc_idle_gait(app, app.source_npc_motion_actor)
		app.source_npc_motion.tick()
		if app.source_npc_motion is NpcExitRoute:
			if not app.source_npc_motion.complete:
				continue
		elif app.source_npc_motion.complete:
			var actor = app.source_npc_motion_actor
			actor.screen_position_override = true
			actor.screen_x = app.source_npc_motion.screen_x
			actor.screen_y = app.source_npc_motion.screen_y + 1
			actor.screen_tracks_camera = true
			actor.screen_camera_x = app.visual_x
			actor.screen_camera_y = app.visual_y
		if app.source_npc_motion.complete:
			var completed: Callable = app.source_npc_motion_completed
			release_source_npc_motion(app)
			if completed.is_valid():
				completed.call()
			return true
		app.source_npc_motion_actor.x = app.source_npc_motion.x
		app.source_npc_motion_actor.previous_x = app.source_npc_motion_actor.x
		app.source_npc_motion_actor.y = app.source_npc_motion.y
		app.source_npc_motion_actor.previous_y = app.source_npc_motion_actor.y
		app.source_npc_motion_actor.direction = WorldTransitionRules.from_nes_direction(app.source_npc_motion.presented_direction)
		app.source_npc_motion_actor.animation_counter = app.source_npc_motion.presented_counter
		app.source_npc_motion_actor.screen_position_override = true
		app.source_npc_motion_actor.screen_x = app.source_npc_motion.presented_x
		app.source_npc_motion_actor.screen_y = app.source_npc_motion.presented_y + 1
	return true


static func tick_source_npc_idle_gait(app, moving_actor) -> void:
	app.party_trail.advance_visible_gait(app.state)
	for actor in app.world_actors.actors:
		if actor != moving_actor and actor.visible and (actor.flags & 4) == 0:
			actor.animation_counter = WorldVisualRules.advance_gait(actor.animation_counter, false)


static func release_source_npc_motion(app) -> void:
	app.source_npc_motion_phase = SourceNpcMotionPhase.NONE
	app.source_npc_motion_owner = null
	app.source_npc_motion_actors = null
	app.source_npc_motion_actor = null
	app.source_npc_motion = null
	app.source_npc_motion_completed = Callable()
	app.source_npc_motion_redraw_completed = Callable()
	app.source_npc_motion_accumulator = 0
	app.source_npc_motion_pending = 0


static func cancel_source_npc_motion(app) -> void:
	if app.source_npc_motion is NpcExitRoute:
		app.source_npc_motion.finish()
	var redraw: bool = app.source_npc_motion_redraw_completed.is_valid() \
			and app.visual_completed == app.source_npc_motion_redraw_completed
	if redraw:
		app.visual_stages = null
		app.visual_completed = Callable()
		app.transition_music_held = false
		if app.mode == ScreenMode.TRANSITION:
			app.mode = ScreenMode.WORLD
	app.source_npc_motion_generation += 1
	release_source_npc_motion(app)


## Mathf.RoundToInt 是远离零舍入，不能替代 → 逐字复刻 ToEven 后再截断。
static func _round(value: float) -> int:
	var floor_value: int = floori(value)
	var difference: float = value - floor_value
	if difference > 0.5:
		return floor_value + 1
	if difference < 0.5:
		return floor_value
	return floor_value + 1 if (floor_value % 2) != 0 else floor_value
