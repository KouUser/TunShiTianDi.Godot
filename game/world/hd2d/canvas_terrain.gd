class_name CanvasTerrain
extends Node2D
## 在原图分辨率记录可见物件的轮廓和高度。只在换格时更新，镜头和流水每帧只改参数。

const FOCUS := preload("res://game/world/hd2d/canvas_focus.tres")
const ATLAS := preload("res://assets/tilesets/scenery_cutouts.png")
const DETAIL := StitchedMap.DETAIL
const TILE := 16
const LENS_SHADER := preload("res://game/world/hd2d/canvas_projection.gdshader")
const ACTOR_SHADER := preload("res://game/world/hd2d/canvas_actor.gdshader")
var surface_material := ShaderMaterial.new()
var actor_material := ShaderMaterial.new()
var _projection_key := Vector4i.ZERO
var _last_lens := Vector4.ZERO
static var _cutouts: Image
static var _masks: Dictionary[Vector2i, Image] = {}

@onready var light_map: SubViewport = $LightMap
@onready var ground: ColorRect = $LightMap/Ground
@onready var lit_surface: Sprite2D = $LitSurface
@onready var petals: MultiMeshInstance2D = $Petals
@onready var contact_template: ColorRect = $Foot
@onready var contact_material: ShaderMaterial = contact_template.material
var _shadows: Array[ColorRect] = []
var _tiles: Dictionary[Vector2i, Vector2i] = {}
var _town: Dictionary[Vector2i, Image] = {}
var _area: Rect2i
var _base: Vector2i
var _relief: Image
var _spare: Image
var _height_map: ImageTexture
var _stamp := Image.create_empty(TILE, TILE, false, Image.FORMAT_RGBA8)


func _ready() -> void:
	surface_material.shader = LENS_SHADER
	actor_material.shader = ACTOR_SHADER
	lit_surface.texture = light_map.get_texture()
	lit_surface.scale = Vector2.ONE * DETAIL


## 地面明暗、水纹和云层在原画像素中心计算。多留一行一列覆盖非整数镜头的边界。
func size_ground(dimensions: Vector2i, moving_camera: bool) -> void:
	var pixels := dimensions / DETAIL
	if moving_camera:
		pixels += Vector2i.ONE
	light_map.size = pixels
	ground.size = Vector2(pixels)


## 光照图保留原分辨率。只给地图的底图、角色和脚影绑定同一套投影参数。
func prepare_lens(projection: HdProjection, place: int, category: int,
		focus: ShaderMaterial, particles: ShaderMaterial) -> void:
	var key := Vector4i(place, category, int(projection.extent.x), int(projection.extent.y))
	if key == _projection_key and _last_lens == projection.lens:
		return
	_projection_key = key
	_last_lens = projection.lens
	# 陵墓内的石像和柱子跨两格，投影必须能从上半格找到下半格的落脚点。
	var low_cave := (category == 2 or place == 17) and not CaoCaoTomb.contains(place)
	var rows := 4 if category == 5 else (1 if low_cave else 2)
	lit_surface.material = null if projection.lens == HdProjection.FLAT else surface_material
	for material: ShaderMaterial in [surface_material, actor_material, contact_material, petals.material, particles]:
		projection.apply_to(material)
	for material: ShaderMaterial in [surface_material, actor_material, contact_material]:
		material.set_shader_parameter("card_rows", 0 if lit_surface.material == null else rows)
	petals.material.set_shader_parameter("detail", float(DETAIL))
	focus.set_shader_parameter("perspective", projection.lens.z / HdProjection.TOWN.z)


## 建筑会跨格延伸。换地点或编辑后一次性生成每格的高度，实际轮廓仍由当帧图块裁切。
func prepare_town(layout: PlaceTerrain) -> void:
	_town = layout.building_heights
	if layout.category == 5 and _town.is_empty():
		_base = layout.pages[0].bounds.position
		HdVillage.paint_town(layout, _paint_strip.bind(true))


func begin_tiles(area: Rect2i, shared: Rect2i) -> void:
	_tiles.clear()
	if _cutouts == null:
		_cutouts = ATLAS.get_image()
		if _cutouts.is_compressed():
			_cutouts.decompress()
	# 交替使用两张图，避免同一张图向右或向下搬移时覆盖尚未拷贝的行。
	var old := _relief
	if shared.has_area():
		_relief = _spare
		_spare = old
	if _relief == null or _relief.get_size() != area.size * TILE:
		_relief = Image.create_empty(area.size.x * TILE, area.size.y * TILE, false, Image.FORMAT_RGBA8)
	else:
		_relief.fill(Color(0, 0, 0, 0))
	if shared.has_area():
		var src := Rect2i((shared.position - _area.position) * TILE, shared.size * TILE)
		_relief.blit_rect(old, src, (shared.position - area.position) * TILE)
	_area = area


func set_tile(cell: Vector2i, uv: Vector2i) -> void:
	_tiles[cell] = uv


