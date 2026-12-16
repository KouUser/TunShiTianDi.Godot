class_name LuofengBattle
extends RefCounted

## 落凤坡南面两排草地跨入了 ROM 的第零章。沿用野战规则，不开放其他空白区。
const BATTLE_ID := -6
const SHU := 6
const BANDIT := 2
const XUANYUAN_SWORD := 0x276
const LINES := [
	"咦？怎么又是你？",
	"这是第零章，你们不应该出现在这里……",
	"三十多年前，你就在这里来回走了！",
]


static func contains(state: GameState) -> bool:
	if state.place != 0:
		return false
	return (state.y == 336 and state.x >= 81 and state.x <= 93) \
			or (state.y == 337 and state.x >= 83 and state.x <= 92)


static func party(db: RomDatabase, seed: Array) -> Array:
	var sizes := EncounterRules.FORMATION_SIZES
	var count: int = sizes[EncounterRules.next(seed, sizes.size())]
	var enemies := []
	for i in count:
		var unit := BattleTypes.BattleUnit.new()
		unit.id = BANDIT
		unit.name = db.character(BANDIT).name
		unit.level = EncounterRules.TROOP_STARTING_LEVELS[SHU] + EncounterRules.next(seed, 4)
		unit.strength = 7
		unit.intelligence = 7
		unit.agility = 7
		unit.max_soldiers = 65535
		unit.soldiers = unit.max_soldiers
		unit.weapon = XUANYUAN_SWORD
		BattleLoadout.apply_equipment(db, unit)
		enemies.append(unit)
	return enemies


static func opening(app) -> void:
	var controller: BattleController = app.battle_controller
	var line: String = LINES[app.battle.next(LINES.size())]
	controller.show_message(line, -1, controller.begin_commands)
