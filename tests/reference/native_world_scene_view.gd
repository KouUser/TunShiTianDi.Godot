extends RefCounted
class_name NativeWorldSceneView

## anchor/animator → [D4]/[D9]；seen/active 簿记忠实保留。
class ActorVisual extends RefCounted:
	var name: String = ""
	var seen: int = 0
	var active: bool = false
	var world_position: Vector2 = Vector2.ZERO  # Pose 换算簿记（[D10]）
	var frame_key: int = -1  # generalId*6+atlasFrame（与 RomSpriteAnimator 键同式）
	var mirror_override = null


var database: RomDatabase = null
var actors = null
var trail = null  # PartyTrail
var map_atlases: Array = []  # Texture2D[7]（[D2]）
var walking_atlas: Texture2D = null
var water_atlas: Texture2D = null
var map_tiles: Dictionary = {}  # int key → Vector3i(sourceX, sourceTop, 16)（[D8]）
var water_tiles: Dictionary = {}  # int key → Vector3i(...)
var actor_frames: Dictionary = {}  # int key → AtlasTexture（RomSpriteAnimator 兼容缓存）
var actor_pool: Dictionary = {}  # int originalOamIndex → ActorVisual
var map_buffer: Array[int] = []
var water_buffer: Array[int] = []
var previous_map_bounds: Rect2i = Rect2i()
var previous_water_bounds: Rect2i = Rect2i()
var has_bounds: bool = false
var disposed: bool = false
var generation: int = 0
var root_active: bool = false
var active_actor_count: int = 0

# [D4] uGUI/场景对象成员保留为 null 的 API 面（禁造假实现）：
var root: Node = null
var map = null
var water = null
var world_camera: Camera2D = null



var actor_pool_count: int:
	get: return actor_pool.size()

var map_bounds: Rect2i:
	get: return previous_map_bounds


func _init(db: RomDatabase, art: RomArt, world_actors, party_trail) -> void:
	if db == null or art == null or world_actors == null or party_trail == null:
		push_error("ArgumentNullException: Native world dependencies")
		return
	database = db
	actors = world_actors
	trail = party_trail
	map_atlases.resize(7)
	for category in map_atlases.size():
		map_atlases[category] = map_atlases_texture(art, category)
	walking_atlas = load_atlas("characters_walk")
	water_atlas = art.water.source_texture if art.water != null else null
	root_active = false


## 缺失回退 Rom/<name>（同 rom_art.gd::Load 的纹理侧；FilterMode/WrapMode 见
static func load_atlas(name: String) -> Texture2D:
	var enhanced: bool = (OS.get_cmdline_args() + OS.get_cmdline_user_args()).has("--enhanced-colors")
	var texture: Texture2D = null
	if enhanced:
		var true_color_path := "res://assets/resources/Rom/TrueColor/" + name + ".png"
		if ResourceLoader.exists(true_color_path):
			texture = load(true_color_path) as Texture2D
	if texture == null:
		var base_path := "res://assets/resources/Rom/" + name + ".png"
		if ResourceLoader.exists(base_path):
			texture = load(base_path) as Texture2D
	if texture == null:
		push_error("Missing ROM world atlas: " + name)
	return texture


static func map_atlases_texture(art: RomArt, category: int) -> Texture2D:
	var image: PixelImage = art.maps[category] if category < art.maps.size() else null
	if image == null or image.source_texture == null:
		push_error("Missing ROM world atlas: maps_" + str(category))
		return null
	return image.source_texture