func build_relief(layout: PlaceTerrain, blocks: Dictionary[Vector2i, int], base: Vector2,
		material: ShaderMaterial, focus: ShaderMaterial) -> void:
	_base = Vector2i(base)
	if layout.category == 5:
		for cell in _tiles:
			if _town.has(cell):
				var dest := (cell - _area.position) * TILE
				_relief.blit_rect_mask(_town[cell], _mask(_tiles[cell]), Rect2i(0, 0, TILE, TILE), dest)
	else:
		HdTerrain.build(layout, blocks, _tiles, base, _paint_strip)
		if (layout.category == 2 or layout.place_id == 17) and not CaoCaoTomb.contains(layout.place_id):
			# 与火光共用缓存坐标。只让盆沿和铁架投影，火星和两脚之间仍透光。
			for page in layout.pages:
				if not page.bounds.intersects(_area):
					continue
				for tile in HdLighting.torch_cells(page):
					if not _tiles.has(tile) and not _tiles.has(tile + Vector2i.DOWN):
						continue
					var start := Vector2(tile) - base + Vector2(0, 0.5)
					_paint_strip(HdScenery.Surface.FURNITURE, Rect2(start, Vector2(1, 1.0625)), 0.67, 0.04)
	if _height_map == null or _height_map.get_size() != Vector2(_area.size * TILE):
		_height_map = ImageTexture.create_from_image(_relief)
		material.set_shader_parameter("relief", _height_map)
		focus.set_shader_parameter("relief", _height_map)
		surface_material.set_shader_parameter("relief", _height_map)
		actor_material.set_shader_parameter("relief", _height_map)
		contact_material.set_shader_parameter("relief", _height_map)
		contact_material.set_shader_parameter("detail", float(DETAIL))
		contact_material.set_shader_parameter("clip_to_ground", true)
	else:
		_height_map.update(_relief)


func _mask(uv: Vector2i) -> Image:
	if not _masks.has(uv):
		_masks[uv] = _cutouts.get_region(Rect2i(uv * TILE, Vector2i(TILE, TILE)))
	return _masks[uv]


func _paint_strip(kind: int, bounds: Rect2, north: float, south: float,
		foot_y := -1.0, bake_town := false) -> void:
	var start := Vector2i((bounds.position * TILE).round()) + _base * TILE
	var end := Vector2i((bounds.end * TILE).round()) + _base * TILE
	var part := Rect2i(start, end - start)
	if not part.has_area():
		return
	# R 保存表面类型，GB 是条带起始高度和斜率。
	var slope := (south - north) / bounds.size.y
	var first := Vector2i((Vector2(part.position) / TILE).floor())
	var last := Vector2i((Vector2(part.end) / TILE).ceil())
	for y in range(first.y, last.y):
		var row := maxi(y * TILE, start.y)
		var height := north + float(row - start.y) * slope / TILE
		# A 减一后，低四位是条带起点，高四位是从格顶到立面底部的格数。零仍为空地。
		var rows := roundi(foot_y + _base.y - y) if foot_y >= 0.0 else 0
		var stamp := (rows << 4) + row - y * TILE + 1
		var ink := Color(kind / 255.0, height * 0.25, 0.5 + slope / 8.0, stamp / 255.0)
		if not bake_town:
			_stamp.fill(ink)
		for x in range(first.x, last.x):
			var tile := Vector2i(x, y)
			var dest := part.intersection(Rect2i(tile * TILE, Vector2i(TILE, TILE)))
			var src := Rect2i(dest.position - tile * TILE, dest.size)
			if bake_town:
				if not _town.has(tile):
					_town[tile] = Image.create_empty(TILE, TILE, false, Image.FORMAT_RGBA8)
				_town[tile].fill_rect(src, ink)
			elif _tiles.has(tile):
				_relief.blit_rect_mask(_stamp, _mask(_tiles[tile]), src, dest.position - _area.position * TILE)


func scatter(points: PackedVector2Array) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 3.0
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.mesh = quad
	batch.instance_count = points.size()
	for i in points.size():
		var pos := points[i] * TILE
		batch.set_instance_transform_2d(i, Transform2D(0.0, pos))
	petals.multimesh = batch


func bind_actors(ink: ShaderMaterial, origin: Vector2, base: Vector2, clock: float) -> void:
	ink.set_shader_parameter("ground_origin", origin - Vector2(_area.position * TILE))
	ink.set_shader_parameter("scene_origin", origin - base * TILE)
	ink.set_shader_parameter("seconds", clock)
	ink.set_shader_parameter("outline", GameplaySettings.actor_outline())


func present(origin: Vector2, base: Vector2, actors: Array[FieldActor], clock: float) -> void:
	var sample_origin := origin - Vector2(_area.position * TILE)
	contact_material.set_shader_parameter("ground_origin", sample_origin)
	if lit_surface.material != null:
		lit_surface.position = Vector2.ZERO
		surface_material.set_shader_parameter("ground_origin", sample_origin)
		bind_actors(actor_material, origin, base, clock)
	else:
		lit_surface.position = (origin.floor() - origin) * DETAIL
	var root: Node2D = $Actors
	root.scale = Vector2.ONE * DETAIL
	root.position = -origin * DETAIL
	if petals.multimesh:
		petals.scale = root.scale
		petals.position = (base * TILE - origin) * DETAIL
		petals.material.set_shader_parameter("seconds", clock)
	var count := 0
	for actor in actors:
		if actor.visible and actor.casts_ground_shadow:
			contact(count, actor.position - origin + HdProjection.FOOT * actor.scale.y, false,
					actor.scale.y, actor.self_modulate.a)
			count += 1
	hide_unused(count)


func contact(index: int, point: Vector2, fallen: bool, factor := 1.0, opacity := 1.0) -> void:
	if index == _shadows.size():
		var shadow := contact_template.duplicate() as ColorRect
		shadow.material = contact_material
		add_child(shadow)
		_shadows.append(shadow)
	var node := _shadows[index]
	node.self_modulate.a = opacity
	node.size = (Vector2(26, 8) if fallen else Vector2(22, 10)) * DETAIL * factor
	node.position = ((point + Vector2(2.5 * factor, 0)) * DETAIL - node.size * 0.5).round()
	node.show()


func hide_unused(count: int) -> void:
	for i in range(count, _shadows.size()):
		_shadows[i].hide()
