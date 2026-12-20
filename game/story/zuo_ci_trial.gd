extends RefCounted
class_name ZuoCiTrial

## 独立的幻境战，不占用 ROM 的战役及对话编号。
const BATTLE_ID := -2
const SLOT := 15  # 原场景槽位最大为 11
const SAGE_SPRITE := 0xDB  # 复用城内老者的行走图
const SPEAKER_ID := 0xF1  # 对白独立，避免给华佗等共用老者行走图的 NPC 换头像
const STAGES := 3
const NO_TACTICS := 1
const NO_ATTACK := 2
const STORM := 3
const TACTIC_BAN := "左慈第一试，我军不能施计。"
const ATTACK_BAN := "左慈第二试，我军不能普攻。"
const NO_CELL := Vector2i(-1, -1)
const INTRO := [
	"老夫借汝等的影子摆下三阵。\n头一阵，汝军不得施计。\n可敢与自己一战？",
	"上回试过武勇，这回考考智谋。\n第二阵，汝军不得攻击或总攻。\n可敢应战？",
	"最后一阵，每回合末，\n老夫将随机施一计，伤汝全军。\n胜则传汝遁甲天书，可敢应战？",
]


static func cities(database) -> Array[int]:
	var result: Array[int] = []
	for place in database.data.places:
		# 结局重建的洛阳不再有自由行军入口，只取原洛阳。
		if (place.category == 5 and place.id not in [81, PlaceMap.LOU_SANG_PLACE]) \
				or place.id == GameSearch.LUOYANG_RUINS:
			result.append(place.id)
	return result


static func deploy(world, state) -> void:
	if state.zuo_ci_wins >= STAGES or world.definitions.has(SLOT):
		return
	var place = world.database.place(state.place)
	if place == null or place.category not in [5, 6] or state.place in [81, PlaceMap.LOU_SANG_PLACE]:
		return
	if state.zuo_ci_route.size() != STAGES:
		# 不推进主线的遭遇随机数；老存档第一次进城时也只抽一次。
		var choices := cities(world.database)
		choices.shuffle()
		state.zuo_ci_route.assign(choices.slice(0, STAGES))
	if state.zuo_ci_route[state.zuo_ci_wins] != state.place:
		return
	var cell := find_cell(world, state, place.category)
	if cell == NO_CELL:
		return
	world.add_stationary_guest(SLOT, SAGE_SPRITE, cell)


## 从城门沿可走地面找一片空地。站在开阔处，四周留路，固定不游走。
static func find_cell(world, state, category: int) -> Vector2i:
	var db = world.database
	var origin := NO_CELL
	var reserved := {GameSearch.FAQIU_SEAL_TILE: true, GuanYuHealing.BAG_TILE: true}
	for warp in db.data.warps:
		reserved[Vector2i(warp.source_x, warp.source_y)] = true
		if warp.place == state.place:
			origin = Vector2i(warp.destination_x, warp.destination_y)
			reserved[origin] = true
	if origin == NO_CELL:
		return NO_CELL
	for npc in world.definitions.values():
		reserved[Vector2i(npc.x, npc.y)] = true
	for actor in world.actors:
		reserved[Vector2i(actor.x, actor.y)] = true
	var mask := ChestMapRules.opened_mask(state, state.place)
	var queue: Array[Vector2i] = [origin]
	var seen := {origin: true}
	var index := 0
	var fallback := NO_CELL
	var best := 0
	while index < queue.size():
		var cell := queue[index]
		index += 1
		var clear: bool = not reserved.has(cell) and not world.occupied(null, state, cell.x, cell.y)
		var sides: Array[Vector2i] = []
		for direction in 4:
			var adj := Vector2i(cell.x + WorldNavigation.DELTA_X[direction],
					WorldNavigation.neighbor_y(cell.y, direction))
			if state.place == LuoyangRuins.PLACE and ViewportRules.encoded_tile_y_to_continuous_tile_y(adj.y) < LuoyangRuins.NORTH_WALL:
				continue
			# 守门剧情可能临时封路，仍按地形搜索城内，禁止在其原位及相邻格部署。
			if reserved.has(adj):
				clear = false
			if not WorldNavigation.is_inside_map(adj.x, adj.y) \
					or db.behavior_at(adj.x, adj.y, category, state.map_variants, state.place, mask) >= 0x0E:
				continue
			sides.append(adj)
			if not seen.has(adj):
				seen[adj] = true
				queue.append(adj)
		if not clear or sides.size() < 3 or ChestMapRules.find_hidden_at(cell.x, cell.y) != null \
				or ChestMapRules.find_at(state.place, cell.x, cell.y) != null:
			continue
		var block: int = db.block_at(cell.x, cell.y, category, state.map_variants, state.place, mask)
		if block not in WorldVisualRules.TOWN_PATHS and block not in [0x69, 0xAB]:
			continue
		# 双格街道只需另一侧能绕行。相邻两边借斜角连通，至少连成一条完整的路。
		var corners := 0
		for horizontal in sides:
			if horizontal.x == cell.x:
				continue
			for vertical in sides:
				if vertical.y != cell.y and not reserved.has(Vector2i(horizontal.x, vertical.y)) \
						and db.behavior_at(horizontal.x, vertical.y, category,
								state.map_variants, state.place, mask) < 0x0E:
					corners += 1
		if corners < sides.size() - 1:
			continue
		var score := sides.size() + int(cell.distance_squared_to(origin) >= 36)
		if score > best:
			best = score
			fallback = cell
			if best == 5:
				break
	return fallback


