extends RefCounted
class_name GameYuanShang17

const M_DIALOGUE := "res://game/ui/game_dialogue.gd"
const M_FIELD_REDRAW := "res://game/world/game_field_redraw.gd"
const M_TRANSITIONS := "res://game/rendering/game_transitions.gd"
const M_BATTLE := "res://game/battle/game_battle.gd"

const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags

enum YuanShangScenePhase { HOLD, DEPARTURE_KEY, REDRAW, MOVING, FINAL_KEY, BEFORE_FINAL_REDRAW, FINAL_REDRAW, AFTER_FINAL_REDRAW, COMPLETE }
enum YuanShangSceneSignal { PERSIST, REDRAW_BEFORE_MOTION, PRESENT_MOTION, HIDE_NPC, REDRAW_FINAL, COMPLETE }


# 终点判定先于世界推进。
class YuanShangMotion extends RefCounted:
	var world_x: int = 0
	var world_y: int = 0
	var screen_x: int = 0
	var screen_y: int = 0
	var counter: int = 0
	var completed_pixel_ticks: int = 0
	var presented_x: int = 0
	var presented_y: int = 0
	var presented_direction: int = 0
	var presented_counter: int = 0
	var complete: bool = false
	var initial_direction: int = 0
	var initial_counter: int = 0
	var player_x: int = 0
	var first: bool = true

	# 9D77：仅当 C0E2 显示帧返回后 05C7 才自增 → 步数滞后 1。
	var pixel_steps: int:
		get:
			return completed_pixel_ticks if complete else maxi(0, completed_pixel_ticks - 1)

	func _init(x: int, y: int, sx: int, sy: int, direction: int, counter: int, leader_x: int) -> void:
		world_x = x
		world_y = y
		screen_x = sx & 255
		screen_y = sy
		initial_direction = direction
		initial_counter = counter
		player_x = leader_x
		presented_x = screen_x
		presented_y = sy
		presented_direction = direction
		presented_counter = counter

	func tick() -> void:
		if complete:
			return
		if completed_pixel_ticks == 8:
			# 9D83 终点比较先于 9D95/C793；源界 ±8。
			if screen_x == 0 or world_x < player_x - 8 or world_x > player_x + 8:
				complete = true
				return
			world_x += 1
			completed_pixel_ticks = 0
		# 本帧提交的 PPU spriteMem 仍含前一源包（帧 0 保留旧朝向）。
		presented_x = screen_x
		presented_y = screen_y
		presented_direction = initial_direction if first else 3
		presented_counter = initial_counter if first else counter
		first = false
		screen_x = (screen_x + 2) & 255
		counter = WorldVisualRules.advance_gait(counter, true)
		completed_pixel_ticks += 1


class YuanShangSequence extends RefCounted:
	enum YuanShangScenePhase { HOLD, DEPARTURE_KEY, REDRAW, MOVING, FINAL_KEY, BEFORE_FINAL_REDRAW, FINAL_REDRAW, AFTER_FINAL_REDRAW, COMPLETE }
	enum YuanShangSceneSignal { PERSIST, REDRAW_BEFORE_MOTION, PRESENT_MOTION, HIDE_NPC, REDRAW_FINAL, COMPLETE }

	var phase: int = YuanShangScenePhase.HOLD
	var motion
	var signal_handler: Callable = Callable()
	var frames: int = 0

	func _init(motion) -> void:
		self.motion = motion

	func emit(emitted_signal: int) -> void:
		if signal_handler.is_valid():
			signal_handler.call(emitted_signal)

	func tick(fresh: int) -> void:
		match phase:
			YuanShangScenePhase.HOLD:
				frames += 1
				if frames == YuanShangRules.HOLD_FRAMES:
					phase = YuanShangScenePhase.DEPARTURE_KEY
					frames = 0
					emit(YuanShangSceneSignal.PERSIST)
			YuanShangScenePhase.DEPARTURE_KEY:
				if (fresh & DialogueWaitRules.AB_MASK) != 0:
					phase = YuanShangScenePhase.REDRAW
					emit(YuanShangSceneSignal.REDRAW_BEFORE_MOTION)
			YuanShangScenePhase.MOVING:
				motion.tick()
				if motion.complete:
					phase = YuanShangScenePhase.FINAL_KEY
					emit(YuanShangSceneSignal.HIDE_NPC)
				else:
					emit(YuanShangSceneSignal.PRESENT_MOTION)
			YuanShangScenePhase.FINAL_KEY:
				if (fresh & DialogueWaitRules.FIELD_MASK) != 0:
					phase = YuanShangScenePhase.BEFORE_FINAL_REDRAW
					frames = 0
			YuanShangScenePhase.BEFORE_FINAL_REDRAW:
				phase = YuanShangScenePhase.FINAL_REDRAW
				emit(YuanShangSceneSignal.REDRAW_FINAL)
			YuanShangScenePhase.AFTER_FINAL_REDRAW:
				phase = YuanShangScenePhase.COMPLETE
				emit(YuanShangSceneSignal.COMPLETE)

	func redraw_completed() -> void:
		if phase == YuanShangScenePhase.REDRAW:
			phase = YuanShangScenePhase.MOVING
			motion.tick()
			emit(YuanShangSceneSignal.PRESENT_MOTION)
		elif phase == YuanShangScenePhase.FINAL_REDRAW:
			phase = YuanShangScenePhase.AFTER_FINAL_REDRAW
		else:
			push_error("InvalidOperationException: Unexpected A903 redraw continuation.")


