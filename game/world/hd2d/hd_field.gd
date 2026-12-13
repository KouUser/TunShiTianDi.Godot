class_name HdField
extends SubViewport
## 俯视格子投到 XZ 平面，屏幕方向与原碰撞坐标完全一致。世界单位为一格。

const DISTANCE := 32.0
const TILE := 16.0
## 前景图集的前四排各容纳两张动态图集，下面的格序和固定地表完全相同。
const STATIC_ROW := 4 * 16
const ACTOR_SHADER := preload("res://game/world/hd2d/actor.gdshader")

@onready var camera: Camera3D = $Stage/Camera
@onready var ground: MeshInstance3D = $Stage/Ground
@onready var landscape: ShaderMaterial = ground.material_override
@onready var scenery: MeshInstance3D = $Stage/Scenery
@onready var petals: MultiMeshInstance3D = $Stage/Petals
@onready var lighting: HdLighting = $Stage/Lighting
@onready var atmosphere: HdAtmosphere = $Stage/Camera/Atmosphere

var _actors: Array[Sprite3D] = []
var _contacts: Array[MeshInstance3D] = []
var _place := -1
var _revision := -1
var _base := Vector2.ZERO
var _pitch := asin(1.0 / HdScenery.DEPTH)
var _map_area := Rect2i()
var _map_key := []
var _map_cells: ImageTexture


func bind_ground(texture: Texture2D) -> void:
	landscape.set_shader_parameter("map_tex", texture)
	landscape.set_shader_parameter("rise_z", HdScenery.RISE_Z)
	scenery.material_override = landscape
	camera.rotation.x = -_pitch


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
	_map_area = area
	_map_key = key
	_sync_layers(cells, area, terrain, overlay)
	var layout := terrain.layout_for(state.place)
	if layout == null or layout.pages.is_empty():
		scenery.mesh = null
		atmosphere.clear()
		return
	if _place != state.place or _revision != terrain.revision:
		_change_place(layout, terrain.revision)
	if layout.category != 5:
		var kind := 2 if state.place == 17 else layout.category
		scenery.mesh = HdTerrain.build(kind, blocks, _base)
	lighting.configure(layout, _base, area, blocks, $Stage/Sun, landscape)
	var cell := Vector2i(state.x, ViewportRules.encoded_tile_y_to_continuous_tile_y(state.y))
	atmosphere.field(layout, blocks, cell)


## R 区分陆地、明水和原版岸影。GB 是前景坐标，A 存行号高位。
func _sync_layers(cells: Dictionary[Vector2i, Vector3i], area: Rect2i,
		terrain: StitchedMap, overlay: TileMapLayer) -> void:
	var extent := area.size * 2
	var pixels := PackedByteArray()
	pixels.resize(extent.x * extent.y * 4)
	for y in area.size.y:
		for x in area.size.x:
			var cell := area.position + Vector2i(x, y)
			var source := overlay.get_cell_source_id(cell)
			var uv: Vector2i
			if source >= 0:
				uv = overlay_coords(source, overlay.get_cell_atlas_coords(cell))
			else:
				uv = terrain.atlas_coords(cell)
				if uv.x < 0:
					continue
				uv.y += STATIC_ROW
			var pos := (y * extent.x + x) * 8
			pixels[pos + 1] = uv.x + 1
			pixels[pos + 2] = uv.y & 255
			pixels[pos + 3] = uv.y >> 8
	for cell in cells:
		var index := cell - area.position * 2
		pixels[(index.y * extent.x + index.x) * 4] = 255 if cells[cell].z else 128
	var mask := Image.create_from_data(extent.x, extent.y, false, Image.FORMAT_RGBA8, pixels)
	if _map_cells == null or _map_cells.get_size() != Vector2(extent):
		_map_cells = ImageTexture.create_from_image(mask)
		landscape.set_shader_parameter("map_cells", _map_cells)
	else:
		_map_cells.update(mask)


func _change_place(layout: PlaceTerrain, revision: int) -> void:
	_place = layout.place_id
	_revision = revision
	_base = Vector2(layout.pages[0].bounds.position)
	scenery.mesh = null
	petals.multimesh = null
	landscape.set_shader_parameter("overworld", layout.category == 0)
	if layout.category == 5:
		scenery.mesh = HdVillage.geometry(layout)
		if _place == PlaceMap.LOU_SANG_PLACE:
			_scatter_petals(layout.pages[0])


