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


func settle(answer := 0) -> void:
	for i in 4200:
		if app.mode == ScreenMode.WORLD and app.field_talk_phase == 0:
			tick(false)
			check(app.unhandled_callbacks.is_empty() and app.story_queue.is_empty(), "对话返回地图，无残留回调")
			return
		if app.mode == ScreenMode.BATTLE:
			break
		if app.mode == ScreenMode.MENU and answer > 0:
			app.menu.entries[answer].selected.call()
			answer = 0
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
	enter(0x69)
	talk(6)
	check(state.flag(F.story_bit(8)), "编成所徐庶过桥")
	enter(0x1D, 0, 0, 0x64)
	talk(0)
	press_a()
	check(state.story_phase == 6 and state.flag(F.story_bit(0x11)) and not state.owns_character(0xD6), "编成所徐庶读信离队")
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
	talk(0)
	check(state.flag(F.story_bit(0x12)) and state.formation.count(0xD5) == 1 and not state.is_in_reserve(0xD5)
		and not state.owns_character(0xA9) and not state.owns_character(0xAA) and state.validate(), "关张离队，孔明从编成所自动归队")
	reload_record()
	check(state.party.size() == 6 and state.has_character(0xD5), "关张离队后读档")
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


func test_events() -> void:
	fresh()
	for id in [0, 1, 2, 3]:
		fixed_win(id)
	enter(3)
	talk(2)
	check(state.flag(F.TAO_QIAN_SUCCESSION) and not state.owns_character(0xA8), "黄巾后陶谦让位，刘备离队")
	press_a()
	check(state.flag(F.TAO_QIAN_SUCCESSION) and not state.owns_character(0xA8), "让位不重复")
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
	enter(0x04)
	talk(3)
	check(not state.flag(F.map_variant(1)), "缺韩忠不能开偏门")
	state.recruit(0x38, db)
	state.formation.erase(0x38)
	state.formation.push_front(0x38)
	talk(3)
	press_a()
	check(state.flag(F.map_variant(1)), "韩忠带队可以开偏门")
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
	GameBattle.start_fixed_battle(app, 0x3D)
	finish_fights("司马懿兵变")
	check(state.flag(F.story_bit(0x19)) and SiegeRules.is_owned(state, 0x3D) and not SiegeRules.is_owned(state, 0x4E), "兵变后放开反计战")
	reload_record()
	GameBattle.start_fixed_battle(app, 0x4E)
	finish_fights("司马懿反计失败")
	check(not SiegeRules.is_owned(state, 0x4E) and state.flag(F.story_bit(0x19)), "失败回城可以再战")
	GameBattle.start_fixed_battle(app, 0x4E)
	finish_fights("司马懿反计成功", true)
	check(SiegeRules.is_owned(state, 0x4E), "反计成功推进")
	print("SPECIAL failures=", failures)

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
	test_materials()
	test_full_story()
	test_events()
	test_battles()
	test_special()
	Input.action_release("fc_confirm")
	print("checks=", checks, " FAILS=", failures)
	quit(1 if failures else 0)