static func start_story_battle(app, id: int, caller: int) -> void:
	if not YuanShangRules.is_caller(id, caller, app.state.place):
		_start_fixed_battle(app, id)
		return
	if not ("yuan_shang_version" in app):
		push_error("RTG2 装配字段未接入（yuanShang*）: StartStoryBattle()")
		return
	var actor = app.world_actors.get_actor(YuanShangRules.PLACE, YuanShangRules.NPC_SLOT)
	if actor == null or not actor.visible:
		push_error("InvalidOperationException: A903 requires its deployed speaker.")
		return
	var direction: int = actor.direction
	if not _start_fixed_battle(app, id):  # BeginBattle 先清全部旧特殊 caller。
		return
	app.yuan_shang_speaker_direction = direction
	app.yuan_shang_return_requested = true
	install_yuan_shang_encounter_gait(app)


static func _start_fixed_battle(app, id: int) -> bool:
	if not ResourceLoader.exists(M_BATTLE):
		push_error("RT 跨批目标未落地: runtime/game_battle.gd :: StartFixedBattle(app,id)。")
		return false
	var battle_module = load(M_BATTLE)
	if not battle_module.has_method("start_fixed_battle"):
		push_error("RT 跨批签名缺失: game_battle.StartFixedBattle(app,id)。")
		return false
	battle_module.start_fixed_battle(app, id)
	return true


static func install_yuan_shang_encounter_gait(app) -> void:
	if app.visual_stages == null or app.visual_stages.size() <= 30 or app.visual_stages[0].encounter_frame != 0:
		push_error("InvalidOperationException: A903 requires its ordinary encounter opening.")
		return
	var version: int = app.yuan_shang_version
	for frame in range(1, 31):
		if app.visual_stages[frame].encounter_frame != frame:
			push_error("InvalidOperationException: A903 encounter frame order differs.")
			return
		var show_actors: bool = frame < 30
		var previous: Callable = app.visual_stages[frame].enter
		app.visual_stages[frame].enter = func() -> void:
			if version != app.yuan_shang_version or not app.yuan_shang_return_requested:
				return
			if previous.is_valid():
				previous.call()
			tick_yuan_shang_idle_gait(app)
			if show_actors:
				app.visual_before = capture_yuan_shang_actor_frame(app, app.visual_background)


##    水波/卷轴不推进。Color[].Clone()/byte[].Clone() → duplicate()。
static func capture_yuan_shang_actor_frame(app, background):
	var transitions = load(M_TRANSITIONS)
	var actors = transitions.capture_field_actors(app, null, null, background.width)
	return transitions.compose_actors(background, actors)


static func start_yuan_shang_battle_return(app) -> void:
	if not ("yuan_shang_version" in app):
		push_error("RTG2 装配字段未接入（yuanShang*）: StartYuanShangBattleReturn()")
		return
	app.return_to_world()
	var actor = app.world_actors.get_actor(YuanShangRules.PLACE, YuanShangRules.NPC_SLOT)
	if actor == null:
		push_error("InvalidOperationException: A903 return speaker was not redeployed.")
		return
	actor.direction = app.yuan_shang_speaker_direction  # E912 恢复保存的 0537。
	app.transition_music_held = true
	app.transition_music = SoundRules.world_music(app.state, app.navigation.category(app.state.place))  # A548/BF62
	var version: int = app.yuan_shang_version
	load(M_TRANSITIONS).begin_visual_transition(app, create_yuan_shang_return_stages(app),
		func() -> void: complete_yuan_shang_battle_return(app, version))


