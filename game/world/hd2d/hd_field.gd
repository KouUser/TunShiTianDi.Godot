class_name HdField
extends SubViewport
## 地图、战场和过门快照用相同的 2D 画布，各自保存地形、光照和景深。
const TILE := 16.0
## 前景图集的前四排各容纳两张动态图集，下面的格序和固定地表完全相同。
const STATIC_ROW := 4 * 16
const CLOUD_NOISE := preload("res://game/battle/cloud_noise.tres")

@onready var canvas: CanvasTerrain = $Stage
@onready var landscape: ShaderMaterial = canvas.ground.material
@onready var lighting: HdLighting = $Stage/Lighting
@onready var atmosphere: HdAtmosphere = $Stage/Camera/Atmosphere

var focus: ShaderMaterial = CanvasTerrain.FOCUS.duplicate()
var _place := -1
var _revision := -1
var _base := Vector2.ZERO
var _map_area := Rect2i()
var _map_key := []
var _map_cells: ImageTexture
var _animated_light := true
var _light_origin := Vector2.INF


func attach_display(display: Sprite2D) -> void:
	display.texture = get_texture()
	display.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	display.material = focus


func bind_ground(texture: Texture2D) -> void:
	landscape.set_shader_parameter("map_tex", texture)
	atmosphere.particles.set_shader_parameter("field_light", canvas.light_map.get_texture())
	landscape.set_shader_parameter("cloud_noise", CLOUD_NOISE)


static func overlay_coords(source: int, uv: Vector2i) -> Vector2i:
	# 楼桑补景与城镇共用图源，空出的第八个位置放剧情山脊。
	if source == WorldScene.LOUSANG_MAP_SOURCE:
		source = 5
	elif source == WorldScene.RIDGE_MAP_SOURCE:
		source = 7
	return Vector2i((source % 2) * 16, (source / 2) * 16) + uv


func sync_tiles(cells: Dictionary[Vector2i, Vector3i], blocks: Dictionary[Vector2i, int],
		area: Rect2i, key: Array, terrain: StitchedMap, state: GameState, overlay: TileMapLayer) -> void:
	if area == _map_area and key == _map_key:
		return
	var shared := _map_area.intersection(area) if key == _map_key else Rect2i()
	_map_area = area
	_map_key = key
	var layout := terrain.layout_for(state.place)
	if layout == null or layout.pages.is_empty():
		atmosphere.clear()
		landscape.set_shader_parameter("beam_strength", 0.0)
		landscape.set_shader_parameter("cloud_strength", 0.0)
		return
	if _place != state.place or _revision != terrain.revision:
		_change_place(layout, terrain.revision)
	# 洞壁、火盆和帐篷的高度取决于相邻格，移动后重新计算交集的最外一圈。
	if shared.has_area() and (layout.category in [2, 3, 4] or layout.place_id == 17):
		shared = shared.grow(-1)
	_sync_layers(cells, area, shared, terrain, overlay)
	canvas.build_relief(layout, blocks, _base, landscape, focus)
	lighting.configure(layout, _base, area, blocks, landscape)
	var cell := Vector2i(state.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(state.y))
	atmosphere.field(layout, blocks, cell, lighting.mood)
	landscape.set_shader_parameter("beam_strength", atmosphere.beam_strength())
	# 大地图和城镇（含楼桑村）共用日照。雪越密，地面接收到的直射光越少。
	var sunlight := 0.0
	if layout.category in [0, 5]:
		sunlight = 1.0 if layout.category == 0 else 0.9
		if atmosphere.kind == HdAtmosphere.Kind.SNOW:
			sunlight *= 1.0 - 0.55 * atmosphere.strength
	landscape.set_shader_parameter("cloud_strength", sunlight)
	# 室内固定光源可随地面保存。保留所有依赖时钟的效果，飘尘和人物在外层独立更新。
	_animated_light = sunlight > 0.0 or not cells.is_empty() or atmosphere.beam_strength() > 0.0 \
			or lighting.mood in [HdLighting.Mood.CAVERN, HdLighting.Mood.RUIN]
	_light_origin = Vector2.INF


