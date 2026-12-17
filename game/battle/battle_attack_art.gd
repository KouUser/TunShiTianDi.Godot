class_name BattleAttackArt
extends RefCounted
## 从原始动作数据解出攻击帧，像素原点在左上角。

const BEFORE_HIT_FRAMES: int = 3
const SOURCE_SHA256 := "8c2d24803049a9a834a81050137cab17734eec6943e3a3a3ab41946796768c94"
# 袁胤、赵范、刘璋共用太守形象，原表没有给这三套行走图分配出招动作。
const GOVERNOR_CLIP := 0x3e
# 专武动作沿用同类兵器的出招节拍。实际图像由原人物各自的动作帧合成。
const WEAPON_CLIPS := {
	WeaponRules.SWORD: 0x10, WeaponRules.BLADE: 0x69, WeaponRules.SPEAR: 0x57,
	WeaponRules.AXE: 0x49, WeaponRules.BOW: 0x65,
}
# 文丑原帧顺序是先伸后收，张苞的蛇矛与握柄分离。烘焙时一并修复。
const REPAIRED_THRUSTS := [0x5A, 0x72]

static var shared = null

static func get_shared() -> BattleAttackArt:
	if shared == null:
		shared = BattleAttackArt.new()
	return shared

class Cell:
	var x: int = 0
	var y: int = 0
	var tile: int = 0
	var attributes: int = 0

	static func from_dict(d: Dictionary) -> Cell:
		var v := Cell.new()
		v.x = int(d.get("x", 0))
		v.y = int(d.get("y", 0))
		v.tile = int(d.get("tile", 0))
		v.attributes = int(d.get("attributes", 0))
		return v

class Pose:
	var ally = null
	var enemy = null

	static func from_dict(d: Dictionary) -> Pose:
		var v := Pose.new()
		v.ally = Pose.cells(d.get("ally", null))
		v.enemy = Pose.cells(d.get("enemy", null))
		return v

	static func cells(raw: Variant) -> Variant:
		if not (raw is Array):
			return null
		var arr: Array[Cell] = []
		for c in raw:
			arr.append(Cell.from_dict(c) if c is Dictionary else null)
		return arr

class Clip:
	var id: int = 0
	var frames_per_pose: int = 0
	var replace_actor: bool = false
	var poses: Array = []

	static func from_dict(d: Dictionary) -> Clip:
		var v := Clip.new()
		v.id = int(d.get("id", 0))
		v.frames_per_pose = int(d.get("framesPerPose", 0))
		v.replace_actor = bool(d.get("replaceActor", false))
		var raw: Variant = d.get("poses", null)
		if raw is Array:
			v.poses.resize(raw.size())
			for i in raw.size():
				v.poses[i] = Pose.from_dict(raw[i]) if raw[i] is Dictionary else null
		return v

class Unit:
	var source_id: int = 0
	var clip: int = 0
	var palette: int = 0

	static func from_dict(d: Dictionary) -> Unit:
		var v := Unit.new()
		v.source_id = int(d.get("sourceId", 0))
		v.clip = int(d.get("clip", 0))
		v.palette = int(d.get("palette", 0))
		return v

var units = []
var clips_by_id = []
var use_officer_clip = []
var low_plane: Array[int] = []
var high_plane: Array[int] = []
var colors: Array[Color] = []
var fallback_by_weapon: Array[int] = []
var fallback_clips: Array = []
var actor_poses: Dictionary = {}

