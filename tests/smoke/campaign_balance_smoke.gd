# 用正常倍率累积经验、金钱，按章节付费补给与换装。只模拟战斗及战后结算，不执行地图寻路和对白。
extends SceneTree

const STAGES := [
	[0, 1, 2, 5], [6, 7, 8, 9, 10, 11, 12, 13], [14, 15, 16, 17, 18, 19],
	[72, 20, 21, 22, 23, 24, 25, 26], [30, 31, 27, 29, 28],
	[32, 34, 33, 35, 36, 37, 38, 39],
	[40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 77],
	[55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 78, 70],
]
const FOLLOW_UP := {77: 54, 70: 71}
const SHOPS := [[0], [2, 4], [6, 8], [10, 13], [15, 19], [21, 24], [28, 30], [32, 34]]
const C := BattleTypes.BattleCommand
const SiegeOrders := preload("res://tests/smoke/siege_orders.gd")
const ROUTE_PATH := "user://siege_route.bin"
var record_sieges := false
var siege_entries := {}
# 可选的后两章配装，用 --accessories=A 或 B。默认沿用实际掉落，两套阵容合计覆盖九件饰品。
const ACCESSORY_SETS := {
	"A": {
		169: OfficerLoot.BROCADE_BRACER, 170: OfficerLoot.DUNJIA_BOOK, 65: OfficerLoot.TIGER_TALLY,
		176: OfficerLoot.QINGLING_BOOK, 213: OfficerLoot.TAIPING_ART,
	},
	"B": {
		169: OfficerLoot.MENGDE_BOOK, 170: OfficerLoot.JADE_GUI, 65: OfficerLoot.QINGNANG_BOOK,
		176: OfficerLoot.DUNJIA_BOOK, 213: OfficerLoot.WHITE_FEATHER_FAN,
	},
}
var accessory_set := ""
var database: RomDatabase
var state: GameState
var battle: BattleEngine
var campaign: CampaignRuntime
var seed_value := 1137
var won := 0
var wild := 0
var retry := 0
var changes := 0
var tactics := 0
var formations := 0
var income := 0
var expense := 0
var drops := 0
var veteran_drops := 0
var field_upgrades := 0
var wild_per_gate := 5
var shop_only := false
var gear_limit := -1
var chapter_upgrades := 0
var chapter_gear := 0
var field_slots := {}
var chapter_xp := 0
var wild_xp := 0
var equipped_accessories := 0
var detail := false
var use_sites := false
var extra_training := false
# --coordinate-party 让军师解阵，治疗分派给不同伤员。默认仍使用原来的选择顺序。
var coordinate_party := false
var wild_failures := 0
var stock := []
var started := Time.get_ticks_msec()


