class_name WorldView
extends RefCounted
## 将队伍和 NPC 的世界位置换算成画布坐标。WorldScene 和转场角色层共享遮挡与排序规则。

var database: RomDatabase = null
var navigation: WorldNavigation = null
var art: RomArt = null
var actors: WorldActors = null
var party_trail: PartyTrail = null
var npc_paint_order: Array[int] = []
var _last_slots := PackedInt32Array()
var actor_draws: Array = []  # Array[WorldActorDraw]（消费方只读，见 world_actor_draw.gd）
var actor_window_bounds = null  # Rect2i | null
var field_dialogue_window_bounds = null
var field_dialogue_portrait_bounds = null  # Rect2i | null（同上）
var additional_actor_window_bounds = null  # Rect2i | null
var third_actor_window_bounds = null  # Rect2i | null
var extra_actor_window_bounds = null
var actor_screen_offset_y: int = 0
var _scenery: MapSceneryRules


func _init(database_: RomDatabase, navigation_: WorldNavigation, art_: RomArt,
		actors_: WorldActors, party_trail_: PartyTrail) -> void:
	database = database_
	navigation = navigation_
	art = art_
	actors = actors_
	party_trail = party_trail_


## 可见图块由地形规则直接解析。进入地点时无须再为全图生成 NPC、传送点和图层。
func scenery_for(place: int, category: int) -> MapSceneryRules:
	if place < 0 or place >= 128 or TimeRiftMap.contains(place) or CaoCaoTomb.contains(place):
		return null
	var entry = database.place(place)
	if entry == null or entry.category != category:
		return null
	if _scenery == null:
		_scenery = MapSceneryRules.new(database)
	return _scenery


## 低编号精灵最后画。同样人数的剧情换位也要重新排序。
func _update_paint_order(deployment: Array) -> void:
	var changed := _last_slots.size() != deployment.size()
	if changed:
		_last_slots.resize(deployment.size())
		npc_paint_order.resize(deployment.size())
	for i in deployment.size():
		var slot: int = deployment[i].slot
		if _last_slots[i] != slot:
			_last_slots[i] = slot
			changed = true
	if not changed:
		return
	for i in deployment.size():
		var insertion: int = i
		while insertion > 0 and _last_slots[npc_paint_order[insertion - 1]] < _last_slots[i]:
			npc_paint_order[insertion] = npc_paint_order[insertion - 1]
			insertion -= 1
		npc_paint_order[insertion] = i


func collect_actors(canvas_width: int, state, visual_x: float, visual_y: float,
		step_progress: float, into: Array, ui_scale := 1.0, projection: HdProjection = null,
		reuse_draws := false) -> void:
	if not reuse_draws:
		into.clear()
	var count := 0
	var padding := GameDisplay.art_padding(canvas_width, ui_scale)
	var to_ui := GameDisplay.art_scale(ui_scale) / ui_scale
	@warning_ignore("integer_division")
	var side_tiles_pixels: int = (canvas_width - GameDisplay.LOGICAL_WIDTH) / 2
	var camera_x: int = roundi(visual_x - WorldVisualRules.CAMERA_ANCHOR_X) - side_tiles_pixels
	var camera_y: int = roundi(visual_y - WorldVisualRules.CAMERA_ANCHOR_Y)
	var deployment: Array = actors.actors
	_update_paint_order(deployment)
	var has_windows := field_dialogue_window_bounds != null or field_dialogue_portrait_bounds != null \
			or actor_window_bounds != null or additional_actor_window_bounds != null \
			or third_actor_window_bounds != null or extra_actor_window_bounds != null
	for i in npc_paint_order.size():
		var actor = deployment[npc_paint_order[i]]
		if not actor.visible:
			continue
		var x: int = actor.screen_x + side_tiles_pixels if actor.screen_position_override \
			else roundi(actor.pixel_x) - camera_x
		var y: int = actor.screen_y if actor.screen_position_override \
			else roundi(actor.pixel_y) - camera_y + WorldVisualRules.SPRITE_Y_OFFSET
		if actor.screen_position_override and actor.screen_tracks_camera:
			x -= roundi(visual_x - actor.screen_camera_x)
			y -= roundi(visual_y - actor.screen_camera_y)
		if has_windows and _hidden_by_window(state.place, x - side_tiles_pixels, y, to_ui, projection, actor.transpose_image):
			continue
		if actor_screen_offset_y != 0:
			y = ViewportRules.positive_modulo(y - 1 + actor_screen_offset_y, 256) + 1
		var lift := projection.lift if projection != null else 0.0
		if x < -16 - padding.x or x >= canvas_width + padding.x \
				or y + lift < -16 - padding.y or y + lift >= GameDisplay.LOGICAL_HEIGHT + padding.y:
			continue
		var npc = actors.definition(actor)
		var appearance: int = actor.appearance_id_override if actor.appearance_id_override >= 0 else npc.general_id
		var draw := _make_draw(into, count, appearance, actor.direction, actor.animation, x, y, actor.transpose_image)
		draw.opacity = actor.exit_opacity
		if state.place == CaoCaoTomb.CRYPT and npc.general_id in CaoCaoTomb.GUARDS:
			draw.opacity *= 0.65
		draw.world_position = Vector2(actor.pixel_x, actor.pixel_y + WorldVisualRules.SPRITE_Y_OFFSET)
		if actor.screen_position_override or actor_screen_offset_y != 0:
			draw.world_position = Vector2(x + camera_x, y + camera_y)
		draw.under_quilt = draw.bed and actors.uses_quilt(npc)
		count += 1
	# Original OAM reserves exactly three map actors before NPC slot 3.
	# Draw in reverse OAM order so the leader retains hardware priority.
	var map_party: Array = actors.map_drawing_ids(state)
	for slot in range(map_party.size() - 1, -1, -1):
		if (party_trail.visibility_mask & (1 << slot)) == 0:
			continue
		if map_party[slot] < 0:
			continue
		var position: Vector2 = party_trail.pixel_position(state, slot, step_progress)
		var px: int = roundi(position.x) - camera_x
		var py: int = roundi(position.y) - camera_y + WorldVisualRules.SPRITE_Y_OFFSET
		if has_windows and _hidden_by_window(state.place, px - side_tiles_pixels, py, to_ui, projection, false):
			continue
		if actor_screen_offset_y != 0:
			py = ViewportRules.positive_modulo(py - 1 + actor_screen_offset_y, 256) + 1
		var draw := _make_draw(into, count, map_party[slot], party_trail.direction(state, slot),
			party_trail.animation(slot), px, py, false)
		draw.world_position = position + Vector2(0, WorldVisualRules.SPRITE_Y_OFFSET)
		if actor_screen_offset_y != 0:
			draw.world_position.y = py + camera_y + position.y - roundf(position.y)
		count += 1
	if into.size() > count:
		into.resize(count)


