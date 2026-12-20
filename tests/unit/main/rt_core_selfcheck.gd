## 在真实场景树中检查启动、输入、行走计时和新游戏状态。
extends "res://tests/unit/self_check.gd"

const TextSpeedRulesScript := preload("res://game/ui/text_speed_rules.gd")


func _initialize() -> void:
	_run_in_tree.call_deferred()


func _check_walk_clock(app: GameApplication) -> void:
	for mode in [ScreenMode.DIALOGUE, ScreenMode.BATTLE, ScreenMode.MENU, ScreenMode.TRANSITION]:
		app.mode = mode
		app._sync_field_refresh()
		app.walk_frame_accumulator = 0.9
		app.return_to_world()
		app._sync_field_refresh()
		_ok(app.walk_frame_accumulator == 0.0 and app._field_motion_delta(0.11) <= 1.0 / 60.0,
				"模式 %d 返回地图不补走暂停时间" % mode)
		app._field_motion_delta(1.0 / 120.0)
		_ok(is_equal_approx(app._field_motion_delta(0.11), 1.0 / 60.0),
				"模式 %d 延迟一帧的卡顿也不连走" % mode)
	for fps in [20, 30, 60, 90, 120, 144]:
		app._reset_walk_clock()
		app._field_motion_delta(1.0 / fps)
		var ticks := 0.0
		for frame in fps:
			ticks += app._field_motion_delta(1.0 / fps) * 60.0
		_ok(is_equal_approx(ticks, 60.0), "%d FPS 稳定行走每秒 60 个逻辑帧" % fps)