## 前景轮廓按整格缓存，水面掩码每格四个象限，分别标记陆地、明水和岸影。
func _sync_layers(cells: Dictionary[Vector2i, Vector3i], area: Rect2i, shared: Rect2i,
		terrain: StitchedMap, overlay: TileMapLayer) -> void:
	var extent := area.size * 2
	canvas.begin_tiles(area, shared)
	for strip in WorldScene._outside_strips(area, shared):
		_sync_strip(strip, terrain, overlay)
	var pixels := PackedByteArray()
	pixels.resize(extent.x * extent.y)
	for cell in cells:
		var index := cell - area.position * 2
		pixels[index.y * extent.x + index.x] = 255 if cells[cell].z > 0 else 128
	var mask := Image.create_from_data(extent.x, extent.y, false, Image.FORMAT_R8, pixels)
	if _map_cells == null or _map_cells.get_size() != Vector2(extent):
		_map_cells = ImageTexture.create_from_image(mask)
		landscape.set_shader_parameter("map_cells", _map_cells)
	else:
		_map_cells.update(mask)


func _sync_strip(strip: Rect2i, terrain: StitchedMap, overlay: TileMapLayer) -> void:
	for y in range(strip.position.y, strip.end.y):
		for x in range(strip.position.x, strip.end.x):
			var cell := Vector2i(x, y)
			var source := overlay.get_cell_source_id(cell)
			var uv: Vector2i
			if source >= 0:
				uv = overlay_coords(source, overlay.get_cell_atlas_coords(cell))
			else:
				uv = terrain.atlas_coords(cell)
				if uv.x < 0:
					continue
				uv.y += STATIC_ROW
			canvas.set_tile(cell, uv)


func _change_place(layout: PlaceTerrain, revision: int) -> void:
	_place = layout.place_id
	_revision = revision
	_base = Vector2(layout.pages[0].bounds.position)
	canvas.prepare_town(layout)
	canvas.petals.multimesh = null
	landscape.set_shader_parameter("overworld", layout.category == 0)
	if _place == PlaceMap.LOU_SANG_PLACE:
		_scatter_petals(layout.pages[0])


func _scatter_petals(page: TerrainPage) -> void:
	var blossoms := PackedVector2Array()
	for i in page.baked.size():
		if page.baked[i] == 0x37 and i % 3 == 1 \
				and not WorldVisualRules.land_bank_at(_place, page.baked, i, page.bounds.size.x):
			var cell := Vector2(i % page.bounds.size.x, i / page.bounds.size.x)
			blossoms.append(cell + Vector2(0.5, 0.7))
	canvas.scatter(blossoms)


func present(dimensions: Vector2i, origin: Vector2, actors: Array[FieldActor], clock: float) -> void:
	if _light_origin != origin or size != dimensions:
		_light_origin = origin
		frame_ground(dimensions)
		canvas.light_map.render_target_update_mode = UPDATE_WHEN_PARENT_VISIBLE if _animated_light else UPDATE_ONCE
		focus.set_shader_parameter("map_offset", origin / TILE - Vector2(_map_area.position))
		landscape.set_shader_parameter("origin", origin / TILE - _base)
		landscape.set_shader_parameter("cell_origin", Vector2(_map_area.position) - _base)
		if atmosphere.kind == HdAtmosphere.Kind.CITY:
			var offset := (origin.x - origin.y * 0.55) * StitchedMap.DETAIL / dimensions.y
			landscape.set_shader_parameter("beam_offset", offset)
	if _animated_light:
		landscape.set_shader_parameter("seconds", clock)
	atmosphere.scroll(origin, clock)
	canvas.present(origin, _base, actors, clock)


func frame_ground(dimensions: Vector2i, moving_camera := true) -> void:
	if size == dimensions and canvas.ground.size != Vector2.ZERO:
		return
	size = dimensions
	canvas.size_ground(dimensions, moving_camera)
	atmosphere.resize(dimensions / StitchedMap.DETAIL)
	var span := Vector2(dimensions) / (StitchedMap.DETAIL * TILE)
	landscape.set_shader_parameter("span", span)
	focus.set_shader_parameter("span", span)