static func _make_draw(into: Array, index: int, id: int, direction: int, animation: int,
		x: int, y: int, bed_pose: bool) -> WorldActorDraw:
	if index == into.size():
		into.append(WorldActorDraw.new())
	var draw: WorldActorDraw = into[index]
	draw.opacity = 1.0
	draw.under_quilt = false
	draw.flip_x = null
	draw.id = id
	draw.direction = direction
	draw.animation = animation
	draw.x = x
	draw.y = y
	draw.bed = bed_pose
	return draw


func shore_edges(state, x: int, continuous_y: int, category: int, opened_chests: int) -> int:
	var up: bool = _water_at(state, x, continuous_y - 1, category, opened_chests)
	var right: bool = _water_at(state, x + 1, continuous_y, category, opened_chests)
	var down: bool = _water_at(state, x, continuous_y + 1, category, opened_chests)
	var left: bool = _water_at(state, x - 1, continuous_y, category, opened_chests)
	return (0 if up else 1) | (0 if right else 2) | (0 if down else 4) | (0 if left else 8)


func _water_at(state, px: int, continuous_py: int, category: int, opened_chests: int) -> bool:
	var y: int = ViewportRules.continuous_tile_y_to_encoded_tile_y(continuous_py)
	var block: int = database.block_at(px, y, category, state.map_variants, state.place, opened_chests)
	return WorldVisualRules.water_mask(category, block) == 15


func _hidden_by_window(place: int, x: int, y: int, to_ui: float, projection: HdProjection, bed: bool) -> bool:
	if projection != null and projection.lens != HdProjection.FLAT:
		var center := projection.extent * 0.5
		var point := center + Vector2(x - 120, y - 112)
		var projected := projection.actor_center(point, bed) - center
		x = roundi(projected.x) + 120
		y = roundi(projected.y) + 112
	return window_suppresses(place, x, y, to_ui)


func window_suppresses(place: int, x: int, y: int, to_ui := 1.0) -> bool:
	var center_x: int = x + 8
	var center_y: int = y + 8
	# 对话框和头像使用界面坐标。旧式格子窗口仍按原始 OAM 位置判断。
	if to_ui != 1.0:
		center_x = 128 + roundi((center_x - 128) * to_ui)
		center_y = 120 + roundi((center_y - 120) * to_ui)
	if field_dialogue_window_bounds != null and _rect_contains(field_dialogue_window_bounds, center_x, center_y):
		return true
	if field_dialogue_portrait_bounds != null and _rect_contains(field_dialogue_portrait_bounds, center_x, center_y):
		return true
	if extra_actor_window_bounds != null:
		for bounds in extra_actor_window_bounds:
			if window_suppresses_window(bounds, place, x, y):
				return true
	return window_suppresses_window(actor_window_bounds, place, x, y) \
		or window_suppresses_window(additional_actor_window_bounds, place, x, y) \
		or window_suppresses_window(third_actor_window_bounds, place, x, y)


func window_suppresses_window(window, place: int, x: int, y: int) -> bool:
	if window == null:
		return false
	if field_dialogue_window_bounds != null and window == field_dialogue_window_bounds:
		return false
	return WindowSuppressionRules.suppresses(x, y, window.position.x, window.position.y, window.size.x, window.size.y, place)


static func _rect_contains(bounds: Rect2i, px: int, py: int) -> bool:
	return bounds.has_point(Vector2i(px, py))
