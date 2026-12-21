## 用法: Godot --headless --path <proj> -s res://tests/unit/rendering/art2_selfcheck.gd
## 断言来源：shared_graphics.json / sanguowai_attacks.json / sanguowai_death_poses.json /
## 外加角色/招式图集 region 尺寸抽样断言（PNG 96×16/48×48/96×96 与动作图块原始边界）。
## 失败退出码 1；全过打印 SMOKE D2 OK。禁止 --import（本脚本纯 FileAccess 读取）。
extends SceneTree

const CharacterArtScript := preload("res://game/battle/battle_character_art.gd")
const AttackArtScript := preload("res://game/battle/battle_attack_art.gd")
const FallenArtScript := preload("res://game/battle/battle_fallen_art.gd")
const BackdropScript := preload("res://game/battle/battle_backdrop.gd")
const AttackAnimScript := preload("res://game/battle/battle_attack_animation.gd")
const TacticEffectsScript := preload("res://game/battle/battle_tactic_effects.gd")
const RomDatabaseScript := preload("res://game/data/rom_database.gd")

const GAME_SHA := "2d31d89989cf0fa69737d39cf83aec49efb1d0e6cd55412015180e9150c35d66"

var _fails := 0


# 接收战斗绘制实际选中的整身帧。空帧、屏外占位和只画兵器都不算动作。
class PoseCapture:
	var draw_layer := ""
	var sprite: PixelImage
	var left: int

	func blit(image: PixelImage, _sx, _sy, _w, _h, x, _y) -> void:
		sprite = image
		left = x

	func reach(side: int) -> int:
		var bounds := sprite.source_texture.get_image().get_used_rect()
		return left + bounds.end.x if side == 0 else -(left + bounds.position.x)

	func visible() -> bool:
		if sprite != null:
			for color in sprite.pixels:
				if color.a8 > 0:
					return true
		return false


func _has_shading(sprite: PixelImage) -> bool:
	if sprite == null:
		return false
	var colors := {}
	for color in sprite.pixels:
		if color.a8 > 0:
			colors[color] = true
			if colors.size() > 3:
				return true
	return false


func _check_costumes(catalog: CharacterCatalog, art: BattleCharacterArt) -> void:
	var actor := load("res://game/world/field_actor.tscn").instantiate() as FieldActor
	for entry in art.entries:
		var id: int = entry.id
		for field in [true, false]:
			var strip := art.field_walk(id) if field else art.walk(id)
			var appearance: CharacterAppearance = catalog.field_walk(id) if field else catalog.entries[id].walking
			_check(_has_shading(strip), "%02X shaded walk, field=%s" % [id, field])
			for i in 6:
				actor.set_actor(entry, [2, 0, 3][i >> 1], i & 1, null, false, not field)
				var frame := actor.current_texture() as AtlasTexture
				_check(frame.atlas == strip.source_texture and frame.atlas == appearance.frames[i].atlas
					and frame.region == Rect2(i * 16, 0, 16, 16), "%02X pose %d" % [id, i])
				if i >= 4:
					_check(not actor.flip_h, "%02X left step %d" % [id, i])
					actor.set_actor(entry, 1, i & 1, null, false, not field)
					_check(actor.flip_h and actor.current_texture() == frame, "%02X right step %d" % [id, i])
	var weapons := (load(ActorColors.WEAPON_WALK) as Texture2D).get_image()
	for id in [0x25, 0x38, 0x71, 0xD4]:
		_check(weapons.get_region(Rect2i(0, id * 16, 96, 16)).is_invisible(), "%02X unarmed walk" % id)
	for offset in [0, 16]:
		var xiahou := art.field_walk(0x7A).pixels
		var wang := art.walk(0x87).pixels
		_check(xiahou[6 * 96 + offset + 5].r8 < 20 and xiahou[6 * 96 + offset + 9].r8 > 150,
				"夏侯惇眼罩两步同侧")
		_check(wang[6 * 96 + offset + 5].r8 > 200 and wang[6 * 96 + offset + 10].r8 > 200,
				"王双双眼分明")
		var kong_ming := art.field_walk(0xD5).pixels
		var skin = kong_ming[4 * 96 + offset + 7]
		var eyes: int = 7 * 96 + offset
		_check(kong_ming[eyes + 6].r8 < 40 and kong_ming[eyes + 9].r8 < 40
				and kong_ming[eyes + 7] == skin, "诸葛亮正面两步保留原图眉眼")
		_check(kong_ming[8 * 96 + offset + 6] == skin and kong_ming[8 * 96 + offset + 9] == skin
				and kong_ming[9 * 96 + offset + 7] == skin and kong_ming[9 * 96 + offset + 8] == skin,
				"诸葛亮正面两步脸颊和下巴保持肤色")
		_check(kong_ming[8 * 96 + offset + 64 + 5] == skin and kong_ming[9 * 96 + offset + 64 + 4] == skin,
				"诸葛亮侧面两步和正面使用相同肤色")
	# 沮授、荀攸共用造型。切换角色时不能沿用上一个人的配色。
	_check(art.walk(48).pixels != art.walk(211).pixels, "shared body retains individual colors")
	actor.free()