func _init() -> void:
	var text := FileAccess.get_file_as_string("res://assets/resources/Rom/Battle/sanguowai_attacks.json")
	var parsed: Variant = JSON.parse_string(text)
	var source: Variant = parsed if parsed is Dictionary else null
	if source != null and (int(source.get("schemaVersion", 0)) != 2 or \
		str(source.get("sourceSha256", "")) != SOURCE_SHA256):
		source = null
	var palette: Variant = source.get("palette", null) if source != null else null
	var units_raw: Variant = source.get("units", null) if source != null else null
	var tiles_raw: Variant = source.get("tiles", null) if source != null else null
	var clips_raw: Variant = source.get("clips", null) if source != null else null
	var fbw_raw: Variant = source.get("fallbackByWeapon", null) if source != null else null
	var fbc_raw: Variant = source.get("fallbackClips", null) if source != null else null
	if source == null or not (fbw_raw is Array) or not (fbc_raw is Array):
		push_error("Missing or invalid Sanguowai attack graphics.")
		units = null
		use_officer_clip = null
		return
	var clips: Array = []
	if clips_raw is Array:
		clips.resize(clips_raw.size())
		for i in clips_raw.size():
			clips[i] = Clip.from_dict(clips_raw[i]) if clips_raw[i] is Dictionary else null
	clips_by_id.resize(0x73)
	for clip in clips:
		clips_by_id[clip.id] = clip
	# 先按形象编号收齐动作。角色换过小人时，旧的武将编号可能仍指向另一套衣冠。
	var body_clips: Dictionary[int, int] = {
		0x17: GOVERNOR_CLIP, 0x34: GOVERNOR_CLIP, 0x4e: GOVERNOR_CLIP,
	}
	units.resize(units_raw.size())
	for i in units_raw.size():
		var unit := Unit.from_dict(units_raw[i])
		units[i] = unit
		# 0 是屏外占位帧，-1 表示缺少动作。
		if unit.source_id >= 0 and unit.clip > 0:
			body_clips[unit.source_id] = unit.clip
	use_officer_clip.resize(units.size())
	for i in units.size():
		var unit: Unit = units[i]
		unit.source_id = BattleCharacterArt.battle_source_id(i)
		unit.clip = body_clips.get(unit.source_id, -1)
		use_officer_clip[i] = unit.clip > 0
		if unit.source_id >= 0:
			unit.palette = BattleFallenArt.get_shared().palette(unit.source_id)
	low_plane.resize(tiles_raw.size())
	high_plane.resize(tiles_raw.size())
	for i in tiles_raw.size():
		var bytes := str(tiles_raw[i])
		low_plane[i] = _parse_plane_hex(bytes.substr(0, 16))
		high_plane[i] = _parse_plane_hex(bytes.substr(16, 16))
	colors.resize(palette.size())
	for i in palette.size():
		colors[i] = PaletteDisplay.color(int(palette[i]))
	fallback_by_weapon.resize(fbw_raw.size())
	for i in fbw_raw.size():
		fallback_by_weapon[i] = int(fbw_raw[i])
	fallback_clips.resize(fbc_raw.size())
	for i in fbc_raw.size():
		fallback_clips[i] = Clip.from_dict(fbc_raw[i]) if fbc_raw[i] is Dictionary else null

static func _parse_plane_hex(s: String) -> int:
	var value: int = 0
	for i in 16:
		value = (value << 4) | s.substr(i, 1).hex_to_int()
	return value

func officer_clip_id(officer_id: int) -> int:
	if use_officer_clip != null and officer_id >= 0 and officer_id < use_officer_clip.size() and use_officer_clip[officer_id]:
		return units[officer_id].clip
	return -1

func weapon_clip(unit) -> Clip:
	var clip_id := officer_clip_id(unit.id)
	if clip_id >= 0:
		var family := WeaponRules.for_officer(unit.id)
		if family != 0 and family != WeaponRules.attack_family(clip_id):
			return clips_by_id[WEAPON_CLIPS[family]]
		return clips_by_id[clip_id]
	# The equipped weapon selects the original weapon-only poses for
	# fighters whose walking art has no Sanguowai officer counterpart.
	var weapon_index: int = unit.weapon_index if unit.weapon_index >= 0 and \
		unit.weapon_index < fallback_by_weapon.size() else 0
	return fallback_clips[fallback_by_weapon[weapon_index]]

func weapon_duration(unit) -> int:
	if use_officer_clip == null:
		return BEFORE_HIT_FRAMES
	var clip: Clip = weapon_clip(unit)
	return (clip.frames_per_pose + 1) * clip.poses.size() - 1 + BEFORE_HIT_FRAMES

static func is_weapon_visible(age: int, duration: int) -> bool:
	return age >= 0 and age < duration - BEFORE_HIT_FRAMES

func replaces_actor(unit) -> bool:
	if use_officer_clip == null:
		return false
	return weapon_clip(unit).replace_actor

func weapon_pose_index(unit, age: int) -> int:
	var ticks: int = weapon_clip(unit).frames_per_pose
	return 0 if age < ticks else 1 + (age - ticks) / (ticks + 1)

func draw_weapon(screen, unit, side: int, position: Vector2i, age: int, character_colors: Variant) -> void:
	if use_officer_clip == null:
		return
	var clip: Clip = weapon_clip(unit)
	# Subsequent poses each take one additional frame as their CHR is uploaded.
	var pose: int = weapon_pose_index(unit, age)
	if clip.replace_actor and (clip.id != officer_clip_id(unit.id) or clip.id in REPAIRED_THRUSTS):
		var sprite := ActorColors.weapon_pose(unit.id, pose, side)
		screen.blit(sprite, 0, 0, sprite.width, sprite.height, position.x - 16, position.y - 17)
		return
	var frame: Pose = clip.poses[pose]
	var palette: int = unit_palette(unit.id)
	if clip.replace_actor:
		draw_actor_pose(screen, frame.ally if side == 0 else frame.enemy, palette, position,
			character_colors, unit.id, pose)
	else:
		draw_pose(screen, frame, palette, side, position, character_colors)

func draw_hit(screen, unit_id: int, side: int, position: Vector2i, critical: bool,
	age: int, character_colors: Variant) -> void:
	if use_officer_clip == null:
		return
	# Native CHR upload makes the displayed phases last 4, 5 and 5 frames.
	var pose: int = 0 if age < 4 else (1 if age < 9 else 2)
	draw_pose(screen, clips_by_id[0x0B if critical else 0x0A].poses[pose], unit_palette(unit_id),
		side, position, character_colors)

