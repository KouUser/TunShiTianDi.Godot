## ROM 解码数据库：索引、汉化覆盖层（ApplyTranslation）、$D83E/$D733 地图查询。
##
##   GDScript 用鸭子类型：MapOverride 为无类型字段，约定实现
##     TryBlock(globalX, encodedY, category, mapVariantFlags, place) -> [ok, block, behavior]
##   Resources.Load<TextAsset>("Rom/game_data")            → res://assets/resources/Rom/game_data.json
##   Resources.Load<TextAsset>("Localization/reference_zh") → res://assets/resources/Localization/reference_zh.json
##   Resources.Load<TextAsset>("Localization/sanguowai_tactic_glyphs")
##       → res://assets/resources/Localization/sanguowai_tactic_glyphs.json
##   * Load() 缺资源/解析失败/chest 不匹配/schema 错误 → push_error + null，
##     调用方必须判空（原代码 throw InvalidOperationException/ArgumentException）。
##   * RomDatabase 构造函数校验失败 → push_error 后 Data 保持 null，Load() 检查
##     database.Data == null 即中止。
## - Regex（SourceDialogueMarks）：GDScript RegEx = PCRE2。
##     （PCRE2 UTF 模式等价；已在独立探针中按 10 组用例验证逐例一致：整句首尾
##     引号剥离、句内引号保留、落单括号删除、行首引号+行尾闭合等）。
##     quote 组命中→保留原文；否则 head+line（删除成对/落单引号）。返回
##     [start,end) 为 UTF-32 码点下标，与 GDScript String 索引一致。
## - Dictionary<K,V>.TryGetValue → has()/[]；Add 重复键异常 → has() 检查 +
##   push_error（语义保持：不允许重复注册）。
## - char → int unicode 标量：ReferenceCharacter(code) 返回码点；默认 '？'
##   `>= '0' && <= '9'` → `>= 48 && <= 57`。
##   数组本体（约定只读；写入点在 ApplyTranslation，每次整体替换，不共享别名）。
## - IReadOnlyList<RomTactic> BattleTactics → Array（只读约定）。
##   * BlockAt/RomBlockAt 越界 → 0；仅 BehaviorAt 越界 → 0x15。
##   * $D83E 两级索引：record.tiles[(ly>>1)*8+(lx>>1)]（record.tiles 长 64）→
##     tileset.metatiles[tile*4+(ly&1)*2+(lx&1)]；lx/ly 仅为 global 的低 4 位
##     （区域号取 (gy>>4)*32+(gx>>4)）。变体切换按 region.slot 查
##     mapVariantFlags（region.variant>=0 且 flags[slot]!=0 才换 eventVariants）。
##   * ResolveChest 仅在 place∈[0,128) 且 openedChestMask!=0 时走宝箱改写。
##   * TilesetForCategory: 0→0，1..3→1，≥4→2。
## - ApplyTranslation 细节照抄源行：story callback 仅当 referenceCallbacks 长度 1
##   且 [0].kind==0xF9 且 address==映射表值（不查 bank）；0x2AD 且空回调 → 清空
##   callbacks；ending tail 判定 id 0x2F6、kind==0xF9、address==0xB469（不查 bank）；
##   菜单 header 只要长度 3 即注册（不要求 valid），referenceMenus 仅白名单
##   {0x02,0x1C,0x21,0x24,0x25,0x29,0x2A} 且 valid 且 text!=null；uiStrings 全量
##   登记；nameTable 需 valid 且 id∈[0,256) 且名非空；referenceCharacters 无条件
## - 静态类跨脚本引用因工程 class 缓存缺失走 preload 别名（见各消费文件头注）。
##   在无 class 缓存时不可用）。返回类型不加注解（同为自引用原因）。

class_name RomDatabase
extends RefCounted

const RomDataScript := preload("res://game/data/rom_data.gd")
const RomTranslationScript := preload("res://game/data/rom_translation.gd")
const SupplementalItemsScript := preload("res://game/data/supplemental_items.gd")
const ChestMapRulesScript := preload("res://game/world/chest_map_rules.gd")
const FieldTextLayoutScript := preload("res://game/ui/field_text_layout.gd")
const OfficerLootScript := preload("res://game/data/officer_loot.gd")
const SanguowaiTacticsScript := preload("res://game/data/sanguowai_tactics.gd")
const NostalgicOfficerScript := preload("res://game/data/nostalgic_officer.gd")

