class_name CaoCaoTomb
extends RefCounted
## 城东河畔的松林暗道通往曹操陵，入口沿用原有林地。
const CHENGDU := 93
const JIZHOU := 102
# 从冀州出城落点 (269, 93) 向北八步、向东十一步、向南三步。
const ENTRANCE := Vector2i(280, 88)
const COURT := 71
const GALLERY := 72
const CRYPT := 73
const NAMES := {COURT: "曹操陵前殿", GALLERY: "曹操陵回廊", CRYPT: "曹操陵内室"}
const AREA := Rect2i(32, 825, 80, 60)
const EXIT := Vector2i(40, 53)
const THRONE := Vector2i(32, 32)
const ALTAR := Vector2i(40, 44)
# 与岩壁相同的阻挡行为。分开上下两格，供原图抠像和实时投影共用。
const STATUE_TOP := 0xa1
const STATUE_BASE := 0xa2
const PILLAR_TOP := 0xa3
const PILLAR_BASE := 0xa4
const LAMP_STAND := 0xa5
const RED_LAMP := 0xb2
const BLUE_LAMP := 0xb3
const FLOOR_INLAY := 0xb4 # 内室龙纹砖不参与立体投影。
const ALTAR_BLOCK := 0xb5
const CAO := 112
const YITIAN_SWORD := 0x139
const BATTLE_ID := -7
const GUARDS := [CAO, 121, 123, 151, 211] # 曹操、典韦、夏侯渊、郭嘉、荀攸
const POSTS := [THRONE, Vector2i(29, 37), Vector2i(35, 37), Vector2i(29, 33), Vector2i(35, 33)]
const VOICES := [
	"", "宛城那一夜，某守的是辕门。\n今日，便为主公守这最后一道门。",
	"定军山上折了将旗，某的弓弦可还未断！",
	"生前未能随主公南下。\n这一回，奉孝可不会缺席了。",
	"世人只知十二奇策，不知其中细节。\n今日一战，足下便可亲自领教。",
]
const FLAGS := CampaignContracts.CampaignFlags
# 回廊中轴通向内室，东西两侧各有一间耳室。
const MAIN_GATE := Vector2i(40, 4)
const WEST_GATE := Vector2i(21, 4)
const EAST_GATE := Vector2i(57, 4)
const WEST_ROOM := Vector2i(7, 55)
const EAST_ROOM := Vector2i(71, 55)
const STAIRS := {
	COURT: {Vector2i(14, 55): [GALLERY, Vector2i(22, 55)]},
	GALLERY: {
		Vector2i(22, 55): [COURT, Vector2i(14, 55)], MAIN_GATE: [CRYPT, Vector2i(43, 8)],
		WEST_GATE: [GALLERY, WEST_ROOM], WEST_ROOM: [GALLERY, WEST_GATE],
		EAST_GATE: [GALLERY, EAST_ROOM], EAST_ROOM: [GALLERY, EAST_GATE],
	},
	CRYPT: {Vector2i(43, 8): [GALLERY, MAIN_GATE]},
}
# 兵书在两块龙纹砖之间，与曹操隔一格。各层的宝箱顺序对应存档里的开箱位。
const CHESTS := {
	COURT: [Vector3i(20, 10, 0x34), Vector3i(18, 43, 0x30), Vector3i(56, 43, 0x34)],
	GALLERY: [Vector3i(7, 51, 0x30), Vector3i(71, 51, 0x34)],
	CRYPT: [Vector3i(61, 4, 0x34), Vector3i(32, 30, OfficerLoot.MENGDE_BOOK)],
}


static func contains(place: int) -> bool:
	return place >= COURT and place <= CRYPT


static func cell(local: Vector2i) -> Vector2i:
	var point := AREA.position + local
	return Vector2i(point.x, ViewportRules.continuous_tile_y_to_encoded_tile_y(point.y))


static func open(state: GameState) -> bool:
	# 关张离队时先置剧情位，成都传完曹操病逝等急报后才切换城内对白。
	return state.campaign_cleared or (state.flag(FLAGS.story_bit(0x12)) and state.flag(FLAGS.place_changed(CHENGDU)))


static func clue(state: GameState) -> String:
	if state.flag(FLAGS.CAO_CAO_JOINED):
		return "冀州老家捎来口信，说夜里城东松林中\n传来一阵马蹄声。天亮一看，\n雪地上竟没留下半个蹄印。"
	return "曹操果真病故了……将军可听过七十二疑冢？\n" \
			+ "我家世代盗墓，我爹当年就是曹操的摸金校尉。\n" \
			+ "我问他真陵在哪儿，他只教我记住这几步。\f" \
			+ "出了冀州城，从城门往北走八步，\n再往东走十一步，往南走三步。\n" \
			+ "河边松林尽头那块封门石，就是我爹亲手埋的。"


static func read_altar(app) -> bool:
	if app.state.place != COURT:
		return false
	var facing = app.facing_tile()
	if app.database.block_at(facing[0], facing[1], 2, null, COURT) != ALTAR_BLOCK:
		return false
	app.say("魏王祭台上刻着几行小字。\n回廊正北，石阶通往内室。\n东西两侧，各有一间耳室。", -1, app.return_to_world)
	return true


