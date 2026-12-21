# NPC 演员的权威位置集合：绘制、对话、碰撞三方共用（含跟随/NPC 部署 EnterScene）。
#
#   PartyGraphicCache` → 只读约定 getter（GDScript 无只读集合；消费方不得改）。
#   Definition()/MapDrawingIds() 的调用面按 null 安全处理。
#   campaign_runtime.gd L169 已确立），调用处解包。
# - InvalidOperationException（BeginKongMingWake/CommitKongMingWake/
#   RetainInteraction/EnterScene 的 flag-only 校验）→ push_error + 提前 return
# - ReferenceEquals(a,b) → `a == b`（GDScript 对象 == 即引用同一）。
# - `(uint)state.randomSeed`：GDScript int 为 64 位，后续全部 `& 255` 取样，
#   以免破坏 usePartyGraphicCache 的“同一缓存随时间演化”语义）。
# - Cross-refs：CampaignRuntime 公开方法逐一核对（OnSceneEntered/NpcVisible/
#   GetNpcDeploymentDialogue/ApplyNpcDeploymentChanges/ApplyNpcScriptedChanges/
#   GetNpcInteraction/GetDeployedNpcInteraction/GetKongMingStandingInteraction）
extends RefCounted
class_name WorldActors

const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignActionKind := Contracts.CampaignActionKind
const CampaignFlags := Contracts.CampaignFlags
const MotionRulesScript := preload("res://game/world/npc_motion_rules.gd")
const ChestMapRulesScript := preload("res://game/world/chest_map_rules.gd")
const RomDataScript := preload("res://game/data/rom_data.gd")

# 客栈的 0～5 号是常驻 NPC。队长睡下铺，另两人依次向上，床铺之间留一格过道。
const SIMA_BED_SLOT := 6
const SIMA_PILLOWS := [Vector2i(51, 22), Vector2i(51, 20), Vector2i(51, 18)]

var database: RomDatabase = null
var party_trail: PartyTrail = null
var actors: Array = []
var definitions: Dictionary = {}  # int slot → RomNpc
var deployed_dialogues: Dictionary = {}  # int slot → int text
var deployed_one_time_lines: Dictionary = {}  # int slot → bool
var retained_interactions: Dictionary = {}  # int slot → int dialogue
var campaign = null
var owner = null
var random = null  # NpcMotionRules.NpcRandom
var accumulator: float = 0.0
var scripted_accumulator: float = 0.0
var phase: int = 0
var place: int = -1
var graphic_owner = null  # GameState
var party_graphic_cache: Array[int] = [-1, -1, -1]
var use_party_graphic_cache: bool = false
var kong_ming_wake_owner = null  # GameState，可为 null
var kong_ming_sleeping = null  # NpcMotionState
var kong_ming_standing = null
var kong_ming_sleeping_before = null
var kong_ming_standing_before = null


var party_visibility_mask: int:
	get: return party_trail.visibility_mask


var uses_party_graphic_cache: bool:
	get: return use_party_graphic_cache


func _init(database_: RomDatabase, party_trail_: PartyTrail) -> void:
	database = database_
	party_trail = party_trail_


func _pillow_at(slot: int) -> Vector2i:
	if is_instance_valid(database.terrain):
		if place == 1 and slot >= SIMA_BED_SLOT and slot < SIMA_BED_SLOT + SIMA_PILLOWS.size():
			return SIMA_PILLOWS[slot - SIMA_BED_SLOT]
		if place == 3 and slot == 2:
			return Vector2i(11, 57)
		if place == 25 and slot == 1:
			return Vector2i(20, 434)
	return Vector2i(-1, -1)


func uses_quilt(npc) -> bool:
	return _pillow_at(npc.slot).x >= 0


