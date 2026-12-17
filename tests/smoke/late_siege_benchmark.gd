extends SceneTree

const SiegeOrders := preload("res://tests/smoke/siege_orders.gd")

## 无饰品逐城基准。默认每阵容一局，复测整批可传 -- --trials=1188 --first=22002。
## --stage=70 只测司马师接司马懿。真实战斗引擎推进，不读写玩家存档。
const C := BattleTypes.BattleCommand
const F := FormationRules.FormationId
const ACT := CampaignContracts.CampaignActionKind
const WIN := BattleTypes.BattleOutcome.VICTORY
const SERIES := {77: 54, 70: 71}
const STAGES := [
	40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 77,
	55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 78, 70,
]
# 后排诸葛亮任军师，五名上阵武将均可留到终战。
const ROSTERS := [
	[215, 66, 65, 176, 213, 172, 173],
	[215, 172, 65, 173, 157, 176, 213],
	[215, 157, 65, 176, 213, 66, 172],
]
const ARMS := [
	{1: 0x138, 2: 0x123, 4: 0x141, 8: 0x13A, 16: 0x146},
	{1: 0x138, 2: 0x144, 4: 0x143, 8: 0x13E, 16: 0x147},
]

class Silent extends RefCounted:
	func play_tactic(_id): pass
	func stop_music(): pass

var database: RomDatabase
var navigation: WorldNavigation
var state: GameState
var campaign: CampaignRuntime
var battle: BattleEngine
var art: RomArt
var battle_controller
var battle_id: int
var battle_defeat_key_wait := false
var battle_rewards_issued := false
var battle_menu_active := false
var menu
var dialogue
var mode: int
var text_speed_raw := 0
var audio_player := Silent.new()
var sima_music_held := false
var sima_music := -1
var cache := {}


func recalculate_strategy_capacity() -> void:
	GameProgression.recalculate_strategy_capacity(self)


func sample(team: int, chapter: int) -> GameState:
	var key := Vector2i(team, chapter)
	if not cache.has(key):
		state = GameState.new_game(true)
		state.random_seed = 19890519
		state.place = 0
		state.story_phase = chapter
		state.chapter = chapter
		state.experience = Progression.next_level_experience(49)
		var seq := LevelUpSequence.new(database, state)
		while not seq.finished:
			seq.next()
		assert(state.level == 50)
		var ids: Array = ROSTERS[team]
		state.recruit(ids[0], database)
		for old in [168, 169, 170]:
			state.detach_physical_slot(state.member(old).physical_slot, true)
		for i in range(1, ids.size()):
			state.recruit(ids[i], database)
		state.formation = ids.duplicate()
		state.strategist_id = 213
		for officer in state.party:
			officer.weapon = ARMS[chapter - 7][WeaponRules.for_officer(officer.id)]
			officer.armor = 0x63 if chapter == 7 else 0x65
			officer.helmet = 0x6E if chapter == 7 else 0x6F
			officer.shield = 0x137
			assert(officer.accessory == 0 and officer.can_equip(officer.weapon))
		state.heal_party()
		recalculate_strategy_capacity()
		var formed := state.set_map_formation(F.ARROW)
		assert(formed)
		state.spent_sp += FormationRules.cost(F.ARROW)
		recalculate_strategy_capacity()
		assert(state.validate() and state.active_party().size() == 5)
		cache[key] = state.to_dict()
	return GameState.from_dict(cache[key].duplicate(true))


func castable(i: int, id: int, target: int) -> bool:
	return SiegeOrders.castable(battle, i, id, target)


func issue_orders() -> void:
	SiegeOrders.issue_orders(battle)


func fight(id: int) -> int:
	var site = database.data.battles[id]
	if site.has_position:
		state.x = site.x
		state.y = site.y
	var enemies := GameBattle.build_garrison(self, site)
	GameBattle.initialize_battle(self, enemies, id)
	if BattleOpeningRules.forces_enemy_surprise(id):
		battle.advance_enemy_surprise_round()
	while battle.outcome == 0 and battle.round_number < 100:
		if battle.pending_interaction != null:
			battle.answer_interaction(false)
			continue
		issue_orders()
		var turn = battle.advance_round()
		GameBattle.commit_battle_state(self, turn)
	if battle.outcome == WIN and SERIES.has(id):
		state.defeated_battles.append(id)
		var next_id := -1
		for action in campaign.on_battle_won(id, state):
			if action.kind == ACT.SET_FLAG:
				state.set_flag(action.id, action.value != 0)
			if action.kind == ACT.START_BATTLE:
				next_id = action.id
		assert(next_id == SERIES[id])
		var points: int = battle.allied_sp
		assert(state.sp == points)
		return fight(next_id)
	return battle.outcome


func _initialize() -> void:
	var trials := 3
	var first := 22002
	var stage := -1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--trials="):
			trials = arg.get_slice("=", 1).to_int()
		if arg.begins_with("--first="):
			first = arg.get_slice("=", 1).to_int()
		if arg.begins_with("--stage="):
			stage = arg.get_slice("=", 1).to_int()
	if trials < 1 or first < 0 or (stage != -1 and not STAGES.has(stage)):
		printerr("需要正数样本数、非负起始序号和有效的攻城首战编号")
		quit(1)
		return
	database = RomDatabase.load_data()
	art = RomArt.new(database)
	navigation = WorldNavigation.new(database)
	campaign = CampaignRuntime.new(database)
	var timeouts := 0
	for id in STAGES:
		if stage != -1 and id != stage:
			continue
		var wins := [0, 0, 0]
		var count := 0
		for n in range(first, first + trials):
			var team := n % ROSTERS.size()
			state = sample(team, 7 if id < 55 or id == 77 else 8)
			state.random_seed = (0x131123D + id * 0x104631 + n * 0x9E3779B1) & 0xFFFFFFFF
			battle = null
			battle_controller = null
			var outcome := fight(id)
			if outcome == WIN:
				wins[team] += 1
				count += 1
			elif outcome == 0:
				timeouts += 1
		print("战斗 %02d  %d/%d  %.1f%%  各队胜场 %s" % [id, count, trials, count * 100.0 / trials, wins])
	print("达到回合上限的场次 ", timeouts)
	battle_controller = null
	battle = null
	quit(int(timeouts > 0))