func _scatter_petals(page: TerrainPage) -> void:
	var blossoms := PackedVector3Array()
	for i in page.baked.size():
		if page.baked[i] == 0x37 and i % 3 == 1:
			var cell := Vector2(i % page.bounds.size.x, i / page.bounds.size.x)
			blossoms.append(HdScenery.on_land(cell + Vector2(0.5, 0.7)))
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 3.0 / TILE
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	batch.instance_count = blossoms.size()
	for i in blossoms.size():
		batch.set_instance_transform(i, Transform3D(camera.basis, blossoms[i]))
	petals.multimesh = batch


func present(dimensions: Vector2i, origin: Vector2, actors: Array[FieldActor], clock: float) -> void:
	var corner := origin / TILE - _base
	frame_ground(dimensions, corner)
	landscape.set_shader_parameter("origin", corner)
	landscape.set_shader_parameter("cell_origin", Vector2(_map_area.position) - _base)
	landscape.set_shader_parameter("seconds", clock)
	atmosphere.scroll(origin, clock)
	if petals.multimesh != null:
		petals.material_override.set_shader_parameter("seconds", clock)
	_sync_actors(actors)


func frame_ground(dimensions: Vector2i, corner: Vector2) -> void:
	var span := Vector2(dimensions) / (StitchedMap.DETAIL * TILE)
	if size != dimensions or not is_equal_approx(ground.scale.x, span.x):
		size = dimensions
		atmosphere.resize(dimensions / StitchedMap.DETAIL)
		camera.size = span.y
		ground.scale = Vector3(span.x, 1.0, span.y * HdScenery.DEPTH)
		landscape.set_shader_parameter("span", span)
	ground.position = HdScenery.on_land(corner + span * 0.5)
	camera.position = ground.position + camera.basis.z * DISTANCE


func _sync_actors(sources: Array[FieldActor]) -> void:
	while _actors.size() < sources.size():
		var sprite := Sprite3D.new()
		sprite.name = "Actor%d" % _actors.size()
		sprite.pixel_size = 1.0 / TILE
		sprite.extra_cull_margin = sprite.pixel_size
		var ink := ShaderMaterial.new()
		ink.shader = ACTOR_SHADER
		ink.render_priority = 1 + mini(_actors.size(), 120)
		sprite.material_override = ink
		sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		$Stage/Actors.add_child(sprite)
		_actors.append(sprite)
		var contact := MeshInstance3D.new()
		contact.mesh = $Stage/Contact.mesh
		contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		$Stage/Actors.add_child(contact)
		_contacts.append(contact)
	for i in _actors.size():
		var figure := _actors[i]
		var shadow := _contacts[i]
		var show_actor := i < sources.size() and sources[i].visible
		figure.visible = show_actor
		shadow.visible = show_actor
		if not show_actor:
			continue
		var sprite := sources[i]
		var pose := sprite.current_texture() as AtlasTexture
		if figure.texture != pose or figure.flip_h != sprite.flip_h or figure.flip_v != sprite.flip_v:
			figure.texture = pose
			var ink := figure.material_override as ShaderMaterial
			ink.set_shader_parameter("sheet", pose.atlas)
			ink.set_shader_parameter("frame_rect", Vector4(pose.region.position.x, pose.region.position.y,
					pose.region.size.x, pose.region.size.y))
			figure.flip_h = sprite.flip_h
			figure.flip_v = sprite.flip_v
			# 精灵局部 Y 朝上，纹理 Y 朝下。翻转时几何和 UV 同步扩出一格。
			ink.set_shader_parameter("pixel_step", Vector2(-1 if figure.flip_h else 1,
					1 if figure.flip_v else -1) * figure.pixel_size)
		figure.basis = camera.basis * Basis(Vector3.BACK, -sprite.rotation)
		var feet := HdScenery.on_land(sprite.position / TILE - _base + Vector2(0, 0.5))
		figure.position = feet + camera.basis.y * 0.5
		shadow.position = feet + Vector3(0.16, 0.16, 0.055)