static func try_enter(app) -> bool:
	var state: GameState = app.state
	if state.place != 0 or Vector2i(state.x, state.y) != ENTRANCE or not open(state):
		return false
	var enter := func() -> void:
		state.field_tactic_cave_entry_warp_id = -1
		state.returns.clear()
		state.place = COURT
		var start := cell(EXIT + Vector2i.UP)
		state.x = start.x
		state.y = start.y
		state.direction = 0
		app.starting_house_music = false
		app.reset_world_visuals()
	app.start_scene_transition(enter, true)
	return true


static func surface_exit() -> RomData.RomWarp:
	# 林尾三面是山水，正常出陵和缩地计都朝北回到来路。
	return _warp(0, ENTRANCE, false)


static func stair(place: int, x: int, y: int) -> RomData.RomWarp:
	var local := Vector2i(x, ViewportRules.encoded_tile_y_to_continuous_tile_y(y)) - AREA.position
	if place == COURT and local == EXIT:
		return surface_exit()
	var link: Array = STAIRS[place].get(local, [])
	if link.is_empty():
		return null
	return _warp(link[0], cell(link[1]), link[0] < place or local in [WEST_ROOM, EAST_ROOM])


static func _warp(place: int, point: Vector2i, down: bool) -> RomData.RomWarp:
	var warp := RomData.RomWarp.new()
	warp.place = place
	warp.destination_x = point.x
	warp.destination_y = point.y
	# 队伍在楼梯口收拢，穿过窄廊时不把后两人摆进墙里。
	warp.raw = [0, 0, 0, 0, 0x80 | (0x20 if down else 0)]
	return warp


static func deploy(world, state: GameState) -> void:
	if state.place == CRYPT and not state.flag(FLAGS.CAO_CAO_JOINED):
		for i in GUARDS.size():
			world.add_stationary_guest(i, GUARDS[i], cell(POSTS[i]))


static func try_talk(app, npc) -> bool:
	var state: GameState = app.state
	if state.place != CRYPT or npc.place != CRYPT or state.flag(FLAGS.CAO_CAO_JOINED):
		return false
	var index := GUARDS.find(npc.general_id)
	if index < 0 or npc.slot != index:
		return false
	app.talking_npc_local_x = null
	if index > 0:
		app.say(VOICES[index], npc.general_id, app.return_to_world)
		app.dialogue.speaker_name = app.database.character(npc.general_id).name + "之魂"
		return true
	if not state.can_accept_recruit(CAO):
		app.say("军中与编成所都已满员。\n先腾出一席，再来见孤。", CAO, app.return_to_world)
		return true
	var challenge := func() -> void:
		if app.battle == null and state.place == CRYPT and not state.flag(FLAGS.CAO_CAO_JOINED):
			GameBattle.begin_battle(app, army(app.database, state.level), BATTLE_ID)
	app.say("何人擅入孤的陵寝，扰孤长眠？\n典韦、妙才！随孤再战一场！", CAO, challenge)
	app.dialogue.speaker_name = "曹操之魂"
	return true


static func army(database: RomDatabase, party_level: int) -> Array:
	var enemies := []
	for id: int in GUARDS:
		var unit = BattleLoadout.from_character(database, id, 1, true, party_level + 10)
		var source = database.character(id)
		unit.max_soldiers = maxi(unit.max_soldiers, NostalgicOfficer.army_cap(source, maxi(1, party_level - 3)))
		unit.max_soldiers += BattleLoadout.reinforcements(unit.level, unit.max_soldiers) / 10
		unit.soldiers = unit.max_soldiers
		unit.troop_scale = NostalgicOfficer.party_scale(party_level)
		if id == 151:  # 郭嘉以伤害计应对八卦阵。
			unit.accessory = OfficerLoot.WHITE_FEATHER_FAN
		BattleLoadout.equip_enemy(database, unit, 17, 18 if id in [CAO, 151, 211] else 15)
		if id == CAO:
			unit.weapon = YITIAN_SWORD
			BattleLoadout.apply_equipment(database, unit)
		unit.can_reappear_in_field = false
		unit.is_spirit = true
		enemies.append(unit)
	return enemies


static func victory(app) -> void:
	var state: GameState = app.state
	var joined := state.recruit(CAO, app.database)
	var message := "军中已无空位。腾出一席，再来见孤。"
	if joined[0]:
		state.set_flag(FLAGS.CAO_CAO_JOINED, true)
		for i in GUARDS.size():
			app.world_actors.hide_actor(CRYPT, i)
		app.recalculate_strategy_capacity()
		message = "痛快！孤这一缕英魂，便随你再看一回天下！\n"
		message += "队伍已满，曹操前往编成所。" if joined[1] else "曹操加入了我军。"
	app.battle = null
	app.battle_controller = null
	app.battle_menu_active = false
	app.battle_id = -1
	app.speaker_id = -1
	app.talking_npc_local_x = null
	GameTransitions.start_battle_return_transition(app, func() -> void:
		app.say(message, CAO, app.return_to_world)
		app.dialogue.speaker_name = "曹操之魂")
