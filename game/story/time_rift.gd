class_name TimeRift
extends RefCounted
## 四关都使用新的战斗编号。进城、调查和遭遇在隐藏关内处理，不运行一代同坐标的脚本。
const LUOYANG := 81
const SLOT := 13
const LIN_KE_SI := 0xf0  # 独立于原角色表 00..ef 的访客
# 洛阳东北角的花树旁。预留四格，旧档的三人队伍恰好站在这里时仍有落脚点。
const HOST_CELLS := [
	Vector2i(188, 402), Vector2i(187, 402), Vector2i(186, 402), Vector2i(187, 403),
]
# 废城北墙外的残院。和 HOST_CELLS 一样使用存档行号，读档时避开整支行军队伍。
const RUINS_CELLS := [
	Vector2i(492, 210), Vector2i(493, 210), Vector2i(491, 210), Vector2i(492, 209),
]
const SEAL_RECEIVED := CampaignContracts.CampaignFlags.IMPERIAL_SEAL_RECEIVED
const INTRO := "天下虽定，时空却已错乱。\n可敢闯过四关，再会故人？\n途中不能折返，请先备好丹药。"
const REPORTS := ["", "袁术已败。沿此路向右出洞，便是成都。", "刘璋已降。可入成都城，\n出城后便去追击曹操！",
		"曹操已败。可入鲁城，\n出城后便去洛阳决战！"]
const SEALED := "一股强大的力量阻止你进入"


static func deploy(world, state: GameState) -> void:
	if world.definitions.has(SLOT):
		return
	if state.place == LuoyangRuins.PLACE and state.rift_stage == 0:
		_place_host(world, state, RUINS_CELLS)
	elif not state.campaign_cleared:
		return
	elif state.place == TimeRiftMap.CAVE and state.rift_stage == 1 and not state.rift_gate_open:
		world.add_stationary_guest(SLOT, 0x1b, TimeRiftMap.encoded(TimeRiftMap.YUAN_SHU))
	elif state.place == LUOYANG and state.rift_stage == 0:
		_place_host(world, state, HOST_CELLS)


static func _place_host(world, state: GameState, cells: Array) -> void:
	var category: int = world.database.place(state.place).category
	for spot: Vector2i in cells:
		if not world.occupied(null, state, spot.x, spot.y) and world.database.behavior_at(
				spot.x, spot.y, category, state.map_variants, state.place) < 0x0e:
			world.add_stationary_guest(SLOT, LIN_KE_SI, spot)
			return


# 访客只在对话时使用名字和肖像，不能进入一代武将表或编成所。
static func _say(app, text: String, then: Callable, ask := true) -> void:
	app.say(text, LIN_KE_SI, then, false, ask)
	app.dialogue.speaker_name = "林克斯"


static func _entrust_seal(app, state: GameState) -> void:
	if state.flag(SEAL_RECEIVED):
		_say(app, "那方玉玺，就拜托将军了。", app.return_to_world, false)
		return
	var leaders := state.map_party_ids()
	var name := GameMenus.field_name(app, state.member(leaders[0])) if not leaders.is_empty() else ""
	var message := "我就是林克斯。洛阳遭此大火，\n我特来取走传国玉玺，\n免得它流落他人之手。\f"
	message += "今日能在此遇见%s将军，\n也算有缘。\n这方玉玺，就交给将军保管吧！" % name
	var give := func() -> void:
		if app.state != state or state.place != LuoyangRuins.PLACE or state.flag(SEAL_RECEIVED):
			return
		if not state.give_item(OfficerLoot.IMPERIAL_SEAL):
			app.say("行囊已满，稍后再来吧。", -1, app.return_to_world)
			return
		state.set_flag(SEAL_RECEIVED, true)
		app.say("获得了传国玉玺！\n" + ItemDetails.SEAL_INSCRIPTION, -1, app.return_to_world)
	_say(app, message, give, false)


static func try_talk(app, npc) -> bool:
	var state: GameState = app.state
	if npc.slot != SLOT or npc.place != state.place:
		return false
	if state.place == LuoyangRuins.PLACE and npc.general_id == LIN_KE_SI:
		_entrust_seal(app, state)
		return true
	if not state.campaign_cleared:
		return false
	if state.place == TimeRiftMap.CAVE and state.rift_stage == 1 and not state.rift_gate_open:
		TimeRiftBattle.challenge(app)
		return true
	if state.place != LUOYANG or state.rift_stage != 0 or npc.general_id != LIN_KE_SI:
		return false
	app.talking_npc_local_x = null
	app.speaker_id = -1
	var accept := func() -> void:
		if app.state == state and state.place == LUOYANG and state.rift_stage == 0:
			enter_stage(app, 1)
	var prompt := INTRO
	if state.rift_clears > 0:
		prompt = "你已平定时空错乱%d次。\n可愿从袁术山洞再战一回？\n入洞之后，便不能折返。" % state.rift_clears
	if state.flag(SEAL_RECEIVED):
		prompt = "咦，我是不是在哪儿见过你？\n我记得……好像还把一件要紧的东西\n交给你保管了。\f" + prompt
	_say(app, prompt, func() -> void:
		GameDialogue.show_story_confirmation(app, accept,
			"也好，进了山洞可就回不了头了。\n等你准备好了，再来洛阳找我吧。"))
	return true


## 读通关档和结束挑战共用重建洛阳的南门。保留正确的一层城外返回点。
static func home(state: GameState) -> void:
	state.rift_stage = 0
	state.rift_gate_open = false
	state.place = LUOYANG
	state.x = 175
	state.y = 430
	state.direction = 0
	state.field_tactic_cave_entry_warp_id = -1
	state.returns.clear()
	var ret := GameState.WorldReturn.new()
	ret.place = 0
	ret.x = 229
	ret.y = 157
	ret.direction = 0
	state.returns.append(ret)
	state.world_trail.clear()