func enter_scene(state, runtime) -> void:
	clear_kong_ming_wake_memento()
	owner = state
	campaign = runtime
	place = state.place
	accumulator = 0.0
	scripted_accumulator = 0.0
	phase = 0
	party_trail.set_visibility_mask(7)
	use_party_graphic_cache = false
	synchronize_party_graphics(state)
	actors.clear()
	definitions.clear()
	retained_interactions.clear()
	deployed_dialogues.clear()
	deployed_one_time_lines.clear()
	if TimeRiftMap.SITE_NAMES.has(place):
		return
	# Original E7C0 loads run scene callbacks before completing deployment.
	# These commands only update the session's persisted flags.
	for action in runtime.on_scene_entered(place, state):
		if action.kind != CampaignActionKind.SET_FLAG:
			push_error("Scene deployment requires a flag-only callback.")
			return
		state.set_flag(action.id, action.value != 0)
		if action.id >= 0x6570 and action.id < 0x6670:
			state.map_variants[action.id - 0x6570] = action.value
	var seed: int = int(state.random_seed)
	random = MotionRulesScript.NpcRandom.new()
	random.ac = seed & 255
	random.ad = (seed >> 8) & 255
	random.ae = ((seed >> 16) & 255) | 1
	var previous_appearance: int = -1
	for npc in database.data.npcs:
		if npc.place != place:
			continue
		var actor = MotionRulesScript.create(npc)
		var pillow := _pillow_at(npc.slot)
		if pillow.x >= 0:
			# 卧榻由左枕右被组成，对话和卧姿共用床头坐标。
			actor.x = pillow.x
			actor.y = pillow.y
			actor.previous_x = actor.x
			actor.previous_y = actor.y
		actor.visible = runtime.npc_visible(npc, state)
		if actor.visible and place == WorldTransitionRules.SI_SHUI_PASS and npc.slot == 0:
			_place_sun_ce(actor, state)
		# E84F reuses the previous deployment's graphics, while the
		# record's own identity still drives interaction and flags.
		if (npc.sprite_flags & 0x40) != 0 and previous_appearance >= 0 \
				and previous_appearance != npc.general_id:
			actor.appearance_id_override = previous_appearance
		previous_appearance = actor.appearance_id_override if actor.appearance_id_override >= 0 else npc.general_id
		actors.append(actor)
		definitions[npc.slot] = npc
		var dialogue: Array = runtime.get_npc_deployment_dialogue(npc, state)  # [text, oneTime]
		deployed_dialogues[npc.slot] = dialogue[0]
		deployed_one_time_lines[npc.slot] = dialogue[1]
	runtime.apply_npc_deployment_changes(actors, state)
	runtime.apply_npc_scripted_changes(actors, state)
	if place == PlaceMap.LOU_SANG_PLACE or place in WorldVisualRules.ISLAND_TOWNS:
		for actor in actors:
			if not database.on_land_bank(place, actor.x, actor.y, state.map_variants):
				continue
			var taken := func(cell: Vector2i) -> bool: return occupied(actor, state, cell.x, cell.y)
			var dest := WorldNavigation.inland(database, state, Vector2i(actor.x, actor.y), taken)
			actor.x = dest.x
			actor.y = dest.y
			actor.previous_x = dest.x
			actor.previous_y = dest.y
	ZuoCiTrial.deploy(self, state)
	GuanYuHealing.deploy(self, state)
	TimeRift.deploy(self, state)
	CaoCaoTomb.deploy(self, state)


## 孙策在关门前等候。用进关方向选边，转身或读档不会把他调到华雄身后。
func _place_sun_ce(actor: NpcMotionRules.NpcMotionState, state: GameState) -> void:
	if state.returns.is_empty():
		return
	var entry: GameState.WorldReturn = state.returns.back()
	if entry.place != 0 or entry.direction != 2:
		return
	# 南侧沿用原位 (119, 394)，北侧同样离关门三格。旧档的队伍可能正站在新位置上。
	actor.y = 388
	actor.previous_y = actor.y
	actor.direction = 0
	for x in [119, 120, 118, 121]:
		if not party_trail.occupies(state, x, actor.y):
			actor.x = x
			actor.previous_x = x
			break


## 支线访客只存在于当次场景，沿用地图角色的碰撞、朝向和交谈判定。
func add_stationary_guest(slot: int, sprite: int, cell: Vector2i, sleeping := false) -> void:
	var npc := RomData.RomNpc.new()
	npc.place = place
	npc.slot = slot
	npc.general_id = sprite
	npc.x = cell.x
	npc.y = cell.y
	npc.x_packed = 0x80
	if sleeping:
		npc.sprite_flags = 0x80
	var actor: NpcMotionRules.NpcMotionState = NpcMotionRules.create(npc)
	actor.direction = 2
	actor.visible = true
	actor.visibility_override = 1
	definitions[slot] = npc
	actors.append(actor)


func definition(actor):
	if not definitions.has(actor.slot):
		push_error("KeyNotFoundException: actor slot has no deployed definition.")
		return null
	return definitions[actor.slot]


func synchronize_party_graphics(state) -> void:
	if graphic_owner != state:
		graphic_owner = state
		for index in party_graphic_cache.size():
			party_graphic_cache[index] = -1
	var ids: Array = state.map_party_ids()
	# 842F only replaces cache slots for the current live formation.
	# Remaining graphics retain actual history, never a guessed ID.
	var limit: int = mini(ids.size(), 3)
	for index in range(limit):
		party_graphic_cache[index] = ids[index]


func map_drawing_ids(state):  # → Array[int]（usePartyGraphicCache 时为共享缓存本体，勿改）
	synchronize_party_graphics(state)
	return party_graphic_cache if use_party_graphic_cache else state.map_party_ids()


