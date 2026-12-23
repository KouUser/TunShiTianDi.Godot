extends SceneTree

## Godot --headless --fixed-fps 60 --path . -s res://tests/smoke/campaign_progress_smoke.gd
## 从剧情节点起跑。A 键经输入映射，选否直接调用菜单。战斗跳过常规回合，验证剧情和结算。
const F = CampaignContracts.CampaignFlags
const K = CampaignContracts.CampaignActionKind
const FULL_BAG := [0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x30, 0x31, 0x32]
var app
var db: RomDatabase
var state: GameState
var checks := 0
var failures := 0
var fights: Array = []
var store: RecordStore


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label, " place=%02X mode=%d " % [state.place, app.mode], state.formation, " reserve=", state.reserve)


func fresh() -> void:
	state = GameState.new_game()
	state.gold = 60000
	state.legacy_search_migrated = true
	NativeSmokeDriver.validation_use_fixture_state(app, state)


func enter(place: int, x := 0, y := 0, parent := 0) -> void:
	state.returns.back().place = parent
	NativeSmokeDriver.validation_fixture_scene(app, x, y, place, 0, false)


func reload_record() -> void:
	var saved := store.try_save(state, 1)
	var loaded := store.try_load(1)
	check(saved[0] and loaded[0] and loaded[1].validate(), "剧情存读档")
	if saved[0] and loaded[0]:
		state = loaded[1]
		NativeSmokeDriver.validation_use_fixture_state(app, state)


func fill_party() -> void:
	for id in [0x20, 0x21, 0x22, 0x23, 0x24, 0x25]:
		if state.party.size() == 7:
			break
		state.recruit(id, db)
	check(state.party.size() == 7 and state.validate(), "七人满编")


func fill_bags() -> void:
	for member in state.party:
		for item in FULL_BAG:
			if member.inventory.size() >= 8:
				break
			if not member.inventory.has(item):
				member.add_item(item)
		check(member.inventory.size() == 8, "满八格")


func count_item(id: int) -> int:
	var count: int = state.equipment_bag.count(id)
	for slot in 7:
		var bag := state.physical_inventory(slot)
		if bag:
			count += bag.quantity(id)
	return count


## 在一帧里多次采样真实动作，加快对话和等待计时，不需要窗口。
func tick(held: bool, frames := 1) -> void:
	if held:
		Input.action_press("fc_confirm")
	else:
		Input.action_release("fc_confirm")
	for i in frames:
		app.update()


func face(slot: int) -> bool:
	var actor = app.world_actors.get_actor(state.place, slot)
	if actor == null or not actor.visible:
		return false
	for direction in [0, 1, 3, 2]:
		var x = actor.x - WorldNavigation.DELTA_X[direction]
		var y = WorldNavigation.neighbor_y(actor.y, (direction + 2) % 4)
		if not app.navigation.can_enter(state, x, y):
			continue
		state.x = x
		state.y = y
		state.direction = direction
		app.party_trail.reset(state, false)
		app.visual_x = x * 16
		app.visual_y = ViewportRules.tile_y_to_pixel_y(y)
		var target = app.resolve_field_interaction()[3]
		if target != null and target.slot == slot:
			return true
	return false


func settle(answer := 0, answer_count := 1) -> void:
	for i in 4200:
		if app.mode == ScreenMode.WORLD and app.field_talk_phase == 0:
			tick(false)
			check(app.unhandled_callbacks.is_empty() and app.story_queue.is_empty(), "对话返回地图，无残留回调")
			return
		if app.mode == ScreenMode.BATTLE:
			break
		if app.mode == ScreenMode.MENU and answer > 0 and answer_count > 0:
			app.menu.entries[answer].selected.call()
			answer_count -= 1
		if app.kong_ming_phase in [GameKongMing.KongMingPhase.ENTRY_SAMPLE, GameKongMing.KongMingPhase.WAITING]:
			tick(false)
		else:
			tick(i % 6 < 3)
	tick(false)
	check(false, "无法回到地图 dialogue=%s" % [app.dialogue.current if app.dialogue else "-"])


func press_a(answer := 0, hold := 1) -> bool:
	tick(false)
	tick(true, hold)
	var triggered: bool = app.mode != ScreenMode.WORLD
	tick(false)
	settle(answer)
	return triggered


func talk(slot: int, answer := 0) -> void:
	var label := "%02X/%d" % [state.place, slot]
	check(face(slot) and press_a(answer), "A 对话 " + label)


func inspect_actions(actions: Array, label: String) -> void:
	for action in actions:
		check(action.kind != K.UNHANDLED, label + " 未处理事件")
		if action.kind == K.SHOW_DIALOGUE and action.id >= 0:
			check(db.dialogue(action.id) != null, label + " 找不到对白 %03X" % action.id)
		elif action.kind == K.TRY_JOIN_PARTY:
			check(db.character(action.id) != null and not db.character(action.id).npc_template, label + " 招募对象")
		elif action.kind in [K.GIVE_ITEM, K.TRY_GIVE_ITEM]:
			check(db.item(action.id) != null, label + " 奖励物品")
		elif action.kind == K.START_BATTLE:
			check(action.id >= 0 and action.id < db.data.battles.size(), label + " 战斗编号")