func render(state, category: int, visual_x: float, visual_y: float, clock: float,
		progress: float, moving: bool, visible: bool, original_poses = null,
		canvas_width: int = PixelScreen.WIDTH) -> void:
	if disposed:
		push_error("ObjectDisposedException: NativeWorldSceneView")
		return
	var show: bool = visible and state != null
	if root_active != show:
		root_active = show
	if not show:
		return
	category = clampi(category, 0, 6)
	var camera_pixel_x: int = roundi(visual_x)
	var camera_pixel_y: int = roundi(visual_y)
	var half_width: float = float(canvas_width) / 240.0 * 7.5
	var first_x: int = floori(camera_pixel_x / 16.0 - half_width) - 1
	var first_y: int = floori(float(camera_pixel_y - WorldVisualRules.CAMERA_ANCHOR_Y) / 16.0) - 1
	var columns: int = ceili(half_width * 2.0) + 3
	var rows: int = 18
	var map_bounds := Rect2i(first_x, -first_y - rows, columns, rows)
	var water_bounds := Rect2i(first_x * 2, map_bounds.position.y * 2, columns * 2, rows * 2)
	var bounds_changed: bool = not has_bounds or previous_map_bounds != map_bounds  # Rect2i == 值比较
	var map_count: int = columns * rows
	var water_count: int = map_count * 4
	if map_buffer.size() != map_count:
		map_buffer.resize(map_count)
		map_buffer.fill(-1)
	if water_buffer.size() != water_count:
		water_buffer.resize(water_count)
		water_buffer.fill(-1)
	var map_changed: bool = bounds_changed
	var water_changed: bool = bounds_changed
	var opened: int = ChestMapRules.opened_mask(state, state.place)
	var phase: int = WorldVisualRules.water_phase(int(clock * 60.0))
	for row in rows:
		var continuous_y: int = -(map_bounds.position.y + row) - 1
		var encoded_y: int = ViewportRules.continuous_tile_y_to_encoded_tile_y(continuous_y)
		for column in columns:
			var block: int = database.block_at(first_x + column, encoded_y, category,
					state.map_variants, state.place, opened)
			var tile: int = map_tile_key(category, block)
			var index: int = row * columns + column
			if map_buffer[index] != tile:
				map_buffer[index] = tile
				map_changed = true
			var mask: int = WorldVisualRules.water_mask(category, block)
			var sub: int = WorldVisualRules.water_palette(category, block)
			for quadrant in 4:
				var qx: int = quadrant & 1
				var qy: int = quadrant >> 1
				var water_index: int = (row * 2 + 1 - qy) * columns * 2 + column * 2 + qx
				var water_tile: int = map_water_key(category, sub, phase) if (mask & (1 << quadrant)) != 0 else -1
				if water_buffer[water_index] != water_tile:
					water_buffer[water_index] = water_tile
					water_changed = true
	#      Map/Water.SetTilesBlock(buffer) + 场景 warp 时的 CompressBounds：
	#      Godot 每帧全量命令流重绘（WorldView.Draw → art.MapBlock 出 tile 图块 +
	#      水四象限 Blit 命令，与上面的键/源选择一一对应），无持久 tilemap 可
	#      擦除/上传/压缩 ⇒ 跳过；mapChanged/waterChanged/boundsChanged 簿记保留
	#      供 parity 对照与未来原生 presenter 接入。
	previous_map_bounds = map_bounds
	previous_water_bounds = water_bounds
	has_bounds = true
	if original_poses == null:
		render_actors(state, progress)
	else:
		render_poses(original_poses)


func map_tile_key(category: int, block: int) -> int:
	var key: int = category * 256 + (block & 255)
	if not map_tiles.has(key):
		# (block&15)*16 / (block>>4)*16：与 RomArt.MapBlock 的 Blit 源坐标同式。
		map_tiles[key] = Vector3i((block & 15) * 16, (block >> 4) * 16, 16)
	return key


func map_water_key(category: int, subpalette: int, phase: int) -> int:
	var key: int = (category * 4 + (subpalette & 3)) * 8 + (phase & 7)
	if not water_tiles.has(key):
		water_tiles[key] = Vector3i(WorldVisualRules.water_source_x(phase),
				WorldVisualRules.water_source_y(category, subpalette), 8)
	return key


## [D8] 已缓存 tile 源矩形（Rect2 顶向下；x/top 见 MapTileKey/MapWaterKey）。
func map_tile_rect(category: int, block: int) -> Rect2:
	var v: Vector3i = map_tiles[map_tile_key(category, block)]
	return Rect2(v.x, v.y, v.z, v.z)