func _initialize():
	for arg in OS.get_cmdline_user_args():
		if arg == "--record-sieges":
			record_sieges = true
			use_sites = true
			coordinate_party = true
			extra_training = true
		if arg.begins_with("--wild="):
			wild_per_gate = maxi(0, arg.get_slice("=", 1).to_int())
		if arg.begins_with("--accessories="):
			accessory_set = arg.get_slice("=", 1).to_upper()
			if not ACCESSORY_SETS.has(accessory_set):
				printerr("饰品组只支持 A 或 B")
				quit(1)
				return
			print("第七、八章使用测试饰品组 ", accessory_set)
		if arg == "--coordinate-party":
			coordinate_party = true
		if arg == "--extra-training":
			extra_training = true
		if arg == "--detail":
			detail = true
		if arg == "--sites":
			use_sites = true
		if arg.begins_with("--seed="):
			seed_value = arg.get_slice("=", 1).to_int()
		if arg == "--shop-only":
			shop_only = true
		if arg == "--no-field-loot":
			gear_limit = 0
		if arg.begins_with("--gear="):
			gear_limit = maxi(0, arg.get_slice("=", 1).to_int())
	print("Simulation seed=%d wild=%d shop_only=%s gear_limit=%d" % [seed_value, wild_per_gate, shop_only, gear_limit])
	database = RomDatabase.load_data()
	campaign = CampaignRuntime.new(database)
	state = GameState.new_game(true)
	if use_sites:
		state.place = 0
		print("Terrain: fixed battle sites")
	state.gold = 200
	for id in [10, 11]:
		state.recruit(id, database)
	NostalgicOfficer.restore_party_caps(state, database)
	for index in STAGES.size():
		state.chapter = index + 1
		chapter_upgrades = 0
		chapter_gear = 0
		field_slots.clear()
		chapter_xp = state.experience
		wild_xp = 0
		if index == 4:
			replace(185, 0xD7)
			replace(184, 0xD5)
		if record_sieges and index == 6:
			# 后两章关张已离队，补回赵云、魏延，沿用本路线取得的装备。
			replace(169, 215)
			replace(170, 66)
			state.formation = [215, 66, 65, 176, 213]

		for shop in SHOPS[index]:
			for id in database.data.shops[shop].item_ids:
				if not stock.has(id):
					stock.append(id)
		if detail:
			var shop_attack := 0
			var defense := [0, 0, 0, 0]
			for item_id in stock:
				var group := FieldInventoryRules.equipment_group(item_id)
				if group == 0:
					shop_attack = maxi(shop_attack, database.item(item_id).attack)
				elif group in [1, 2, 3]:
					defense[group] = maxi(defense[group], database.item(item_id).defense)
			var veteran_attack := 0
			for item_id in BattleLoadout.VETERAN_WEAPONS[state.chapter]:
				veteran_attack = maxi(veteran_attack, database.item(item_id).attack)
			print("Supply ", state.chapter, " shop=", shop_attack, "/", mini(255, defense[1]+defense[2]+defense[3]), " veteran=", veteran_attack)
		for id in STAGES[index]:
			for i in wild_per_gate:
				if not train():
					return fail("野外 %d" % id)
			prepare()
			if record_sieges:
				# 保存首次出击前的队伍，失败重试和补练不能抬高本关的测试等级。
				siege_entries[id] = state.to_dict().duplicate(true)
			var success := false
			var attempts := 24 if record_sieges else 12
			for attempt in attempts:
				if assault(id):
					success = true
					break
				retry += 1
				if attempt == attempts - 1:
					break
				if extra_training and attempt % 3 == 2:
					for i in 4:
						if not train():
							return fail("补给 %d" % id)
				prepare()
			if not success:
				return fail("守军 %d" % battle.fixed_battle_id)
			won += 2 if FOLLOW_UP.has(id) else 1
			if id == 6:
				replace(10, 185)
				replace(11, 184)
			if id == 31:
				replace(0xD7, 0x41)
				replace(0xA8, 0x42)
			if id == 36:
				replace(0x42, 0xB0)
		print("Chapter %d LV%d exp=%d gold=%d gates=%d wild=%d retries=%d field_xp=%d siege_xp=%d gear=%d upgrades=%d" % [
			state.chapter, state.level, state.experience, state.gold, won, wild, retry,
			wild_xp, state.experience - chapter_xp - wild_xp, chapter_gear, chapter_upgrades])
	if won != 73 or not state.is_battle_won(71) or state.gold != 200 + income - expense or drops == 0 or changes == 0 or tactics == 0:
		return fail("结算")
	if not extra_training and wild != (won - FOLLOW_UP.size()) * wild_per_gate:
		return fail("野战场次")
	if record_sieges:
		var output := FileAccess.open(ROUTE_PATH, FileAccess.WRITE)
		if output == null:
			return fail("写入攻城测试队伍")
		output.store_var(siege_entries)
		output.close()
	print("战役模拟耗时 %d ms" % (Time.get_ticks_msec() - started))
	print("Field upgrades=%d veteran_drops=%d wild_retries=%d accessories=%d" % [field_upgrades, veteran_drops, wild_failures, equipped_accessories])
	print("SMOKE campaign OK drops=%d swaps=%d tactics=%d formations=%d income=%d spent=%d" % [
			drops, changes, tactics, formations, income, expense])
	quit()


func fail(reason: String):
	printerr("FAIL ", reason, " LV", state.level, " gold=", state.gold, " exp=", state.experience)
	if battle == null:
		quit(1)
		return
	for u in battle.allies:
		print(u.name, " ", [u.soldiers, u.max_soldiers, u.attack, u.defense])
	for u in battle.enemies:
		print(u.name, " ", [u.soldiers, u.max_soldiers, u.attack, u.defense])
	quit(1)


func replace(old: int, recruit: int):
	state.detach_physical_slot(state.member(old).physical_slot, false)
	state.recruit(recruit, database)
	for key in field_slots.keys():
		var member = state.member_at_physical_slot(key.x)
		if not member or member.get(OfficerInventory.SLOTS[key.y]) != field_slots[key].id:
			field_slots.erase(key)


