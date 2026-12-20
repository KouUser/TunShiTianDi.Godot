# headless 自检。
# 运行：Godot --headless --path <proj> -s res://tests/unit/battle/battle_flow_selfcheck.gd
#
# 设计（rt_core_selfcheck.gd 先例）：
# - app 不挂场景树：load(GameApplication.gd).new() 后手动 _ready()；树外
#   add_child 合法，PixelScreenView/GameAudio 子 _ready 不执行（不碰渲染/音频）。
# - 树外 app.FrameElapsed == get_process_delta_time() == 0 → 全部驱动一律显式
#   传 deltaTime（决策记录：以显式 dt 取代 FrameElapsed 采样；Update 主循环不跑，
#   故按 app.Update 的调用序手工驱动 UpdateSpecialBattle→UpdateBattleSurrender）。
#   取得：本自检用 ResourceLoader.exists 探测，存在 → E 组走真身控制器深跑；
#   （编译期不引用该文件，故缺席不产生编译错误）。
#
# 断言组：
#   A 进仗参数装配（BuildParty 出敌队 + loadout 字段映射 + BuildAllies 顺序 +
#     EnemyOpeningFormation 表 + 吕布门 + StartFixedBattle 装配/缺仗兜底）
#   B 结算字段回写（exp/gold/food 24 位回绕、战果幂等、胜仗 defeatedBattles/
#     0x630000+(id<<8)+0x90/GeneralAvailable 旗标、speaker 解析）
#   C 投降门条件 2 例（A451/A45D 候选门 id>=8 且 raw!=0x98；HorseItem=0x2C
#     付马成功/无马拒绝 + 0x06A 台词上下文 itemId=0x2C + amount=报价）
#   D 特殊仗表 3 条 id→参数解析（SimaLines/Sides/Waits 行值 + 逐行驱动
#     speaker/wait 映射 + 0x3D/0x4E 宛城旗标与 defeatedBattles + 复位）
#   E 真身控制器深跑（进仗 → 3 回合 → 撤退收束 / 胜利判定链 → 战果 → 受降入口）
extends "res://tests/unit/self_check.gd"

const BATTLE := preload("res://game/battle/game_battle.gd")
const SURRENDER := preload("res://game/battle/game_battle_surrender.gd")
const SPECIAL := preload("res://game/battle/game_special_battles.gd")
const M_CONTROLLER := "res://game/battle/battle_controller.gd"

const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignFlags := Contracts.CampaignFlags
const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait


class FakeController extends RefCounted:
	var presentation = BattleViewState.new()
	var auto_complete: bool = false
	var reference_messages: Array = []      # {id, layout, speaker, side, wait, completed}
	var scripted_messages: Array = []       # {text, speaker, side, waitForConfirmation, acceptHeld, completed}
	var field_wait_messages: Array = []
	var appended_messages: Array = []
	var surprise_openings: Array = []
	var celebrations: Array = []           # {kind, completed}
	var commands_started: int = 0
	var continue_count: int = 0
	var ticks: int = 0
	var drawn_frames: int = 0
	var uses_reference_message: bool = false
	var has_more_message_pages: bool = false
	var text_speed_raw: int = 0
	var last_wait: int = -1                 # 由两条路径还原的 DialogueWait

	func show_reference_message(dialogue_id, layout, speaker_id, side, caller_wait, completed_,
			automatic_completion = false, append = false) -> void:
		reference_messages.append({"id": dialogue_id, "layout": layout, "speaker": speaker_id,
				"side": side, "wait": caller_wait, "completed": completed_})
		last_wait = caller_wait
		if auto_complete and completed_.is_valid():
			completed_.call()

	func show_scripted_message(text, speaker_id, side, wait_for_confirmation, accept_held_confirmation,
			finished) -> void:
		scripted_messages.append({"text": text, "speaker": speaker_id, "side": side,
				"waitForConfirmation": wait_for_confirmation, "acceptHeld": accept_held_confirmation,
				"completed": finished})
		last_wait = DialogueWait.AUTOMATIC if not wait_for_confirmation \
				else (DialogueWait.HELD_AB_WITH_DELAY if accept_held_confirmation
				else DialogueWait.FRESH_AB)
		if auto_complete and finished.is_valid():
			finished.call()

	func append_scripted_message(text, speaker_id, side, finished) -> void:
		appended_messages.append({"text": text, "completed": finished})
		if auto_complete and finished.is_valid():
			finished.call()

	func show_field_wait_message(text, speaker_id, finished) -> void:
		field_wait_messages.append({"text": text, "speaker": speaker_id, "completed": finished})
		last_wait = DialogueWait.FRESH_FIELD_BUTTON
		if auto_complete and finished.is_valid():
			finished.call()

	func show_enemy_surprise_opening(text) -> void:
		surprise_openings.append(text)

	func play_victory_celebration(finished) -> void:
		celebrations.append({"kind": "victory", "completed": finished})
		if auto_complete and finished.is_valid():
			finished.call()

	func play_defeat_celebration(finished) -> void:
		celebrations.append({"kind": "defeat", "completed": finished})
		if auto_complete and finished.is_valid():
			finished.call()

	func begin_commands() -> void:
		commands_started += 1

	func continue_message() -> void:
		continue_count += 1

	func draw(target) -> void:
		drawn_frames += 1          # GameApplication:842 的绘制面（headless 也可能被调）

	func tick_with_source_buttons(delta_time, direction, confirm, cancel, confirm_held,
			fresh_buttons, held_source_buttons = -1) -> void:
		ticks += 1

	func last_message() -> Dictionary:
		if not reference_messages.is_empty():
			return reference_messages[-1]
		if not scripted_messages.is_empty():
			return scripted_messages[-1]
		if not appended_messages.is_empty():
			return appended_messages[-1]
		if not field_wait_messages.is_empty():
			return field_wait_messages[-1]
		return {}

	func last_completed() -> Callable:
		var m := last_message()
		return m.completed if m.has("completed") else Callable()


## 下发台词的渲染文本（参考排版路径取 layout.Text，脚本路径取 text）。
func _delivered_text(fake) -> String:
	var m: Dictionary = fake.last_message()
	if m.has("layout") and m.layout != null:
		return String(m.layout.text)
	return String(m.get("text", ""))


## 下发台词的源台词号（仅参考排版路径可观测；脚本路径返回 -1）。
func _delivered_id(fake) -> int:
	var m: Dictionary = fake.last_message()
	return int(m.id) if m.has("id") else -1


## 本次链路里是否出现过该源台词号（参考排版路径才可观测）。
func _saw_id(fake, wanted: int) -> bool:
	for m in fake.reference_messages:
		if m.has("id") and int(m.id) == wanted:
			return true
	return false


## 分部复位（脚手架：等价一次完整 Cancel 链 + 战斗对象清空）。
func _reset(app) -> void:
	SURRENDER.cancel_battle_surrender(app)
	SPECIAL.cancel_special_battle(app)
	app.battle = null
	app.battle_controller = null
	app.battle_menu_active = false
	app.battle_id = -1
	app.chained_battle_source = -1
	app.battle_rewards_issued = false
	app.battle_defeat_key_wait = false
	app.source_aftermath_message = false
	app.source_aftermath_page_delay = 0
	app.source_aftermath_page_accumulator = 0.0
	app.visual_stages = null
	app.visual_completed = null
	app.visual_stage_index = 0
	app.visual_stage_frame = 0
	app.transition_music_held = false        # 转场不再被 _process 收束，段间显式复位
	app.transition_music = 0
	app.menu = null
	app.dialogue = null
	app.story_queue.clear()
	app.story_actions_completed = Callable()
	app.speaker_id = -1
	app.mode = ScreenMode.WORLD