func audit_tables() -> void:
	var addresses := {}
	var deployments := {}
	var calls := 0
	var candidate = null
	for npc in db.data.npcs:
		if npc.place == 7 and npc.slot == 0:
			candidate = npc
		var key := "%02X/%d" % [npc.place, npc.slot]
		check(not deployments.has(key), key + " 重复部署位")
		deployments[key] = true
		check(db.character(npc.general_id) != null and db.place(npc.place) != null, key + " 缺少 NPC 或地图")
		for changed in [false, true]:
			var sample := GameState.new_game()
			sample.place = npc.place
			sample.set_flag(F.place_changed(npc.place), changed)
			var rt := CampaignRuntime.new(db)
			var row := rt.get_npc_deployment_dialogue(npc, sample)
			for repeat in 2:
				var actions := rt.get_deployed_npc_interaction(npc, sample, row[0], row[1])
				inspect_actions(actions, key)
				sample.set_flag(F.npc_spoken(npc.place, npc.slot), true)
	for place in db.data.places:
		var sample := GameState.new_game()
		sample.place = place.id
		var rt := CampaignRuntime.new(db)
		inspect_actions(rt.on_scene_entered(place.id, sample), "进入 %02X" % place.id)
	for battle in db.data.battles:
		var rt := CampaignRuntime.new(db)
		var sample := GameState.new_game()
		var victory := rt.on_battle_won(battle.id, sample)
		inspect_actions(victory, "战后 %02X" % battle.id)
		for action in victory:
			if action.kind == K.SET_FLAG:
				sample.set_flag(action.id, action.value != 0)
		check(not SiegeRules.can_trigger_battle(sample, battle.id), "战后据点仍开放 %02X" % battle.id)
	for dialogue in db.data.dialogues:
		for callback in dialogue.callbacks:
			calls += 1
			var address: int = callback.address
			if addresses.has(address):
				continue
			addresses[address] = true
			var rt := CampaignRuntime.new(db)
			var sample := GameState.new_game()
			if address == 0x9CE9:
				rt.active_npc = candidate
			if address == 0xAD55:
				sample.set_flag(F.story_bit(0x10), true)
			inspect_actions(rt.resolve_callback(address, sample), "事件 %04X" % address)
	print("AUDIT places=", db.data.places.size(), " npc=", deployments.size(), " battles=", db.data.battles.size(),
		" dialogues=", db.data.dialogues.size(), " calls=", calls, " addresses=", addresses.size())


func test_gifts() -> void:
	fresh()
	enter(0x7F)
	var food := state.food
	talk(1)
	for i in 4:
		press_a(0, 120 if i == 0 else 1)
	check(state.gold == 60200 and state.food == food + 1000, "原地连按和长按 A 只领一次初始钱粮")
	talk(3)
	for i in 3:
		press_a()
	check(state.formation.count(0x0A) == 1 and state.formation.count(0x0B) == 1, "宋仁宋勇各一人")
	for row in [[0x6B, 0, 0x1A], [0x10, 0, 0x1B], [0x6A, 7, 0x18], [0x68, 0, 0x22]]:
		fresh()
		fill_party()
		fill_bags()
		var item: int = row[2]
		var label: String = db.item(item).name
		if item == 0x22:
			state.set_flag(F.place_changed(0x68), true)
			state.map_variants[0x28] = 1
		enter(row[0])
		talk(row[1])
		check(count_item(item) == 0 and state.gold == 60000, label + " 满包不扣款")
		state.party[0].take_entry(0)
		press_a()
		check(count_item(item) == 1, label + " 腾格原地重试")
		for i in 3:
			press_a()
		reload_record()
		enter(row[0])
		if face(row[1]):
			press_a()
		check(count_item(item) == 1 and state.gold == (56000 if item == 0x18 else 60000), label + " 连按重进读档不重复")
	print("GIFTS failures=", failures)

func test_search_and_departure() -> void:
	for row in [[0x29, 202, 538, 0x1D], [0x2A, 471, 562, 0x23], [0x30, 18, 731, 0x1F],
			[0x5C, 324, 451, 0x1E], [0, 284, 173, 0x21]]:
		fresh()
		fill_party()
		fill_bags()
		var item: int = row[3]
		var label: String = db.item(item).name
		enter(row[0], row[1], row[2])
		check(press_a(1) and count_item(item) == 0, label + " 满包拒绝替换")
		reload_record()
		state.party[0].take_entry(0)
		check(press_a() and count_item(item) == 1, label + " 读档腾格能重取")
		for i in 3:
			press_a()
		check(count_item(item) == 1, label + " 连按只获得一份")
	for row in [[0x18, 0x68, 316, 21], [0x1B, 0x17, 23, 518], [0x22, 0x28, 135, 521], [0x23, 0x22, 76, 418]]:
		fresh()
		var item: int = row[0]
		var label: String = db.item(item).name
		state.member(0xA8).add_item(0x28)
		state.member(0xA8).add_item(item)
		state.detach_story_member(0xA8)
		reload_record()
		enter(row[1], row[2], row[3])
		check(press_a() and count_item(item) == 0 and count_item(0x28) == 1, label + " 离队后仍能按 A 精确消费")
		for i in 3:
			press_a()
		match item:
			0x18:
				check(state.map_variants[0x28] == 1, "银钥匙开门只一次")
			0x1B:
				check(state.map_variants[5] == 1, "火药只爆破一次")
			0x22:
				check(state.formation.count(0xD7) == 1 and not app.world_actors.get_actor(0x28, 0).visible, "只收一次赵云")
			0x23:
				check(count_item(0x19) == 1 and state.flag(CampaignKeyEvents.gold_cache_flag()), "金钥匙只换一把七星刀")
	print("SEARCH failures=", failures)


func _sishui_step(direction: int) -> bool:
	tick(false, 3)
	if not app.move_direction(direction):
		return false
	for frame in 240:
		tick(false)
		if app.mode == ScreenMode.WORLD and not app.moving:
			return true
	return false