func unit_palette(unit_id: int) -> int:
	if units == null or unit_id < 0 or unit_id >= units.size():
		return 0
	return units[unit_id].palette

static func cell_visible(x: int, y: int) -> bool:
	return x >= 0 and x < GameDisplay.LOGICAL_WIDTH and y > 0 and y < GameDisplay.LOGICAL_HEIGHT

func draw_actor_pose(screen, cells, palette: int, position: Vector2i, character_colors: Variant,
		actor_id: int, pose: int) -> void:
	var mask: int = 0
	for i in cells.size():
		if cell_visible(position.x + cells[i].x, position.y + cells[i].y):
			mask |= 1 << i
	if mask == 0:
		return
	var key := [cells, mask, palette, character_colors, actor_id, pose]
	if not actor_poses.has(key):
		actor_poses[key] = decode_actor_pose(cells, mask, palette, character_colors, actor_id, pose)
	var sprite: Dictionary = actor_poses[key]
	screen.blit(sprite.image, 0, 0, sprite.image.width, sprite.image.height,
		position.x + sprite.Offset.x, position.y + sprite.Offset.y)

func decode_actor_pose(cells, mask: int, inherited_palette: int, character_colors: Variant,
		actor_id: int = -1, pose: int = 0) -> Dictionary:
	var left: int = 0x7FFFFFFF
	var top: int = 0x7FFFFFFF
	var right: int = -0x80000000
	var bottom: int = -0x80000000
	for i in cells.size():
		if (mask & (1 << i)) == 0:
			continue
		var cell: Cell = cells[i]
		left = mini(left, cell.x)
		top = mini(top, cell.y)
		right = maxi(right, cell.x + 8)
		bottom = maxi(bottom, cell.y + 8)
	var width: int = right - left
	var height: int = bottom - top
	var pixels := PixelImage.transparent_pixels(width * height)
	# 整体替换角色的动作按原顺序拼合所有图块，保留图块间的遮挡。
	for i in range(cells.size() - 1, -1, -1):
		if (mask & (1 << i)) == 0:
			continue
		var cell: Cell = cells[i]
		var uses_officer_colors: bool = (cell.attributes & 4) != 0
		var palette: int = inherited_palette if uses_officer_colors else cell.attributes & 3
		var flip_x: bool = (cell.attributes & 0x40) != 0
		var tile := ActorColors.action_tile(actor_id, pose, i)
		for row in 8:
			var planes := pattern_row(cell, row)
			var low: int = planes[0]
			var high: int = planes[1]
			var at: int = (cell.y - top + row) * width + cell.x - left
			for column in 8:
				var bit: int = column if flip_x else 7 - column
				var color: int = (low >> bit & 1) | ((high >> bit & 1) << 1)
				if color != 0:
					if actor_id >= 0 and uses_officer_colors and character_colors == null:
						var y := 7 - row if (cell.attributes & 0x80) != 0 else row
						var painted := ActorColors.action_pixel(tile, 7 - bit, y)
						if painted.a8 != 0:
							pixels[at + column] = painted
							continue
					pixels[at + column] = pose_color(color, palette, uses_officer_colors, character_colors)
	return {image = PixelImage.from_sprite_pixels(width, height, pixels), Offset = Vector2i(left, top)}

func pattern_row(cell: Cell, row: int) -> Array:
	var flip_y: bool = (cell.attributes & 0x80) != 0
	var shift: int = (row if flip_y else 7 - row) * 8
	return [(low_plane[cell.tile] >> shift) & 0xFF, (high_plane[cell.tile] >> shift) & 0xFF]

func pose_color(color: int, palette: int, uses_officer_colors: bool, character_colors: Variant) -> Color:
	return character_colors[color - 1] if uses_officer_colors and character_colors != null \
		else colors[palette * 4 + color]

func draw_pose(screen, pose: Pose, inherited_palette: int, side: int,
	position: Vector2i, character_colors: Variant) -> void:
	var cells = pose.ally if side == 0 else pose.enemy
	# The lowest OAM index is in front of other overlapping cells.
	for i in range(cells.size() - 1, -1, -1):
		var cell: Cell = cells[i]
		var x: int = position.x + cell.x
		var y: int = position.y + cell.y
		if not cell_visible(x, y):
			continue
		var uses_officer_colors: bool = (cell.attributes & 4) != 0
		var palette: int = inherited_palette if uses_officer_colors else cell.attributes & 3
		var flip_x: bool = (cell.attributes & 0x40) != 0
		for row in 8:
			var planes := pattern_row(cell, row)
			var low: int = planes[0]
			var high: int = planes[1]
			var run_start: int = 0
			var run_color: int = 0
			for column in 9:
				var bit: int = column if flip_x else 7 - column
				var color: int = (low >> bit & 1) | ((high >> bit & 1) << 1) if column < 8 else 0
				if color == run_color:
					continue
				if run_color != 0:
					var display: Color = pose_color(run_color, palette, uses_officer_colors, character_colors)
					screen.fill(x + run_start, y + row, column - run_start, 1, display)
				run_start = column
				run_color = color