# 对照路线只限制同时穿戴的本章野外装备。遇到更大提升时，换回收益最低部位的原装。
func reserve_slot(key: Vector2i, gain: int) -> bool:
	if gear_limit < 0 or field_slots.size() < gear_limit or field_slots.has(key):
		return true
	var weakest := Vector2i(-1, -1)
	for slot in field_slots:
		var member = state.member_at_physical_slot(slot.x)
		var original: int = field_slots[slot].original
		if original != 0 and (not member.can_equip(original) or not member.equipment_bag.has(original)):
			continue
		var delta := BattleLoadout.equipment_totals(database, member) - BattleLoadout.equipment_totals(database, member, slot.y, original)
		if delta.x + delta.y < gain:
			weakest = slot
			gain = delta.x + delta.y
	if weakest.x < 0:
		return false
	var owner = state.member_at_physical_slot(weakest.x)
	var previous: int = field_slots[weakest].original
	var index := OfficerInventory.WORN + weakest.y
	if previous != 0:
		index = OfficerInventory.SPARES + owner.equipment_bag.find(previous)
	if not owner.toggle_equipment(index):
		return false
	field_slots.erase(weakest)
	return true


func improve(id: int, price: int, from_field: bool = false) -> bool:
	var group := FieldInventoryRules.equipment_group(id)
	if group < 0 or group > 4 or price > state.gold:
		return false
	var best = null
	var gain := 0
	for member in state.party:
		if not member.can_equip(id):
			continue
		if group == 4:
			if member.accessory == 0:
				var caster := OfficerLoot.TACTIC_DAMAGE_BONUSES.has(id) or id == OfficerLoot.MENGDE_BOOK
				var officer = NostalgicOfficer.get_entry(member.id)
				var score: int = officer.intelligence if caster else officer.strength
				if score > gain:
					best = member
					gain = score
			continue
		var delta := BattleLoadout.equipment_totals(database, member, group, id) - BattleLoadout.equipment_totals(database, member)
		if delta.x + delta.y > gain:
			best = member
			gain = delta.x + delta.y
	if best == null:
		return false
	var key := Vector2i(best.physical_slot, group)
	if from_field and not reserve_slot(key, gain):
		return false
	var original: int = best.get(OfficerInventory.SLOTS[group])
	if not best.add_item(id) or not best.toggle_equipment(OfficerInventory.SPARES + best.equipment_bag.size() - 1):
		return false
	if from_field:
		if field_slots.has(key):
			original = field_slots[key].original
		field_slots[key] = {"original": original, "id": id}
	else:
		field_slots.erase(key)
	state.gold -= price
	expense += price
	changes += 1
	if group == 4:
		equipped_accessories += 1
	if detail and price == 0:
		print("  Equip ", best.id, " ", database.item(id).name, " +", gain)
	return true


func prepare():
	# 以章节估算往返客栈费用。保留一笔周转金，战后不出售闲置装备。
	var cost := state.chapter * 5
	if state.gold >= cost:
		state.gold -= cost
		expense += cost
		state.heal_party()
	state.strategist_id = 0xD5 if state.member(0xD5) != null else 0xA8
	GameProgression.recalculate_strategy_capacity(self)
	for group in [0, 1, 2, 3]:
		for i in range(stock.size() - 1, -1, -1):
			var id: int = stock[i]
			if FieldInventoryRules.equipment_group(id) == group:
				var price: int = database.item(id).price
				while price > 0 and state.gold >= price + cost * 2 and improve(id, price):
					pass


func train() -> bool:
	for attempt in 12:
		prepare()
		if fight(-1):
			wild += 1
			return true
		wild_failures += 1
	return false


func assault(id: int) -> bool:
	if not FOLLOW_UP.has(id):
		return fight(id)
	# 第一战无奖励。第二战失败只能从连战前重来，不得中途回满、换装或额外练级。
	var checkpoint := state.to_dict().duplicate(true)
	if not fight(id):
		return false
	if fight(FOLLOW_UP[id]):
		return true
	state = GameState.from_dict(checkpoint)
	print("Retry chain ", id, " + ", FOLLOW_UP[id])
	return false


func apply_site(id: int) -> void:
	# 没有坐标的剧情战和训练战沿用统一的野外条件，不猜测玩家走过哪一格。
	battle.battle_terrain = BattleBackdrop.BackdropTerrain.PLAINS
	if not use_sites or id < 0:
		return
	var site = database.data.battles[id]
	if not site.has_position:
		return
	state.x = site.x
	state.y = site.y
	var terrain := database.behavior_at(state.x, state.y, 0, state.map_variants, state.place)
	battle.battle_terrain = BattleBackdrop.select(database, state, id, 0, terrain)
	battle.water_nearby = BattleOpeningRules.water_nearby(database, state.x, state.y, 0, state.map_variants)
	battle.wood_nearby = BattleOpeningRules.wood_nearby(database, state.x, state.y, 0, state.map_variants)
	battle.trap_allowed = terrain not in [6, 7, 0x0B]
	battle.formation_flat_terrain = terrain <= 2


