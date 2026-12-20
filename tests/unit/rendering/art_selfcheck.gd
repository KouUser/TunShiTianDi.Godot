extends SceneTree

var failures := 0

func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		push_error("FAIL: " + label)

func _initialize() -> void:
	print("== D1: 纹理解码与装配冒烟 ==")
	var t0 := Time.get_ticks_msec()
	# ---- 1. PNG 运行时加载（CompressedTexture2D）----
	var font_tex := load("res://assets/resources/Rom/font.png") as Texture2D
	_check(font_tex != null, "load font.png")
	_check(font_tex != null and font_tex.get_width() == 512 and font_tex.get_height() == 800,
		"font.png 尺寸 512x800（asset_manifest）")
	var walk_tex := load("res://assets/resources/Rom/characters_walk.png") as Texture2D
	_check(walk_tex != null and walk_tex.get_width() == 1536 and walk_tex.get_height() == 240,
		"characters_walk.png 尺寸 1536x240（240×96px 条）")

	# ---- 2. RomArt 构建（maps/水/楼桑/标题/宣誓 全解码）----
	var db = RomDatabase.load_data()
	print("   RomDatabase.Load: ", Time.get_ticks_msec() - t0, " ms")
	_check(db != null, "RomDatabase.Load()")
	var art = RomArt.new(db)
	print("   RomArt.new: ", Time.get_ticks_msec() - t0, " ms")
	_check(art.maps[0] != null and art.maps[0].width == 256 and art.maps[0].height == 256,
		"maps_0 PixelImage 256x256")
	_check(art.maps[0] != null and art.maps[0].palette_indices != null
		and art.maps[0].palette_indices.size() == 65536,
		"maps_0 sidecar 65536 索引（Indexed/maps_0.bytes，左上原序）")
	_check(art.water != null and art.water.width == 64 and art.water.height == 224,
		"water_animations 64x224")
	_check(art.title != null and art.title.width == 256 and art.title.height == 240,
		"title 256x240")
	_check(art.opening_oath != null and art.opening_oath.width > 0,
		"Opening/oath_background 解码")
	_check(art.lousang_map != null and art.lousang_water != null and art.lousang_shore != null
		and art.lousang_shore.width == 64 and art.lousang_shore.height == 16,
		"楼桑村 maps_5/water/shore(64x16) 装配")

	# ---- 3. 字模图集 region 抽查（font.png，glyph.atlasIndex → 16×16 cell）----
	var font_img := font_tex.get_image()
	if font_img.get_format() != Image.FORMAT_RGBA8:
		font_img.convert(Image.FORMAT_RGBA8)
	var keys: Array = db.glyphs.keys()
	keys.sort()
	var sampled := 0
	for code in keys:
		if sampled >= 3:
			break
		if code == 0x20 or code == 0x3000:
			continue  # 空格类字模本来就空白（ROM 原设计），不能作“非默认像素”证据
		var glyph = db.glyphs[code]
		var cell_x: int = (glyph.atlas_index % 32) * 16
		var cell_y: int = (glyph.atlas_index / 32) * 16
		if cell_x + 16 > font_img.get_width() or cell_y + 16 > font_img.get_height():
			_check(false, "字模 cell 越界 code=%d idx=%d" % [code, glyph.atlas_index])
			continue
		var tl := font_img.get_pixel(cell_x, cell_y)
		var br := font_img.get_pixel(cell_x + 15, cell_y + 15)
		var ink := 0
		for yy in 16:
			for xx in 16:
				if font_img.get_pixel(cell_x + xx, cell_y + yy).a8 > 0:
					ink += 1
		print("   glyph U+%04X atlasIndex=%d cell=(%d,%d) TL=%s BR=%s ink=%d" % [
			code, glyph.atlas_index, cell_x, cell_y, _c(tl), _c(br), ink])
		_check(ink > 0, "字模 U+%04X cell 有非默认（非全空）像素" % code)
		sampled += 1
	# 整幅不透明图集的角像素证据（title：模拟器帧直拷，全不透明）
	var title_img: Image = art.title.source_texture.get_image()
	if title_img.get_format() != Image.FORMAT_RGBA8:
		title_img.convert(Image.FORMAT_RGBA8)
	var t00: Color = title_img.get_pixel(0, 0)
	var tbr: Color = title_img.get_pixel(255, 239)
	print("   title TL=", _c(t00), " BR=", _c(tbr))
	_check(t00.a8 == 255 and tbr.a8 == 255 and (t00.to_rgba32() != 0 or tbr.to_rgba32() != 0),
		"title 左上/右下有实色像素（非默认全 0）")

	# ---- 4. 行走图集帧 rect（RomSpriteAnimator，Unity 底向上 Rect → Godot 顶向下 region）----
	var animator := RomSpriteAnimator.new()
	var frames: Dictionary = {}
	animator.configure(walk_tex, frames, null)
	animator.set_pose(0x12, 1, 0, 1000)  # 方向右 → atlasFrame 4；key=0x12*6+4
	var fr1: AtlasTexture = frames.get(0x12 * 6 + 4, null)
	_check(fr1 != null and fr1.region == Rect2(256, 16, 16, 16),
		"id=0x12 frame=4 region=Rect2(256,16,16,16)（(2*96+64, 1*16)）")
	animator.set_pose(0xEF, 3, 1, 999)  # 方向左 → atlasFrame 5 + 镜像补偿
	var fr2: AtlasTexture = frames.get(0xEF * 6 + 5, null)
	_check(fr2 != null and fr2.region == Rect2(1520, 224, 16, 16),
		"id=0xEF frame=5 region=Rect2(1520,224,16,16)")
	_check(fr2 != null and fr2.region.size == Vector2(16, 16)
		and animator.flip_h and animator.position == Vector2(16, 0)
		and animator.z_index == 999 and animator.centered == false,
		"帧 rect 尺寸 16×16 + 镜像补偿 position.x=16（=Unity 1 单位@PPU16）+ z_index")
	_check(fr1 != null and fr2 != null
		and int(fr2.region.end.x) <= walk_tex.get_width() and int(fr2.region.end.y) <= walk_tex.get_height(),
		"region 右下界在 1536x240 图集内")
	animator.free()

	# ---- 5. WorldVisualRules 数据面 ----
	_check(WorldVisualRules.water_mask(0, 4) == 15 and WorldVisualRules.water_palette(5, 0) == 2,
		"json 读数：WaterMask(0,4)=15、WaterPalette(5,0)=2")
	_check(WorldVisualRules.water_phase(32) == 2 and WorldVisualRules.water_source_x(2) == 16
		and WorldVisualRules.water_source_y(5, 3) == 184, "水动画相位/源坐标公式 ((5*4+3)*8=184)")
	_check(WorldVisualRules.steps_per_second(2) == 7.5 and WorldVisualRules.pixels_per_frame(0) == 1,
		"移动速度公式 7.5 步/秒、1px/帧")
	_check(WorldVisualRules.advance_gait(0, true, 2) == 4 and WorldVisualRules.advance_gait(0x1F, true, 2) == 0x80,
		"步态计数：+4 进位翻 bit7")
	# 一格宽的水道两边地面不同。按北、东、南、西给出相邻地块，分别检查岸线和水影。
	for sample in [
			[101, 0x40, 0x2f, 0x40, 0xab, 8, 5], # 长沙宫西
			[101, 0x2f, 0x40, 0xab, 0x40, 4, 3], # 宫门前
			[101, 0x2f, 0x40, 0xab, 0x9d, 4, 7], # 石桥东
			[110, 0xab, 0x40, 0x40, 0x40, 1, 3], # 宛城北街
			[110, 0x40, 0x40, 0x75, 0x40, 4, 0], # 宛城南坡
			[110, 0x40, 0x8d, 0xab, 0x40, 6, 0]]:
		var cells := PackedByteArray([0x40, sample[1], 0x40, sample[4], 0x40, sample[2], 0x40, sample[3], 0x40])
		var bank := WorldVisualRules.shore_mask(cells, 4, 3, sample[0])
		_check(WorldVisualRules.shore_coords(bank) == Vector2i(sample[5], 0)
				and WorldVisualRules.water_shadow_mask(bank) == sample[6],
				"城市岸线和投影独立 %s" % str(sample))
	# 洞窟 4 的池子两端沿墙接水，上下仍然接地面。土洞、地下密道也按同一规则选边。
	for sample in [
			[0xcd, 0xbf, 0xbf, 0x2c, WorldVisualRules.CAVE_WALL_RIM + 9],
			[0xbf, 0x2c, 0xb7, 0xbf, WorldVisualRules.CAVE_WALL_RIM + 6],
			[0xd8, 0xd2, 0xbf, 0xbf, WorldVisualRules.EARTH_WALL_RIM + 3],
			[0xe3, 0xbf, 0xbf, 0x04, WorldVisualRules.CAVE_WALL_RIM + 9],
			[0xbf, 0xdd, 0xdd, 0xbf, WorldVisualRules.CAVE_WALL_RIM + 6],
			[0xcd, 0xbf, 0xbf, 0xb7, WorldVisualRules.CAVE_RIM + 9],
			[0xb7, 0xbc, 0xbd, 0xbe, WorldVisualRules.CAVE_RIM + 15]]:
		var cells := PackedByteArray([0xbf, sample[0], 0xbf, sample[3], 0xbf, sample[1], 0xbf, sample[2], 0xbf])
		_check(WorldVisualRules.shore_mask(cells, 4, 3) == sample[4], "洞窟水面贴墙 %s" % str(sample))

	# ---- 6. MapBlock 命令流（图块 + 水四象限，解码像素直接进 Blit）----
	var screen := PixelScreen.new()
	screen.clear(Color8(0, 0, 0, 255))
	art.map_block(screen, 4, 0, 32, 32, 0)
	_check(screen.commands.size() == 5, "MapBlock(block4,cat0)：1 图块 + 4 水象限 = 5 命令")
	var blk := PixelScreen.new()
	blk.clear(Color8(0, 0, 0, 255))
	blk.blit(art.maps[0], 0, 0, 16, 16, 0, 0)
	_check(blk.pixels[5 * 256 + 3].is_equal_approx(art.maps[0].pixels[5 * 256 + 3]),
		"Blit 像素级等价：maps_0 (3,5) 像素 == 屏缓冲 (3,5)")

	# ---- 7. 文本度量/标签行 ----
	_check(art.advance(32) == 8 and art.measure("\u3000\u3000") == 32, "Advance/Measure 度量")
	var label_screen := PixelScreen.new()
	art.label_value_line(label_screen, "兵力:", 100, 0, 0, 112, Color8(255, 255, 255, 255))
	_check(label_screen.commands.size() == 1 and String(label_screen.commands[0].text).contains("100"),
		"LabelValueLine 右对齐数值入命令文本")

	# ---- 8. 目录/外观回退路径 ----
	# tools/art/convert_character_catalog.py 产出（.asset GUID→res:// 路径+region 展开），
	var character_catalog = CharacterCatalog.load_data()
	_check(character_catalog != null and character_catalog.entries.size() == 240,
		"CharacterCatalog：json 孪生已产出 → Load 非 null、entries=240")
	var saved_settings = GameplaySettings.settings
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	var cao = art.character_portrait(0x70)
	var cao_large = art.characters.full_size_portrait(0x70)
	_check(cao.source_texture.resource_path.ends_with("/portrait_second_3f59012287f1.png")
			and cao_large.source_texture.resource_path.ends_with("/portrait_second_3f59012287f1_native.png"),
			"曹操使用二代大小头像")
	var guan_xing = art.character_portrait(0xAC)
	for style in [GameplaySettings.PortraitStyle.FIRST, GameplaySettings.PortraitStyle.SECOND,
			GameplaySettings.PortraitStyle.FIRST, GameplaySettings.PortraitStyle.DEFAULT]:
		GameplaySettings.settings.portrait_style = style
		_check(art.character_portrait(0x70) == cao and art.characters.full_size_portrait(0x70) == cao_large,
				"切换头像风格后曹操仍使用二代图 %d" % style)
		_check((art.character_portrait(0xAC) != guan_xing) == (style == GameplaySettings.PortraitStyle.FIRST),
				"关兴仍跟随头像风格切换 %d" % style)
	GameplaySettings.settings = saved_settings
	var sage = character_catalog.entries[0x3A]
	_check(sage.name == "水镜先生" and db.character(0x3A).name == sage.name
			and db.character(0x3B).name == "陈登", "水镜与入队陈登没有混用姓名")
	var face = art.character_portrait(0x3A)
	var walk = art.characters.field_walk(0x3A)
	_check(face != null and face != art.character_portrait(0x3B)
			and face.source_texture == sage.portrait.atlas, "水镜先生使用独立头像")
	_check(walk != null and walk != art.characters.field_walk(0x3B)
			and walk.source_texture == character_catalog.field_walk(0x3A).frames[0].atlas,
			"水镜先生使用独立行走图")
	var tiger = art.characters.field_walk(0xEC)
	_check(tiger != null and tiger.source_texture.resource_path.ends_with("/walk_nec.png")
			and tiger.source_texture == character_catalog.field_walk(0xEC).frames[0].atlas,
			"武陵、长沙的汪汪都使用老虎行走图")
	_check(db.character(0xB3).name == "零陵路人" and art.character_portrait(0xB3) == null
			and character_catalog.entries[0xB3].portrait == null,
			"零陵谜语路人沿用普通对白，不展示占位武将头像")
	_check(character_catalog != null and character_catalog.field_walk(6) != null
			and character_catalog.field_walk(2) == character_catalog.entries[2].walking,
		"FieldWalk：有 fieldWalking 用之、无则回退 walking（json 实数据 id6/id2）")
	_check(CharacterAppearance.frame(0, 0) == 2 and CharacterAppearance.frame(2, 1) == 1
		and CharacterAppearance.frame(1, 0) == 4 and CharacterAppearance.frame(3, 1) == 5,
		"CharacterAppearance.Frame 帧映射 上=2 下=0 侧=4 (+步相)")
	var look := CharacterAppearance.new()
	_check(look.flip(3, 5, null) == false and look.flip(1, 4, null) == true
		and look.flip(1, 0, true) == true,
		"Flip：左侧→镜像、侧帧朝左翻转、override 生效")

	print("SMOKE D1 " + ("OK" if failures == 0 else "FAILED failures=" + str(failures)))
	quit(0 if failures == 0 else 1)

static func _c(color: Color) -> String:
	return "(%d,%d,%d,%d)" % [int(round(color.r * 255.0)), int(round(color.g * 255.0)),
		int(round(color.b * 255.0)), int(round(color.a * 255.0))]