func tick(delta_time: float, state, runtime) -> void:
	if owner != state or place != state.place or campaign != runtime:
		enter_scene(state, runtime)
	refresh_visibility(state, runtime)
	runtime.apply_npc_scripted_changes(actors, state)
	var opened_chests: int = ChestMapRulesScript.opened_mask(state, place)
	accumulator += minf(0.25, delta_time) * 60.0
	while accumulator >= 1.0:
		accumulator -= 1.0
		var behavior_at := Callable(self, "_behavior_at").bind(place, state, opened_chests)
		var occupied := Callable(self, "_occupied").bind(state)
		MotionRulesScript.tick(actors, phase, behavior_at, occupied, random)
		phase += 1


func tick_scripted(delta_time: float, state, runtime) -> void:
	if owner != state or place != state.place or campaign != runtime:
		enter_scene(state, runtime)
	refresh_visibility(state, runtime)
	runtime.apply_npc_scripted_changes(actors, state)
	scripted_accumulator += minf(0.25, delta_time) * 60.0  # 同上（SD-D R）
	while scripted_accumulator >= 1.0:
		scripted_accumulator -= 1.0
		MotionRulesScript.tick_scripted(actors)


func _behavior_at(actor, x: int, y: int, scene: int, state, opened_chests: int) -> int:
	var place_obj = database.place(scene)
	var category: int = place_obj.category if place_obj != null else 0
	return database.behavior_at(x, y, category, state.map_variants, scene, opened_chests)


func _occupied(actor, x: int, y: int, state) -> bool:
	return occupied(actor, state, x, y) or GuanYuHealing.can_find_bag(state, x, y)


func get_actor(scene: int, slot: int):
	if scene != place:
		return null
	for actor in actors:
		if actor.slot == slot:
			return actor
	return null


func refresh_visibility(state, runtime) -> void:
	for actor in actors:
		# E888 selects visibility only when F8DC deploys the scene.
		# Later6300/story writes do not rewrite the cached0500 flags.
		if actor.visibility_override >= 0:
			actor.visible = actor.visibility_override != 0
		elif state.flag(CampaignFlags.npc_consumed(actor.place, actor.slot)):
			hide_actor(actor.place, actor.slot)


func hide_actor(scene: int, slot: int) -> bool:
	var actor = get_actor(scene, slot)
	if actor == null:
		return false
	actor.flags = 0
	actor.visible = false
	actor.visibility_override = 0
	return true


func begin_kong_ming_wake(state) -> void:
	if state != owner or state.place != 0x19 or place != 0x19:
		push_error("InvalidOperationException: Kong Ming wake requires the current cottage deployment.")
		return
	if kong_ming_wake_owner != null:
		push_error("InvalidOperationException: Kong Ming wake already owns this deployment.")
		return
	var sleeping = get_actor(0x19, 1)
	var standing = get_actor(0x19, 3)
	if sleeping == null or standing == null:
		push_error("InvalidOperationException: Kong Ming source actors are missing.")
		return
	kong_ming_wake_owner = state
	kong_ming_sleeping = sleeping
	kong_ming_standing = standing
	kong_ming_sleeping_before = sleeping.script_snapshot()
	kong_ming_standing_before = standing.script_snapshot()
	# AA77 copies only0540..0590: current screen and world positions.
	# Keep the standing actor's own0530 direction,05A0 gait, graphic,
	# identity and dialogue. The source flags replace0506 with88.
	standing.x = sleeping.x
	standing.y = sleeping.y
	if uses_quilt(sleeping) and not sleeping.screen_position_override:
		# 起身后站在床边，避开等待的队伍。两格床面都不能用来站人。
		for offset in [Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP, Vector2i(-1, 1), Vector2i(1, 1)]:
			var cell: Vector2i = Vector2i(sleeping.x, sleeping.y) + offset
			if not occupied(standing, state, cell.x, cell.y) and _behavior_at(standing, cell.x, cell.y, place, state, 0) < 0x0e:
				standing.x = cell.x
				standing.y = cell.y
				break
	standing.screen_position_override = sleeping.screen_position_override
	standing.screen_x = sleeping.screen_x
	standing.screen_y = sleeping.screen_y
	sleeping.flags = 0
	sleeping.visible = false
	sleeping.visibility_override = 0
	standing.flags = 0x88
	standing.visible = true
	standing.visibility_override = 1
	standing.scripted = false


func owns_kong_ming_wake(state) -> bool:
	return state == kong_ming_wake_owner and state == owner and place == 0x19 and state.place == 0x19 \
		and get_actor(0x19, 1) == kong_ming_sleeping and get_actor(0x19, 3) == kong_ming_standing