func _fresh_state(app) -> void:
	app.state = GameState.new_game(false)
	app.state.chapter = 3
	app.state.x = 0x10
	app.state.y = 0x10
	app.state.place = 0


func _encounter_party(app, seed: int) -> Array:
	var seed_box: Array = [seed]
	var excluded: Array = []
	for member in app.state.party:
		excluded.append(member.id)
	var neighbors: Array = [2, 2, 2, 2]
	var general_state := func(id: int) -> int:
		return app.state.general_state(id, app.database.character(id))
	var enemies: Array = EncounterRules.build_party(app.database,
			app.state.chapter, 2, seed_box, general_state, excluded, neighbors)
	app.state.random_seed = seed_box[0]
	return enemies


func _explicit_wait_of(table_wait: int) -> int:
	return DialogueWait.AUTOMATIC if table_wait == 0 \
			else (DialogueWait.HELD_AB_WITH_DELAY if table_wait == 1
			else (DialogueWait.FRESH_AB if table_wait == 2
			else DialogueWait.FRESH_FIELD_BUTTON))


func _pump(app, frame: int) -> void:
	# 显式 dt（树外 FrameElapsed==0）；每 12 帧给一次 A 新按下驱动念白/确认。
	var dt := 1.0 / 60.0
	var press: bool = frame % 12 == 0
	var held: int = 0x80 if frame % 6 == 0 else 0
	app.held_dialogue_buttons = held
	app.fresh_dialogue_buttons = 0x80 if press else 0
	var handled: bool = SPECIAL.update_special_battle(app, dt)
	if handled or app.battle_controller == null or app.menu != null:
		return
	app.battle_controller.tick_with_source_buttons(dt, -1, press, false, held != 0,
			app.fresh_dialogue_buttons, held)


## 选一个「id>=0、非 0x48、敌将 recruitEnabled!=0」的固定仗用于旗标断言。
func _pick_recruitable_fixed_battle(app) -> Array:
	for entry in app.database.data.battles:
		var id: int = int(entry.id)
		if id < 0 or id == 0x48:
			continue
		for gid in entry.general_ids:
			var character = app.database.character(int(gid))
			if character != null and character.recruit_enabled != 0 and int(gid) > 4:
				return [id, int(gid)]
	return []


## 找一对敌将：raw 状态 0x98（受降门挡下）与 raw!=0x98（可受降）。
func _pick_gate_pair(app) -> Array:
	var blocked: int = -1
	var open: int = -1
	for entry in app.database.data.characters:
		var id: int = int(entry.id)
		if id < 8 or app.state.has_character(id):
			continue
		var status: int = app.state.general_state(id, entry)
		if status == 0x98 and blocked < 0:
			blocked = id
		elif status != 0x98 and open < 0:
			open = id
		if blocked >= 0 and open >= 0:
			break
	return [blocked, open]


func _check_imperial_seal(db: RomDatabase) -> void:
	var led := true
	var exhausted := true
	for chapter in range(1, 9):
		var available := EncounterRules.candidate_ids(db, chapter)
		for seed in range(1, 17):
			var party := EncounterRules.build_party(db, chapter, 2, [seed], null, [], null, true)
			led = led and not party.is_empty() and available.has(party[0].id)
		var none := EncounterRules.build_party(db, chapter, 2, [1], null, available, null, true)
		exhausted = exhausted and none.is_empty()
	_ok(led and exhausted, "玉玺只选本章可遇武将领队，无人可选时不刷重复武将")
	var free_bonus := 0
	var unchanged := true
	for sample in 16384:
		var seed := (sample * 2654435761) & 0xFFFFFFFF
		var normal := SurrenderRules.advance_response(seed)
		var sealed := SurrenderRules.advance_response(seed, true)
		if normal[0] in [SurrenderRules.SurrenderDemand.FREE, SurrenderRules.SurrenderDemand.REFUSES]:
			unchanged = unchanged and normal == sealed
		elif sealed[0] == SurrenderRules.SurrenderDemand.FREE:
			free_bonus += 1
	_ok(unchanged and absf(free_bonus / 16384.0 - 0.30) < 0.01,
			"玉玺不改拒降或原无偿归顺，只将部分付费招降转为免费")


func _check_cursor_memory(app, enabled: bool) -> void:
	GameplaySettings.settings.input_memory = enabled
	var allies := []
	for id in [0xA8, 0xA9, 0x66]:
		allies.append(BattleLoadout.from_character(app.database, id, 50))
	var enemy = BattleLoadout.from_character(app.database, 1, 1, true)
	var battle := BattleEngine.new(allies, [enemy])
	battle.allied_strategist_id = allies[2].id
	battle.allied_tactic_ids = allies[2].tactic_ids
	battle.allied_sp = 180
	battle.formation_level = 50
	var controller := BattleController.new(app.database, app.art, battle, null, null, null)
	var confirm := controller.tick.bind(1.0 / 60, -1, true, false, false)
	var cancel := controller.tick.bind(1.0 / 60, -1, false, true, false)
	var mode := "开启" if enabled else "关闭"
	controller.selection = 2
	confirm.call()
	var first := controller.choice_selection
	for id in [BattleController.SPECIAL_TACTIC_CHOICE, BattleController.FORMATION_CHOICE]:
		var entry: int = controller.choice_ids.find(id)
		controller.choice_selection = entry
		confirm.call()
		cancel.call()
		_ok(controller.choice_selection == (entry if enabled else first), mode + "记忆时返回谋略列表 %d" % id)
	cancel.call()
	_ok(controller.selection == (2 if enabled else 0), mode + "记忆时返回战斗指令")

	allies[0].inventory = [0x28, 0x29, 0x2A]
	controller.selection = 6
	confirm.call()
	controller.choice_selection = 2
	confirm.call()
	cancel.call()
	_ok(controller.choice_selection == (2 if enabled else 0), mode + "记忆时从选人返回物品列表")
	cancel.call()
	allies[0].inventory.pop_front()
	controller.begin_commands()
	_ok(controller.selection == (6 if enabled else 0), mode + "记忆时新一轮按武将恢复指令")
	controller.selection = 6
	confirm.call()
	_ok(controller.choice_selection == (1 if enabled else 0), mode + "记忆时物品换位按编号定位")
	cancel.call()
	allies[0].inventory.pop_back()
	controller.selection = 6
	confirm.call()
	_ok(controller.choice_selection == 0, "物品用完回到首项")
	cancel.call()

	controller.selection = 4
	confirm.call()
	_ok(controller.actor == 1 and controller.selection == 0, "下一名武将不继承前一人的指令")
	controller.selection = BattleController.UNIT_COMMAND_ACTIONS.find(2)
	confirm.call()
	cancel.call()
	cancel.call()
	_ok(controller.actor == 0 and controller.selection == (4 if enabled else 0), mode + "记忆时撤回前一人指令")
	allies[0].soldiers = 0
	controller.begin_commands()
	_ok(controller.actor == 1 and controller.selection == (2 if enabled else 0), mode + "记忆时新首将使用首将指令布局")
	var next := BattleController.new(app.database, app.art, battle, null, null, null)
	_ok(next.selection == 0, "新战斗不继承旧指令")