func test_sishui_sun_ce() -> void:
	for direction in [2, 0]:
		fresh()
		state.story_phase = 2
		var side := "汜水关北口" if direction == 2 else "汜水关南口"
		WorldTransitionRules.travel_to_city(state, 292, 171 if direction == 2 else 173)
		NativeSmokeDriver.validation_fixture_scene(app, state.x, state.y, 0, direction, true)
		# 从大地图进关后直走三步，不用 face() 把队伍传送到 NPC 身边。
		for step in 4:
			check(_sishui_step(direction), side + "走到关前")
		state.direction = (direction + 2) % 4
		reload_record()
		check(not app.move_direction(direction), side + "转身读档后孙策仍在来路一侧")
		var target = app.resolve_field_interaction()[3]
		check(target != null and target.general_id == 0x56 and npc_reply(0).id == 0x12D, side + "孙策断粮对白")
		check(press_a() and state.flag(F.place_exited(WorldTransitionRules.SI_SHUI_CAMP)), side + "孙策对话退场")
		check(not press_a(), side + "再次按 A 不重复触发")
		reload_record()
		for step in 3:
			check(_sishui_step(direction), side + "退场后通行")
		check(SiegeRules.find_triggered_battle_dir(state, db, direction) == 6, side + "前方仍是华雄战")


func test_luoyang_seal() -> void:
	var seal := OfficerLoot.FAQIU_SEAL
	fresh()
	check(not GameSearch.has_search_tile(app, 479, 235, true), "洛阳以外的同坐标没有发丘印")
	fill_bags()
	enter(0x71, 479, 234)
	state.direction = 2
	check(app.navigation.can_enter(state, 479, 235) and not GameSearch.has_search_tile(app, 479, 235, false),
			"两池之间可走，没有可见宝箱")
	check(not press_a() and count_item(seal) == 0, "不能隔一格取得发丘印")
	enter(0x71, 479, 235)
	tick(false)
	tick(true)
	check(app.search_dialogue_ids == [0x002] and app.dialogue != null
			and app.dialogue.current == "刘备环顾四周。" and not state.flag(F.FAQIU_SEAL_FOUND)
			and count_item(seal) == 0, "调查发丘印先显示领队环顾四周，尚未入包")
	tick(true, 16)
	tick(false)
	settle()
	check(app.search_dialogue_ids == [0x002, 0x007], "发丘印沿用隐藏物品的调查和发现对白")
	check(state.flag(F.FAQIU_SEAL_FOUND) and state.equipment_bag.count(seal) == 1,
			"道具满包时发丘印直接进装备袋")
	for i in 3:
		press_a()
	reload_record()
	enter(0x71, 479, 235)
	check(not press_a() and count_item(seal) == 1 and not GameSearch.has_search_tile(app, 479, 235, true),
			"连按、重进和读档后不重复获得发丘印")

	fresh()
	enter(0x71, 464, 237)
	talk(7)
	talk(4)
	check(db.dialogue(0x0F7).text.contains("发丘中郎将") and db.dialogue(0x0F4).text.contains("两池之间")
			and count_item(seal) == 0 and not state.flag(F.FAQIU_SEAL_FOUND), "洛阳两人只提供线索")
	state.give_item(seal)
	state.set_flag(F.place_changed(0x71), true)
	enter(0x71, 479, 235)
	check(press_a() and state.equipment_bag.count(seal) == 2, "洛阳对白切换和贾诩掉落不影响隐藏搜索")
	print("LUOYANG_SEAL failures=", failures)


func test_shui_jing_book() -> void:
	var book := OfficerLoot.DUNJIA_BOOK
	for id in [0xD5, 0x9D]:
		fresh()
		state.recruit(id, db)
		enter(0x0E, 487, 18)
		talk(0)
		check(not state.flag(F.DUNJIA_CLUE) and not GameSearch.has_search_tile(app, 489, 18, true),
				"只有一位贤士时沿用原剧情")

	fresh()
	state.recruit(0xD5, db)
	state.recruit(0x9D, db)
	state.member(0xA8).add_item(0x1A)
	state.set_flag(F.place_changed(0x0E), true)
	enter(0x0E, 487, 23)
	talk(1)
	talk(0)
	check(state.flag(F.DUNJIA_CLUE) and count_item(0x1A) == 0, "二贤在队时取得线索并交还介绍信")

	fresh()
	fill_party()
	state.recruit(0x9D, db)
	state.recruit(0xD5, db)
	fill_bags()
	state.give_item(book)
	reload_record()
	check(state.is_in_reserve(0xD5) and state.is_in_reserve(0x9D), "二贤都在编成所")
	enter(0x0E, 487, 23)
	check(press_a() and state.flag(CampaignRuntime.GUARD_MOVED_FLAG)
			and app.world_actors.get_actor(0x0E, 1).x != 487, "错过介绍信时书童也会让路")
	check(app.navigation.can_enter(state, 489, 18) and not GameSearch.has_search_tile(app, 489, 18, true),
			"回访前青瓮左边可站立但不能提前得到天书")
	talk(0)
	talk(0)
	check(state.flag(F.DUNJIA_CLUE) and not state.flag(F.DUNJIA_FOUND) and count_item(book) == 1,
			"重复回访只给线索，已有掉落不影响寻书")
	reload_record()
	enter(0x0E, 489, 18)
	check(not GameSearch.has_search_tile(app, 490, 18, true) and not GameSearch.has_search_tile(app, 489, 18, false),
			"只可在青瓮左侧脚下调查")
	check(press_a() and state.flag(F.DUNJIA_FOUND) and state.equipment_bag.count(book) == 2,
			"读档后满背包调查，额外一卷直接进装备袋")
	check(app.search_dialogue_ids == [0x002, 0x007], "遁甲天书沿用隐藏物品的调查和发现对白")
	reload_record()
	talk(0)
	enter(0x0E, 489, 18)
	press_a()
	check(count_item(book) == 2 and not GameSearch.has_search_tile(app, 489, 18, true),
			"领取后存读档、再对话和调查都不能重复获得")
	print("SHUI_JING failures=", failures)


