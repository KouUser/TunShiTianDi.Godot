## Godot --headless --path . -s res://tests/smoke/town_service_smoke.gd
## 用导入后的地形走城门到店门，再通过真实的传送、柜台查询和回城逻辑。
extends SceneTree

const Flags := CampaignContracts.CampaignFlags
var app: GameApplication
var errors := 0
var towns := 0
var doors := 0
var shops := 0
var services := {}
var rooms := {}
var wells := 0


func _initialize() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	app.begin_new_game()
	app.return_to_world()
	check_village_exit()
	for place in range(81, 128):
		if app.navigation.category(place) in [5, 6]:
			check_town(place)
	for warp in app.database.data.warps:
		if warp.id < 229 and app.navigation.category(warp.place) == 1 and warp.place != 1:
			check_room(warp)
	check_bed()
	print("Town service: ", towns, " maps, ", doors, " entrances, ", wells, " wells, ",
			rooms.size(), " other interiors, ", shops, " services ", services, ", ", errors, " errors")
	if errors == 0 and towns == 27 and doors == 147 and shops == 101 and services.size() == 6 and wells == 25 and rooms.size() == 24:
		print("SMOKE TOWN-SERVICE OK")
		quit(0)
	else:
		quit(1)


func fail(message: String) -> void:
	errors += 1
	if errors <= 15:
		printerr(message)


func check_village_exit() -> void:
	var state := app.state
	WorldTransitionRules.pop_parent(state) # 从新游戏的家中回到楼桑村。
	state.x = 373
	state.y = 382
	app.reset_world_visuals()
	GameMarch.activate_item(state, FieldResourceRules.SMOKE_ITEM)
	app.held_field_buttons = FieldInputRules.LEFT
	for x in [311, 310, 309]:
		walk_one_tile()
		if state.place != 0 or state.x != x or state.y != 121 or not state.returns.is_empty():
			fail("楼桑村西口持续向左行走，未到达大地图 (%d,121)" % x)
			break
	app.held_field_buttons = FieldInputRules.RIGHT
	walk_one_tile()
	app.held_field_buttons = 0
	GameMarch.clear_effects(state)
	if state.place != PlaceMap.LOU_SANG_PLACE or state.returns.size() != 1 or state.returns[0].x != 310:
		fail("离开入口再回头应能从左侧正常进村")


func walk_one_tile() -> void:
	for tick in ViewportRules.TILE_PIXELS:
		app.advance_world_movement(1)
		if not app.moving:
			break


func tile(x: int, y: int) -> Vector2i:
	return Vector2i(x, ViewportRules.encoded_tile_y_to_continuous_tile_y(y))


func behavior(place: int, pos: Vector2i) -> int:
	var y := ViewportRules.continuous_tile_y_to_encoded_tile_y(pos.y)
	return app.database.behavior_at(pos.x, y, app.navigation.category(place), app.state.map_variants, place)


# 门与楼梯只能作为终点，不能穿门抄近路。城内 NPC 会巡逻，这里只检查静态道路。
func flood(place: int, area: Rect2i, starts: Array[Vector2i]) -> Dictionary:
	var visited := {}
	var queue := starts.duplicate()
	for start in starts:
		visited[start] = behavior(place, start)
	while not queue.is_empty():
		var here: Vector2i = queue.pop_back()
		for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next := here + dir
			if visited.has(next) or not area.grow(1).has_point(next):
				continue
			var kind := behavior(place, next)
			visited[next] = kind
			if kind < 0x0e and area.has_point(next):
				queue.append(next)
	return visited