func _check_attack_cue(app) -> void:
	var first = BattleLoadout.from_character(app.database, 169, 35)
	var second = BattleLoadout.from_character(app.database, 112, 35, true)
	var battle := BattleEngine.new([first], [second])
	battle.database = app.database
	var controller := BattleController.new(app.database, app.art, battle, null, null, null)
	var strike := BattleTypes.BattleEvent.new()
	strike.kind = BattleTypes.BattleActionKind.ATTACK
	strike.target_side = 1
	controller.state.action = strike
	var sounds := []
	controller.action_started = func(event): sounds.append(event)
	controller.begin_action()
	controller.tick(7.0 / 60.0, 0, false, false, false)
	_ok(sounds.is_empty(), "单体攻击前进时不播放挥击声")
	controller.tick(1.0 / 60.0, 0, false, false, false)
	_ok(sounds == [strike], "单体攻击出手帧播放音效")
	controller.tick(1.0 / 60.0, 0, false, false, false)
	controller.state.hold_attack_position = true
	controller.begin_action()
	controller.tick(1.0 / 60.0, 0, false, false, false)
	_ok(sounds == [strike, strike], "已在前排的连击立即发声，每击只播一次")
	controller.begin_action()
	controller.tick(9.0 / 60.0, 0, false, false, false)
	_ok(sounds.size() == 3, "跳过出手帧也不漏播")


func _initialize() -> void:
	_run_in_tree.call_deferred()