func test_materials() -> void:
	fresh()
	state.member(0xA8).add_item(0x1D)
	state.detach_story_member(0xA8)
	enter(0x31)
	talk(0)
	check(count_item(0x1D) == 0 and state.flag(0x673108), "铁匠能接收离队武将身上的铁")
	press_a()
	check(not state.flag(F.story_bit(0x1A)), "铁匠不可提前完成")
	state.set_flag(SiegeRules.ownership_flag(0x27), true)
	enter(0, 134, 274)
	check(WorldTransitionRules.try_apply(state, db, 0x0E) and state.place == 0x31, "重走铁匠铺入口")
	app.reset_world_visuals()
	talk(0)
	check(state.flag(F.story_bit(0x1A)), "攻城重返铁匠后推进剧情")
	for first in [0x1E, 0x1F]:
		fresh()
		state.give_item(first)
		enter(0x5C)
		talk(2)
		press_a(1)
		check(count_item(first) == 1 and not state.flag(F.story_bit(0x16)), "只有一种材料时不收料 %02X" % first)
		state.detach_story_member(0xA8)
		state.give_item(0x3D - first)
		reload_record()
		talk(2)
		check(count_item(0x1E) + count_item(0x1F) == 0 and state.flag(F.story_bit(0x16)), "两种材料同时交付")
		check(state.map_variants[3] == 1 and state.flag(F.place_changed(0x5C)), "水计演出只触发一次")
		press_a()
		enter(0x5C)
		talk(2)
		check(state.map_variants[3] == 1, "再次对话不重复水计")
	fresh()
	state.set_flag(ChestMapRules.hidden_flag_key(ChestMapRules.find_hidden_at(324, 451).slot), true)
	state.give_item(0x1F)
	enter(0x5C)
	talk(2)
	check(state.map_variants[3] == 1 and count_item(0x1F) == 0, "旧档已交树枝补交硝石")
	print("MATERIALS failures=", failures)


func test_full_story() -> void:
	fresh()
	state.detach_story_member(0xA8)
	state.story_phase = 5
	state.chapter = 4
	for bit in [4, 5, 0x0D, 0x0E]:
		state.set_flag(F.story_bit(bit), true)
	state.set_flag(0x607E64, true)
	state.set_flag(0x607F64, true)
	state.set_flag(F.TAO_QIAN_SUCCESSION, true)
	fill_party()
	enter(0x1D, 0, 0, 0x64)
	talk(0)
	check(not state.flag(F.story_bit(0x11)), "未找到徐庶不可提前读信")
	enter(0x17)
	talk(0, 1)
	check(not state.flag(F.story_bit(0x1C)) and not state.owns_character(0xD6), "拒绝徐庶不锁剧情")
	enter(0x17)
	check(face(0), "拒绝后重新进洞徐庶仍在")
	state.set_flag(F.story_bit(0x1C), true)
	reload_record()
	talk(0)
	press_a()
	check(state.reserve.count(0xD6) == 1 and state.flag(F.story_bit(0x1C)), "旧档恢复徐庶，满编仅收一次")
	enter(0x69, 423, 245)
	check(not app.navigation.can_enter(state, 423, 244) and npc_reply(6).id == 0x16F,
			"徐庶到场仍须先向姑娘借道")
	talk(6)
	check(state.flag(F.story_bit(8)) and npc_reply(2).id < 0 and npc_reply(6).id < 0,
			"编成所徐庶过桥，姑娘和村民当场改口")
	reload_record()
	check(app.navigation.can_enter(state, 423, 244), "渤海桥口读档后仍可通行")
	enter(0x1D, 0, 0, 0x64)
	talk(0)
	press_a()
	check(state.story_phase == 6 and state.flag(F.story_bit(0x11)) and not state.owns_character(0xD6), "编成所徐庶读信离队")
	enter(0x69, 423, 245)
	Input.action_press("move_up")
	for i in 60:
		tick(false)
		if state.y <= 243:
			break
	Input.action_release("move_up")
	tick(false, 16)
	check(state.y == 243 and npc_reply(6).id < 0, "徐庶离队后重返渤海，可从南侧走过桥口")
	enter(0x17)
	check(not face(0), "离队后不可重收徐庶")
	enter(0x64)
	talk(6)
	check(state.general_state(0xD6, db.character(0xD6)) == 0, "徐庶临别推荐孔明")
	enter(0x19)
	talk(0)
	press_a()
	check(state.flag(F.story_bit(7)) and not state.flag(F.story_bit(0x10)), "一顾连按不跳关")
	enter(0x1B)
	talk(0)
	check(state.flag(F.story_bit(0x0F)), "崔州平指路")
	enter(0x19)
	talk(0)
	check(CampaignRuntime.pending_court(state) == 0x6A, "二顾迁往南阳")
	enter(0x1D, 0, 0, 0x64)
	enter(0x0C, 0, 0, 0x6A)
	talk(0)
	check(state.flag(F.place_changed(0x19)), "南阳得知孔明归来")
	enter(0x19)
	talk(0)
	talk(1, 1)
	check(state.flag(F.story_bit(0x10)) and not state.owns_character(0xD5), "三顾静候孔明")
	enter(0x1D, 0, 0, 0x64)
	talk(7)
	press_a()
	reload_record()
	check(state.reserve.count(0xD5) == 1 and state.flag(F.story_bit(0x1E)) and not face(7), "满编孔明只收一次")
	state.set_flag(0x607E64, false)
	state.set_flag(0x607F64, false)
	state.set_flag(0x607E5D, true)
	state.set_flag(0x607F5D, true)
	state.set_flag(F.story_bit(0x1A), true)
	enter(0x24, 0, 0, 0x5D)
	check(not CaoCaoTomb.open(state), "成都急报前曹操陵未开放")
	talk(0)
	check(state.flag(F.story_bit(0x12)) and state.formation.count(0xD5) == 1 and not state.is_in_reserve(0xD5)
		and not state.owns_character(0xA9) and not state.owns_character(0xAA) and state.validate(), "关张离队，孔明从编成所自动归队")
	reload_record()
	check(state.party.size() == 6 and state.has_character(0xD5), "关张离队后读档")
	check(CaoCaoTomb.open(state), "成都急报后读档保留曹操陵线索")
	fixed_win(0x28)
	fixed_win(0x29)
	enter(0x24, 0, 0, 0x5D)
	talk(0)
	press_a()
	press_a()
	check(state.map_variants[8] == 1 and state.story_phase == 7, "盟书齐全后入蜀，原地按 A 不重复切图")
	print("FULL STORY failures=", failures)

