class_name NpcExitRoute
extends RefCounted
## 剧情退场期间队伍和其他 NPC 不走动。对话结束后只寻路一次，按地图格播放。

const STEP_FRAMES := 8
const FADE_FRAMES := 10
const SEARCH_LIMIT := 512
const FALLBACK_RADIUS := 6

var actor: NpcMotionRules.NpcMotionState
var cells: Array[Vector2i]
var returning := false
var frame := 0
var complete := false


func _init(walker: NpcMotionRules.NpcMotionState, path: Array[Vector2i], back := false) -> void:
	actor = walker
	cells = path
	returning = back


## 进场时按原路线折返。水计中途没有换图，其他角色也保持原位。
func return_trip() -> NpcExitRoute:
	var path := cells.duplicate()
	path.reverse()
	return NpcExitRoute.new(actor, path, true)


static func plan(actors: WorldActors, walker: NpcMotionRules.NpcMotionState,
		preferred: int, to_house := false) -> NpcExitRoute:
	var state: GameState = actors.owner
	var db := actors.database
	var category: int = db.place(state.place).category
	var opened := ChestMapRules.opened_mask(state, state.place)
	var start := Vector2i(walker.x, walker.y)
	var blocked := _occupied_cells(actors, state, walker)
	var queue: Array[Vector2i] = [start]
	var parent := {start: start}
	var destination := start
	var fallback_distance := 0
	var index := 0
	var found := false
	# 洛阳城外东西两端也有返回格，袁术从南边的林间空地回封地。
	var south_road := state.place == 0x21
	if south_road:
		preferred = 2
	var order := [preferred, (preferred + 1) % 4, (preferred + 3) % 4, (preferred + 2) % 4]
	while not found and index < queue.size() and index < SEARCH_LIMIT:
		var cell := queue[index]
		index += 1
		for direction in order:
			var next := Vector2i(cell.x + WorldNavigation.DELTA_X[direction],
					WorldNavigation.neighbor_y(cell.y, direction))
			if parent.has(next) or blocked.has(next) or not WorldNavigation.is_inside_map(next.x, next.y):
				continue
			var behavior := db.behavior_at(next.x, next.y, category, state.map_variants, state.place, opened)
			# 出口、门槛只作终点，不穿过传送格，也不让 NPC 触发玩家换图。
			if behavior == (0x0E if to_house else 0x0F) and (not south_road or direction == 2):
				destination = cell
				found = true
				break
			if behavior >= 6:
				continue
			if category == 0 and db.block_at(next.x, next.y, category, state.map_variants,
					state.place) != MapSceneryRules.WORLD_GRASS:
				continue
			parent[next] = cell
			queue.append(next)
			# 出口被队伍堵死时就近退到空地；无路可走也要完成剧情回调。
			var distance := _map_delta(start, next).length_squared()
			if distance <= FALLBACK_RADIUS * FALLBACK_RADIUS and distance > fallback_distance:
				destination = next
				fallback_distance = distance
	var path: Array[Vector2i] = [destination]
	while destination != start:
		destination = parent[destination]
		path.append(destination)
	path.reverse()
	if not to_house:
		_trim_offscreen(path, state)
	return NpcExitRoute.new(walker, path)


static func _map_delta(a: Vector2i, b: Vector2i) -> Vector2i:
	return Vector2i(b.x - a.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(b.y)
			- ViewportRules.encoded_tile_y_to_continuous_tile_y(a.y))


## 徐庶离城等长路线走出画面即可交还控制，给宽屏和人物脚影留一格余量。
static func _trim_offscreen(path: Array[Vector2i], state: GameState) -> void:
	var window := GameDisplay.render_size()
	var scale := GameDisplay.frame_rect(window.x, window.y).size.y / GameDisplay.LOGICAL_HEIGHT
	var half_view := Vector2(window) / (2.0 * GameDisplay.art_scale(scale)) + Vector2(16, 16)
	for i in range(1, path.size()):
		var offset := _map_delta(Vector2i(state.x, state.y), path[i]).abs() * 16
		if offset.x >= half_view.x or offset.y >= half_view.y:
			path.resize(i + 1)
			break


static func _occupied_cells(actors: WorldActors, state: GameState, walker) -> Dictionary:
	var occupied := {}
	for other in actors.actors:
		if other == walker or not other.visible:
			continue
		occupied[Vector2i(other.x, other.y)] = true
		if other.moving:
			occupied[Vector2i(other.previous_x, other.previous_y)] = true
		if actors.uses_quilt(other):
			occupied[Vector2i(other.x + 1, other.y)] = true
	var ids: Array = actors.map_drawing_ids(state)
	for i in mini(PartyTrail.VISIBLE_SLOTS, ids.size()):
		if ids[i] < 0 or (actors.party_visibility_mask & (1 << i)) == 0:
			continue
		var pos := actors.party_trail.pixel_position(state, i, 1.0)
		var y := ViewportRules.continuous_tile_y_to_encoded_tile_y(roundi(pos.y / 16))
		occupied[Vector2i(roundi(pos.x / 16), y)] = true
	return occupied


func tick() -> void:
	if complete:
		return
	var walk_frames := (cells.size() - 1) * STEP_FRAMES
	var duration := maxi(FADE_FRAMES, walk_frames)
	if frame >= duration:
		finish()
		return
	if frame < walk_frames:
		@warning_ignore("integer_division")
		var edge := frame / STEP_FRAMES
		var from := cells[edge]
		var to := cells[edge + 1]
		actor.previous_x = from.x
		actor.previous_y = from.y
		actor.x = to.x
		actor.y = to.y
		if to.x != from.x:
			actor.direction = 1 if to.x > from.x else 3
		else:
			actor.direction = 2 if to.y > from.y else 0
		actor.flags |= 0x20
		actor.progress_frames = (frame % STEP_FRAMES + 1) * 2
		actor.animation_counter = WorldVisualRules.advance_gait(actor.animation_counter, true)
	frame += 1
	var fade := frame if returning else duration - frame
	actor.exit_opacity = minf(1.0, float(fade) / FADE_FRAMES)


func finish() -> void:
	actor.flags &= ~0x20
	actor.previous_x = actor.x
	actor.previous_y = actor.y
	actor.exit_opacity = 1.0
	complete = true