static func enter_stage(app, stage: int) -> void:
	var state: GameState = app.state
	if not state.campaign_cleared or stage != state.rift_stage + 1 or stage > 4:
		return
	if stage == 1 and state.place != LUOYANG or stage > 1 and not state.rift_gate_open:
		return
	var change := func() -> void:
		var start := TimeRiftMap.encoded(TimeRiftMap.START[stage])
		state.place = TimeRiftMap.CAVE if stage == 1 else TimeRiftMap.WORLD
		state.rift_stage = stage
		state.rift_gate_open = false
		state.x = start.x
		state.y = start.y
		state.direction = TimeRiftMap.FACING[stage]
		state.field_tactic_cave_entry_warp_id = -1
		state.returns.clear()
		app.starting_house_music = false
		app.reset_world_visuals()
	app.start_scene_transition(change, true)


## 二代城楼周边可走，只有走向正门才接敌。
static func approach(app, x: int, y: int) -> bool:
	var state: GameState = app.state
	if state.rift_stage == 0 or state.rift_gate_open or not state.campaign_cleared \
			or state.place not in [TimeRiftMap.CAVE, TimeRiftMap.WORLD]:
		return false
	var point := TimeRiftMap.cell(x, y)
	var gate: Vector2i = TimeRiftMap.GATES[state.rift_stage]
	if state.rift_stage == 1:
		if point != TimeRiftMap.YUAN_SHU and point != TimeRiftMap.EXIT:
			return false
	elif point != gate:
		return false
	TimeRiftBattle.challenge(app)
	return true


## 入口在迈步前处理，回程落在进门前的空地，避免一出门又换场。
static func is_transfer(state: GameState, x: int, y: int) -> bool:
	var point := TimeRiftMap.cell(x, y)
	var stage := state.rift_stage
	if TimeRiftMap.SITE_NAMES.has(state.place):
		return TimeRiftMap.site_tile(state.place, point) == TimeRiftMap.TRANSFER
	return stage > 0 and not (stage == 1 and point == TimeRiftMap.EXIT) \
			and TimeRiftMap.route_at(stage, point) == TimeRiftMap.TRANSFER


static func transfer(app, x: int, y: int) -> bool:
	var state: GameState = app.state
	if not state.campaign_cleared or state.rift_stage < 2:
		return false
	var point := TimeRiftMap.cell(x, y)
	var target := TimeRiftMap.destination(state.rift_stage, state.place, point)
	if target >= 0:
		if state.place == TimeRiftMap.WORLD and point == TimeRiftMap.GATES[state.rift_stage] and not state.rift_gate_open:
			return false
		var page: Dictionary = TimeRiftMap.sites()[str(target)]
		var entry := TimeRiftMap.encoded(Vector2i(page.spawnX, page.spawnY))
		var enter := func() -> void:
			var ret := GameState.WorldReturn.new()
			ret.place = state.place
			ret.x = state.x
			ret.y = state.y
			ret.direction = (state.direction + 2) % 4
			state.returns.append(ret)
			state.place = int(page.place)
			state.x = entry.x
			state.y = entry.y
			state.direction = 0
			app.reset_world_visuals()
		app.start_scene_transition(enter, true)
		return true
	if not TimeRiftMap.SITE_NAMES.has(state.place) or state.returns.is_empty():
		return false
	# 从屋内出来只退一层。胜后重访沿途关隘也不推进关数。
	if state.rift_gate_open and state.place == TimeRiftMap.destination(
			state.rift_stage, TimeRiftMap.WORLD, TimeRiftMap.GATES[state.rift_stage]):
		enter_stage(app, state.rift_stage + 1)
		return true
	var leave := func() -> void:
		var ret: GameState.WorldReturn = state.returns.pop_back()
		state.place = ret.place
		state.x = ret.x
		state.y = ret.y
		state.direction = ret.direction
		app.reset_world_visuals()
	app.start_scene_transition(leave, true)
	return true


static func land(app) -> void:
	var state: GameState = app.state
	if state.place == TimeRiftMap.CAVE and state.rift_gate_open and TimeRiftMap.cell(state.x, state.y) == TimeRiftMap.EXIT:
		enter_stage(app, 2)


static func return_home(app, victory: bool) -> void:
	var state: GameState = app.state
	if victory:
		state.rift_clears += 1
	else:
		# 战败仍能从洛阳整队。行军物资、已取走的宝箱和出战中用掉的物品按实保留。
		for member in state.party:
			if not state.is_alive(member):
				member.soldiers = maxi(1, member.maximum_soldiers / 4)
				member.zero_soldier_alive = false
		state.clear_map_formation()
		GameMarch.clear_effects(state)
	home(state)
	app.reset_world_visuals()
	app.recalculate_strategy_capacity()
	var message := "时空已经复原。\n四关尽破，后会有期！" if victory else "我把你们送回洛阳了。\n整顿兵马，再来挑战吧。"
	var completed: Callable = app.return_to_world
	if victory:
		message += "\n是否保存本次战果？"
		completed = func() -> void:
			var save := func() -> void: GameRecords.open_save(app, app.return_to_world, app.return_to_world)
			GameDialogue.show_story_confirmation(app, save,
				"好，这次就先不存了。\n离开游戏前，别忘了自己存档。")
	GameTransitions.start_battle_return_transition(app, func() -> void:
		_say(app, message, completed, victory))
