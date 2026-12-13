extends RefCounted
class_name PartyTrail

const GameStateScript := preload("res://game/state/game_state.gd")
const WorldNavigationScript := preload("res://game/world/world_navigation.gd")
const WorldVisualRulesScript := preload("res://game/world/world_visual_rules.gd")
const ViewportRulesScript := preload("res://game/world/viewport_rules.gd")

const VISIBLE_SLOTS: int = 3

var previous: Array = [null, null, null]  # WorldTrailPoint[VisibleSlots]
var gait_counters: Array = [0, 0, 0]  # int[VisibleSlots]
var gait_accumulator: float = 0.0
var owner: GameState = null
var visibility_mask: int = 7
var visible_count_override: int = -1


func set_visibility_mask(mask: int, visible_count: int = -1) -> void:
	visibility_mask = mask & 7
	visible_count_override = visible_count


func reset(state: GameState, initial_formation: bool = false) -> void:
	owner = state
	visibility_mask = 7
	visible_count_override = -1
	gait_accumulator = 0.0
	for i in range(gait_counters.size()):
		gait_counters[i] = 0
	state.world_trail = []
	# E50D stacks actors. E495 calculates both follower logical tiles
	# from the leader, but accumulates their screen offsets: the last
	# actor is two squares behind visually, one square behind in RAM.
	var dx: int = WorldNavigationScript.DELTA_X[state.direction] if initial_formation else 0
	var dy: int = WorldNavigationScript.DELTA_Y[state.direction] if initial_formation else 0
	for i in range(VISIBLE_SLOTS):
		var logical_distance: int = min(i, 1)
		var extra_visual_distance: int = max(0, i - 1)
		var point = GameStateScript.WorldTrailPoint.new()
		point.x = state.x - dx * logical_distance
		point.y = ViewportRulesScript.offset_tile_y(state.y, -dy * logical_distance)
		point.direction = state.direction
		point.visual_offset_x = -dx * extra_visual_distance * 16
		point.visual_offset_y = -dy * extra_visual_distance * 16
		state.world_trail.append(point)
		previous[i] = copy(point)


func attach(state: GameState) -> void:
	owner = state
	visibility_mask = 7
	visible_count_override = -1
	if state.world_trail == null or state.world_trail.size() != VISIBLE_SLOTS or state.world_trail[0] == null \
			or state.world_trail[0].x != state.x or state.world_trail[0].y != state.y:
		reset(state)
		return
	# Older saved trails may include the storage-only row15. Rebuild
	# those following positions with the same original walking rule.
	for point in state.world_trail:
		if point == null or not ViewportRulesScript.is_canonical_tile_y(point.y):
			reset(state)
			return
	for i in range(VISIBLE_SLOTS):
		previous[i] = copy(state.world_trail[i])


func begin_step(state: GameState, destination_x: int, destination_y: int, direction: int) -> void:
	if owner != state or state.world_trail == null or state.world_trail.size() != VISIBLE_SLOTS:
		attach(state)
	for i in range(VISIBLE_SLOTS):
		previous[i] = copy(state.world_trail[i])
	# $F3F2 keeps the current foot and clears its low frame counter.
	for i in range(VISIBLE_SLOTS):
		gait_counters[i] = WorldVisualRulesScript.begin_walking_step(gait_counters[i])
	for i in range(VISIBLE_SLOTS - 1, 0, -1):
		var target = previous[i - 1]
		var dx: int = target.x - previous[i].x
		var dy: int = target.y - previous[i].y
		var point = GameStateScript.WorldTrailPoint.new()
		point.x = target.x
		point.y = target.y
		if dx != 0:
			point.direction = 1 if dx > 0 else 3
		elif dy != 0:
			point.direction = 2 if dy > 0 else 0
		else:
			point.direction = previous[i].direction
		state.world_trail[i] = point
	var head = GameStateScript.WorldTrailPoint.new()
	head.x = destination_x
	head.y = destination_y
	head.direction = direction
	state.world_trail[0] = head


func pixel_position(state: GameState, slot: int, progress: float) -> Vector2:
	if owner != state or state.world_trail == null or state.world_trail.size() != VISIBLE_SLOTS:
		attach(state)
	var target = state.world_trail[slot]
	var from = previous[slot]
	return Vector2(lerpf(from.x * 16, target.x * 16, clampf( progress, 0.0, 1.0)) +
			lerpf(from.visual_offset_x, target.visual_offset_x, clampf( progress, 0.0, 1.0)),
			ViewportRulesScript.interpolate_pixel_y(from.y, target.y, progress) +
			lerpf(from.visual_offset_y, target.visual_offset_y, clampf( progress, 0.0, 1.0)))


func direction(state: GameState, slot: int) -> int:
	return state.direction if slot == 0 else state.world_trail[slot].direction


func animation(slot: int) -> int:
	return WorldVisualRulesScript.gait_frame(gait_counters[slot])


func tick_gait(delta_time: float, moving: bool) -> void:
	gait_accumulator += min(0.25, delta_time) * 60.0
	var ticks: int = int(gait_accumulator)
	gait_accumulator -= ticks
	advance_gait(ticks, 2 if moving else 0)


func advance_gait(ticks: int, pixels_per_tick: int) -> void:
	var moving: bool = pixels_per_tick > 0
	var movement_flags: int = 2 if pixels_per_tick == 2 else 0
	for tick in range(ticks):
		for i in range(gait_counters.size()):
			gait_counters[i] = WorldVisualRulesScript.advance_gait(gait_counters[i], moving, movement_flags)


# C89C during a blocking source palette restore advances only the
# visible map actors, without consuming field movement/RNG ticks.
func advance_visible_gait(state: GameState) -> void:
	if owner != state:
		push_error("InvalidOperationException: Party gait owner changed.")
		return
	var count: int = visible_count_override if visible_count_override >= 0 else state.map_party_ids().size()
	for i in range(min(VISIBLE_SLOTS, count)):
		if (visibility_mask & (1 << i)) != 0:
			gait_counters[i] = WorldVisualRulesScript.advance_gait(gait_counters[i], false)


func occupies(state: GameState, x: int, y: int) -> bool:
	if state.world_trail == null:
		return state.x == x and state.y == y
	var visible: int = visible_count_override if visible_count_override >= 0 else state.map_party_ids().size()
	for i in range(min(visible, state.world_trail.size())):
		if (visibility_mask & (1 << i)) != 0 and state.world_trail[i].x == x and state.world_trail[i].y == y:
			return true
	return false


static func copy(point) -> Variant:
	var c = GameStateScript.WorldTrailPoint.new()
	c.x = point.x
	c.y = point.y
	c.direction = point.direction
	c.visual_offset_x = point.visual_offset_x
	c.visual_offset_y = point.visual_offset_y
	return c