func fixed_win(id: int) -> void:
	NativeSmokeDriver.validation_fixed_victory(app, id)
	settle()
	check(SiegeRules.is_owned(state, id) and not SiegeRules.can_trigger_battle(state, id), "胜利后关闭据点 %02X" % id)


func test_yuan_shu() -> void:
	# 先测伏诛，再读放走的档，确保同一份战斗表和对白不会被上一次选择改写。
	for refusals in [4, 0, 3]:
		var executed: bool = refusals == 4
		var label := "南阳拒绝%d次 " % refusals
		fresh()
		state.detach_story_member(0xA8)
		# 袁绍拦路必须实际扛过奇袭。各分支使用同一支有防具的队伍和相同的战斗种子。
		state.random_seed = 19890519
		state.level = 45
		state.experience = Progression.next_level_experience(44)
		for member in state.party:
			member.soldiers = 10000
			member.maximum_soldiers = 10000
			member.armor = 0x60
			member.helmet = 0x6C
			member.shield = 0x135
		NativeSmokeDriver.validation_fixed_victory(app, 0x13)
		settle(1, refusals)
		reload_record()
		check(state.flag(F.YUAN_SHU_EXECUTED) == executed and CampaignRuntime.pending_court(state) == 0x6A,
				label + "读档保留处置结果和迁都")
		enter(0x6A)
		check(app.world_actors.get_actor(0x6A, 6).visible == (not executed), label + "南阳目击者")
		var notice = db.dialogue(app.world_actors.deployed_dialogues[5])
		var warning: String = app.format_rom_text(notice, GameDialogue.create_rom_dialogue_context(app, notice.id))
		check(warning.contains("报仇" if executed else "投奔"), label + "南阳军情")
		enter(0x12)
		check(app.world_actors.deployed_dialogues[0] == (0x16B if executed else 0x16A), label + "村民传闻")
		enter(0x69)
		check(app.world_actors.deployed_dialogues[5] == (0x16D if executed else 0x16C), label + "渤海传闻")
		for id in [0x48, 0x1A]:
			var record = db.data.battles[id]
			enter(0, record.x, record.y + 1)
			GameBattle.start_fixed_battle(app, id)
			for i in 300:
				tick(false)
				if app.battle_controller != null and app.battle_controller.reference_dialogue_id >= 0:
					break
			var controller = app.battle_controller
			if controller == null:
				check(false, label + "未进入战斗 %02X" % id)
				return
			if id == 0x48:
				check(controller.presentation.speaker_id == 0x26 and controller.presentation.message.contains(
						"报仇" if executed else "袁术"), label + "袁绍拦路")
			else:
				var ids: Array = app.battle.enemies.map(func(enemy): return enemy.id)
				check(ids == ([0x26, 0x2F, 0x30, 0xC4] if executed else [0x26, 0x1B, 0x2F, 0x30, 0xC4]),
						label + "冀州守军")
				check(controller.reference_dialogue_id == (0x26D if executed else 0x26E)
						and controller.presentation.speaker_id == (0x26 if executed else 0x1B), label + "冀州叫阵和头像")
			finish_fights(label + "%02X" % id)
			check(SiegeRules.is_owned(state, id), label + "据点结算 %02X" % id)
		check(state.flag(F.story_bit(4)), label + "平定冀州")
	print("YUAN SHU failures=", failures)


func npc_reply(slot: int) -> CampaignContracts.CampaignAction:
	var actor = app.world_actors.get_actor(state.place, slot)
	var actions = app.world_actors.interaction(app.world_actors.definition(actor), state)
	for action in actions:
		if action.kind == K.SHOW_DIALOGUE:
			return action
	return null


func test_story_followups() -> void:
	fresh()
	state.story_phase = 4
	enter(0x0D)
	check(npc_reply(2).id == 0x15C and npc_reply(3).id == 0x2A5, "营救前两位酒客都在求救")
	state.set_flag(F.map_variant(0x0D), true)
	enter(0x68)
	talk(0)
	reload_record()
	enter(0x0D)
	check(count_item(0x22) == 1 and npc_reply(2).id == 0x147 and npc_reply(3).id == 0x2A6,
			"赵云妹妹交信后，酒客不再说她被抓")
	fresh()
	state.story_phase = 5
	enter(0x63)
	check(npc_reply(1).id == 0x305, "零陵初访保留出兵线索")
	talk(1)
	check(state.flag(0x639D98), "初访开启庞统伏兵")
	fixed_win(0x4B)
	reload_record()
	enter(0x63)
	check(state.has_character(0x9D) and str(npc_reply(1).text).contains("庞统大人已投"), "庞统加入后零陵村民改口")
	talk(1)
	check(not state.flag(0x639D98), "零陵回访不再触发庞统伏兵")