func _run_in_tree() -> void:
	var app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	_ok(app.fatal_error == null, "Awake 无 fatalError: %s" % str(app.fatal_error))
	_ok(app.database != null, "database (RomDatabase.Load)")
	_ok(app.is_ready, "IsReady")
	_ok(app.art != null, "art (RomArt)")
	_ok(app.text_formatter != null, "textFormatter (RomTextFormatter)")
	_ok(app.hud_width() == GameDisplay.LOGICAL_WIDTH, "screen 256 逻辑宽")
	_ok(app.navigation != null, "navigation (WorldNavigation)")
	_ok(app.campaign != null, "campaign (CampaignRuntime)")
	_ok(app.party_trail != null, "partyTrail (PartyTrail)")
	_ok(app.world_actors != null, "worldActors (WorldActors)")
	_ok(app.world_view != null, "worldView (WorldView)")
	_ok(app.navigation.lookup_npc != null and app.navigation.lookup_npc.is_valid(),
			"navigation.LookupNpc = worldActors.NpcAt")
	_ok(app.navigation.is_visible != null and app.navigation.is_visible.is_valid(),
			"navigation.IsVisible lambda")
	_ok(app.saves != null, "saves (SaveStore user://Records)")
	_ok(app.audio_player != null, "audioPlayer (GameAudio, add_child 树外)")
	_ok(app.ui_scene is UiScene and app.world_scene is WorldScene, "主场景挂载世界和界面")
	_ok(app.state == null, "Awake 不建 state（C# 一致）")
	_ok(app.mode == ScreenMode.MENU and app.records_active and app.menu is RecordPanel
			and app.menu.entries[0].menu_label == "新的游戏", "启动直接显示新游戏和读取存档")
	_ok(app.active_slot == 1 and app.speaker_id == -1, "activeSlot=1 / speakerId=-1 初值")

	# ── RT 波面代表字段缺省（须在任何流程触发前验）──
	_ok(not app.transition_scene.is_presenting() and app.visual_stages == null and app.visual_completed == null
			and app.records_active and app.active_slot == 1
			and app.field_item_command == 3 and app.ending_stage_index == -1,
			"波面代表字段缺省（frozenTextFrame/visualStages/visualCompleted(RTF1=null)/-1/Items=3/StageIndex=-1）")
	_ok(app.bohai_bridge_phase == 0 and app.field_talk_pending == 0 and app.flood_frames == 0
			and app.level_up_messages == 0
			and app.record_officer_cursor_ticks == 0 and app.new_game_opening_frame == 0,
			"波面各模块 int 计数缺省 0 ×6")
	_ok(app.source_npc_motion_generation == 1,
			"sourceNpcMotionGeneration _ready 期被 EnterOriginalTitle Cancel 链代际+1（陈旧回调防护，语义正确）")

	# 单独触发 Start，避免 Enter 同时触发确认键而掩盖未接线的动作。
	var masks := {"fc_start": 0x10, "fc_select": 0x20, "fc_cancel": 0x40, "fc_confirm": 0x80}
	for action in masks:
		Input.action_press(action)
		var held := GameLuoGate.sample_field_buttons(app)
		var mask: int = masks[action]
		_ok(held == mask and app.fresh_dialogue_buttons == mask, action + " 按下")
		GameLuoGate.sample_field_buttons(app)
		_ok(app.fresh_dialogue_buttons == 0, action + " 长按不重复触发")
		Input.action_release(action)
		_ok(GameLuoGate.sample_field_buttons(app) == 0, action + " 松开")

	# 标题、待机旁白和武将介绍都只应绘制一次。背景层不参与这些画面。
	GameOpening.validation_restart_original_title(app, true)
	for frame in [300, 2970, 4590, 10620]:
		app.title_clock.frame = frame
		app.render_frame()
		var labels := 0
		for group in [app.title_scene.get_node("Headings"), app.title_scene.get_node("Introduction")]:
			if group.visible:
				for label in group.get_children():
					labels += int(label is Label and label.visible)
		_ok(not app.world_scene.visible and not app.ui_scene.visible \
				and app.title_scene.visible and labels > 0 and not app.has_node("UiLayer"),
				"标题帧 %d 只有一个显示文字的场景" % frame)
	app.title_clock.frame = 0

	# ── NewGame 状态装载 ──
	_check_walk_clock(app)
	app.begin_new_game()
	_ok(app.state != null, "BeginNewGame → state 非空")
	_ok(app.state.place == 5 and app.state.x == 454, "NewGame 出生点 place=5/x=454")
	_ok(app.mode == ScreenMode.OPENING,
			"BeginNewGame → mode=Opening（game_opening 落地后 BeginOriginalNewGameOpening 依 C# 置 Opening）")
	_ok(not app.moving and app.walk_frame_accumulator == 0.0, "移动/步频累加器清零")
	_ok(app.visual_x == float(app.state.x * 16), "visualX 对齐 state.x*16")
	_ok(app.visual_y == float(ViewportRules.tile_y_to_pixel_y(app.state.y)),
			"visualY 对齐 TileYToPixelY")
	_ok(app.starting_house_music, "startingHouseMusic=true（C# L357）")
	_ok(app.campaign != null, "BeginNewGame 重建 campaign")

	# ── 输入位掩码纯函数（合成 heldFieldButtons）──
	var up: int = FieldInputRules.UP
	var right: int = FieldInputRules.RIGHT
	var down: int = FieldInputRules.DOWN
	var left: int = FieldInputRules.LEFT
	_ok(up == 8 and right == 1 and down == 4 and left == 2,
			"FC 方向位 Up=8/Right=1/Down=4/Left=2（FieldInputRules）")
	_ok(app.CONFIRM_BUTTON == 0x80 and app.CANCEL_BUTTON == 0x40 and app.START_BUTTON == 0x10,
			"FC 按钮位常量 0x80/0x40/0x10（GameLuoGate.cs L7 照抄）")
	app.held_field_buttons = up
	_ok(app.read_direction(false) == 0, "ReadDirection(Up)=0")
	app.held_field_buttons = right
	_ok(app.read_direction(false) == 1, "ReadDirection(Right)=1")
	app.held_field_buttons = down
	_ok(app.read_direction(false) == 2, "ReadDirection(Down)=2")
	app.held_field_buttons = left
	_ok(app.read_direction(false) == 3, "ReadDirection(Left)=3")
	app.held_field_buttons = 0
	_ok(app.read_direction(false) == -1, "ReadDirection(0)=-1")
	app.held_field_buttons = up | right
	_ok(app.read_direction(false) == 0, "ReadDirection(Up|Right)=0（优先级 Up 优先）")
	app.held_field_buttons = left
	_ok(app.read_walking_direction() == 3, "ReadWalkingDirection(Left)=3")
	app.held_field_buttons = up | down
	_ok(app.read_walking_direction() == -1, "ReadWalkingDirection(Up|Down)=-1（ROM 查表 Directions[12] 互斥抵消）")
	# 重复节流：ReadDirection(true) 首次命中后 repeatAt 前再读应为 -1
	app.held_field_buttons = down
	var first: int = app.read_direction(true)
	var second: int = app.read_direction(true)
	_ok(first == 2 and second == -1, "ReadDirection 重复节流（repeatAt 门控）")

	#    在 GDScript 侧为 push_error+(-1)，属主规则已落地，本处只用合法值）
	app.set_text_speed(4)
	_ok(app.validation_text_speed == TextSpeedRulesScript.validate_raw(4) and app.validation_text_speed == 4,
			"SetOriginalTextSpeed(4) → 4")
	app.set_text_speed(2)
	_ok(app.validation_text_speed == 2, "SetOriginalTextSpeed(2) → 2")
	app.set_text_speed(0)
	_ok(app.validation_text_speed == 0 and app.validation_text_speed == app.text_speed_raw,
			"SetOriginalTextSpeed(0) → 0（Validation 属性回读字段）")

	# ── RTD 对齐面（RTD→rt-core 消息 2）：Callable 字段缺省 ──
	_ok(app.story_actions_completed is Callable and not app.story_actions_completed.is_valid(),
			"storyActionsCompleted 缺省 Callable()（未挂接，决策15）")
	_ok(app.statistics_back is Callable and not app.statistics_back.is_valid(),
			"statisticsBack 缺省 Callable()")
	_ok(app.field_key_wait_completed is Callable and not app.field_key_wait_completed.is_valid(),
			"fieldKeyWaitCompleted 缺省 Callable()")
	var surface: Array = ["pump_actions", "say", "format_rom_text", "queue_actions", "show_records",
			"restart_title", "return_to_world", "recalculate_strategy_capacity", "reset_world_visuals",
			"render_frame", "hud_width", "battle_music_for_presentation", "presented_field_dialogue",
			"cancel_field_talk", "cancel_source_npc_motion", "cancel_flood_plan",
			"cancel_field_quake", "cancel_guan_zhang_departure", "cancel_lu_bu_departure",
			"cancel_records", "cancel_bohai_bridge_pass", "is_kong_ming_ui_visible",
			"is_zhou_cang_ui_visible", "is_guan_zhang_ui_visible", "is_shop_ui_visible",
			"is_field_talk_ui_visible", "is_flood_ui_visible", "is_field_quake_ui_visible",
			"is_bohai_bridge_ui_visible", "apply_bohai_bridge_window_bounds",
			"apply_field_quake_window_bounds",
			"apply_kong_ming_window_bounds", "apply_zhou_cang_window_bounds",
			"apply_guan_zhang_window_bounds", "apply_shop_window_bounds",
			"apply_field_talk_window_bounds", "apply_flood_window_bounds", "wide_canvas_width"]
	var missing: Array = []
	for m in surface:
		if not app.has_method(m):
			missing.append(m)
	_ok(missing.is_empty(), "RTD 鸭子面实例方法 %d 个齐备（缺:%s）" % [surface.size(), str(missing)])
	_ok(Callable(app, "restart_title").is_valid(),
			"Callable(app,\"RestartOriginalTitle\") 有效（game_opening 依赖）")
	# 未落地属主 → 缺省值兜底；已落地属主 → 只验可调与不崩，不锁业务值
	_ok(Callable(app, "battle_music_for_presentation").is_valid(),
			"BattleMusicForPresentation 可调（属主已落地，值语义随 battle 现场）")
	_ok(app.viewing_battle_officer() == false and app.source_npc_motion_keeps_windows == false,
			"officer_sheet 走 RTB2 装配转发(false)/scripted_npc_motion 未落地兜底 false")
	_ok(not app.is_kong_ming_ui_visible() and not app.is_zhou_cang_ui_visible()
			and not app.is_guan_zhang_ui_visible() and not app.is_shop_ui_visible()
			and not app.is_flood_ui_visible(), "未落地 Is*UiVisible 兜底 false ×5")
	_ok(app.wide_canvas_width() >= PixelScreen.WIDTH,
			"WideCanvasWidth 可调且≥256（现值=%d）" % app.wide_canvas_width())
	var tb: float = app.transition_brightness
	_ok(tb >= 0.0 and tb <= 1.0, "TransitionBrightness 属性桥（landed）∈[0,1]（%f）" % tb)
	var emo: int = app.ending_music_override
	_ok(emo == -1 or emo >= 0, "EndingMusicOverride 属性桥（landed）可调（%d）" % emo)
	_ok(app.ending_shows_world == false, "EndingShowsWorld 属性桥（landed）可调，非结局期=false")
	_ok(app.shows_field_overview == false, "ShowsFieldOverview 属性桥（landed）可调，无概览=false")
	app.pump_actions()   # game_dialogue 已落地：空队列 PumpActions 不崩即通过
	_ok(not app.story_actions_completed.is_valid(),
			"PumpActions（landed）空队列后 storyActionsCompleted 仍未挂接")

	# ── RT 波面（method scan 对齐）：代表 shim 存在 + 无状态 shim 行为 ──
	var wave_surface: Array = ["begin_confirmed_field_quake", "redraw_source_field", "redraw_source_field_prepared",
			"begin_visual_transition", "start_scene_transition", "add_screen_fade", "show_menu", "ui",
			"present_field_popup", "present_field_skills", "run_level_ups", "say_reference_field",
			"capture_field_background", "tick_source_npc_idle_gait", "show_field_skill_confirmation"]
	var wave_missing: Array = []
	for m in wave_surface:
		if not app.has_method(m):
			wave_missing.append(m)
	_ok(wave_missing.is_empty(), "RT 波实例方法 shim 15 代表齐备（缺:%s）" % str(wave_missing))
	_ok(app.ui("__no_such_key__", "兜底") == "兜底", "Ui() 缺省回退 fallback（game_menus 已落地亦不崩）")

	# ── 世界入口纯判定（合成方向+不可进入 → MoveDirection 不崩溃）──
	app.held_field_buttons = 0
	var moved_out: bool = app.move_direction(2)
	print("  info MoveDirection(Down) 返回=%s（可行走或被阻挡，均不得崩溃）" % str(moved_out))

	app.free()
	if _fails == 0:
		print("SMOKE RTA OK")
		quit(0)
	else:
		printerr("SMOKE RTA FAIL (%d)" % _fails)
		quit(1)
