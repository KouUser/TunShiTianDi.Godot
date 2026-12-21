class_name TimeRiftBattle
extends RefCounted
## 不借用主线战役号，避免触发招降、主线掉落和城池占领。
const GUARD := -3
const PATROL := -4
const FINAL := -5
const LEVEL := 99
# 按本作武将编号加成，分别是袁术、刘璋、曹操、司马师和司马懿。
const COMMANDER_PERCENT := {27: 110, 71: 110, 112: 120, 142: 120, 136: 130}
const DATA := "res://assets/resources/Rom/time_rift.json"
# 二代编号 → 本作的行走图、兵力成长和装备模板。缺席的五人只在战斗内借用相近模板。
const TEMPLATES := {
	0x13: 27, 0x69: 29, 0x1c: 31, 0x14: 30, 0x18: 28,
	0x4e: 71, 0x5a: 74, 0x4c: 83, 0x59: 80, 0x4d: 84,
	0x87: 112, 0xaf: 120, 0x97: 121, 0xc3: 178, 0x8c: 210,
	0xf6: 142, 0xf7: 141, 0xdb: 121, 0xdc: 133,
	0xb1: 136, 0xbf: 47, 0xac: 208, 0xdf: 134, 0xe2: 123,
}
# 二代原始数值对应较早章节。按来源编号设挑战属性下限，换位不改变分工。
const VETERANS := {
	0x13: Vector2i(210, 238), 0x69: Vector2i(245, 140), 0x1c: Vector2i(210, 225),
	0x14: Vector2i(235, 140), 0x18: Vector2i(210, 155),
	0x4e: Vector2i(200, 235), 0x5a: Vector2i(245, 155), 0x4c: Vector2i(170, 215),
	0x59: Vector2i(210, 230), 0x4d: Vector2i(160, 205),
	0xc3: Vector2i(235, 220),
}
const NAMES := {
	0x1c: "乐就", 0x18: "张勋", 0x8c: "荀彧", 0xdb: "典满", 0xdc: "董衡",
	0xbf: "张郃", 0xdf: "夏侯威", 0xe2: "夏侯霸",
}
const OPENING := [
	"", "袁术　想从此处出洞，先胜过我！", "刘璋　成都乃我最后的城池，岂能拱手相让！",
	"曹操　孤在鲁城，等候诸位多时了！", "司马师　洛阳在此，谁敢进犯！",
	"司马懿　竟能破我前军。且看这一阵！",
]
static var _armies: Array = []


static func is_guard(id: int) -> bool:
	return id == GUARD or id == FINAL


static func handles(id: int) -> bool:
	return is_guard(id) or id == PATROL


## 只在挑战中使用我方满级成长。主将加成保留为实际兵力，不并入战损和恢复的折算倍率。
static func _set_starting_soldiers(unit: BattleTypes.BattleUnit, database: RomDatabase) -> void:
	unit.troop_scale = NostalgicOfficer.party_scale(LEVEL)
	if unit.id <= 4:
		# 洞内巡逻队与洛阳随军兵士共用半数轻兵。
		unit.max_soldiers = roundi(NostalgicOfficer.troops_at_level(0, LEVEL) * unit.troop_scale * 0.5)
	else:
		var base := NostalgicOfficer.army_cap(database.character(unit.id), LEVEL)
		var percent: int = COMMANDER_PERCENT.get(unit.id, 100)
		@warning_ignore("integer_division")
		unit.max_soldiers = base * percent / 100
	unit.max_soldiers += BattleLoadout.reinforcements(LEVEL, unit.max_soldiers) / 10
	unit.soldiers = unit.max_soldiers


