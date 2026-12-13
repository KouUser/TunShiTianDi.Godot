class_name WorldView
extends RefCounted
## 将队伍和 NPC 的世界位置换算成画布坐标。WorldScene 和转场角色层共享遮挡与排序规则。

const MapCatalogScript := preload("res://game/world/map_catalog.gd")
const MapSceneryRulesScript := preload("res://game/world/map_scenery_rules.gd")
const PlaceMapScript := preload("res://game/world/place_map.gd")

var database: RomDatabase = null
var navigation: WorldNavigation = null
var art: RomArt = null
var actors: WorldActors = null
var party_trail: PartyTrail = null
var npc_paint_order: Array[int] = []
var actor_draws: Array = []  # Array[WorldActorDraw]（消费方只读，见 world_actor_draw.gd）
var actor_window_bounds = null  # Rect2i | null
var field_dialogue_window_bounds = null
var field_dialogue_portrait_bounds = null  # Rect2i | null（同上）
var additional_actor_window_bounds = null  # Rect2i | null
var third_actor_window_bounds = null  # Rect2i | null
var extra_actor_window_bounds = null
var actor_screen_offset_y: int = 0
var _scenery_catalog: MapCatalog = null
var _scenery_rules: MapSceneryRules = null
var _scenery_maps: Dictionary = {}
var _scenery_tried: bool = false


func _init(database_: RomDatabase, navigation_: WorldNavigation, art_: RomArt,
		actors_: WorldActors, party_trail_: PartyTrail) -> void:
	database = database_
	navigation = navigation_
	art = art_
	actors = actors_
	party_trail = party_trail_


func get_scenery_map(place: int, category: int) -> PlaceMap:
	return _scenery_map(place, category)


func scenery_region(state, category: int) -> int:
	return _scenery_rules.visibility_region(state, category) if _scenery_rules != null else 0


## 原生替身：MapOverride 为 null 时按 place 取（并缓存）该图，category 不符即
func _scenery_map(place: int, category: int) -> PlaceMap:
	if place < 0:
		return null
	if not _scenery_tried:
		_scenery_tried = true
		_scenery_catalog = MapCatalogScript.load_data(database)
		if _scenery_catalog != null:
			_scenery_rules = MapSceneryRulesScript.new(database)
	if _scenery_catalog == null:
		return null
	if not _scenery_maps.has(place):
		_scenery_maps[place] = _scenery_catalog.load_place(place)
	var map: PlaceMap = _scenery_maps[place]
	return map if map != null and map.category == category else null


## 返回 [呈现块 id | -1（沿用本格原块）, 帐墙外侧土地条偏移]。
## PlaceMap.ShowScenery L205-211 的 region 对齐只作用于 Tilemap 建层路径）。
func _scenery_cell(map: PlaceMap, x: int, encoded_y: int, state, opened_chests: int) -> Array:
	if is_instance_valid(database.terrain):
		var painted := database.terrain.edited_block(state.place, x, encoded_y)
		if painted >= 0:
			return [RomDatabase.resolve_chest(painted, state.place, x, encoded_y, opened_chests), -1]
	var result: Array = map.scenery_tile(database, _scenery_catalog, _scenery_rules,
			PlaceMapScript.cell(x, encoded_y), state.map_variants, state.x, state.y)
	var tile: RomBlockTile = result[0]
	if tile == null:
		return [-1, result[1]]
	var block: int = tile.block
	# RomDatabase.BlockAt 内部完成，此处只补 scenery 替换出的块）。
	if block == 1 and state.place >= 0 and opened_chests != 0 \
			and ChestMapRules.resolve_block(1, state.place, x, encoded_y, opened_chests) == 2:
		block = 2
	return [block, result[1]]


func collect_actors(canvas_width: int, state, visual_x: float, visual_y: float,
		step_progress: float, into: Array, ui_scale := 1.0) -> void:
	into.clear()
	var padding := GameDisplay.art_padding(canvas_width, ui_scale)
	var to_ui := GameDisplay.art_scale(ui_scale) / ui_scale
	@warning_ignore("integer_division")
	var side_tiles_pixels: int = (canvas_width - GameDisplay.LOGICAL_WIDTH) / 2
	var camera_x: int = roundi(visual_x - WorldVisualRules.CAMERA_ANCHOR_X) - side_tiles_pixels
	var camera_y: int = roundi(visual_y - WorldVisualRules.CAMERA_ANCHOR_Y)
	# Paint higher slots first so lower original OAM indexes win an
	# overlap, independently of the deployment collection's order.
	var deployment: Array = actors.actors
	if npc_paint_order.size() != deployment.size():
		npc_paint_order.resize(deployment.size())
	for i in deployment.size():
		var insertion: int = i
		while insertion > 0 and deployment[npc_paint_order[insertion - 1]].slot < deployment[i].slot:
			npc_paint_order[insertion] = npc_paint_order[insertion - 1]
			insertion -= 1
		npc_paint_order[insertion] = i
	for i in npc_paint_order.size():
		var actor = deployment[npc_paint_order[i]]
		if not actor.visible:
			continue
		var npc = actors.definition(actor)
		var x: int = actor.screen_x + side_tiles_pixels if actor.screen_position_override \
			else roundi(actor.pixel_x) - camera_x
		var y: int = actor.screen_y if actor.screen_position_override \
			else roundi(actor.pixel_y) - camera_y + WorldVisualRules.SPRITE_Y_OFFSET
		if actor.screen_position_override and actor.screen_tracks_camera:
			x -= roundi(visual_x - actor.screen_camera_x)
			y -= roundi(visual_y - actor.screen_camera_y)
		if window_suppresses(state.place, x - side_tiles_pixels, y, to_ui):
			continue
		if actor_screen_offset_y != 0:
			y = ViewportRules.positive_modulo(y - 1 + actor_screen_offset_y, 256) + 1
		if x < -16 - padding.x or x >= canvas_width + padding.x \
				or y < -16 - padding.y or y >= GameDisplay.LOGICAL_HEIGHT + padding.y:
			continue
		var appearance: int = actor.appearance_id_override if actor.appearance_id_override >= 0 else npc.general_id
		var draw := _make_draw(appearance, actor.direction, actor.animation, x, y, actor.transpose_image)
		draw.world_position = Vector2(actor.pixel_x, actor.pixel_y + WorldVisualRules.SPRITE_Y_OFFSET)
		if actor.screen_position_override or actor_screen_offset_y != 0:
			draw.world_position = Vector2(x + camera_x, y + camera_y)
		draw.under_quilt = draw.bed and actors.uses_quilt(npc)
		into.append(draw)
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
		if window_suppresses(state.place, px - side_tiles_pixels, py, to_ui):
			continue
		if actor_screen_offset_y != 0:
			py = ViewportRules.positive_modulo(py - 1 + actor_screen_offset_y, 256) + 1
		var draw := _make_draw(map_party[slot], party_trail.direction(state, slot),
			party_trail.animation(slot), px, py, false)
		draw.world_position = position + Vector2(0, WorldVisualRules.SPRITE_Y_OFFSET)
		if actor_screen_offset_y != 0:
			draw.world_position.y = py + camera_y + position.y - roundf(position.y)
		into.append(draw)


static func _make_draw(id: int, direction: int, animation: int, x: int, y: int, bed_pose: bool) -> WorldActorDraw:
	var draw := WorldActorDraw.new()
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


## UnityEngine.Rect2i.Contains(Vector2Int) 复刻（Rect2i shim 无此成员且禁改）。
static func _rect_contains(bounds: Rect2i, px: int, py: int) -> bool:
	return bounds.has_point(Vector2i(px, py))