func test_xuzhou_succession(route: int) -> void:
	fresh()
	for id in [0, 1, 2]:
		fixed_win(id)
	if route == 3:
		state.recruit(0x38, db)
		state.formation.erase(0x38)
		state.formation.push_front(0x38)
		enter(0x04)
		talk(3)
		press_a()
		check(state.flag(F.map_variant(1)), "韩忠带队开桥后走后山")
	fixed_win(route)
	enter(3, 0, 0, 0x7E)
	check(face(2), "找到陶谦")
	var answers := 0
	var phases: Array[String] = []
	var old_scene := true
	var new_scene := true
	tick(false)
	for i in 1200:
		if app.mode == ScreenMode.MENU and answers < 2:
			check(phases.is_empty() and not state.flag(F.TAO_QIAN_SUCCESSION), "拒绝后重新询问，不提前换场")
			for id in [0x10, 0xBA]:
				check(GameBattle.encounter_general_state(app, id) == 0x80, "路线%d 让位前不可遇 %02X" % [route, id])
			app.menu.entries[1 - answers].selected.call()
			answers += 1
		elif app.mode == ScreenMode.TRANSITION:
			var stage = app.visual_stages[app.visual_stage_index]
			var phase := "黑屏" if stage.black else ("淡入" if stage.after else "淡出")
			if phases.is_empty() or phases.back() != phase:
				phases.append(phase)
			if stage.black or stage.after:
				new_scene = new_scene and state.flag(F.TAO_QIAN_SUCCESSION) and not state.owns_character(0xA8) \
					and state.place == 3 and state.x == 24 and state.y == 59 and app.dialogue == null
			else:
				old_scene = old_scene and not state.flag(F.TAO_QIAN_SUCCESSION) and state.owns_character(0xA8)
		elif app.mode == ScreenMode.DIALOGUE and state.flag(F.TAO_QIAN_SUCCESSION):
			break
		tick(i % 6 < 3)
	check(answers == 2 and phases == ["淡出", "黑屏", "淡入"] and old_scene and new_scene, "只在接受徐州后的黑场换队并转到朝堂")
	check(app.mode == ScreenMode.DIALOGUE and app.dialogue != null and app.dialogue.speaker == 0xA8, "朝堂淡入后刘备开口")
	var lord = app.world_actors.get_actor(3, 0)
	var envoy = app.world_actors.get_actor(3, 8)
	check(lord != null and lord.visible and envoy != null and envoy.visible, "徐州朝堂保留刘备和使者")
	settle()
	check(state.flag(F.TAO_QIAN_SUCCESSION) and not state.owns_character(0xA8), "黄巾后陶谦让位，刘备离队")
	var reader := func(id): return GameBattle.encounter_general_state(app, id)
	var candidates := EncounterRules.candidate_ids(db, 1, reader)
	for id in [0x10, 0xBA]:
		check(id in candidates and SurrenderRules.eligible(id, reader.call(id)), "路线%d 徐州继任后可遇可降 %02X" % [route, id])
	press_a()
	check(state.flag(F.TAO_QIAN_SUCCESSION) and not state.owns_character(0xA8), "让位不重复")
	state.set_flag(0x631080, true)
	state.set_flag(0x63BA80, true)
	reload_record()
	check(state.flag(0x631090) and state.flag(0x63BA90), "补回旧档漏掉的徐州招降名单")
	for id in [0x10, 0xBA]:
		state.recruit(id, db)
	state.store_member(0xBA)
	reload_record()
	check(state.has_character(0x10) and state.is_in_reserve(0xBA)
			and GameBattle.encounter_general_state(app, 0x10) == 0
			and GameBattle.encounter_general_state(app, 0xBA) == 0, "读档不重复开放在队和寄存武将")