func prepare_accessories() -> bool:
	var gear: Dictionary = ACCESSORY_SETS[accessory_set]
	for id in gear:
		var member = state.member(id)
		if member == null:
			return false
		if member.accessory == gear[id]:
			continue
		if member.accessory != 0 and not member.toggle_equipment(OfficerInventory.WORN + 4):
			return false
		if not member.add_item(gear[id]):
			return false
		var slot: int = OfficerInventory.SPARES + member.equipment_bag.size() - 1
		if not member.toggle_equipment(slot) or member.accessory != gear[id]:
			return false
	GameProgression.recalculate_strategy_capacity(self)
	return true


func fight(id: int) -> bool:
	if not simulate_battle(id):
		return false
	var fixed := id >= 0
	var enemies: Array = battle.enemies
	GameBattle.commit_battle_state(self, null)
	if fixed:
		var remaining := 0
		var capacity := 0
		for unit in battle.allies:
			remaining += unit.soldiers
			capacity += unit.max_soldiers
		print("Gate %d %s lv=%d rounds=%d alive=%d gear=%d worn=%d retries=%d enemy_lv=%d remaining=%d%%" % [
			id, enemies[0].name, state.level, battle.round_number, battle.allies.filter(func(a): return a.is_alive).size(),
			chapter_gear, field_slots.size(), retry, enemies[0].level, 100 * remaining / maxi(capacity, 1)])
		state.defeated_battles.append(id)
		for action in campaign.on_battle_won(id, state):
			if action.kind == CampaignContracts.CampaignActionKind.SET_FLAG:
				state.set_flag(action.id, action.value != 0)
	if FOLLOW_UP.has(id) or id in [0x48, 0x3D]:
		return true
	state.experience = Progression.clamp_experience(state.experience + battle.experience_reward())
	if not fixed:
		wild_xp += battle.experience_reward()
	var net := battle.gold_reward()
	state.gold += net
	income += net
	for loot in BattleOfficerLoot.roll_rewards(battle):
		drops += 1
		if loot[1].is_veteran:
			veteran_drops += 1
		# 对照组只限制本章野外换上的武器、防具，饰品和药品不计入。
		var group := FieldInventoryRules.equipment_group(loot[0])
		var field_gear := not fixed and group >= 0 and group < 4
		if field_gear:
			chapter_gear += 1
		if not shop_only and improve(loot[0], 0, field_gear):
			if field_gear:
				chapter_upgrades += 1
				field_upgrades += 1
		else:
			state.give_item(loot[0])
	var sequence := LevelUpSequence.new(database, state)
	while not sequence.finished:
		sequence.next()
	return true


func choose(i: int):
	var u = battle.allies[i]
	var target := 0
	var threat := -1
	for j in battle.enemies.size():
		var other = battle.enemies[j]
		if other.is_alive:
			var score: int = other.intelligence + other.attack * 2 + other.strength - other.soldiers / 30
			if score > threat:
				threat = score
				target = j
	if not battle.is_fixed_battle:
		return C.attack(target)
	if battle.formation(1) == FormationRules.FormationId.BAGUA:
		var candidates := battle.formation_gate_candidates(0)
		for slot in battle.enemies.size():
			if candidates & (1 << slot) and battle.enemies[slot].is_alive:
				target = slot
				break
		var dispeller := i == 0
		if coordinate_party:
			dispeller = u.id == state.strategist_id and not battle.formation_gate_known(0)
		if dispeller and battle.command_strategy_points >= 16 and battle.tactic_ids_for(0, i).has(112):
			tactics += 1
			return C.tactic(112, target)
	var available := battle.command_strategy_points
	if i == 0 and battle.round_number == 0 and battle.formation(0) == 0:
		for formation in [FormationRules.FormationId.FISH, FormationRules.FormationId.CRANE]:
			if battle.can_form(0, formation, i):
				formations += 1
				return C.change_formation(formation)
	var hurt := -1
	var low := 60
	for j in battle.allies.size():
		var ally = battle.allies[j]
		# 模拟玩家分配任务。已有人救援的同伴本回合不再重复治疗。
		if coordinate_party and battle.pending.values().any(func(cmd):
			return cmd.kind == BattleTypes.BattleActionKind.TACTIC and cmd.target_index == j \
				and cmd.data_id in [11, 12, 13, 14, 15]):
			continue
		var ratio: int = ally.soldiers * 100 / maxi(1, ally.max_soldiers)
		if ally.is_alive and ratio < low:
			hurt = j
			low = ratio
	var skills := battle.tactic_ids_for(0, i)
	var can_cast: bool = u.intelligence >= 155 and u.attack < 140 and (u.strength < 190 or u.attack < 35) and hurt == -1
	if can_cast and battle.battle_terrain == BattleBackdrop.BackdropTerrain.CITY:
		for stone in [0x4F, 0x4E, 0x4D]:
			if skills.has(stone) and available >= database.tactic(stone).sp_cost:
				tactics += 1
				return C.tactic(stone, target)
	for skill in skills:
		var data = database.tactic(skill)
		if data == null or available < data.sp_cost:
			continue
		if u.intelligence >= 145 and hurt >= 0 and skill in [11, 12, 13, 14, 15] and u.intelligence > 85:
			tactics += 1
			return C.tactic(skill, hurt)
		var elemental: bool = skill in [6, 7, 8, 9, 10] if battle.water_nearby else skill in [1, 2, 3, 4, 5]
		if can_cast and elemental:
			tactics += 1
			return C.tactic(skill, target)
	return C.attack(target)