const GAME_DATA_RESOURCE_PATH := "res://assets/resources/Rom/game_data.json"
const REFERENCE_TRANSLATION_RESOURCE_PATH := "res://assets/resources/Localization/reference_zh.json"
const DIALOGUE_RESOURCE_PATH := "res://assets/resources/Localization/dialogue_zh.json"
const TACTIC_GLYPH_RESOURCE_PATH := "res://assets/resources/Localization/sanguowai_tactic_glyphs.json"

# A corner quote at the start of an utterance is a source display
# marker. Keep paired quotations embedded in a sentence.
#   仅 \u3000 → \x{3000} 转写，PCRE2 UTF 等价。）
const SOURCE_DIALOGUE_MARKS_PATTERN := "(?<head>(?:\\A|[\\r\\n\\f])[ \\t\\x{3000}]*)「(?<line>[^「」\\r\\n\\f]*)」(?=[ \\t\\x{3000}]*(?:[\\r\\n\\f]|\\z))|(?<quote>「[^「」\\r\\n\\f]*」)|[「」]"

static var _source_dialogue_marks: RegEx = null

var data = null
var characters := {}
var items := {}
var tactics := {}
var dialogues := {}
var places := {}
var reference_menu_headers := {}
var reference_dialogue_raw := {}
# 整理稿按剧情编号覆盖正文。值为原文末尾是否带有一次翻页等待。
var revised_dialogues: Dictionary[int, bool] = {}
var reference_menus := {}
var glyphs := {}
var reference_glyphs := {}
var ui_strings := {}
var name_table := {}
var reference_characters := {}
var translation_sha256: String = ""
var reference_font_resource: String = ""
var has_reference_ending_tail: bool = false
var battle_tactics: Array = []
## IMapSource 覆盖层（World 层实现；null=纯 ROM）。见文件头契约说明。
var terrain: StitchedMap


## 游戏使用整理稿，原始数据的校验与提取仍通过 load_data 进行。
static func load_game() -> RomDatabase:
	var db: RomDatabase = load_data()
	if db == null:
		return null
	db._load_officer_catalog()
	var script_text: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIALOGUE_RESOURCE_PATH))
	if not script_text is Dictionary:
		push_warning("对白整理稿无法读取，沿用原文。")
		return db
	var controls := RegEx.create_from_string("<[^>]+>")
	for key: String in script_text:
		var id := key.hex_to_int()
		var source = db.dialogue(id)
		var body: Variant = script_text[key]
		if key != "%03X" % id or source == null or not db.reference_dialogue_raw.has(id) \
				or not body is String or body.strip_edges().is_empty() or source.text.strip_edges().is_empty() \
				or _controls(controls, source.text) != _controls(controls, body):
			push_warning("对白 %s 的编号、正文或占位符有误，沿用原文。" % key)
			continue
		db.revised_dialogues[id] = source.text.ends_with("\f")
		source.text = body
	return db


## 图鉴按存档编号覆盖参考数据。编辑器缓存的资源不能与运行中的数据库共享可变字段。
func _load_officer_catalog() -> void:
	var catalog := load("res://assets/data/officers.tres") as OfficerCatalog
	if catalog == null:
		push_warning("无法读取人物表，使用参考数据。")
		return
	var profiles := catalog.instantiate_profiles(data.characters)
	if profiles.is_empty():
		push_warning("人物表编号缺失或重复，使用参考数据。")
		return
	data.characters = profiles
	for profile in profiles:
		characters[profile.id] = profile


static func _controls(pattern: RegEx, text: String) -> Array[String]:
	var tokens: Array[String] = []
	for token in pattern.search_all(text):
		tokens.append(token.get_string())
	tokens.sort()
	return tokens


