extends RefCounted
class_name BattleBackdrop
## 战斗场景和转场快照共用全景图的选取、裁切和亮度。

class BackdropTerrain:
	const NONE := -1
	const PLAINS := 0
	const HILLS := 1
	const FOREST := 2
	const WATER := 3
	const MOUNTAIN_PASS := 4
	const CITY := 5
	const FORTIFIED_CAMP := 6
	const CAVE := 7

const DRAW_LAYER: String = "Battle Background"
const PANORAMA_WIDTH := 1024
# 1080p 时场景使用 4 倍整像素，需 270 行。普通窗口只取前 240 行。
const PANORAMA_HEIGHT := 270
const TERRAIN_COUNT := BackdropTerrain.CAVE + 1
const PANORAMA_FOLDER := "res://assets/resources/Rom/Battle/Panoramas/"
const TERRAIN_NAMES: Array[String] = [
	"Plains", "Hills", "Forest", "Water", "MountainPass", "City", "FortifiedCamp", "Cave"]

static var panoramas = []
static var _textures: Dictionary[int, Texture2D] = {}

static func select(database: RomDatabase, state, battle_id: int, category: int, terrain: int) -> int:
	# This battle is explicitly the pirate encounter, even when
	# the story starts it while the party is still in town.
	if battle_id == 0x4C:
		return BackdropTerrain.WATER
	var x: int = state.x
	var y: int = state.y
	var current_site = site(database, category, x, y)
	if current_site != null:
		return current_site
	if category == 0 and battle_id >= 0:
		if battle_id == 0x01:
			return BackdropTerrain.HILLS  # Daxing Mountain.
		if battle_id == 0x20:
			return BackdropTerrain.FOREST  # Fallen Phoenix Slope.
		var location = null
		for record in database.data.battles:
			if record.id == battle_id:
				location = record
				break
		if location != null and location.has_position:
			x = location.x
			y = location.y
			var entrance = WorldTransitionRules.find_ordinary_entry(database, x, y)
			var destination = database.place(entrance.place) if entrance != null else null
			if entrance != null and entrance.place == 0x21:
				return BackdropTerrain.CITY  # Final city entrance.
			var fixed_site = site(database, destination.category, entrance.destination_x,
				entrance.destination_y) if destination != null else null
			if fixed_site != null:
				return fixed_site
			terrain = database.behavior_at(x, y, category, state.map_variants, state.place)
	match terrain:
		3:
			return BackdropTerrain.FOREST
		4, 5, 0x14:
			return BackdropTerrain.HILLS
		0x0E, 0x0F:
			return BackdropTerrain.FORTIFIED_CAMP
		0x10:
			return BackdropTerrain.WATER
		1, 2:
			if borders_water(database, state, x, y, category):
				return BackdropTerrain.WATER
		_:
			pass
	return BackdropTerrain.PLAINS

static func site(database: RomDatabase, category: int, x: int, y: int) -> Variant:
	match category:
		2:
			return BackdropTerrain.CAVE
		4:
			return BackdropTerrain.FORTIFIED_CAMP if is_camp_region(database, x, y) \
				else BackdropTerrain.MOUNTAIN_PASS
		1, 3, 5, 6:
			return BackdropTerrain.CITY
		_:
			return null

static func is_camp_region(database: RomDatabase, x: int, y: int) -> bool:
	if x < 0 or x >= 512 or y < 0 or y >= 1024:
		return false
	# Category 4 groups passes and tent interiors. These original
	# records are the shared layouts for the camp interiors.
	var record: int = database.data.regions[(y >> 4) * 32 + (x >> 4)].record
	match record:
		440, 441, 501, 519:
			return true
		_:
			return false

# The original broad search still governs water tactics. Only a
# directly adjacent shore supplies a background for open ground.
static func borders_water(database: RomDatabase, state, x: int, y: int, category: int) -> bool:
	for direction in 4:
		var neighbor_x: int = x + WorldNavigation.DELTA_X[direction]
		var neighbor_y: int = ViewportRules.offset_tile_y(y, WorldNavigation.DELTA_Y[direction])
		if database.behavior_at(neighbor_x, neighbor_y, category, state.map_variants, state.place) == 0x10:
			return true
	return false