##    顺序执行 + 复位（capture 内无异常路径）。
static func create_yuan_shang_return_stages(app) -> Array:
	var version: int = app.yuan_shang_version
	var frozen_clock: float = app.clock
	var frozen_background := {"snapshot": null}
	var transitions = load(M_TRANSITIONS)
	var capture := func() -> void:
		if version != app.yuan_shang_version or not app.yuan_shang_return_requested:
			return
		var previous: float = app.clock
		app.clock = frozen_clock
		frozen_background["snapshot"] = transitions.capture_field_background(app, ScreenMode.WORLD)
		app.visual_after = capture_yuan_shang_actor_frame(app, frozen_background["snapshot"])
		app.clock = previous
	var advance := func() -> void:
		if version != app.yuan_shang_version or not app.yuan_shang_return_requested:
			return
		tick_yuan_shang_idle_gait(app)
		app.visual_after = capture_yuan_shang_actor_frame(app, frozen_background["snapshot"])
	var stages: Array = []
	var head = transitions.VisualStage.new()
	head.frames = YuanShangRules.RETURN_BLACK_FRAMES
	head.black = true
	head.enter = capture
	stages.append(head)
	# 源 C151 的 preparation 加 12 palette 帧推进 C89C 十三次；此淡入期间
	# 自主移动与水相不运行（同背景时钟重捕获 actor）。
	transitions.add_screen_fade(app, stages, false, true, 3, advance, true)
	var preparation = transitions.VisualStage.new()
	preparation.frames = YuanShangRules.WINDOW_PREPARATION_FRAMES
	preparation.after = true
	preparation.enter = advance
	stages.append(preparation)
	return stages


static func complete_yuan_shang_battle_return(app, version: int) -> void:
	if version != app.yuan_shang_version or not app.yuan_shang_return_requested:
		return
	app.yuan_shang_return_requested = false
	app.yuan_shang_victory_context = true
	load(M_DIALOGUE).pump_actions(app)


static func start_yuan_shang_departure(app) -> void:
	if not ("yuan_shang_version" in app):
		push_error("RTG2 装配字段未接入（yuanShang*）: StartYuanShangDeparture()")
		return
	if app.yuan_shang_sequence != null or not app.yuan_shang_victory_context \
		or app.state.place != YuanShangRules.PLACE or app.dialogue == null:
		push_error("InvalidOperationException: A903 departure requires the printed17C victory caller.")
		return
	app.yuan_shang_actor = app.world_actors.get_actor(YuanShangRules.PLACE, YuanShangRules.NPC_SLOT)
	if app.yuan_shang_actor == null or not app.yuan_shang_actor.visible:
		push_error("InvalidOperationException: A903 departure requires its cached actor.")
		return
	# 即将到来的 6327=00 影响未来的 F8DC，不影响此缓存 actor。
	app.yuan_shang_actor.visibility_override = 1
	var sx: int = _round(app.yuan_shang_actor.pixel_x - app.visual_x + WorldVisualRules.CAMERA_ANCHOR_X)
	var sy: int = _round(app.yuan_shang_actor.pixel_y - app.visual_y + WorldVisualRules.CAMERA_ANCHOR_Y \
		+ WorldVisualRules.SPRITE_Y_OFFSET) - 1
	var motion := YuanShangMotion.new(app.yuan_shang_actor.x, app.yuan_shang_actor.y, sx, sy,
		YuanShangRules.to_nes_direction(app.yuan_shang_actor.direction),
		app.yuan_shang_actor.animation_counter, app.state.x)
	app.yuan_shang_sequence = YuanShangSequence.new(motion)
	app.yuan_shang_sequence.signal_handler = func(emitted_signal: int) -> void: consume_yuan_shang_signal(app, emitted_signal)
	app.yuan_shang_accumulator = 0.0
	app.yuan_shang_fresh_pending = 0
	# 保留已打印的 DialoguePanel；UpdateSpecialBattle 独占输入，
	# 普通 Dialogue.Continue 不得再次消费。
	app.mode = ScreenMode.DIALOGUE


static func update_yuan_shang_scene(app, delta_time: float) -> bool:
	if not ("yuan_shang_version" in app):
		return false
	if app.yuan_shang_sequence == null:
		return false
	# 保留源 tick 间采样到的按键沿；仅活动键等待可保留，Hold/红画/移动期间
	# 的按键不得变成后续等待的 fresh 沿。
	var sampled_phase: int = app.yuan_shang_sequence.phase
	if sampled_phase == YuanShangScenePhase.DEPARTURE_KEY or sampled_phase == YuanShangScenePhase.FINAL_KEY:
		app.yuan_shang_fresh_pending |= app.fresh_dialogue_buttons
	else:
		app.yuan_shang_fresh_pending = 0
	app.yuan_shang_accumulator += minf(0.25, maxf(0.0, delta_time)) * 60.0
	while app.yuan_shang_accumulator >= 1.0 and app.yuan_shang_sequence != null:
		app.yuan_shang_accumulator -= 1.0
		var fresh: int = app.yuan_shang_fresh_pending
		app.yuan_shang_fresh_pending = 0
		var phase: int = app.yuan_shang_sequence.phase
		if phase == YuanShangScenePhase.MOVING or phase == YuanShangScenePhase.FINAL_KEY \
			or phase == YuanShangScenePhase.BEFORE_FINAL_REDRAW or phase == YuanShangScenePhase.AFTER_FINAL_REDRAW:
			tick_yuan_shang_idle_gait(app)
		app.yuan_shang_sequence.tick(fresh)
		if app.mode == ScreenMode.TRANSITION:
			app.yuan_shang_accumulator = 0.0
			break
	return true