func commit_kong_ming_wake(state) -> void:
	if not owns_kong_ming_wake(state):
		push_error("InvalidOperationException: Kong Ming wake deployment changed.")
		return
	# Normal1BE completion leaves the standing cached actor in this
	# room. A real EnterScene rebuild, not ReturnToWorld, removes it.
	clear_kong_ming_wake_memento()


func cancel_kong_ming_wake(state) -> void:
	if owns_kong_ming_wake(state):
		restore_kong_ming_actor(kong_ming_sleeping, kong_ming_sleeping_before)
		restore_kong_ming_actor(kong_ming_standing, kong_ming_standing_before)
	clear_kong_ming_wake_memento()


static func restore_kong_ming_actor(actor, before) -> void:
	# Restore only fields owned by this source replacement.
	actor.x = before.x
	actor.y = before.y
	actor.flags = before.flags
	actor.visible = before.visible
	actor.visibility_override = before.visibility_override
	actor.screen_position_override = before.screen_position_override
	actor.screen_x = before.screen_x
	actor.screen_y = before.screen_y
	actor.screen_tracks_camera = before.screen_tracks_camera
	actor.screen_camera_x = before.screen_camera_x
	actor.screen_camera_y = before.screen_camera_y
	actor.scripted = before.scripted


func clear_kong_ming_wake_memento() -> void:
	kong_ming_wake_owner = null
	kong_ming_sleeping = null
	kong_ming_standing = null
	kong_ming_sleeping_before = null
	kong_ming_standing_before = null


func begin_sima_bed_scene(state) -> void:
	var party: Array = state.map_party_ids()
	synchronize_party_graphics(state)
	use_party_graphic_cache = false
	for index in mini(party.size(), SIMA_PILLOWS.size()):
		add_stationary_guest(SIMA_BED_SLOT + index, party[index], SIMA_PILLOWS[index], true)
	party_trail.set_visibility_mask(0)


func end_sima_bed_scene(state) -> void:
	for slot in range(SIMA_BED_SLOT, SIMA_BED_SLOT + SIMA_PILLOWS.size()):
		var actor = get_actor(place, slot)
		if actor != null:
			actors.erase(actor)
			definitions.erase(slot)
	# 队长在原落脚点起身。跟随者沿过道向右排开，向上排会站在中铺上。
	for index in range(1, PartyTrail.VISIBLE_SLOTS):
		var follower = PartyTrail.copy(state.world_trail[0])
		follower.x += index
		state.world_trail[index] = follower
	party_trail.attach(state)
	var count: int = state.map_party_ids().size()
	party_trail.set_visibility_mask((1 << count) - 1)


func restore_sima_return_party_flags(state) -> void:
	# 不足三人时保留起身时的实际人数，避免旧队友从缓存重新出现。
	if state.map_party_ids().size() < PartyTrail.VISIBLE_SLOTS:
		return
	synchronize_party_graphics(state)
	use_party_graphic_cache = true
	party_trail.set_visibility_mask(7, 3)


func retain_interaction(scene: int, slot: int, dialogue: int) -> void:
	var actor = get_actor(scene, slot)
	if actor == null or not actor.visible:
		push_error("InvalidOperationException: Cannot retain an absent scene actor.")
		return
	retained_interactions[slot] = dialogue


func interaction(npc, state) -> Array:
	var actor = get_actor(npc.place, npc.slot)
	if actor == null or not actor.visible:
		return []
	if npc.place == 0x19 and npc.slot == 3 and actor.visibility_override == 1:
		return campaign.get_kong_ming_standing_interaction(npc, state)
	if retained_interactions.has(npc.slot):
		return campaign.get_npc_interaction(npc, state, retained_interactions[npc.slot])
	if not deployed_dialogues.has(npc.slot) or not deployed_one_time_lines.has(npc.slot):
		push_error("InvalidOperationException: The visible actor has no deployed dialogue.")
		return []
	return campaign.get_deployed_npc_interaction(npc, state, deployed_dialogues[npc.slot],
		deployed_one_time_lines[npc.slot])


func occupied(self_actor, state, x: int, y: int) -> bool:
	if party_trail.occupies(state, x, y):
		return true
	for actor in actors:
		if actor != self_actor and actor.visible and actor.x == x and actor.y == y:
			return true
	return false


func npc_at(scene: int, x: int, y: int):
	if scene != place:
		return null
	for actor in actors:
		if not actor.visible or actor.y != y:
			continue
		# 床头与被尾都能交谈，空床没有交互。
		if x == actor.x or (x == actor.x + 1 and uses_quilt(actor)):
			return definition(actor)
	return null


func face(npc, direction: int) -> void:
	for actor in actors:
		if actor.slot == npc.slot and actor.place == npc.place:
			MotionRulesScript.face(actor, direction)
			return