# CPU 快照没有云影，适当降低地面亮度，洞窟保留原有暗部细节。
static func _brightness(terrain: int) -> float:
	return 1.0 if terrain == BackdropTerrain.CAVE else 0.60


static func draw(screen, terrain: int) -> void:
	if terrain == BackdropTerrain.NONE:
		return
	if screen is UiScene and screen.battle_scene != null and screen.battle_scene.is_inside_tree() \
			and DisplayServer.get_name() != "headless":
		# 原生战场只采样导入的纹理，避免首次遇敌时同步回读并拆解整张图的像素。
		var texture := _panorama_texture(terrain)
		if texture != null:
			var padding := GameDisplay.art_padding(screen.canvas_width, screen.ratio)
			screen.battle_scene.show_panorama(terrain, texture, screen.canvas_width, padding, screen.next_order())
		return
	var panorama := BattleBackdrop.panorama(terrain)
	if panorama == null:
		return
	var previous_layer: String = screen.draw_layer
	screen.draw_layer = DRAW_LAYER
	var value := _brightness(terrain)
	var tint := Color(value, value, value, 1.0)
	# 天际线从顶边起画。中央的 FC2 景条和城门在所有尺寸下都逐行保留。
	var pad := Vector2i.ZERO
	if screen is UiScene and screen.battle_scene != null:
		pad = GameDisplay.art_padding(screen.canvas_width, screen.ratio)
	var height := GameDisplay.LOGICAL_HEIGHT + 2 * pad.y
	var span: int = screen.canvas_width + 2 * pad.x
	var left: int = ViewportRules.floor_divide(panorama.width - span, 2)
	var x := 0
	while x < span:
		var strip: int = ViewportRules.floor_divide(left + x, panorama.width)
		var offset: int = left + x - strip * panorama.width
		var width: int = mini(span - x, panorama.width - offset)
		var mirror: bool = (strip & 1) != 0
		var source_x: int = panorama.width - offset - width if mirror else offset
		var dst_x: int = x - pad.x - screen.center_offset_x
		screen.blit(panorama, source_x, 0, width, mini(height, panorama.height), dst_x, 0, mirror, tint)
		# 仅当移动端安全区外仍需要补景时，和着色器一样延续最下方的 8 行。
		for y in range(panorama.height, height, 8):
			screen.blit(panorama, source_x, panorama.height - 8, width, mini(8, height - y),
				dst_x, y, mirror, tint)
		x += width
	screen.draw_layer = previous_layer

static func _panorama_texture(terrain: int) -> Texture2D:
	if not _textures.has(terrain):
		var path := PANORAMA_FOLDER + TERRAIN_NAMES[terrain] + ".png"
		var texture := ResourceLoader.load(path) as Texture2D if ResourceLoader.exists(path) else null
		if texture == null or texture.get_size() != Vector2(PANORAMA_WIDTH, PANORAMA_HEIGHT):
			var decoded := panorama(terrain)
			if decoded == null:
				return null
			texture = decoded.source_texture
		_textures[terrain] = texture
	return _textures[terrain]


static func panorama(terrain: int) -> PixelImage:
	var index: int = terrain
	if panoramas.is_empty():
		panoramas.resize(TERRAIN_COUNT)
	var cached: PixelImage = panoramas[index]
	if cached != null and cached.source_texture != null:
		return cached
	var texture := BattleCharacterArt.load_png(PANORAMA_FOLDER + TERRAIN_NAMES[index] + ".png")
	if texture == null or texture.source_texture == null or texture.width != PANORAMA_WIDTH or \
		texture.height != PANORAMA_HEIGHT:
		push_error("Missing or malformed battle panorama: " + TERRAIN_NAMES[index])
		return null
	panoramas[index] = texture
	return texture