## 加载解码 ROM 数据 + 汉化覆盖 + 补充道具/掉落/计策表。
static func load_data():
	if not FileAccess.file_exists(GAME_DATA_RESOURCE_PATH):
		push_error("Missing decoded ROM resource: Rom/game_data.json")
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(GAME_DATA_RESOURCE_PATH))
	if not (parsed is Dictionary):
		push_error("Failed to parse decoded ROM resource: Rom/game_data.json")
		return null
	var database = new(RomDataScript.from_dict(parsed))
	if database.data == null:
		return null
	if not ChestMapRulesScript.supports_source(database.data.source_sha256):
		push_error("Chest table does not match the decoded ROM.")
		return null
	if FileAccess.file_exists(REFERENCE_TRANSLATION_RESOURCE_PATH):
		var translated: Variant = JSON.parse_string(FileAccess.get_file_as_string(REFERENCE_TRANSLATION_RESOURCE_PATH))
		if translated is Dictionary:
			database.apply_translation(RomTranslationScript.from_dict(translated))
		else:
			push_error("Failed to parse Localization/reference_zh.json")
	# 两版姓名表都把 39、3A、3B 指向同一行。3A 只在水镜庄和赠火药的场景出场，
	# 真正入队的陈登为 3B。只分开显示身份，保留剧情和存档使用的编号。
	database.character(0x3A).name = "水镜先生"
	# 成都三道急报借用了徐庶、诸葛瑾和吕蒙的编号。演出结束后仍能交谈，小人和说话人共用传令兵身份。
	for npc in database.data.npcs:
		if npc.place == 0x24 and npc.slot in [1, 2, 3]:
			npc.general_id = 0xEE
	# 零陵出谜的路人只有一段玩笑对白。原表的占位名和拼错的头像不能当作武将资料。
	var villager = database.character(0xB3)
	villager.name = "零陵路人"
	villager.has_portrait = false
	var riddle = database.dialogue(0x1A9)
	riddle.text = riddle.text.replace("所我就特地", "所以我就特地")
	# 四个编号共用会心丹，商店、宝箱和旧档里的同名道具保持同价。
	for id in SupplementalItemsScript.CRITICAL_PILL_IDS:
		var pill = database.item(id)
		pill.price = 1000
		pill.display_price = pill.price
	database._add_supply_item(SupplementalItemsScript.CAMPING_TENT, "野营帐", 500)
	database._add_supply_item(SupplementalItemsScript.TACTICS_PILL, "智复丹", 1500)
	SupplementalItemsScript.configure_shop_pills(database.data.shops)
	for item in OfficerLootScript.items():
		if database.items.has(item.id):
			push_error("An item path cannot address extended loot item %d." % item.id)
			continue
		database.items[item.id] = item
	var battle_tactics: Array = []
	database.tactics.clear()
	for row in SanguowaiTacticsScript.rows():
		if row == null:
			continue
		database.tactics[row.id] = row
		if row.category != 4:
			battle_tactics.append(row)
	database.battle_tactics = battle_tactics
	if not FileAccess.file_exists(TACTIC_GLYPH_RESOURCE_PATH):
		push_error("Missing Sanguowai tactic glyphs.")
		return null
	var tactic_glyphs: Variant = JSON.parse_string(FileAccess.get_file_as_string(TACTIC_GLYPH_RESOURCE_PATH))
	if not (tactic_glyphs is Dictionary):
		push_error("Failed to parse Localization/sanguowai_tactic_glyphs.json")
		return null
	for glyph in RomTranslationScript.from_dict(tactic_glyphs).glyphs:
		if not database.glyphs.has(glyph.unicode):
			database.glyphs[glyph.unicode] = glyph
	return database


func _init(data) -> void:
	if data == null or data.schema_version != 1:
		push_error("Unsupported decoded ROM data schema. (data)")
		return
	if data.regions == null or data.regions.size() != 2048:
		push_error("Expected the original 32 x 64 region address table. (data)")
		return
	self.data = data
	for value in data.characters:
		var officer = NostalgicOfficerScript.get_entry(value.id)
		if officer != null and officer.has_reference:
			value.strength = officer.strength
			value.intelligence = officer.intelligence
			value.agility = officer.speed
		characters[value.id] = value
	for value in data.items: items[value.id] = value
	for value in data.tactics: tactics[value.id] = value
	for value in data.dialogues: dialogues[value.id] = value
	for value in data.places: places[value.id] = value
	# 隐藏关只占用空白地点，不改一代的入口、区域表和战役表。
	places[TimeRiftMap.CAVE] = RomDataScript.RomPlace.from_dict({"id": TimeRiftMap.CAVE, "category": 2, "name": "袁术山洞"})
	places[TimeRiftMap.WORLD] = RomDataScript.RomPlace.from_dict({"id": TimeRiftMap.WORLD, "category": 0, "name": "时空错乱"})
	for id: int in TimeRiftMap.SITE_NAMES:
		places[id] = RomDataScript.RomPlace.from_dict({"id": id, "category": 1 if id == TimeRiftMap.ROOMS else 5,
			"name": TimeRiftMap.SITE_NAMES[id]})
	for id: int in CaoCaoTomb.NAMES:
		places[id] = RomDataScript.RomPlace.from_dict({"id": id, "category": 2, "name": CaoCaoTomb.NAMES[id]})
	for value in data.glyphs:
		if not glyphs.has(value.unicode): glyphs[value.unicode] = value


