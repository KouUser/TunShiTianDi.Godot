class_name GuanYuHealing
extends RefCounted

## 关羽留守长沙期间的寻医支线。华佗自行赴约，不进队伍或编成所。
const F := CampaignContracts.CampaignFlags
const Action := CampaignContracts.CampaignAction
const Kind := CampaignContracts.CampaignActionKind
const GUAN_YU := 0xA9
const CHANGSHA := 0x65
const HALL := 0x1C
const WULING := 0x62
const LINGLING := 0x63
const HOUSE := 0x1E
const DOCTOR_SLOT := 14
const DOCTOR_SPRITE := 0xDB
const BAG_TILE := Vector2i(440, 424)  # 零陵客栈门前 (444,424) 向西四步。
const HOUSE_SPOTS := [Vector2i(170, 755), Vector2i(171, 757), Vector2i(169, 756), Vector2i(172, 754)]
const HALL_SPOTS := [Vector2i(487, 294), Vector2i(489, 294), Vector2i(490, 294), Vector2i(486, 294), Vector2i(490, 296)]
const CLUE := "武陵城门的军士也中过毒箭。\n听说是华佗救了他，你去问问吧。"
const ADDRESS := "华佗在零陵城西墙外的青瓦屋里。\n从南门往西，沿着城墙外侧往北绕。"
const DIRECTIONS := "从零陵客栈门前往西走四步，\n调查脚下，兴许能找到药囊。"


static func _available(state) -> bool:
	return state.flag(F.story_bit(0x12)) and not state.owns_character(GUAN_YU) \
			and not state.flag(F.GUAN_YU_HEALED)


static func deploy(world, state) -> void:
	if state.place not in [HOUSE, HALL] or world.definitions.has(DOCTOR_SLOT) \
			or not _available(state) or not state.flag(F.GUAN_YU_SEEKS_DOCTOR):
		return
	if state.flag(F.HUA_TUO_INVITED) != (state.place == HALL):
		return
	# 避开猜谜人、关兴、关索和队列。原地读档时可能有人站在首选格。
	var category: int = world.database.place(state.place).category
	var spots := HALL_SPOTS if state.place == HALL else HOUSE_SPOTS
	for cell in spots:
		if not world.occupied(null, state, cell.x, cell.y) and world.database.behavior_at(
				cell.x, cell.y, category, state.map_variants, state.place) < 0x0E:
			world.add_stationary_guest(DOCTOR_SLOT, DOCTOR_SPRITE, cell)
			return


static func can_find_bag(state, x: int, y: int) -> bool:
	return state.place == LINGLING and Vector2i(x, y) == BAG_TILE \
			and state.flag(F.HUA_TUO_LOST_BAG) and not state.flag(F.HUA_TUO_BAG_FOUND) \
			and not state.flag(F.HUA_TUO_INVITED) and _available(state)


static func try_talk(app, npc) -> bool:
	var state: GameState = app.state
	if npc.place != state.place or npc.place not in [HALL, HOUSE, WULING, CHANGSHA] or not _available(state):
		return false
	var accepted := state.flag(F.GUAN_YU_SEEKS_DOCTOR)
	# 首次拜见留给关兴和桂阳的原事件。两封盟书到齐后，旧档可直接回访。
	var visited := state.flag(F.npc_spoken(HALL, 0)) or state.flag(F.place_changed(HALL))
	if npc.place == CHANGSHA and npc.slot == 0 and not accepted and visited:
		app.say("关将军的右臂又渗血了。\n他还在宫里，你们再去劝劝他吧！", -1, app.return_to_world)
	elif npc.place == HALL and npc.slot == 0 and npc.general_id == GUAN_YU and (visited or accepted):
		_visit_guan_yu(app, state)
	elif npc.place == WULING and npc.slot == 0 and accepted and not state.flag(F.HUA_TUO_INVITED):
		state.set_flag(F.HUA_TUO_CLUE, true)
		app.say("这条命是华先生救的！他听说零陵伤兵多，昨日便赶过去了。\n" + ADDRESS, -1, app.return_to_world)
	elif npc.slot == DOCTOR_SLOT and accepted and npc.place == HOUSE and not state.flag(F.HUA_TUO_INVITED):
		_visit_doctor(app, state)
	elif npc.slot == DOCTOR_SLOT and accepted and npc.place == HALL and state.flag(F.HUA_TUO_INVITED):
		_treat(app, state)
	else:
		return false
	return true