func check_town(place: int) -> void:
	var layout := app.world_scene.backdrop.layout_for(place)
	if layout == null:
		return
	towns += 1
	var page: TerrainPage = layout.pages[0]
	var area := page.bounds
	var starts: Array[Vector2i] = []
	if place == 81:
		starts.append(tile(175, 430)) # 重建后的洛阳在传送时改落点。
	for warp in app.database.data.warps:
		if warp.place == place and area.has_point(tile(warp.destination_x, warp.destination_y)):
			starts.append(tile(warp.destination_x, warp.destination_y))
	var visited := flood(place, area, starts)
	for i in page.baked.size():
		if page.baked[i] != 0x43:
			continue
		var well := area.position + Vector2i(i % area.size.x, i / area.size.x)
		wells += 1
		if visited.get(well, -1) != 0x14:
			fail("Well unreachable or walkable in %d at %s" % [place, well])
	for warp in app.database.data.warps:
		var door := tile(warp.source_x, warp.source_y)
		if warp.id >= 229 or not area.has_point(door):
			continue
		if visited.get(door, -1) != 0x0e:
			door.x += 1 # 同一门号可从相邻的右半入口进入。
		if visited.get(door, -1) != 0x0e:
			fail("Unreachable door %d in %d at %s" % [warp.id, place, door])
			continue
		doors += 1
		var state := app.state
		state.returns.clear()
		state.place = place
		state.x = door.x
		state.y = warp.source_y
		if not WorldTransitionRules.try_apply(state, app.database, 0x0e) or state.place != warp.place:
			fail("Wrong warp %d in %d" % [warp.id, place])
		elif state.place == 1:
			check_service(warp.id, place, door)


func check_service(id: int, town: int, door: Vector2i) -> void:
	app.reset_world_visuals()
	var state := app.state
	var arrival := tile(state.x, state.y)
	for page in app.world_scene.backdrop.layout_for(1).pages:
		if not page.bounds.has_point(arrival):
			continue
		var path := flood(1, page.bounds, [arrival])
		for clerk in app.world_actors.actors:
			var counter := tile(clerk.x, clerk.y) + Vector2i.DOWN
			if not page.bounds.has_point(counter) or not clerk.visible:
				continue
			var front := counter + Vector2i.DOWN
			if page.baked.has(0x51) and (page.baked.count(0x08) != 1 or page.block_at(counter) != 0x08 \
					or behavior(1, counter + Vector2i.RIGHT) >= 0x0e):
				fail("Inn counter must occupy only the tile in front of the clerk, warp %d" % id)
				return
			state.direction = 0
			state.x = front.x
			state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(front.y)
			var target = app.find_talk_target(front.x, WorldNavigation.neighbor_y(state.y, 0), 1, 0)[0]
			if path.get(front, 255) >= 14 or behavior(1, counter) != 0x16 or target == null \
					or target.slot != clerk.slot or app.world_actors.interaction(target, state).is_empty():
				fail("Counter in %d, warp %d, slot %d, floor %d, counter %d" % [
						town, id, clerk.slot, path.get(front, 255), behavior(1, counter)])
				return
			for exit: Vector2i in path:
				if path[exit] != 0x0f:
					continue
				state.x = exit.x
				state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(exit.y)
				if WorldTransitionRules.try_apply(state, app.database, 0x0f) and state.place == town \
						and tile(state.x, state.y) == door:
					shops += 1
					services[clerk.slot] = services.get(clerk.slot, 0) + 1
					return
			fail("Cannot return from shop %d in %d" % [id, town])
			return
	fail("No clerk for warp %d in %d" % [id, town])


func check_room(warp) -> void:
	var arrival := tile(warp.destination_x, warp.destination_y)
	var layout := app.world_scene.backdrop.layout_for(warp.place)
	for page in layout.pages:
		if not page.bounds.has_point(arrival):
			continue
		rooms[page.image_path] = true
		var path := flood(warp.place, page.bounds, [arrival])
		if path[arrival] >= 14 or not path.values().has(15):
			fail("Blocked entry/exit %d in %d" % [warp.id, warp.place])
		return
	fail("Missing room %d for warp %d" % [warp.place, warp.id])


func check_bed() -> void:
	var state := app.state
	state.place = 25
	state.story_phase = 6
	state.x = 20
	state.y = 435
	state.set_flag(Flags.place_changed(25), true)
	state.set_flag(Flags.story_bit(0x10), false)
	app.reset_world_visuals()
	var actors := app.world_actors
	var head = actors.npc_at(25, 20, 434)
	var foot = actors.npc_at(25, 21, 434)
	if head == null or foot == null or head.slot != 1 or foot.slot != 1:
		fail("Missing bedside interaction")
		return
	actors.begin_kong_ming_wake(state)
	var actor = actors.get_actor(25, 3)
	if not actor.visible or behavior(25, tile(actor.x, actor.y)) >= 14 or (actor.x == state.x and actor.y == state.y):
		fail("Kong Ming woke on a blocked tile")
	actors.cancel_kong_ming_wake(state)
	if actors.npc_at(25, 20, 434) != head:
		fail("Kong Ming lost his pillow")