func character(id: int):
	return characters[id] if characters.has(id) else null


func _add_supply_item(id: int, item_name: String, price: int) -> void:
	if items.has(id):
		push_error("An item path cannot address extended loot item %d." % id)
		return
	var item = RomDataScript.RomItem.new()
	item.id = id
	item.name = item_name
	item.kind = "consumable"
	item.price = price
	item.display_price = price
	item.offset = -1
	item.original_offset = -1
	items[id] = item


func item(id: int):
	return items[id] if items.has(id) else null


func tactic(id: int):
	return tactics[id] if tactics.has(id) else null


func dialogue(id: int):
	return dialogues[id] if dialogues.has(id) else null


func reference_menu_header(id: int):
	return reference_menu_headers[id].duplicate() if reference_menu_headers.has(id) else null


func get_reference_dialogue_raw(id: int):
	return reference_dialogue_raw[id] if reference_dialogue_raw.has(id) else null


func reference_field_layout(id: int, formatted: String):
	if revised_dialogues.has(id):
		return FieldTextLayoutScript.from_revised(formatted, revised_dialogues[id])
	if not reference_dialogue_raw.has(id):
		return null
	return FieldTextLayoutScript.from_reference(formatted, reference_dialogue_raw[id])


func reference_menu(id: int):
	return reference_menus[id] if reference_menus.has(id) else null


func place(id: int):
	return places[id] if places.has(id) else null


func glyph(unicode: int):
	if reference_glyphs.has(unicode):
		return reference_glyphs[unicode]
	return glyphs[unicode] if glyphs.has(unicode) else null


func try_glyph(unicode: int) -> Array:
	var glyph = self.glyph(unicode)
	return [glyph != null, glyph]


func is_reference_glyph(unicode: int) -> bool:
	return reference_glyphs.has(unicode)


func reference_character(code: int) -> int:
	return reference_characters[code] if reference_characters.has(code) else 65295


func ui(key: String, fallback: String) -> String:
	return ui_strings[key] if ui_strings.has(key) else fallback


func name_table_value(index: int):
	return name_table[index] if name_table.has(index) else null


func apply_translation(translation) -> void:
	if translation == null or translation.schema_version != 1 or translation.logic_rom_sha256 != data.source_sha256 \
			or translation.source_sha256 != "d3b1eaf05069ab82796b66593f7d0b2fe6bf888718fcfa00bf527270d4df9e2e":
		push_error("Translation does not match the explicitly selected reference ROM.")
		return
	translation_sha256 = translation.source_sha256
	reference_font_resource = translation.font_resource
	for row in translation.characters:
		if row.valid and character(row.id) != null:
			character(row.id).name = row.name
	for row in translation.items:
		if row.valid and item(row.id) != null:
			item(row.id).name = row.name
	for row in translation.tactics:
		if row.valid and tactic(row.id) != null:
			tactic(row.id).name = row.name
	for row in translation.dialogues:
		if not row.valid or not row.logic_id_exists:
			continue
		var dialogue = self.dialogue(row.id)
		if dialogue == null:
			continue
		dialogue.text = null if row.text == null else _strip_dialogue_marks(row.text)
		if row.raw != null:
			reference_dialogue_raw[row.id] = row.raw.duplicate()
		if row.reference_callbacks == null:
			continue
		# The selected ROM attaches these story actions to deployed NPC lines.
		var story_callback := 0
		match row.id:
			0x0AB:
				story_callback = 0xA33A  # Ma Yuanyi's challenge
			0x0E4:
				story_callback = 0xA47C  # Cao Cao's departure
			0x0E9:
				story_callback = 0xA497  # Red Hare inquiry
			0x12D:
				story_callback = 0xA449  # Sun Ce's departure
			0x26F:
				story_callback = 0xA0EB  # Liu Bei acknowledges the court notice
			_:
				story_callback = 0
		if story_callback != 0 and row.reference_callbacks.size() == 1 \
				and row.reference_callbacks[0].kind == 0xF9 \
				and row.reference_callbacks[0].address == story_callback:
			var story := RomDataScript.RomCallback.new()
			story.kind = 0xF9
			story.bank = 0x0D
			story.address = story_callback
			story.index = -1 if row.raw == null else row.raw.size() - 3
			dialogue.callbacks = [story]
		# 2AD is the silver-key merchant's follow-up. Only 2AC offers the key.
		if row.id == 0x2AD and row.reference_callbacks.size() == 0:
			dialogue.callbacks = []
		# The fixed ending tail is not a normal NPC routine. The selected ROM
		# carries it on id 0x2F6 as kind 0xF9 with three address bytes ($B469).
		if row.id == 0x2F6:
			for callback in row.reference_callbacks:
				if callback.kind == 0xF9 and callback.address == 0xB469:
					has_reference_ending_tail = true
	for row in translation.menus:
		if row.header == null or row.header.size() != 3:
			continue
		reference_menu_headers[row.id] = row.header.duplicate()
		# Menu22 text contains executable F8/data bytes and is not
		# a valid literal template. Only its bound header is used.
		if (row.id == 0x02 or row.id == 0x1C or row.id == 0x21 or row.id == 0x24
				or row.id == 0x25 or row.id == 0x29 or row.id == 0x2A) \
				and row.valid and row.text != null:
			reference_menus[row.id] = row
	for row in translation.ui_strings:
		ui_strings[row.key] = row.value
	if translation.name_table != null:
		for row in translation.name_table:
			if row.valid and row.id >= 0 and row.id < 256 and not row.name.is_empty():
				name_table[row.id] = row.name
	for glyph in translation.glyphs:
		# Latin digits remain host-ROM owned. They are absent from the
		# reference bitmap set; mixing sources corrupts numeric strings.
		if not (glyph.unicode >= 48 and glyph.unicode <= 57):
			reference_glyphs[glyph.unicode] = glyph
		reference_characters[glyph.rom_code] = glyph.unicode