func test_events() -> void:
	test_xuzhou_succession(3)
	test_xuzhou_succession(5)
	fresh()
	state.detach_story_member(0xA8)
	enter(0x17)
	talk(0)
	check(state.flag(F.story_bit(0x1C)) and state.has_character(0xD6), "正常招募徐庶后写标记")
	state.strategist_id = 0xD6
	state.set_flag(F.story_bit(4), true)
	app.queue_actions(app.campaign.resolve_callback(0xAC1F, state))
	settle()
	check(state.strategist_id == -1 and not state.owns_character(0xD6), "徐庶军师读信正常离队")
	enter(0x69, 422, 244)
	check(state.flag(F.story_bit(8)) and app.world_actors.get_actor(0x69, 6).x == 424
			and app.navigation.can_enter(state, 423, 244), "旧档缺过桥标记时恢复通行并避开队伍")
	fresh()
	enter(0x14)
	talk(0)
	var xp := state.experience
	press_a()
	reload_record()
	talk(0)
	check(xp > 0 and state.experience == xp, "经验奖励不能重复领取")
	fresh()
	fill_party()
	state.set_flag(F.place_changed(0x58), true)
	enter(0x58)
	talk(2)
	press_a()
	reload_record()
	talk(2)
	check(count_item(0x51) == 1, "平盗奖励只发一次")
	fresh()
	fill_party()
	fixed_win(0x24)
	check(state.reserve.count(0xB0) == 1 and state.reserve.count(0xB1) == 1, "马超马岱满编同时加入")
	fixed_win(0x4B)
	reload_record()
	check(state.reserve.count(0x9D) == 1, "庞统满编入编成所并读档")
	enter(0x63)
	check(npc_reply(1).id < 0 and app.campaign.resolve_callback(0xAE81, state).is_empty(),
			"没有初访标记的旧档也不能把编成所庞统写回伏兵")
	fresh()
	fill_party()
	for row in [[0x17, 1, 0x99], [0x78, 6, 0xB9], [0x71, 9, 0x09], [0x6F, 11, 0x08],
			[3, 9, 0xAE], [8, 1, 0x3B], [0x1A, 1, 0xA0], [0x2A, 0, 0xAF],
			[0x65, 6, 0x41], [0x65, 7, 0x42], [0x1C, 1, 0xAC], [0x1D, 9, 0xAD], [0x56, 1, 0xD4]]:
		var id: int = row[2]
		var label: String = db.character(id).name
		match id:
			0xAE:
				state.set_flag(F.story_bit(0), true)
			0xA0:
				state.set_flag(F.story_bit(5), true)
			0xAF:
				state.set_flag(ChestMapRules.flag_key(0x2A, 0), true)
			0x41:
				fixed_win(0x1F)
			0xAC:
				state.set_flag(F.story_bit(0x12), true)
			0xD4:
				state.recruit(0xD5, db)
		enter(row[0])
		talk(row[1])
		press_a()
		reload_record()
		check(state.reserve.count(id) == 1 and not state.has_character(id), label + " 满编重复互动不重复入队")
		if id != 0x3B:
			check(not app.world_actors.get_actor(row[0], row[1]).visible, label + " 重进后招募对象隐藏")
		else:
			talk(row[1])
			check(state.reserve.count(id) == 1, "陈登在编成所，父亲不再重复招募")
	fresh()
	state.member(0xA8).add_item(0x1A)
	state.detach_story_member(0xA8)
	enter(0x0E)
	talk(0)
	press_a()
	check(count_item(0x1A) == 0, "水镜先生从离队背包取介绍信")
	fresh()
	enter(0x7B)
	check(npc_reply(1).id == 0x1E3, "招降前保留韩忠线索")
	enter(0x04)
	talk(3)
	check(not state.flag(F.map_variant(1)), "缺韩忠不能开偏门")
	state.recruit(0x38, db)
	enter(0x7B)
	check(str(npc_reply(1).text).contains("最前面"), "招降后提示韩忠带队")
	enter(0x04)
	state.formation.erase(0x38)
	state.formation.push_front(0x38)
	talk(3)
	press_a()
	check(state.flag(F.map_variant(1)), "韩忠带队可以开偏门")
	reload_record()
	enter(0x7B)
	check(str(npc_reply(1).text).contains("已搭好"), "搭桥后不再提示招降韩忠")
	fresh()
	for id in [0x0D, 0x13, 0x1A, 0x1C, 0x27, 0x28, 0x29, 0x36, 0x42, 0x47, 0x4F]:
		fixed_win(id)
	check(state.flag(F.story_bit(4)) and state.flag(F.story_bit(5)), "荆州两路战后事件")
	check(state.flag(F.story_bit(0x13)) and state.flag(F.story_bit(0x14))
			and state.flag(F.place_changed(0x1C)), "两封盟书都已完成")
	check(state.map_variants[2] != 0 and state.map_variants[7] != 0 and state.map_variants[10] != 0,
			"后期洛阳地图变更")
	check(state.flag(F.story_bit(0x1D)) and CampaignRuntime.pending_court(state) == 0x51, "迁都洛阳")
	print("EVENTS failures=", failures)

func battle_talk(slot: int, label: String) -> void:
	if not face(slot):
		check(false, label + " 接触 NPC")
		return
	tick(false)
	tick(true)
	tick(false)
	finish_fights(label)


## 开场剧情及敌方先手正常运行，到了第一条可操作指令才注入胜利。
func finish_fights(label: String, counter := false) -> void:
	var battle = null
	for i in 18000:
		if app.mode == ScreenMode.WORLD and app.field_talk_phase == 0 and app.battle == null:
			tick(false)
			check(app.unhandled_callbacks.is_empty() and app.story_queue.is_empty(), label + " 战后返回")
			return
		if app.mode == ScreenMode.BATTLE and app.battle != null and app.battle != battle and app.battle_controller != null \
				and app.battle_controller.presentation.phase in [BattlePhase.FIRST_COMMAND, BattlePhase.COMMAND]:
			battle = app.battle
			fights.append(app.battle_id)
			print("FIGHT ", label, " id=", app.battle_id)
			for enemy in battle.enemies:
				enemy.soldiers = 0
			battle.outcome = BattleTypes.BattleOutcome.VICTORY
			GameBattle.complete_battle(app, battle.outcome)
		if counter and app.sima_script_active and app.sima_phase == GameSpecialBattles.SimaPhase.COUNTERSPELL:
			tick(false)
			for direction in ["move_up", "move_up", "move_down", "move_down", "move_left", "move_right", "move_up", "move_down"]:
				Input.action_press(direction)
				tick(false, 2)
				Input.action_release(direction)
				tick(false, 2)
			check(app.sima_counterspell.matched == 8 and app.sima_counterspell.frames <= 33, "反计逐帧识别八次方向输入")
			counter = false
		tick(i % 6 < 3)
	tick(false)
	print("stalled level=", state.level, " queue=", app.story_queue.size(), " battle=", app.battle_id)
	check(false, label + " 未正常结束")


func test_battles() -> void:
	for row in [[0x04, 1, 3], [0x7D, 4, 4], [0x58, 1, 0x32], [0x34, 0, 0x4C], [0x67, 4, 0x17], [0x1D, 5, 0x1B]]:
		fresh()
		state.level = 45
		state.experience = Progression.next_level_experience(44)
		if row[0] == 0x1D:
			state.detach_story_member(0xA8)
			state.story_phase = 5
		enter(row[0])
		fights.clear()
		var label := "战斗 %02X" % row[2]
		battle_talk(row[1], label)
		check(fights == [row[2]] and state.defeated_battles.has(row[2]), label + " 胜利结算")
		if app.battle != null:
			return
		var gold := state.gold
		var experience := state.experience
		for i in 3:
			press_a()
			if app.battle != null:
				check(false, label + " 原地重复战斗")
				return
		enter(row[0])
		if face(row[1]):
			press_a()
		check(state.gold == gold and state.experience == experience and app.battle == null, label + " 重进不重复奖励")
		if app.battle != null:
			return
	for pair in [[0x46, 0x47], [0x4D, 0x36]]:
		fresh()
		state.level = 45
		state.experience = Progression.next_level_experience(44)
		fights.clear()
		GameBattle.start_fixed_battle(app, pair[0])
		finish_fights("连战 %02X" % pair[0])
		check(fights == pair and SiegeRules.is_owned(state, pair[1]), "两段连战各结算一次")
	print("BATTLES failures=", failures)