##    不跑自主移动与新碰撞选择。
static func tick_yuan_shang_idle_gait(app) -> void:
	app.party_trail.tick_gait(1.0 / 60.0, false)
	for actor in app.world_actors.actors:
		if actor != app.yuan_shang_actor and actor.visible and (actor.flags & 4) == 0:
			actor.animation_counter = WorldVisualRules.advance_gait(actor.animation_counter, false)


static func consume_yuan_shang_signal(app, emitted_signal: int) -> void:
	if emitted_signal == YuanShangSceneSignal.PERSIST:
		YuanShangRules.persist_victory(app.state)
	elif emitted_signal == YuanShangSceneSignal.REDRAW_BEFORE_MOTION or emitted_signal == YuanShangSceneSignal.REDRAW_FINAL:
		var pending = app.yuan_shang_sequence
		load(M_FIELD_REDRAW).redraw_source_field(app, func() -> void:
			if app.yuan_shang_sequence != pending:
				return
			app.mode = ScreenMode.WAITING
			pending.redraw_completed())
	elif emitted_signal == YuanShangSceneSignal.PRESENT_MOTION:
		var motion = app.yuan_shang_sequence.motion
		app.yuan_shang_actor.previous_x = motion.world_x
		app.yuan_shang_actor.x = motion.world_x
		app.yuan_shang_actor.previous_y = motion.world_y
		app.yuan_shang_actor.y = motion.world_y
		app.yuan_shang_actor.flags &= ~0x20
		app.yuan_shang_actor.direction = WorldTransitionRules.from_nes_direction(motion.presented_direction)
		app.yuan_shang_actor.animation_counter = motion.presented_counter
		app.yuan_shang_actor.screen_position_override = true
		app.yuan_shang_actor.screen_x = motion.presented_x
		app.yuan_shang_actor.screen_y = motion.presented_y + 1  # 原生绘制自加源 sprite Y+1
		app.yuan_shang_actor.visible = true
		app.yuan_shang_actor.visibility_override = 1
		app.mode = ScreenMode.WAITING
	elif emitted_signal == YuanShangSceneSignal.HIDE_NPC:
		app.yuan_shang_actor.flags &= ~0x80
		app.yuan_shang_actor.visible = false
		app.yuan_shang_actor.visibility_override = 0
		app.state.set_flag(CampaignFlags.npc_consumed(YuanShangRules.PLACE, YuanShangRules.NPC_SLOT), true)
		app.mode = ScreenMode.WAITING
	elif emitted_signal == YuanShangSceneSignal.COMPLETE:
		cancel_yuan_shang_scene(app)
		app.return_to_world()
		load(M_DIALOGUE).pump_actions(app)


static func cancel_yuan_shang_scene(app) -> void:
	if not ("yuan_shang_version" in app):
		return
	app.yuan_shang_version += 1  # 源 unchecked 块（回绕无观察意义）→ 普通自增。
	app.yuan_shang_return_requested = false
	app.yuan_shang_victory_context = false
	if app.yuan_shang_actor != null:
		app.yuan_shang_actor.screen_position_override = false
		app.yuan_shang_actor.scripted = false
		app.yuan_shang_actor.flags &= ~0x20
		app.yuan_shang_actor.visibility_override = -1
		app.yuan_shang_actor.visible = app.state != null \
			and app.state.general_state(YuanShangRules.GENERAL_ID, app.database.character(YuanShangRules.GENERAL_ID)) == 0x80 \
			and not app.state.flag(CampaignFlags.npc_consumed(YuanShangRules.PLACE, YuanShangRules.NPC_SLOT))
	app.yuan_shang_sequence = null
	app.yuan_shang_actor = null
	app.yuan_shang_accumulator = 0.0
	app.yuan_shang_fresh_pending = 0


##    _Round ToEven 同款；floor/差值/奇偶三段）。
static func _round(value: float) -> int:
	var floor_value: int = int(floor(value))
	var difference: float = value - float(floor_value)
	if difference > 0.5:
		return floor_value + 1
	if difference < 0.5:
		return floor_value
	return floor_value if (floor_value % 2) == 0 else floor_value + 1