## quote 组命中 → 原样保留；否则以 head+line 替换（去除句首/整行引号标记）。
static func _get_source_dialogue_marks() -> RegEx:
	if _source_dialogue_marks == null:
		_source_dialogue_marks = RegEx.new()
		var err := _source_dialogue_marks.compile(SOURCE_DIALOGUE_MARKS_PATTERN)
		if err != OK:
			push_error("Failed to compile SourceDialogueMarks pattern.")
			_source_dialogue_marks = null
	return _source_dialogue_marks


static func _strip_dialogue_marks(text: String) -> String:
	if text == "":
		return text
	var regex := _get_source_dialogue_marks()
	if regex == null:
		return text
	var out := ""
	var pos := 0
	while pos < text.length():
		var m := regex.search(text, pos)
		if m == null:
			break
		out += text.substr(pos, m.get_start() - pos)
		if not m.get_string("quote").is_empty():
			out += m.get_string()
		else:
			out += m.get_string("head") + m.get_string("line")
		pos = m.get_end()
	out += text.substr(pos)
	return out


## 原版 $D83E：region → record（$6570[slot] 变体切换）→ tiles → metatiles 两级索引。
func rom_block_at(global_x: int, global_y: int, category: int, map_variant_flags = null, place: int = -1, opened_chest_mask: int = 0) -> int:
	if global_x < 0 or global_x >= 512 or global_y < 0 or global_y >= 1024:
		return 0
	var region: RomDataScript.RomRegion = data.regions[(global_y >> 4) * 32 + (global_x >> 4)]
	var record: RomDataScript.RomMapRecord = data.region_records[region.record]
	# The original $D872-$D87B switches page 0C to 0D according to $6570[slot].
	if region.variant >= 0 and map_variant_flags != null and region.slot < map_variant_flags.size() \
			and map_variant_flags[region.slot] != 0:
		record = data.event_variants[region.variant]
	var local_x := global_x & 15
	var local_y := global_y & 15
	var tile: int = record.tiles[(local_y >> 1) * 8 + (local_x >> 1)]
	var tileset: RomDataScript.RomTileset = data.tilesets[tileset_for_category(category)]
	var block: int = tileset.metatiles[tile * 4 + (local_y & 1) * 2 + (local_x & 1)]
	return resolve_chest(block, place, global_x, global_y, opened_chest_mask)


static func tileset_for_category(category: int) -> int:
	return 0 if category == 0 else (1 if category < 4 else 2)