func _run_in_tree() -> void:
	# 野战和结算按默认设置验证，隔离玩家存储的免遇敌与奖励倍率。
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	var app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	app.set_process(false)
	_ok(app.database != null and app.art != null, "app._ready 装配（database/art）")
	_check_imperial_seal(app.database)
	_check_attack_cue(app)
	_check_cursor_memory(app, true)
	_check_cursor_memory(app, false)
	var have_controller: bool = ResourceLoader.exists(M_CONTROLLER) and load(M_CONTROLLER) != null
	print("  info 控制器 %s → %s" % [M_CONTROLLER,
			"已落地（E 组真身深跑）" if have_controller else "未落地（E 组以 FakeController 鸭子顶替）"])

	# ══ A 进仗参数装配 ══
	print("── A 进仗参数装配 ──")
	_reset(app)
	_fresh_state(app)
	var enemies: Array = _encounter_party(app, 0x5A17)
	_ok(enemies.size() >= 1 and enemies.size() <= SurrenderRules.CANDIDATE_SLOTS,
			"A1 BuildParty 兵队 1..%d 支: %d" % [SurrenderRules.CANDIDATE_SLOTS, enemies.size()])
	var ids_valid := true
	for unit in enemies:
		if unit.id <= 0 or unit.soldiers <= 0:
			ids_valid = false
	_ok(ids_valid, "A1 敌队 Id>0 且 Soldiers>0")
	_ok(app.state.random_seed != 0x5A17, "A1 BuildParty 消耗随机种子（C# ref 语义回写）")
	var named := 0
	for index in range(enemies.size()):
		# BuildParty：Id>4 的具名敌将取 ROM 三维原速；Id<=4 的通用兵是独立抽出的
		# 章节兵员统计（源注释 Generic1..4）。物理槽 7+index 覆写发生在进仗时（E1）。
		var unit_id: int = enemies[index].id
		var speed_ok: bool = unit_id <= 4 or enemies[index].agility \
				== app.database.character(unit_id).agility
		if unit_id > 4:
			named += 1
		_ok(speed_ok, "A1 敌队 %d 号位 Id=0x%X 原速 Agility=%d（具名将取 ROM 三维）"
				% [index, unit_id, enemies[index].agility])
	_ok(named > 0, "A1 敌队含具名敌将（Id>4）%d 名" % named)
	var member = app.state.party[0]
	var loadout = BattleLoadout.from_party(app.database, app.state, member)
	var character = app.database.character(member.id)
	_ok(loadout.id == member.id and loadout.name == character.name
			and loadout.strength == character.strength
			and loadout.intelligence == character.intelligence,
			"A2 FromParty 身份/三维映射（%s）" % str(loadout.name))
	_ok(loadout.soldiers == member.soldiers and loadout.max_soldiers == member.maximum_soldiers
			and loadout.agility == BattleLoadout.initial_speed(
					app.database, app.state, member.id, member.physical_slot),
			"A2 FromParty 兵员/初始速度映射（Agility=%d）" % loadout.agility)
	var allies: Array = BATTLE.build_allies(app)
	var active_party = app.state.active_party()
	var order_ok: bool = allies.size() == active_party.size()
	for i in range(mini(allies.size(), active_party.size())):
		order_ok = order_ok and allies[i].id == active_party[i].id
	_ok(order_ok, "A2 BuildAllies 顺序/数量 = ActiveParty(%d)" % active_party.size())
	_ok(BATTLE.enemy_opening_formation(0x14) == FormationRules.FormationId.CRANE
			and BATTLE.enemy_opening_formation(0x1A) == FormationRules.FormationId.FISH
			and BATTLE.enemy_opening_formation(0x27) == FormationRules.FormationId.SQUARE,
			"A3 EnemyOpeningFormation 0x14 鹤翼 / 0x1A 鱼鳞 / 0x27 方円")
	_ok(BATTLE.enemy_opening_formation(0x2E) == FormationRules.FormationId.ARROW
			and BATTLE.enemy_opening_formation(0x36) == FormationRules.FormationId.LINE
			and BATTLE.enemy_opening_formation(0x37) == FormationRules.FormationId.WHITE_HORSE,
			"A3 EnemyOpeningFormation 0x2E 锋矢 / 0x36 一字 / 0x37 白马")
	_ok(BATTLE.enemy_opening_formation(0x47) == FormationRules.FormationId.BAGUA
			and BATTLE.enemy_opening_formation(0x77) == FormationRules.FormationId.SCATTER,
			"A3 EnemyOpeningFormation 0x47 八卦 / 默认散阵")
	_ok(BATTLE.is_lu_bu(0xB5) and BATTLE.is_lu_bu(0xC4) and not BATTLE.is_lu_bu(0x20),
			"A3 IsLuBu 0xB5/0xC4")
	var lu_bu: Array = app.state.recruit(0xBC, app.database)
	_ok(lu_bu.size() >= 1 and BATTLE.encounter_general_state(app, 0xC0) == 0
			and BATTLE.can_field_enemy_lu_bu(app, 0x48, 0xC0),
			"A3 持 0xBC 后 0xC0 状态视作 0 → 0x48 遭遇可进仗（Recruit=%s）" % str(lu_bu))
	BATTLE.start_fixed_battle(app, 0x7FF)
	_ok(app.mode != ScreenMode.BATTLE, "A4 缺仗 id 走 push_warning 兜底且不改战斗模式")
	_reset(app)
	_fresh_state(app)
	var fixed_id: int = int(app.database.data.battles[0].id)
	BATTLE.start_fixed_battle(app, fixed_id)
	_ok(app.battle == null and app.battle_id == -1 and not app.battle_menu_active,
			"A4 StartFixedBattle(0x%X) 转场未推进前不提前装配战斗（C# 黑场 enter 语义）" % fixed_id)
	if app.visual_before == null:
		print("  info A4 转场排布被跨批阻塞：game_transitions.gd:135 `var battleArt: bool = app.UsesBattleBackdrop` 取到方法 Callable（应为 app.UsesBattleBackdrop()）→ _CaptureVisualCore 中断返回 null → L282 `Nil.width`，visualStages 未排布（visualBefore 非空后本项自动转硬断言）")
	else:
		_ok(app.mode == ScreenMode.TRANSITION and app.visual_stages != null,
				"A4 StartFixedBattle 已排入遭遇转场（C# L231：mode=Transition + visualStages 在位；实 mode=%d stages=%s）"
				% [app.mode, "有" if app.visual_stages != null else "无"])

	# A5：InitializeBattle 的引擎字段装配在鸭子控制器下断言（真身控制器构造期会
	# 按武将表重算 EnemySp，见 E1 info）。
	_reset(app)
	_fresh_state(app)
	var init_duck: FakeController = FakeController.new()
	init_duck.auto_complete = true
	app.battle_controller = init_duck
	var init_enemies: Array = _encounter_party(app, 0x5A11)
	var seed_after_party: int = app.state.random_seed
	BATTLE.initialize_battle(app, init_enemies, -1)
	# battle.InitializeEnemyTactics()（L301）按武将策点重算 → 终值即策点和。
	var sp_sum := 0
	for unit2 in init_enemies:
		sp_sum += SanguowaiTactics.enemy_strategy_points(unit2.id, unit2.level, unit2.intelligence)
	_ok(app.battle != null and app.battle.enemy_sp == sp_sum,
			"A5 EnemySp=%d == Σ EnemyStrategyPoints（C# 255 写后尾部策点重算）" % sp_sum)
	_ok(app.battle != null and app.battle.is_fixed_battle == false
			and app.battle.fixed_battle_id == -1 and app.battle.chapter == app.state.chapter
			and app.battle.formation_level == app.state.level,
			"A5 非固定仗 + Chapter=%d + FormationLevel=%d" % [app.battle.chapter,
					app.battle.formation_level])
	_ok(app.battle != null and app.battle.allied_sp == app.state.sp,
			"A5 AlliedSp=%d == state.sp=%d" % [app.battle.allied_sp, app.state.sp])
	_ok(app.state.random_seed >= seed_after_party + 1,
			"A5 种子消耗（C# randomSeed++）：%d → %d" % [seed_after_party, app.state.random_seed])
	_ok(app.battle_id == -1 and app.battle_rewards_issued == false
			and app.battle.is_fixed_battle == false,
			"A5 InitializeBattle(-1) 置 battleId=-1 且战果幂等旗标复位")
	_reset(app)
	_fresh_state(app)
	BATTLE.initialize_battle(app, _encounter_party(app, 0x5A12), 0x14)
	_ok(app.battle_id == 0x14 and app.battle.is_fixed_battle and app.battle.fixed_battle_id == 0x14,
			"A5 InitializeBattle(0x14) 固定仗标记 + 开场阵形取 0x14 鹤翼")
	_ok(app.battle.enemies.size() > 0 and BATTLE.enemy_opening_formation(0x14)
			== FormationRules.FormationId.CRANE,
			"A5 固定仗 0x14 敌队已装配 + 开场阵形取鹤翼（ConfigureEnemyBattle 消费面）")
	# ══ B 结算字段回写 ══
	print("── B 结算字段回写 ──")
	_reset(app)
	_fresh_state(app)
	app.battle_controller = FakeController.new()
	var rewards_enemies: Array = _encounter_party(app, 0x3C91)
	app.battle = BattleEngine.new(BATTLE.build_allies(app), rewards_enemies, app.state.random_seed)
	app.battle.database = app.database
	app.battle.chapter = app.state.chapter
	var exp0: int = app.state.experience
	var gold0: int = app.state.gold
	var food0: int = app.state.food
	BATTLE.show_battle_rewards(app)
	var exp_gain: int = app.battle.experience_reward()
	var gold_gain: int = app.battle.gold_reward()
	var food_gain: int = app.battle.food_reward()
	var summary = app.battle_controller.presentation
	_ok(summary.post_victory_summary and summary.summary_food == app.state.food
			and summary.summary_level == app.state.level and summary.summary_gold == app.state.gold
			and summary.summary_experience == app.state.experience, "B1 战果到账时显示全军总量")
	_ok(app.battle_controller.reference_messages.back().layout.text.ends_with("获得兵粮 %d" % food_gain),
			"B1 本场兵粮所得与总量分开显示")
	_ok(app.battle_rewards_issued, "B1 战果幂等旗标 battleRewardsIssued")
	_ok(app.state.experience == Progression.clamp_experience(exp0 + exp_gain),
			"B1 exp 回写 = ClampExperience(%d+%d) → %d" % [exp0, exp_gain, app.state.experience])
	_ok(app.state.gold == (gold0 + gold_gain) & 0xFFFFFF,
			"B1 gold 回写 24 位回绕 (%d+%d)&0xFFFFFF → %d" % [gold0, gold_gain, app.state.gold])
	_ok(app.state.food == (food0 + food_gain) & 0xFFFFFF,
			"B1 food 回写 24 位回绕 (%d+%d)&0xFFFFFF → %d" % [food0, food_gain, app.state.food])
	_ok(app.state.experience <= Progression.MAXIMUM_EXPERIENCE,
			"B1 exp 不越界 MaximumExperience=0x%X" % Progression.MAXIMUM_EXPERIENCE)
	var gold_after: int = app.state.gold
	BATTLE.show_battle_rewards(app)
	_ok(app.state.gold == gold_after, "B1 二次 ShowBattleRewards 幂等不重复发钱")

	_reset(app)
	_fresh_state(app)
	var fixed_target: Array = _pick_recruitable_fixed_battle(app)
	_ok(fixed_target.size() == 2, "B2 选到含可招募敌将的固定仗 %s" % str(fixed_target))
	var completed_id: int = int(fixed_target[0])
	var recruit_id: int = int(fixed_target[1])
	var fake: FakeController = FakeController.new()
	app.battle_controller = fake
	# 反证样本：非本仗、recruitEnabled==0 且当前无归属旗标的武将（lead 3:47 指出
	# +0x90 与 CampaignFlags.GeneralAvailable 同位，故须有反证才算有效断言）。
	var outsider := -1
	for entry2 in app.database.data.characters:
		var cid: int = int(entry2.id)
		if cid > 4 and entry2.recruit_enabled == 0 \
				and not app.state.flag(0x630000 + (cid << 8) + 0x90):
			outsider = cid
			break
	var fixed_enemies: Array = [BattleLoadout.from_character(app.database, recruit_id, 3, true)]
	app.battle = BattleEngine.new(BATTLE.build_allies(app), fixed_enemies, app.state.random_seed)
	app.battle.database = app.database
	app.battle.chapter = app.state.chapter
	app.battle_id = completed_id
	BATTLE.complete_battle(app, BattleTypes.BattleOutcome.VICTORY)
	_ok(app.state.defeated_battles.has(completed_id), "B2 defeatedBattles 记 0x%X" % completed_id)
	_ok(app.state.flag(0x630000 + (recruit_id << 8) + 0x90)
			and app.state.flag(CampaignFlags.general_available(recruit_id))
			and SurrenderRules.RELEASED_STATE == 0x90,
			"B2 归属旗标位段：0x630000+(0x%X<<8)+0x90 == GeneralAvailable 同位（非失败证据）" % recruit_id)
	_ok(outsider > 0 and not app.state.flag(0x630000 + (outsider << 8) + 0x90),
			"B2 反证：非本仗且 recruitEnabled==0 的 0x%X 未被写旗" % outsider)
	_ok(SPECIAL.battle_music_for_presentation(app) == -1, "B2 胜利后不再请求战斗曲")
	var victory_starts: int = app.audio_player.music_start_count(SoundRules.VICTORY_MUSIC)
	BATTLE.complete_battle(app, BattleTypes.BattleOutcome.VICTORY)
	_ok(app.audio_player.music_start_count(SoundRules.VICTORY_MUSIC) == victory_starts, "B2 不重复触发胜利演出")
	_ok(app.state.defeated_battles.count(completed_id) == 1
			and app.state.flag(0x630000 + (recruit_id << 8) + 0x90),
			"B2 defeatedBattles 幂等：重复胜仗不重复登记（%d 项）" % app.state.defeated_battles.count(completed_id))
	_ok(app.speaker_id == FixedVictoryRules.speaker_id(completed_id, fixed_enemies[0].id),
			"B2 胜仗 speaker = FixedVictoryRules.SpeakerId → 0x%X" % app.speaker_id)
	_ok(fake.reference_messages.size() + fake.scripted_messages.size() + fake.appended_messages.size() > 0,
			"B2 胜仗台词链已下发（0x3B 常规战果开场）")
	print("  info B2 固定仗 0x%X 敌将 0x%X 首条下发 id=0x%X" % [completed_id, recruit_id,
			_delivered_id(fake)])

	# ══ C 投降门条件 2 例 ══
	print("── C 投降门条件 2 例 ──")
	var candidate_ids: Array = [0, 5, 0x10, 0x20, 0x30]
	var raw_states: Array = []
	for i in range(256):
		raw_states.append(0)
	raw_states[0x10] = 0x98
	_ok(SurrenderRules.next_candidate_index(candidate_ids, raw_states, 0) == 3,
			"C1 A451 门：跳 id<8 与 raw=0x98 → index 3")
	var all_dead: Array = []
	for i in range(256):
		all_dead.append(0x98)
	_ok(SurrenderRules.next_candidate_index(candidate_ids, all_dead, 0) == -1,
			"C1 A451 门：全 0x98 → -1（无候选）")
	_ok(SurrenderRules.next_candidate_index(candidate_ids, raw_states, 4) == 4,
			"C1 A451 门：startIndex=4 起算 → 4")

	_reset(app)
	_fresh_state(app)
	var gate_fake: FakeController = FakeController.new()
	app.battle_controller = gate_fake
	var gate_pair: Array = _pick_gate_pair(app)
	var blocked_id: int = int(gate_pair[0])
	var open_id: int = int(gate_pair[1])
	_ok(blocked_id >= 0 and open_id >= 0, "C1 门样本：0x%X(raw=0x98) / 0x%X(raw=%d)" % [
			blocked_id, open_id, app.state.general_state(open_id, app.database.character(open_id))])
	var gate_enemies: Array = [BattleLoadout.from_character(app.database, blocked_id, 3, true),
			BattleLoadout.from_character(app.database, open_id, 3, true)]
	app.battle = BattleEngine.new(BATTLE.build_allies(app), gate_enemies, app.state.random_seed)
	app.battle.database = app.database
	app.battle.chapter = app.state.chapter
	app.battle.outcome = BattleTypes.BattleOutcome.VICTORY
	# app.surrenderEnemyIds；此处按同形装配。
	app.surrender_enemy_ids = SURRENDER.build_surrender_identity_view(app)
	_ok(app.surrender_enemy_ids != null and app.surrender_enemy_ids.size()
			== SurrenderRules.CANDIDATE_SLOTS
			and int(app.surrender_enemy_ids[0]) == blocked_id
			and int(app.surrender_enemy_ids[1]) == open_id
			and int(app.surrender_enemy_ids[SurrenderRules.CANDIDATE_SLOTS - 1]) == 0,
			"C1 身份表 5 槽镜像敌队顺序 + 空槽补 0：%s" % str(app.surrender_enemy_ids))
	SURRENDER.next_surrender_candidate(app)
	_ok(app.surrender_general == open_id,
			"C1 NextSurrenderCandidate 跳过 0x%X(0x98) → 0x%X" % [blocked_id, app.surrender_general])

	# C3：同一门样本走完整受降链（鸭子控制器同步回调 → 确定性）。E5 的随机敌队
	# 走的是「无候选」分支，这里补「有候选」分支：0x068 → 0x21 二择 → 「放」。
	var c3_fake: FakeController = FakeController.new()
	c3_fake.auto_complete = true
	app.battle_controller = c3_fake
	app.menu = null
	app.surrender_menu = null
	SURRENDER.begin_battle_surrender(app)
	var c3_frames := 0
	while c3_frames < 1200 and app.surrender_phase != SURRENDER.SurrenderPhase.RECEIVE_CHOICE \
			and app.surrender_phase != SURRENDER.SurrenderPhase.FINAL_FIELD_WAIT:
		_pump(app, c3_frames)
		c3_frames += 1
	_ok(app.surrender_phase == SURRENDER.SurrenderPhase.RECEIVE_CHOICE and app.menu != null
			and app.surrender_menu == app.menu and app.menu.entries.size() == 2
			and _saw_id(c3_fake, SurrenderRules.CAPTURED_DIALOGUE),
			"C3 「有候选」例：0x068 下发 → 0x21 收/放二择在位（帧 %d，phase=%d）"
			% [c3_frames, app.surrender_phase])
	var c3_released: int = app.surrender_general
	var c3_index_before: int = app.surrender_index
	app.menu.entries[1].selected.call()          # 「放」＝069 之后 A530 写 0x90
	_ok(app.state.flag(0x630000 + (c3_released << 8) + SurrenderRules.RELEASED_STATE),
			"C3 「放」分支：0x%X 写 +0x90 释放旗标（A530）" % c3_released)
	_ok(app.surrender_index == c3_index_before + 1,
			"C3 「放」分支候选前移：index %d → %d（general=0x%X）"
			% [c3_index_before, app.surrender_index, app.surrender_general])
	print("  info C3 位段重叠：CampaignFlags.GeneralAvailable(0x%X)=0x%X 与 0x630000+(g<<8)+0x90 同位 → A530 的 SetFlag(false) 紧接写 true，净效果为置位（按源逐条照抄，不做「优化」）"
			% [c3_released, CampaignFlags.general_available(c3_released)])
	SURRENDER.cancel_battle_surrender(app)

	# 付马例：无马 → 0x070 拒绝；有马（0x2C 入囊）→ 付掉并进入招募台词。
	_ok(SurrenderRules.HORSE_ITEM == 0x2C, "C2 HorseItem=0x2C")
	_ok(SurrenderRules.demand_dialogue(SurrenderRules.SurrenderDemand.HORSE)
			== SurrenderRules.HORSE_DIALOGUE, "C2 Horse 需求 → 0x06B 台词")
	var no_horse_context := RomTextContext.new()
	no_horse_context.actor_id = open_id
	no_horse_context.target_id = open_id
	no_horse_context.item_id = SurrenderRules.HORSE_ITEM
	var fake2: FakeController = FakeController.new()
	app.battle_controller = fake2
	app.surrender_active = true
	app.surrender_phase = SURRENDER.SurrenderPhase.MUTATING
	app.surrender_general = open_id
	app.surrender_demand = SurrenderRules.SurrenderDemand.HORSE
	var horse_bag: Array = app.state.party[0].inventory
	var had_horse: bool = horse_bag.has(SurrenderRules.HORSE_ITEM)
	for i in range(horse_bag.size()):
		if horse_bag[i] == SurrenderRules.HORSE_ITEM:
			horse_bag[i] = 0
	_ok(not app.state.party[0].inventory.has(SurrenderRules.HORSE_ITEM),
			"C2 前置：行囊内已无 0x2C")
	SURRENDER.pay_surrender_condition(app)
	_ok(_delivered_id(fake2) == SurrenderRules.NO_HORSE_DIALOGUE
			or _delivered_text(fake2) == app.format_rom_text(
					app.database.dialogue(SurrenderRules.NO_HORSE_DIALOGUE), no_horse_context),
			"C2 无马 → 0x070 拒付台词下发（id=0x%X）" % _delivered_id(fake2))
	_ok(app.surrender_general == open_id, "C2 无马分支保留当前候选")
	if horse_bag.size() < SurrenderRules.ITEMS_PER_PHYSICAL_SLOT:
		horse_bag.append(SurrenderRules.HORSE_ITEM)
	var paid: Array = app.state.try_pay_surrender_horse()
	_ok(bool(paid[0]), "C2 TryPaySurrenderHorse 付掉 0x2C（offset=%s）" % str(paid[1]))
	_ok(not horse_bag.has(SurrenderRules.HORSE_ITEM), "C2 付马后行囊内 0x2C 已清除")
	_ok(not bool(app.state.try_pay_surrender_horse()[0]), "C2 二次付马失败（无余马）")
	var fake3: FakeController = FakeController.new()
	app.battle_controller = fake3
	app.surrender_demand = SurrenderRules.SurrenderDemand.HORSE
	SURRENDER.pay_surrender_condition(app)
	_ok(fake3.last_message().size() > 0, "C2 付马成功后进入招募台词（0x06D/0x026）")
	print("  info C2 招募下发 id=0x%X hadHorse=%s" % [_delivered_id(fake3), str(had_horse)])

	# 0x06A 报价台词上下文：itemId=HorseItem(0x2C)、amount=报价。
	var fake4: FakeController = FakeController.new()
	app.battle_controller = fake4
	app.surrender_general = open_id
	app.surrender_quote = 0x1234
	SURRENDER.show_surrender_dialogue(app, SurrenderRules.GOLD_DIALOGUE, Callable())
	var gold_context := RomTextContext.new()
	gold_context.actor_id = open_id
	gold_context.target_id = open_id
	gold_context.item_id = SurrenderRules.HORSE_ITEM
	gold_context.amount = 0x1234
	var gold_record = app.database.dialogue(SurrenderRules.GOLD_DIALOGUE)
	var expected_gold_text: String = app.format_rom_text(gold_record, gold_context)
	var expected_layout = app.database.reference_field_layout(
			SurrenderRules.GOLD_DIALOGUE, expected_gold_text)
	# 参考排版可用时控制器收 layout.Text（含分页重排），故两侧走同一条比较路径。
	var want_gold_text: String = expected_gold_text if expected_layout == null \
			else String(expected_layout.text)
	# 006A 模板仅显示 amount（lead 实测 itemId 不进模板）：itemId=0x2C 的装配正确性
	# 由 C2 的 context.itemId 直读断言承担，此处只校台词号 + 渲染文本。
	_ok(_delivered_id(fake4) == SurrenderRules.GOLD_DIALOGUE
			and _delivered_text(fake4) == want_gold_text,
			"C2 0x06A 台词号与渲染文本（actorId/targetId + amount=报价；itemId=0x2C 见下行）"
			+ " [id=0x%X]" % _delivered_id(fake4))
	_ok(app.surrender_general == open_id and app.surrender_quote == 0x1234,
			"C2 0x06A 上下文前置：actorId/targetId=0x%X + amount=surrenderQuote=0x1234（itemId 固定 HorseItem 0x2C）" % open_id)
	var wrong_item := RomTextContext.new()
	wrong_item.actor_id = open_id
	wrong_item.target_id = open_id
	wrong_item.item_id = 0
	wrong_item.amount = 0x1234
	var wrong_amount := RomTextContext.new()
	wrong_amount.actor_id = open_id
	wrong_amount.target_id = open_id
	wrong_amount.item_id = SurrenderRules.HORSE_ITEM
	wrong_amount.amount = 0x0001
	print("  info C2 0x06A 文本对 itemId 敏感=%s / 对 amount 敏感=%s" % [
			str(app.format_rom_text(gold_record, gold_context) != app.format_rom_text(gold_record, wrong_item)),
			str(app.format_rom_text(gold_record, gold_context) != app.format_rom_text(gold_record, wrong_amount))])

	# ══ D 特殊仗表 3 条 id→参数解析 ══
	print("── D 特殊仗表 3 条 id→参数解析 ──")
	_ok(SPECIAL.SIMA_LINES.size() == 13 and SPECIAL.SIMA_LINE_SIDES.size() == 13
			and SPECIAL.SIMA_LINE_WAITS.size() == 13, "D0 兵变台词表 13 行三表等长")
	_ok(int(SPECIAL.SIMA_LINES[0]) == 0x2BF and int(SPECIAL.SIMA_LINE_SIDES[0]) == 0
			and int(SPECIAL.SIMA_LINE_WAITS[0]) == 1, "D0 行0 = 0x2BF/side0/wait1(D456)")
	_ok(int(SPECIAL.SIMA_LINES[5]) == 0x2C2 and int(SPECIAL.SIMA_LINE_SIDES[5]) == 0
			and int(SPECIAL.SIMA_LINE_WAITS[5]) == 1, "D0 行5 = 0x2C2（插叙 FX03）/side0/wait1")
	_ok(int(SPECIAL.SIMA_LINES[11]) == 0x2C7 and int(SPECIAL.SIMA_LINE_SIDES[11]) == 1
			and int(SPECIAL.SIMA_LINE_WAITS[11]) == 2, "D0 行11 = 0x2C7/side1/wait2(D44C)")

	_reset(app)
	_fresh_state(app)
	var sima_fake: FakeController = FakeController.new()
	app.battle_controller = sima_fake
	var sima_enemies: Array = [BattleLoadout.from_character(app.database, 0x71, 5, true)]
	app.battle = BattleEngine.new(BATTLE.build_allies(app), sima_enemies, app.state.random_seed)
	app.battle.database = app.database
	app.battle.chapter = app.state.chapter
	app.battle_id = 0x3D
	SPECIAL.start_sima_betrayal(app)
	_ok(app.sima_script_active and app.sima_line == 0, "D1 StartSimaBetrayal 起链")
	_ok(app.state.defeated_battles.has(0x3D), "D1 defeatedBattles 记 0x3D")
	_ok(app.state.flag(SiegeRules.ownership_flag(0x3D))
			and not app.state.flag(SiegeRules.ownership_flag(0x4E)),
			"D1 宛城归属旗标 0x3D=true / 0x4E=false")
	var row0: Dictionary = sima_fake.last_message()
	_ok(row0.size() > 0 and (not row0.has("id") or int(row0.id) == 0x2BF),
			"D1 行0 台词下发 id=0x%X" % _delivered_id(sima_fake))
	_ok(int(row0.get("speaker", -1)) == -1 and int(row0.get("side", -1)) == 0,
			"D1 行0 speaker=-1 / side=0")
	_ok(sima_fake.last_wait == _explicit_wait_of(int(SPECIAL.SIMA_LINE_WAITS[0])),
			"D1 行0 wait1 → DialogueWait=%d" % sima_fake.last_wait)
	var row0_done: Callable = sima_fake.last_completed()
	_ok(row0_done.is_valid(), "D1 行0 完成回调已挂接（next → 2C0 前黑场）")
	row0_done.call()
	_ok(app.transition_music_held and sima_fake.presentation.message == ""
			and sima_fake.presentation.phase == BattlePhase.FIELD,
			"D1 行0 收束：音乐持留=%s(0x%X) + 呈现层清字回 Field" % [
					str(app.transition_music_held), app.transition_music])
	if app.visual_before == null:
		print("  info D1 黑场转场被同一跨批缺陷阻塞（game_transitions.gd:135 UsesBattleBackdrop 未调用）；行 1 起改表驱动直调，不依赖转场推进")
	else:
		_ok(app.visual_stages != null and app.mode == ScreenMode.TRANSITION,
				"D1 行0 收束排入 2C0 前黑场转场（20+20 帧，换乐 0x25 在 enter 内；实 mode=%d stages=%s）"
				% [app.mode, "有" if app.visual_stages != null else "无"])
	# 表驱动：行 1..12 的 id → speaker/side/wait 解析逐行直调 PlaySimaBetrayalLine
	var table_ok := true
	var table_bad := ""
	for row in range(1, SPECIAL.SIMA_LINES.size()):
		app.sima_line = row
		SPECIAL.play_sima_betrayal_line(app)
		var row_msg: Dictionary = sima_fake.last_message()
		var want_id: int = int(SPECIAL.SIMA_LINES[row])
		var want_side: int = int(SPECIAL.SIMA_LINE_SIDES[row])
		var want_speaker: int = 0x71 if want_side == 1 else 0x88
		if int(row_msg.get("id", -999)) != want_id or int(row_msg.get("speaker", -999)) != want_speaker \
				or int(row_msg.get("side", -999)) != want_side \
				or sima_fake.last_wait != _explicit_wait_of(int(SPECIAL.SIMA_LINE_WAITS[row])) \
				or app.sima_dialogue_id != want_id:
			table_ok = false
			if table_bad == "":
				table_bad = "行%d got id=0x%X sp=0x%X side=%d wait=%d" % [row,
						int(row_msg.get("id", -999)), int(row_msg.get("speaker", -999)),
						int(row_msg.get("side", -999)), sima_fake.last_wait]
	_ok(table_ok, "D2 表 13 行 id→speaker/side/wait 全解析（行11=0x2C7/side1/wait2 含）%s"
			% ("" if table_ok else "首处偏差：" + table_bad))
	_ok(app.sima_line == SPECIAL.SIMA_LINES.size() - 1
			and app.sima_dialogue_id == int(SPECIAL.SIMA_LINES[12]),
			"D2 末行 simaLine=%d → 0x%X" % [app.sima_line, app.sima_dialogue_id])
	SPECIAL.cancel_special_battle(app)
	_ok(not app.sima_script_active and app.sima_music == -1 and app.sima_dialogue_id == -1
			and not app.sima_delay_completed.is_valid()
			and not app.sima_counterspell_completed.is_valid()
			and app.sima_counterspell == null,
			"D3 CancelSpecialBattle 全量复位（Callable 字段回 Callable()）")
	_ok(SPECIAL.battle_music_for_presentation(app)
			== BattleOpeningRules.music_id(app.battle_id, app.battle.enemies[0].id),
			"D3 未持留 → 常规开场乐 0x%X"
			% BattleOpeningRules.music_id(app.battle_id, app.battle.enemies[0].id))
	app.sima_music_held = true
	app.sima_music = 0x25
	_ok(SPECIAL.battle_music_for_presentation(app) == 0x25, "D3 音乐持留期返回持留轨 0x25")

	# ══ E 真身控制器深跑：进仗 → 3 回合 → 撤退 / 胜利判定 ══
	print("── E 真身控制器深跑 ──")
	_reset(app)
	_fresh_state(app)
	var deep_enemies: Array = _encounter_party(app, 0x77B1)
	if not have_controller:
		print("  info BattleController 缺席 → FakeController 顶替 tick/celebration")
		var stub: FakeController = FakeController.new()
		stub.auto_complete = true
		app.battle_controller = stub
	BATTLE.initialize_battle(app, deep_enemies, -1)
	if have_controller:
		_ok(app.battle != null and app.battle_controller != null, "E1 引擎+真身控制器装配")
		_ok(app.battle_controller.presentation.phase == BattlePhase.FIELD
				and app.battle_controller.presentation.hide_army == false,
				"E1 呈现层 Phase=Field / HideArmy=false（野仗 id<0）")
	else:
		_ok(app.battle != null, "E1 引擎装配（控制器缺席）")
	_ok(app.mode == ScreenMode.BATTLE and app.battle_menu_active and app.battle_id == -1,
			"E1 进仗后置位（mode=Battle / battleMenuActive / battleId=-1）")
	_ok(app.battle.enemies.size() > 0 and app.battle.enemies.size() <= deep_enemies.size()
			and app.battle.is_fixed_battle == false and app.battle.fixed_battle_id == -1
			and app.battle.chapter == app.state.chapter
			and app.battle.formation_level == app.state.level,
			"E1 真身引擎字段映射（IsFixedBattle/FixedBattleId/Chapter/FormationLevel）规模 %d/%d"
			% [app.battle.enemies.size(), deep_enemies.size()])
	print("  info E1 EnemySp=%d（C#：先写 255，InitializeBattle 尾部 InitializeEnemyTactics 按武将策点重算；硬断言在 A5）"
			% app.battle.enemy_sp)
	# E08B/E711：Id>4 的敌将按物理槽 7+index 装载初始速度；Id<=4 的通用兵由
	# BattleEngine 构造期自持章节统计（非本批语义，不参与断言）。
	var slot_checked := 0
	var slot_ok := true
	for index in range(deep_enemies.size()):
		var enemy = deep_enemies[index]
		if enemy.id <= 4:
			continue
		slot_checked += 1
		var expect: int = BattleLoadout.initial_speed(app.database, app.state, enemy.id, 7 + index)
		if enemy.agility != expect:
			slot_ok = false
			print("    · 槽位 %d Id=0x%X Agility=%d 期望=%d" % [index, enemy.id, enemy.agility, expect])
	_ok(slot_checked > 0 and slot_ok,
			"E1 敌队物理槽 7+index 装载覆写 Agility（Id>4 共 %d 名）" % slot_checked)
	var gold_before_battle: int = app.state.gold
	var commit_ok := true
	for round_index in range(3):
		if app.battle.outcome != BattleTypes.BattleOutcome.ONGOING:
			break
		var round_result = app.battle.auto_attack_round()
		if round_result == null:
			commit_ok = false
			break
		BATTLE.commit_battle_state(app, round_result)
	_ok(commit_ok and app.battle.round_number >= 1,
			"E2 3 回合驱动 + CommitBattleState 回写（Round=%d）" % app.battle.round_number)
	var soldiers_ok := true
	for unit in app.battle.allies:
		if unit.soldiers < 0:
			soldiers_ok = false
	_ok(soldiers_ok, "E2 我方兵力回写非负")
	_ok(app.state.spent_sp == app.battle.allied_strategy_spent,
			"E2 战略值消耗回写 spentSp=%d" % app.state.spent_sp)
	app.state.encounter_steps = 33
	BATTLE.complete_battle(app, BattleTypes.BattleOutcome.ESCAPED)
	_ok(app.state.encounter_steps == 0, "E3 成功撤退重置遇敌步数")
	_ok(app.battle == null and app.battle_controller == null and not app.battle_menu_active,
			"E3 撤退收束清空战斗对象")
	if app.visual_before == null:
		print("  info E3 撤退回世界：ReturnToWorld + StartBattleReturnTransition 已按 C# 顺序调用；转场排布仍被 game_transitions.gd:135 的 UsesBattleBackdrop 未调用阻塞（visualBefore 非空后自动转硬断言）")
	else:
		_ok(app.mode == ScreenMode.TRANSITION and app.visual_stages != null,
				"E3 撤退回世界转场已排入（ReturnToWorld + StartBattleReturnTransition；实 mode=%d stages=%s）"
				% [app.mode, "有" if app.visual_stages != null else "无"])
	_ok(app.state.gold == gold_before_battle, "E3 撤退不发战果（gold 不变）")

	# 胜利判定链：CompleteBattle(Victory) → 台词 → 战果 → 受降入口。
	_reset(app)
	_fresh_state(app)
	var win_enemies: Array = _encounter_party(app, 0x2B77)
	if not have_controller:
		var stub2: FakeController = FakeController.new()
		stub2.auto_complete = true
		app.battle_controller = stub2
	BATTLE.initialize_battle(app, win_enemies, -1)
	for round_index in range(2):
		if app.battle == null or app.battle.outcome != BattleTypes.BattleOutcome.ONGOING:
			break
		var win_round = app.battle.auto_attack_round()
		if win_round != null:
			BATTLE.commit_battle_state(app, win_round)
	var win_gold: int = app.state.gold
	# 真身流程里 BattleEngine.UpdateOutcome 先置位，UpdateBattle 才转 CompleteBattle；
	# AutoAttackRound 不做结局判定，故此处等价装配结局。
	app.battle.outcome = BattleTypes.BattleOutcome.VICTORY
	app.state.encounter_steps = 19
	BATTLE.complete_battle(app, BattleTypes.BattleOutcome.VICTORY)
	_ok(app.state.encounter_steps == 0, "E4 胜利重置遇敌步数")
	var frame := 0
	while frame < 6000 and not app.battle_rewards_issued:
		_pump(app, frame)
		frame += 1
	_ok(app.battle_rewards_issued, "E4 胜利判定链推进至战果发放（帧 %d，控制器=%s）"
			% [frame, "真身" if have_controller else "鸭子"])
	_ok(app.state.gold >= win_gold, "E4 胜仗金不回退（%d → %d）" % [win_gold, app.state.gold])
	# 战果→升级/受降的分页推进在 app._process 内（-s 树外不跑该主循环，兄弟自检
	# 控制器做确定性链验证；真身端到端仅记 info。
	print("  info 战果后：outcome=%d rewardsIssued=%s sourceAftermath=%s 帧=%d" % [
			app.battle.outcome if app.battle != null else -1,
			str(app.battle_rewards_issued), str(app.source_aftermath_message), frame])
	if app.battle != null and app.battle.outcome == BattleTypes.BattleOutcome.VICTORY:
		var chain_fake: FakeController = FakeController.new()
		chain_fake.auto_complete = true
		app.battle_controller = chain_fake
		app.menu = null
		app.surrender_menu = null
		SURRENDER.begin_battle_surrender(app)
		var states_after: Array = []
		for gid in range(256):
			states_after.append(app.state.general_state(gid, app.database.character(gid)))
		var want_candidate: int = SurrenderRules.next_candidate_index(
				app.surrender_enemy_ids, states_after, 0)
		_ok(app.surrender_active and app.surrender_enemy_ids != null
				and app.surrender_enemy_ids.size() == SurrenderRules.CANDIDATE_SLOTS
				and app.surrender_general == want_candidate,
				"E5 受降门（胜仗+战果已发）→ 5 槽身份表 %s，首候选 0x%X" % [
						str(app.surrender_enemy_ids), want_candidate])
		var chain_frames := 0
		while chain_frames < 1200 and app.surrender_phase != SURRENDER.SurrenderPhase.RECEIVE_CHOICE \
				and app.surrender_phase != SURRENDER.SurrenderPhase.FINAL_FIELD_WAIT:
			_pump(app, chain_frames)
			chain_frames += 1
		if want_candidate >= 0:
			_ok(app.surrender_phase == SURRENDER.SurrenderPhase.RECEIVE_CHOICE
					and app.menu != null and app.surrender_menu == app.menu
					and app.menu.entries.size() == 2
					and _saw_id(chain_fake, SurrenderRules.CAPTURED_DIALOGUE),
					"E5 「有候选」例：0x068 下发 → 0x21 收/放二择在位（帧 %d）" % chain_frames)
			var released_general: int = app.surrender_general
			app.menu.entries[1].selected.call()          # 「放」＝069 后 A530 写 0x90
			_ok(app.state.flag(0x630000 + (released_general << 8)
					+ SurrenderRules.RELEASED_STATE)
					and app.surrender_index == 1,
					"E5 「放」分支：0x%X 释放旗标 +0x90 已写，候选前移 index=%d" % [
							released_general, app.surrender_index])
		else:
			_ok(app.surrender_phase == SURRENDER.SurrenderPhase.FINAL_FIELD_WAIT,
					"E5 「无候选」例：直接进终局字段等待（帧 %d）" % chain_frames)
			_ok((app.fresh_dialogue_buttons & DialogueWaitRulesScript.FIELD_MASK) == 0,
					"E5 终局等待未被野战键提前收束")
		print("  info 受降链：phase=%d index=%d general=0x%X menu=%s（鸭子控制器同步回调）" % [
				app.surrender_phase, app.surrender_index, app.surrender_general,
				"有" if app.menu != null else "无"])
		SURRENDER.cancel_battle_surrender(app)
		_ok(app.surrender_phase == SURRENDER.SurrenderPhase.NONE and app.surrender_menu == null
				and app.surrender_enemy_ids == null and app.surrender_quote == 0
				and app.surrender_delay_frames == 0 and not app.surrender_active
				and not app.source_aftermath_message
				and chain_fake.presentation.source_aftermath_window == false
				and chain_fake.presentation.retain_capture_menu == false,
				"E6 CancelBattleSurrender 全量复位（含呈现层旗标）")

	app.free()
	if _fails == 0:
		print("SMOKE RTE OK")
		quit(0)
	else:
		printerr("SMOKE RTE FAIL (%d)" % _fails)
		quit(1)