func test_special() -> void:
	for full in [false, true]:
		fresh()
		if full:
			fill_party()
		state.level = 45
		state.experience = Progression.next_level_experience(44)
		for member in state.party:
			member.soldiers = 10000
			member.maximum_soldiers = 10000
		state.recruit(0xBC, db)
		check(state.is_in_reserve(0xBC) == full, "吕布在队或编成所")
		GameBattle.start_fixed_battle(app, 0x48)
		finish_fights("吕布离队")
		check(not state.owns_character(0xBC) and SiegeRules.is_owned(state, 0x48), "吕布离队不留副本")
	fresh()
	state.story_phase = 8
	state.chapter = 7
	state.level = 45
	state.experience = Progression.next_level_experience(44)
	state.detach_story_member(0xA8)
	for id in [0xD7, 0x41, 0xB0, 0xD5]:
		state.recruit(id, db)
	state.strategist_id = 0xD5
	var accessories := [OfficerLoot.BROCADE_BRACER, OfficerLoot.DUNJIA_BOOK, OfficerLoot.JADE_GUI,
		OfficerLoot.TIGER_TALLY, OfficerLoot.QINGLING_BOOK, OfficerLoot.TAIPING_ART]
	for i in state.party.size():
		var member = state.party[i]
		member.maximum_soldiers = NostalgicOfficer.army_cap(db.character(member.id), state.level)
		member.soldiers = member.maximum_soldiers
		member.armor = 0x61
		member.helmet = 0x6B
		member.shield = 0x136
		member.accessory = accessories[i]
	enter(0x1C)
	check(not app.world_actors.get_actor(0x1C, 2).visible, "兵变前关索不提前泄露口诀")
	GameBattle.start_fixed_battle(app, 0x3D)
	finish_fights("司马懿兵变")
	check(state.flag(F.story_bit(0x19)) and SiegeRules.is_owned(state, 0x3D) and not SiegeRules.is_owned(state, 0x4E), "兵变后放开反计战")
	reload_record()
	for action in CampaignRuntime.relocate_court_actions(0x57):
		state.set_flag(action.id, action.value != 0)
	enter(0x27, 0, 0, 0x57)
	talk(0)
	reload_record()
	enter(0x1C)
	check(state.flag(F.GUAN_SUO_INTRODUCED) and app.world_actors.get_actor(0x1C, 2).visible
			and npc_reply(2).id == 0x2CF, "刘备引见后关索在长沙传授口诀")
	talk(2)
	GameBattle.start_fixed_battle(app, 0x4E)
	finish_fights("司马懿反计失败")
	check(not SiegeRules.is_owned(state, 0x4E) and state.flag(F.story_bit(0x19)), "失败回城可以再战")
	enter(0x1C)
	check(npc_reply(2).id == 0x2CF, "破计失败还能回去问关索")
	GameBattle.start_fixed_battle(app, 0x4E)
	finish_fights("司马懿反计成功", true)
	check(SiegeRules.is_owned(state, 0x4E), "反计成功推进")
	reload_record()
	enter(0x1C)
	check(str(npc_reply(2).text).contains("破了"), "破计后关索不再让玩家去破计")
	test_dian_wei()
	print("SPECIAL failures=", failures)


func test_dian_wei() -> void:
	# 汝南后典韦解除禁招，后面还有一场由他领军的守城战。
	var general_state := func(id: int): return GameBattle.encounter_general_state(app, id)
	var army := func(): return GameBattle.build_garrison(app, db.data.battles[0x43]).map(func(e): return e.id)
	fixed_win(0x42)
	check(app.campaign.can_trigger_battle(0x43, state) and EncounterRules.candidate_ids(db, 8, general_state).has(0x79)
			and SurrenderRules.eligible(0x79, general_state.call(0x79)), "汝南后可在野外招降典韦")
	check(army.call() == [0x79, 0x82, 0x7F, 4, 4], "未招降时典韦仍为守将")
	var remaining := [0x82, 0x7F, 4, 4]
	state.recruit(0x79, db)
	reload_record()
	check(state.has_character(0x79) and army.call() == remaining, "已入队的典韦不再守城")
	state.store_member(0x79)
	state.set_flag(0x637990, true)
	reload_record()
	check(state.is_in_reserve(0x79) and army.call() == remaining
			and not EncounterRules.candidate_ids(db, 8, general_state).has(0x79), "旧档编成所典韦不再出现在敌方")
	state.dismiss_reserve(state.reserve.find(0x79))
	check(army.call().front() == 0x79, "遣散后典韦恢复敌方资格")
	state.recruit(0x79, db)
	state.store_member(0x79)
	var stored := state.general_state(0x79, db.character(0x79))
	GameBattle.start_fixed_battle(app, 0x43)
	finish_fights("招降典韦后攻城")
	check(SiegeRules.is_owned(state, 0x43) and state.is_in_reserve(0x79)
			and state.general_state(0x79, db.character(0x79)) == stored, "攻城胜利保留编成所典韦的状态")


func run() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	db = app.database
	store = RecordStore.new(SaveStore.new("user://campaign-progress-smoke"))
	fresh()
	audit_tables()
	test_gifts()
	test_search_and_departure()
	test_sishui_sun_ce()
	test_luoyang_seal()
	test_shui_jing_book()
	test_materials()
	test_full_story()
	test_yuan_shu()
	test_story_followups()
	test_events()
	test_battles()
	test_special()
	Input.action_release("fc_confirm")
	print("checks=", checks, " FAILS=", failures)
	quit(1 if failures else 0)