static func _visit_guan_yu(app, state: GameState) -> void:
	if not state.flag(F.GUAN_YU_SEEKS_DOCTOR):
		var accept := func() -> void:
			app.return_to_world()
			if app.state == state and _available(state):
				state.set_flag(F.GUAN_YU_SEEKS_DOCTOR, true)
				app.say(CLUE, GUAN_YU, app.return_to_world)
		app.say("守城时右臂中了毒箭。\n箭虽拔了，这几日竟连刀也提不稳了。\n长沙一日不可无守将。可愿替关某寻访神医华佗？",
			GUAN_YU, func() -> void:
				GameDialogue.show_story_confirmation(app, accept,
					"军务要紧，先去忙吧。\n这点箭伤，关某还撑得住。"))
	elif state.flag(F.HUA_TUO_INVITED):
		_treat(app, state)
	elif state.flag(F.HUA_TUO_BAG_FOUND):
		app.say("快把药囊送还华先生吧！\n" + ADDRESS, GUAN_YU, app.return_to_world)
	elif state.flag(F.HUA_TUO_LOST_BAG):
		app.say(DIRECTIONS, GUAN_YU, app.return_to_world)
	else:
		app.say(ADDRESS if state.flag(F.HUA_TUO_CLUE) else CLUE, GUAN_YU, app.return_to_world)


static func _visit_doctor(app, state: GameState) -> void:
	if state.flag(F.HUA_TUO_BAG_FOUND):
		app.say("华佗　药囊找回来了！关将军的伤耽搁不得。\n我先走一步，咱们长沙宫里见。", -1, func() -> void:
			if app.state == state and state.place == HOUSE:
				state.set_flag(F.HUA_TUO_INVITED, true)
				app.world_actors.hide_actor(HOUSE, DOCTOR_SLOT)
			app.return_to_world()
		)
	elif state.flag(F.HUA_TUO_LOST_BAG):
		app.say("华佗　" + DIRECTIONS, -1, app.return_to_world)
	else:
		state.set_flag(F.HUA_TUO_LOST_BAG, true)
		app.say("华佗　关将军中了毒箭？我这就去！\n且慢，方才在街上救人，药囊落下了。\n" + DIRECTIONS.replace("\n", ""),
			-1, app.return_to_world)


static func _line(text: String, speaker := -1) -> CampaignContracts.CampaignAction:
	var line := Action.new(Kind.SHOW_DIALOGUE, -1, 0, text)
	line.dialogue_speaker_id = speaker
	return line


static func _treat(app, state: GameState) -> void:
	var lines := [
		_line("华佗　箭毒已入骨，须刮骨去毒。\n我叫人取绳来，缚住将军的手臂。"),
		_line("何须绳索！取棋盘来。\n咱们下一局，先生只管动手。", GUAN_YU),
		_line("刮骨声起，左右掩面。\n关羽却拈起一枚黑子，笑着落在盘上。"),
		_line("这一着，可又叫我吃了三子！", GUAN_YU),
		_line("华佗　毒已去尽。老夫行医半生，\n今日方见真丈夫！"),
		_line("右臂已能伸屈自如了。\n长沙有我，诸位只管放心出征！", GUAN_YU),
	]
	GameDialogue.run_story_actions_then(app, lines, func() -> void:
		if app.state != state or state.place != HALL or not _available(state) or not state.flag(F.HUA_TUO_INVITED):
			app.return_to_world()
			return
		if not state.give_item(OfficerLoot.QINGNANG_BOOK):
			app.say("行囊已满，腾出空位再来领取吧。", -1, app.return_to_world)
			return
		state.set_flag(F.GUAN_YU_HEALED, true)
		app.say("华佗　多谢将军替我寻回药囊。\n这卷青囊书，留给军中救人吧。\n得到了青囊书！", -1, func() -> void:
			if app.state == state:
				app.world_actors.hide_actor(HALL, DOCTOR_SLOT)
			app.return_to_world()
		)
	)