static func army(app, index: int) -> Array:
	if _armies.is_empty():
		_armies = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var enemies := []
	var seed_box := [app.state.random_seed]
	for record: Dictionary in _armies[index]:
		var source := int(record.id)
		if source == 0xfc:
			enemies.append(EncounterRules.create_troop(app.database, 4, 8, seed_box, LEVEL))
			continue
		var unit = BattleLoadout.from_character(app.database, TEMPLATES[source], 1, true, LEVEL)
		# 旧模板只提供武器类别，挑战按各军的实际武器和防具出战。
		var original: int = unit.weapon
		var attack: int = unit.attack
		BattleLoadout.equip_enemy(app.database, unit, 17, [18, 18, 16, 10, 12][index])
		if source == 0xaf:
			unit.accessory = OfficerLoot.QINGNANG_BOOK
		elif source == 0x8c:
			unit.accessory = OfficerLoot.WHITE_FEATHER_FAN
		var family := WeaponRules.for_officer(unit.id)
		unit.weapon = {
			WeaponRules.SWORD: 0x138, WeaponRules.BLADE: 0x144, WeaponRules.SPEAR: 0x143,
			WeaponRules.AXE: 0x13E, WeaponRules.BOW: 0x147,
		}.get(family, original)
		BattleLoadout.apply_equipment(app.database, unit)
		if attack >= unit.attack:
			unit.weapon = original
			BattleLoadout.apply_equipment(app.database, unit)
		unit.name = NAMES.get(source, unit.name)
		unit.strength = int(record.strength)
		unit.intelligence = BattleLoadout.intellect(int(record.intelligence), unit.accessory)
		unit.agility = int(record.agility)
		if VETERANS.has(source):
			var stats: Vector2i = VETERANS[source]
			unit.strength = maxi(unit.strength, stats.x)
			unit.intelligence = maxi(unit.intelligence, stats.y)
			unit.agility = maxi(unit.agility, 180)
		unit.tactic_ids = SanguowaiTactics.enemy_tactics(unit.id, LEVEL, unit.intelligence, unit.strength)
		unit.can_reappear_in_field = false
		enemies.append(unit)
	for unit in enemies:
		_set_starting_soldiers(unit, app.database)
	app.state.random_seed = seed_box[0]
	return enemies


static func challenge(app) -> void:
	if app.battle != null or app.state.rift_gate_open or app.state.rift_stage not in [1, 2, 3, 4]:
		return
	GameBattle.begin_battle(app, army(app, app.state.rift_stage - 1), GUARD)


static func try_patrol(app, behavior: int) -> void:
	var state: GameState = app.state
	if state.rift_stage != 1 or GameplaySettings.skip_random_encounters():
		return
	var p := TimeRiftMap.cell(state.x, state.y)
	if p.y == TimeRiftMap.EXIT.y or p == TimeRiftMap.START[1]:
		return
	if not EncounterRules.roll_step(state, behavior, 2):
		return
	var seed_box := [state.random_seed]
	# 二代第一章洞内普通地面（$B2E1、$B304），同一队用一种兵，人数沿用二代十六项表。
	var thieves := EncounterRules.next(seed_box, 2) != 0
	var count: int = EncounterRules.FORMATION_SIZES[EncounterRules.next(seed_box, 16)]
	var enemies := []
	for i in count:
		var unit = EncounterRules.create_troop(app.database, 3 if thieves else 4, 8, seed_box, LEVEL)
		unit.name = "盗贼" if thieves else "黄巾贼"
		_set_starting_soldiers(unit, app.database)
		enemies.append(unit)
	state.random_seed = seed_box[0]
	GameBattle.begin_battle(app, enemies, PATROL)


static func opening(app) -> void:
	var controller = app.battle_controller
	if app.battle_id == PATROL:
		controller.begin_commands()
		return
	var wave: int = 5 if app.battle_id == FINAL else app.state.rift_stage
	controller.show_message(OPENING[wave], -1, controller.begin_commands)


static func finish(app, outcome: int) -> void:
	var id: int = app.battle_id
	var victory := outcome == BattleTypes.BattleOutcome.VICTORY
	if victory and id == GUARD and app.state.rift_stage == 4:
		# 第一仗已按回合写回战损和道具，直接用现队伍开第二仗，中间不能移动、补给或存档。
		GameBattle.initialize_battle(app, army(app, 4), FINAL)
		opening(app)
		return
	app.battle = null
	app.battle_controller = null
	app.battle_menu_active = false
	app.battle_id = -1
	app.speaker_id = -1
	app.talking_npc_local_x = null
	if outcome == BattleTypes.BattleOutcome.DEFEAT or (id == FINAL and victory):
		TimeRift.return_home(app, victory)
		return
	if victory and id == GUARD:
		app.state.rift_gate_open = true
		if app.state.rift_stage == 1:
			app.world_actors.hide_actor(app.state.place, TimeRift.SLOT)
		var message: String = TimeRift.REPORTS[app.state.rift_stage]
		GameTransitions.start_battle_return_transition(app, func() -> void:
			app.say(message, -1, app.return_to_world))
		return
	GameTransitions.start_battle_return_transition(app, app.return_to_world)
