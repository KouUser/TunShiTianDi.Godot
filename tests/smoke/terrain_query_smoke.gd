## 对照原图块查询与画面快速路径，覆盖图页边沿、开箱和剧情变体。
## Godot --headless --path . -s res://tests/smoke/terrain_query_smoke.gd
extends SceneTree

const MapReference := preload("res://tests/reference/map_reference.gd")

var reference: MapReference

var checked := 0
var failures := 0


func _initialize() -> void:
	var app: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	app.begin_new_game()
	app.return_to_world()
	reference = MapReference.new(app.database)
	var world := app.world_scene
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/index.json"))
	for key in catalog:
		var place := int(key)
		app.state.place = place
		var layout := world.backdrop.layout_for(place)
		if layout == null:
			push_error("Missing place " + key)
			failures += 1
			continue
		for page in layout.pages:
			var center := page.bounds.get_center()
			app.state.x = center.x
			app.state.y = ViewportRules.continuous_tile_y_to_encoded_tile_y(center.y)
			var scenery := reference.map_for(place, layout.category)
			for flag in 2:
				app.state.map_variants.fill(flag)
				var opened := 0 if flag == 0 else 0xffff
				_compare(app, layout, scenery, opened, page.bounds.grow(1))
	print("Terrain queries ", checked, " places=", catalog.size(), " errors=", failures)
	app.queue_free()
	await process_frame
	quit(0 if failures == 0 and checked > 0 else 1)


func _compare(app: GameApplication, layout: PlaceTerrain, scenery: PlaceMap, opened: int, area: Rect2i) -> void:
	var state := app.state
	var world := app.world_scene
	var category := layout.category
	var rules := app.world_view.scenery_for(state.place, category)
	if (rules == null) != (scenery == null):
		push_error("Scenery availability mismatch %d" % state.place)
		failures += 1
	for y in range(area.position.y, area.end.y):
		var encoded := ViewportRules.continuous_tile_y_to_encoded_tile_y(y)
		for x in range(area.position.x, area.end.x):
			var tile := Vector2i(x, y)
			var expected := Vector2i(-1, -1)
			if scenery != null:
				var old := reference.cell(scenery, x, encoded, state, opened)
				expected = Vector2i(old[0], old[1])
			elif TimeRiftMap.contains(state.place) or CaoCaoTomb.contains(state.place):
				# 附加场景没有原版地点模型。独立读图页索引和地块表，核对重烘焙后的运行时 TileSet。
				var block := StitchedMap.extra_block(null, state.place, x, encoded)
				expected.x = RomDatabase.resolve_chest(block, state.place, x, encoded, opened)
			if expected.x < 0:
				expected.x = app.database.block_at(x, encoded, category, state.map_variants, state.place, opened)
			var value := world._resolve_tile(state, tile, encoded, category, rules, opened, false, layout)
			checked += 1
			if value != expected:
				if failures < 10:
					push_error("place=%d cell=%s flags=%s got=%s expected=%s" % [
							state.place, tile, opened, value, expected])
				failures += 1