# 只约束新画的普通刀。张辽原有的钩镰刀、三尖两刃刀和铁鞭都有自己的形状。
func _check_blade(sprite: PixelImage, side: int, pose: int, label: String) -> void:
	var image := sprite.source_texture.get_image()
	if side == 0:
		image.flip_x()
	var tip := image.get_used_rect().position.x
	var top := 0
	while top < image.get_height() and image.get_pixel(tip, top).a == 0:
		top += 1
	if top + (11 if pose == 0 else 3) >= image.get_height() or tip + 10 >= image.get_width():
		_check(false, label + " 刀尖越界")
		return
	var straight := true
	if pose == 0:
		# 斜举时每两行前移一格，亮刃和暗背平行，柄延续到手。
		for j in 6:
			var x := tip + ((j + 1) >> 1)
			straight = straight and image.get_pixel(x, top + j) == Color.WHITE
			straight = straight and image.get_pixel(x + 2, top + j).a > 0
		for j in range(7, 12):
			straight = straight and image.get_pixel(tip + 8 - ((13 - j) >> 1), top + j).a > 0
	else:
		# 落刀后刀背、刃口和刀柄分别落在同一行，避免再套用弯钩。
		for j in range(2, 7):
			straight = straight and image.get_pixel(tip + j, top + 3) == Color.WHITE
			straight = straight and image.get_pixel(tip + j, top + 1).a > 0
		for j in range(7, 11):
			straight = straight and image.get_pixel(tip + j, top + 2).a > 0
	_check(straight, "%s 刀身与握柄 side %d pose %d" % [label, side, pose])


func _check_battle_poses(entries: Array, art: BattleCharacterArt, attack: BattleAttackArt,
		fallen: BattleFallenArt) -> void:
	var catalog: CharacterCatalog = CharacterCatalog.load_data()
	_check_costumes(catalog, art)
	var capture := PoseCapture.new()
	var checked := 0
	for entry in entries:
		var id := int(entry.id)
		if id == 0 or art.database.character(id).npc_template or entry["match"] == "npc":
			continue
		checked += 1
		var body := BattleCharacterArt.battle_source_id(id)
		var actor := BattleTypes.BattleUnit.new()
		actor.id = id
		var clip := attack.weapon_clip(actor)
		var label := "%02X %s" % [id, catalog.entries[id].name]
		for frame in catalog.entries[id].walking.frames:
			_check(frame != null and frame.atlas == art.walk(id).source_texture, label + " walking sheet")
		_check(body >= 0 and attack.units[id].source_id == body, label + " body")
		_check(clip != null and clip.replace_actor, label + " full attack")
		var colors = art.get_battle_colors(id)
		for side in 2:
			var poses := {}
			var reach: Array[int] = []
			if clip != null and clip.replace_actor:
				for index in clip.poses.size():
					capture.sprite = null
					var age := index * (clip.frames_per_pose + 1)
					attack.draw_weapon(capture, actor, side, Vector2i(100, 90), age, colors)
					_check(capture.visible(), "%s side %d attack %d" % [label, side, index])
					_check(_has_shading(capture.sprite), "%s side %d attack colors %d" % [label, side, index])
					if capture.sprite != null:
						poses[hash(capture.sprite.pixels)] = true
						if WeaponRules.attack_family(clip.id) == WeaponRules.SPEAR:
							reach.append(capture.reach(side))
						if clip.id == BattleAttackArt.WEAPON_CLIPS[WeaponRules.BLADE] \
								and clip.id != attack.officer_clip_id(id) and id not in [0x1D, 0x25, 0x5E]:
							_check_blade(capture.sprite, side, index, label)
			if not reach.is_empty():
				_check(reach.size() == 2 and reach[1] - reach[0] >= 3, "%s side %d 前刺位移 %s" % [label, side, reach])
			_check(poses.size() >= 2, "%s side %d distinct poses" % [label, side])
			capture.sprite = null
			var drawn := fallen.try_draw(capture, body, side, Vector2i(100, 90), id, colors)
			_check(drawn and capture.visible(), "%s side %d fallen" % [label, side])
			_check(_has_shading(capture.sprite), "%s side %d fallen colors" % [label, side])
	_check(checked == 214, "combat roster excluding empty and NPC entries")
	print("Battle poses: ", checked, " combat entries, both sides")