# 对照试验只跑战斗，不结算经验、战利品或剧情。
func simulate_battle(id: int, rush := false) -> bool:
	seed_value += 5077
	state.random_seed = seed_value
	var fixed := id >= 0
	var enemies: Array
	if fixed:
		enemies = GameBattle.build_garrison(self, database.data.battles[id])
	else:
		var seed_box := [seed_value]
		enemies = EncounterRules.build_party(database, state.chapter, 2, seed_box, null, state.formation)
		state.random_seed = seed_box[0]
	for i in enemies.size():
		if enemies[i].id > 4:
			enemies[i].agility = BattleLoadout.initial_speed(database, state, enemies[i].id, 7 + i)
	if state.chapter >= 7 and not accessory_set.is_empty() and not prepare_accessories():
		push_error("无法完成饰品组 " + accessory_set + " 配装")
		return false
	var previous = battle
	battle = BattleEngine.new(GameBattle.build_allies(self), enemies, state.random_seed)
	battle.previous_wave_loot = BattleOfficerLoot.previous_wave_reward(previous, id)
	battle.database = database
	battle.chapter = state.chapter
	battle.fixed_battle_id = id
	battle.is_fixed_battle = fixed
	apply_site(id)
	battle.formation_level = state.level
	battle.allied_sp = state.sp
	var adviser = GameFieldTactics.field_strategist(self)
	battle.allied_strategist_id = -1 if adviser == null else adviser.id
	if adviser == null:
		battle.allied_sp = 0
	battle.allied_strategy_capacity = state.strategy_capacity
	battle.allied_starting_sp_spent = state.spent_sp
	battle.allied_tactic_ids = [] if adviser == null else SanguowaiTactics.player_tactics(adviser.id, state.level)
	battle.set_initial_formation(0, state.map_formation_id)
	GameBattle.configure_enemy_battle(self, id, enemies)
	if detail and fixed:
		print("  Gate ", id, " XP ", state.experience, " gold ", state.gold,
			" team ", battle.allies.map(func(u): return [u.max_soldiers, u.attack, u.defense]),
			" vs ", battle.enemies.map(func(u): return [u.max_soldiers, u.attack, u.defense]))
	if fixed and BattleOpeningRules.forces_enemy_surprise(id):
		battle.advance_enemy_surprise_round()
	while battle.outcome == 0 and battle.round_number < 160:
		if battle.pending_interaction != null:
			battle.answer_interaction(false)
			continue
		if rush:
			battle.auto_attack_round()
			continue
		if record_sieges and fixed and (state.chapter >= 7 or id in [75, 79]):
			SiegeOrders.issue_orders(battle)
		else:
			for i in battle.allies.size():
				if battle.can_command_officer(0, i):
					var command = choose(i)
					if command.kind == BattleTypes.BattleActionKind.TACTIC and not SiegeOrders.castable(
							battle, i, command.data_id, command.target_index):
						command = C.defend()
					battle.queue_command(i, command)
		battle.advance_round()

	return battle.outcome == BattleTypes.BattleOutcome.VICTORY