func block_at(global_x: int, global_y: int, category: int, map_variant_flags = null, place: int = -1, opened_chest_mask: int = 0) -> int:
	if global_x < 0 or global_x >= 512 or global_y < 0 or global_y >= 1024:
		return 0
	if TimeRiftMap.contains(place) or CaoCaoTomb.contains(place):
		var baked := StitchedMap.extra_block(terrain, place, global_x, global_y)
		return resolve_chest(baked, place, global_x, global_y, opened_chest_mask)
	if is_instance_valid(terrain):
		var painted := terrain.edited_block(place, global_x, global_y)
		if painted >= 0:
			return resolve_chest(painted, place, global_x, global_y, opened_chest_mask)
	var raw := rom_block_at(global_x, global_y, category, map_variant_flags)
	return field_block(raw, global_x, global_y, category, map_variant_flags, place, opened_chest_mask)


## 碰撞与地图绘制共用剧情覆盖。绘制已为补景取过原始编号，不必再做一次查表。
func field_block(raw: int, global_x: int, global_y: int, category: int, map_variant_flags,
		place: int, opened_chest_mask: int) -> int:
	# 离屏寻路没有可编辑地图时，仍沿用北门外相同的行走格。
	if place == LuoyangRuins.PLACE and not is_instance_valid(terrain):
		var tile := LuoyangRuins.block_at(Vector2i(global_x, ViewportRules.encoded_tile_y_to_continuous_tile_y(global_y)))
		if tile >= 0:
			return tile
	# 韩忠洞开启时在洞顶接一排山脊。与洞门读取同一剧情变体，通行和画面共用山格。
	if global_y == 97 and global_x >= 295 and global_x <= 297 and category == 0 and place <= 0 \
			and rom_block_at(297, 98, 0, map_variant_flags) == 0x07:
		return 0x09
	# 汜水关内寨的北门与南门同宽。编辑器烘焙与运行时碰撞共用这个开口。
	if place == WorldTransitionRules.SI_SHUI_CAMP and global_y == WorldTransitionRules.CAMP_NORTH_Y and global_x in [387, 388]:
		return 0x90
	return resolve_chest(raw, place, global_x, global_y, opened_chest_mask)


static func resolve_chest(block: int, place: int, global_x: int, global_y: int, opened_chest_mask: int) -> int:
	if place >= 0 and place < 128 and opened_chest_mask != 0:
		return ChestMapRulesScript.resolve_block(block, place, global_x, global_y, opened_chest_mask)
	return block


func behavior_at(global_x: int, global_y: int, category: int, map_variant_flags = null, place: int = -1, opened_chest_mask: int = 0) -> int:
	if global_x < 0 or global_x >= 512 or global_y < 0 or global_y >= 1024:
		return 0x15
	var block := block_at(global_x, global_y, category, map_variant_flags, place, opened_chest_mask)
	var behavior: int = data.tilesets[tileset_for_category(category)].behaviors[block]
	if place == LuoyangRuins.PLACE and behavior == 0x0f:
		return LuoyangRuins.exit_behavior(global_x, global_y)
	if category == 5 and behavior < 0x0e and on_land_bank(place, global_x, global_y, map_variant_flags, block):
		return 0x14
	return behavior


## 地表编号继续用于选图，玩家和漫步 NPC 共用岸壁的阻挡行为。跨区纵坐标要跳过存储填充行。
func on_land_bank(place: int, x: int, y: int, flags, block := -1) -> bool:
	if place != PlaceMap.LOU_SANG_PLACE and place not in WorldVisualRules.ISLAND_TOWNS:
		return false
	if block < 0:
		block = block_at(x, y, 5, flags, place)
	if block in WorldVisualRules.TOWN_CHANNEL:
		return false
	var up := ViewportRules.offset_tile_y(y, -1)
	var down := ViewportRules.offset_tile_y(y, 1)
	var sides := WorldVisualRules.land_bank(place, block,
			block_at(x - 1, y, 5, flags, place), block_at(x + 1, y, 5, flags, place),
			block_at(x, up, 5, flags, place), block_at(x, down, 5, flags, place),
			block_at(x - 1, down, 5, flags, place), block_at(x + 1, down, 5, flags, place))
	return WorldVisualRules.exposed_bank(place, block, sides)


func terrain_behavior_at(global_x: int, global_y: int, category: int, map_variant_flags = null, place: int = -1, opened_chest_mask: int = 0) -> int:
	return behavior_at(global_x, global_y, category, map_variant_flags, place, opened_chest_mask)