func _initialize():
	_run()
	print("art2_selfcheck: FAILS=", _fails)
	if _fails == 0:
		print("SMOKE D2 OK")
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, label: String) -> void:
	if not cond:
		_fails += 1
		print("  FAIL: ", label)


func _load_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _count_filled(arr) -> int:
	var n := 0
	for e in arr:
		if e != null:
			n += 1
	return n


func _run() -> void:
	print("== TunShiTianDi D2 (sanguowai battle art) self-check ==")

	# ---- shared_graphics.json（BattleView 的共享图形，D2 仅做计数基线核对） ----
	var shared := _load_json("res://assets/resources/Rom/Battle/shared_graphics.json")
	_check(str(shared.get("sourceSha256", "")) == GAME_SHA, "shared_graphics.sourceSha256 == game rom sha")
	_check((shared.get("handPattern", []) as Array).size() == 64, "shared_graphics.handPattern 64")
	_check((shared.get("hurtPattern", []) as Array).size() == 64, "shared_graphics.hurtPattern 64")
	_check((shared.get("paletteRgb", []) as Array).size() == 64, "shared_graphics.paletteRgb 64")
	print("shared_graphics: hand=", (shared.get("handPattern", []) as Array).size(),
		" hurt=", (shared.get("hurtPattern", []) as Array).size(),
		" paletteRgb=", (shared.get("paletteRgb", []) as Array).size())

	var raw_a := _load_json("res://assets/resources/Rom/Battle/sanguowai_attacks.json")
	_check((raw_a.get("units", []) as Array).size() == 240, "attacks raw units 240")
	var attack := AttackArtScript.get_shared()
	_check(attack.units != null, "BattleAttackArt.Shared() parsed")
	if attack.units == null:
		return
	_check(attack.units.size() == (raw_a.units as Array).size(),
		"attacks units count port(%d) == raw(%d)" % [attack.units.size(), (raw_a.units as Array).size()])
	_check(attack.low_plane.size() == (raw_a.tiles as Array).size() and \
		attack.high_plane.size() == (raw_a.tiles as Array).size(),
		"attacks tiles/plane count port(%d) == raw(%d)" % [attack.low_plane.size(), (raw_a.tiles as Array).size()])
	_check(_count_filled(attack.clips_by_id) == (raw_a.clips as Array).size(),
		"attacks clips count port(%d) == raw(%d)" % [_count_filled(attack.clips_by_id), (raw_a.clips as Array).size()])
	_check(attack.fallback_by_weapon.size() == (raw_a["fallbackByWeapon"] as Array).size(),
		"attacks fallbackByWeapon port(%d) == raw(%d)" % [attack.fallback_by_weapon.size(), (raw_a["fallbackByWeapon"] as Array).size()])
	_check(attack.fallback_clips.size() == (raw_a["fallbackClips"] as Array).size(),
		"attacks fallbackClips port(%d) == raw(%d)" % [attack.fallback_clips.size(), (raw_a["fallbackClips"] as Array).size()])
	_check(attack.colors.size() == (raw_a.palette as Array).size(), "attacks palette 16")
	# 位平面抽样：tiles[0] 前 16 hex = lowPlane[0]（64 位补码按位比较）。
	var tile0 := str((raw_a.tiles as Array)[0])
	_check(attack.low_plane[0] == AttackArtScript._parse_plane_hex(tile0.substr(0, 16)) and \
		attack.high_plane[0] == AttackArtScript._parse_plane_hex(tile0.substr(16, 16)),
		"attacks tiles[0] bitplanes == raw hex")
	# ctor 调色板改写入证：首个 walkingSource 与 unit.sourceId 不一致的单位，
	# 其 palette 应已被重写为 BattleFallenArt.Palette(walkingSource)。
	var fallen := FallenArtScript.get_shared()
	_check(fallen.source_units != null, "BattleFallenArt.Shared() parsed")
	var rewritten := 0
	for i in (raw_a.units as Array).size():
		var walking_source: int = CharacterArtScript.battle_source_id(i)
		if walking_source >= 0 and int((raw_a.units as Array)[i]["sourceId"]) != walking_source:
			_check(attack.units[i].palette == fallen.palette(walking_source),
				"unit %d palette rewritten from fallen art" % i)
			rewritten += 1
			break
	_check(rewritten > 0, "found at least one palette-rewrite unit")
	print("attacks: units=", attack.units.size(), " tiles=", attack.low_plane.size(),
		" clips=", _count_filled(attack.clips_by_id),
		" fbw=", attack.fallback_by_weapon.size(), " fbc=", attack.fallback_clips.size())

	# ---- 招式图集 region 抽样：首个 replaceActor clip 的姿态解码尺寸 ----
	var repl_idx := -1
	for i in (raw_a.clips as Array).size():
		if bool((raw_a.clips as Array)[i].get("replaceActor", false)):
			repl_idx = i
			break
	_check(repl_idx >= 0, "attacks has replaceActor clip")
	if repl_idx >= 0:
		var raw_clip: Dictionary = (raw_a.clips as Array)[repl_idx]
		var raw_cells: Array = (raw_clip.poses as Array)[0].ally
		var min_x := 0x7FFFFFFF
		var min_y := 0x7FFFFFFF
		var max_r := -0x80000000
		var max_b := -0x80000000
		for c in raw_cells:
			min_x = mini(min_x, int(c.x))
			min_y = mini(min_y, int(c.y))
			max_r = maxi(max_r, int(c.x) + 8)
			max_b = maxi(max_b, int(c.y) + 8)
		var clip: Variant = attack.clips_by_id[int(raw_clip.id)]
		var mask: int = (1 << raw_cells.size()) - 1
		var pose: Dictionary = attack.decode_actor_pose(clip.poses[0].ally, mask, 0, null)
		_check(pose.image != null and pose.image.width == max_r - min_x and \
			pose.image.height == max_b - min_y,
			"attack pose region %dx%d == bounds(%d,%d)" % [pose.image.width, pose.image.height,
				max_r - min_x, max_b - min_y])
		_check(pose.Offset == Vector2i(min_x, min_y), "attack pose offset == bounds origin")
		print("attack pose sample: clip=", int(raw_clip.id), " region=", pose.image.width, "x", pose.image.height,
			" (cells=", raw_cells.size(), ")")

	# ---- sanguowai_death_poses.json：计数 + 阵亡姿态 region 抽样 ----
	var raw_d := _load_json("res://assets/resources/Rom/Battle/sanguowai_death_poses.json")
	_check(fallen.source_units.size() == (raw_d.units as Array).size(),
		"death units port(%d) == raw(%d)" % [fallen.source_units.size(), (raw_d.units as Array).size()])
	_check(_count_filled(fallen.profiles) == (raw_d.profiles as Array).size(),
		"death profiles port(%d) == raw(%d)" % [_count_filled(fallen.profiles), (raw_d.profiles as Array).size()])
	_check(fallen.tiles.size() == (raw_d.tiles as Array).size(),
		"death tiles port(%d) == raw(%d)" % [fallen.tiles.size(), (raw_d.tiles as Array).size()])
	_check(fallen.source_palette.size() == (raw_d.palette as Array).size(), "death palette 16")
	var sample_group := int((raw_d.units as Array)[2].group)
	var raw_profile: Dictionary = {}
	for p in (raw_d.profiles as Array):
		if int(p.group) == sample_group:
			raw_profile = p
			break
	_check(not raw_profile.is_empty(), "death profile group %d exists" % sample_group)
	if not raw_profile.is_empty():
		var raw_cells: Array = raw_profile.ally
		var min_x := 0x7FFFFFFF
		var min_y := 0x7FFFFFFF
		var max_r := int(raw_cells[0].x) + 8
		var max_b := int(raw_cells[0].y) + 8
		for c in raw_cells:
			min_x = mini(min_x, int(c.x))
			min_y = mini(min_y, int(c.y))
			max_r = maxi(max_r, int(c.x) + 8)
			max_b = maxi(max_b, int(c.y) + 8)
		var pose: Dictionary = fallen.decode(fallen.profiles[sample_group].ally,
			fallen.source_units[2].palette, null)
		_check(pose.image != null and pose.image.width == max_r - min_x and \
			pose.image.height == max_b - min_y,
			"death pose region %dx%d == bounds(%d,%d)" % [pose.image.width, pose.image.height,
				max_r - min_x, max_b - min_y])
		_check(pose.Offset == Vector2i(min_x, min_y), "death pose offset == bounds origin")
		print("death pose sample: group=", sample_group, " region=", pose.image.width, "x", pose.image.height)

	# ---- characters.json：240 条 + walkingSourceId 语义 + 图集 region（PNG 直读） ----
	var raw_c := _load_json("res://assets/resources/SanguowaiArt/characters.json")
	var catalog = CharacterArtScript.read_catalog()
	_check(catalog != null, "character catalog parsed")
	if catalog == null:
		return
	_check(catalog.entries.size() == (raw_c.entries as Array).size(),
		"characters entries port(%d) == raw(%d)" % [catalog.entries.size(), (raw_c.entries as Array).size()])
	_check(CharacterArtScript.battle_source_id(0) == 0xFF, "walk_ff officer body -> 255")
	var npc_id := -1
	for e in (raw_c.entries as Array):
		if str(e.get("walking", "")).begins_with("walk_n"):
			npc_id = int(e.id)
			break
	_check(npc_id >= 0 and CharacterArtScript.battle_source_id(npc_id) == -1, "walk_n NPC -> -1")
	var db = RomDatabaseScript.load_data()
	_check(db != null, "RomDatabase.Load()")
	if db == null:
		return
	var art = CharacterArtScript.new(db)
	_check_battle_poses(raw_c.entries, art, attack, fallen)
	_check(art.get_battle_colors(5) == null and (raw_c.entries as Array)[5].get("mobileBattleColors", null) == null,
		"BattleColors null consistent with raw JSON")
	var walk: Variant = art.walk(6)
	_check(walk != null and walk.width == 96 and walk.height == 16, "walk region 96x16 (top-left PNG read)")
	var portrait_id := -1
	var full_id := -1
	for e in (raw_c.entries as Array):
		var id := int(e.id)
		var rec = db.character(id)
		if rec == null or not rec.has_portrait:
			continue
		if portrait_id < 0 and str(e.get("portrait", "")) != "":
			portrait_id = id
		if full_id < 0 and str(e.get("fullSizePortrait", "")) != "":
			full_id = id
		if portrait_id >= 0 and full_id >= 0:
			break
	var portrait: Variant = art.portrait(portrait_id) if portrait_id >= 0 else null
	_check(portrait != null and portrait.width == 48 and portrait.height == 48,
		"portrait region 48x48 (id=%d)" % portrait_id)
	var full: Variant = art.full_size_portrait(full_id) if full_id >= 0 else null
	_check(full != null and full.width == 96 and full.height == 96,
		"full-size portrait region 96x96 (id=%d)" % full_id)
	_check(portrait == null or portrait.source_texture != null, "portrait carries ImageTexture")
	print("characters: entries=", catalog.entries.size(), " walk=96x16 portrait=%d(48x48) full=%d(96x96)"
		% [portrait_id, full_id])

	_check(AttackAnimScript.duration(false) == 10 + 14 + 7 + 1, "BattleAttackAnimation.Duration plain=32")
	_check(AttackAnimScript.duration(true, 20) == mini(12, 20) + 14 + 7 + 1, "Duration total=34")
	_check(AttackAnimScript.recoil(14) == -2 and AttackAnimScript.recoil(15) == 2 and AttackAnimScript.recoil(21) == 0,
		"Recoil waveform")
	_check(TacticEffectsScript.duration(null, false) == 24 and TacticEffectsScript.APPROACH_TICKS == 8,
		"BattleTacticEffects no-visual duration 24 (tactic anim stub)")
	_check(BackdropScript.BackdropTerrain.NONE == -1 and BackdropScript.TERRAIN_COUNT == 8,
		"terrain enum constants")
	# 桌面 1080p 按 4 倍整像素显示，所有战场都要能直接取满 270 行。
	for kind in BackdropScript.TERRAIN_COUNT:
		var pano: Variant = BackdropScript.panorama(kind)
		_check(pano != null and pano.width == 1024 and pano.height == 270,
				BackdropScript.TERRAIN_NAMES[kind] + " panorama 1024x270")