func water_tile_rect(category: int, subpalette: int, phase: int) -> Rect2:
	var v: Vector3i = water_tiles[map_water_key(category, subpalette, phase)]
	return Rect2(v.x, v.y, v.z, v.z)


func actor(original_oam_index: int) -> ActorVisual:
	if actor_pool.has(original_oam_index):
		return actor_pool[original_oam_index]
	var visual := ActorVisual.new()
	visual.name = ("Party OAM " if original_oam_index < 3 else "NPC OAM ") + str(original_oam_index)
	actor_pool[original_oam_index] = visual
	return visual


func pose(original_oam_index: int, id: int, direction: int, animation: int,
		pixel_x: float, pixel_y: float, mirror_override = null) -> void:
	var visual: ActorVisual = actor(original_oam_index)
	if not visual.active:
		visual.active = true
	visual.seen = generation
	visual.world_position = world_actor_world_position(pixel_x, pixel_y)  # [D10]
	visual.mirror_override = mirror_override
	# 与 RomSpriteAnimator.SetPose 同式（帧号 + 共享帧缓存键）。z 序契约
	# 1000-originalOamIndex 记录为簿记（命令流侧 z 序=绘制序，WorldView 注明）。
	var atlas_frame: int = 2 if direction == 0 else 0 if direction == 2 else 4
	atlas_frame += animation & 1
	visual.frame_key = clampi(id, 0, 239) * 6 + atlas_frame
	_ensure_frame(visual.frame_key, id, atlas_frame)
	active_actor_count += 1


static func world_actor_world_position(pixel_x: float, pixel_y: float) -> Vector2:
	return Vector2(roundi(pixel_x) / 16.0,
			-float(roundi(pixel_y) + WorldVisualRules.SPRITE_Y_OFFSET) / 16.0)


## RomSpriteAnimator.SetPose 的帧缓存等价（rom_sprite_animator.gd L83-94 同式；
func _ensure_frame(key: int, id: int, atlas_frame: int) -> void:
	if actor_frames.has(key) or walking_atlas == null:
		return
	var general_id: int = clampi(id, 0, 239)
	var sprite := AtlasTexture.new()
	sprite.atlas = walking_atlas
	sprite.region = Rect2((general_id & 15) * 96 + atlas_frame * 16, (general_id >> 4) * 16, 16, 16)
	sprite.resource_name = "ROM General " + ("%02X" % general_id) + " Frame " + str(atlas_frame)
	actor_frames[key] = sprite


func render_actors(state, progress: float) -> void:
	generation += 1
	active_actor_count = 0
	for actor in actors.actors:
		if actor.visible:
			# appearanceIdOverride），与 WorldView 的取法有意不同。
			pose(3 + actor.slot, actors.definition(actor).general_id, actor.direction,
					actor.animation, actor.pixel_x, actor.pixel_y)
	var party: Array = state.map_party_ids()
	for slot in range(party.size() - 1, -1, -1):
		var position: Vector2 = trail.pixel_position(state, slot, progress)
		pose(slot, party[slot], trail.direction(state, slot), trail.animation(slot),
				position.x, position.y)
	for visual in actor_pool.values():
		if visual.seen != generation and visual.active:
			visual.active = false


func render_poses(poses) -> void:
	generation += 1
	active_actor_count = 0
	for pose in poses:
		self.pose(pose.source_index, pose.general_id, pose.direction, pose.animation,
				pose.pixel_x, pose.pixel_y, pose.flip_x)
	for visual in actor_pool.values():
		if visual.seen != generation and visual.active:
			visual.active = false


func dispose() -> void:
	if disposed:
		return
	disposed = true
	root_active = false
	# [D11] Release/Destroy：Tile/Sprite/Material/GameObject 在 Godot 侧为
	# Vector3i 描述符 + AtlasTexture(RefCounted) + RomArt 持有纹理，清表即释放。
	map_tiles.clear()
	water_tiles.clear()
	actor_frames.clear()
	actor_pool.clear()
	map_buffer.clear()
	water_buffer.clear()