static func _say(app, text: String, completed: Callable, ask := false) -> void:
	app.say(text, SPEAKER_ID, completed, false, ask)
	app.dialogue.speaker_name = "左慈"


static func talk(app) -> void:
	var wins: int = app.state.zuo_ci_wins
	if wins >= STAGES or wins >= app.state.zuo_ci_route.size() or app.state.zuo_ci_route[wins] != app.state.place:
		app.return_to_world()
		return
	var accept := func() -> void:
		app.return_to_world()
		GameBattle.begin_battle(app, [], BATTLE_ID)
	var prompt: String = INTRO[wins]
	if wins + 1 == NO_ATTACK and GameFieldTactics.field_strategist(app) == null:
		prompt = "第二阵，汝军不得攻击或总攻。\n汝军尚无军师，难施计谋。\n仍要应战么？"
	_say(app, prompt, func() -> void:
		GameDialogue.show_story_confirmation(app, accept,
			"呵呵，倒也沉得住气。\n待汝准备妥当，再来此处寻我。"), true)


static func item_error(stage: int, item: int) -> String:
	if item == 0x19:
		return "幻影无法招降。"
	if stage == NO_TACTICS and OfficerLoot.is_book(item):
		return TACTIC_BAN
	if stage == NO_ATTACK and ((0x35 <= item and item <= 0x38) or item == OfficerLoot.CRITICAL_STONE):
		return ATTACK_BAN
	return ""


## 按等级取每系当前一阶。左慈在场外施法，不受所在城的水木地形和军师流派限制。
static func storm_tactics(level: int) -> Array:
	var tiers := {}
	for row in SanguowaiTactics.rows():
		if row != null and row.category in [0, 1, 2] and SanguowaiTactics.group_selectable(row.sanguowai_id) \
				and SanguowaiTactics.unlocked(row, level):
			tiers[row.category] = row
	return tiers.values()


static func cast_storm(engine, result) -> void:
	var pool := storm_tactics(engine.formation_level)
	if pool.is_empty():
		return
	var tactic = pool[engine.next(pool.size())]
	var caster := BattleTypes.BattleUnit.new()
	caster.name = "左慈"
	caster.intelligence = 255
	var turn := BattleEngine.Turn.new()
	turn.side = 1
	turn.index = -1
	turn.command = BattleTypes.BattleCommand.tactic(tactic.id, BattleTypes.BattleCommand.ALL_TARGETS)
	var start: int = result.events.size()
	var divisor := SanguowaiTactics.group_divisor(engine.living_unit_count(0))
	for index in engine.allies.size():
		var unit = engine.allies[index]
		if not unit.is_alive:
			continue
		var damage := SanguowaiTactics.elemental_damage(tactic, caster.intelligence, engine.next(16),
				divisor, engine.effects[1].reduced_tactic_damage)
		engine.apply_tactic_damage(result, turn, tactic, caster, unit, 0, index, damage)
	if result.events.size() > start:
		result.events[start].group_event_count = result.events.size() - start


static func finish(app, outcome: int) -> void:
	var stage: int = app.battle.zuo_ci_stage
	var message := "胜己不易，整顿兵马再来吧。"
	if outcome == BattleTypes.BattleOutcome.VICTORY and stage == app.state.zuo_ci_wins + 1:
		app.state.zuo_ci_wins = stage
		app.world_actors.hide_actor(app.state.place, SLOT)
		if stage == STAGES:
			app.state.give_item(OfficerLoot.DUNJIA_BOOK)
			message = "三试皆胜，此书归汝！\n获得遁甲天书。"
		elif stage == NO_TACTICS:
			message = "好身手！下一阵，且看汝的智谋。\n老夫在别城等你。"
		else:
			message = "有勇有谋，果然不凡！\n再到别城寻我，破最后一阵吧。"
	elif outcome == BattleTypes.BattleOutcome.ESCAPED:
		message = "待汝准备妥当，再来此地。"
	app.battle = null
	app.battle_controller = null
	app.battle_menu_active = false
	app.battle_id = -1
	app.speaker_id = -1
	app.talking_npc_local_x = null
	GameTransitions.start_battle_return_transition(app,
		func() -> void: _say(app, message, app.return_to_world))
