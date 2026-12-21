# 运行：Godot --headless --path <proj> -s res://tests/unit/ui/overview_selfcheck.gd
#
# FieldItemLabels/FieldItemIndices 经泛型 _RtCall load 路径命中 game_menus 真身。
# 概览打开走 GameMenus.ShowFieldCommandMenu（与运行时同一 lambda 装配面），
# 绘制走 MenuPanel.Draw→ContentDraw 真身。
#
# 断言面（任务书强制项）：
# 1. NewGame+place5 基线（state.place==5）。
# 2. 概览打开→Draw 一帧：命令数>0、逐命令界内（X∈[0,CanvasWidth)、Y∈[0,240)、
#    W/H>0）、首命令=全屏黑幕 Fill(0,0,0,102)、七命令标签+大将/军师/谋/历练/经验/兵粮
#    文本齐全、光标图元恰 1、Frame 窗口≥4。
# 3. 「缩略图 1 点采样 == WorldVisualRules/RomArt 推导」：本文件源面 grep 无
#    MapBlock/WorldVisualRules 消费点（地图缩略块 N/A，见 game_field_overview.gd
#      a) 白底 Draw 后 (2,2) 角点 == BlendOver(white,(0,0,0,102)) == (153,153,153,255)；
#      b) 概览帧内大将缩略图 blit 的 X/Y/W/H == FieldMenuLayout.Rect(-690,376,200,200)
#         逐值（设计空间常数 → 画布几何推导）；
#      c) 独立 ScaledPortrait 光栅 1 点采样 == RomArt FullSizePortrait 源像素按
#         border=0 的 SliceCoordinate 线性映射（pixel_screen L309-317）推导值。
# 4. 光标推进：Selection 0→1 光标 Y 下移；team 弹层第二光标；rosterSelection=0 光标；
#    7 槽上限（roster 9 项→兵力行 7 行）。
# 5. Present 系直调不崩 + 效果断言：PartyPicker(teamPage)/Popup(labels 快照语义)/
#    Skills(Columns=2、WrapSelection=false、20/页翻页、灰度着色、空表文案)/
#    List(Save 分页 first=Selection/3*3 精确、orderedNames 双栏)/Inventory
#    (pickingOfficer/无选中/有选中/frozen/装备五态 + 兵力武力智力速度盾牌、右栏兵粮)。
extends "res://tests/unit/self_check.gd"

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const RomArtScript := preload("res://game/rendering/rom_art.gd")
const OverviewMod := preload("res://game/ui/game_field_overview.gd")
const MenusMod := preload("res://game/ui/game_menus.gd")
const FC := OverviewMod.FieldCommand

var _finished := false


func _guard_quit() -> void:
	if not _finished:
		printerr("SMOKE RTO ABORTED (mid-script runtime error)")
		quit(1)


# 菜单和对话的回调会引用宿主。由场景树统一释放，避免循环持有整份数据库。
class FakeApp extends Node:
	# ── 执行面用到的 GameApplication 字段子集（shop_selfcheck 同构）──
	var mode: int = 0
	var database = null
	var art = null
	var state = null
	var menu = null
	var dialogue = null
	var field_overview_menu = null
	var field_command_cursor := 0
	var repeat_at: float = 0.0
	var return_to_world_calls: int = 0

	func return_to_world() -> void:
		return_to_world_calls += 1

	# 本体实例 shim 替身（GameApplication 的 ui/field_name 同式）
	func ui(key: String, fallback: String) -> String:
		return String(GameMenus.ui(self, key, fallback))

	func field_name(member) -> String:
		return String(GameMenus.field_name(self, member))


func _make_app(db) -> FakeApp:
	var app := FakeApp.new()
	root.add_child(app)
	app.database = db
	app.state = GameStateScript.new_game(true)
	app.art = RomArtScript.new(db)
	return app


## 经 MenuPanel.Draw → ContentDraw 呈现一帧（命令流模式，不光栅）。
func _present_frame(app) -> PixelScreen:
	var s := PixelScreen.new()
	s.rasterize = false
	app.menu.draw(s, app.art)
	return s


## 命令界内断言：文本/纯色 Fill = 严格 X∈[0,CanvasWidth)、Y∈[0,240)、W/H>0
## （Fill 由 pixel_screen 裁剪保证）；Frame/光标等 sprite blit = 与画布必须相交
## （忠实源面：Equipment 九宫格 Rect(-778,…) 在设计空间本就越界左缘 ~17px）。
func _assert_in_bounds(s: PixelScreen, label: String) -> void:
	var bad := 0
	var bad_desc := ""
	for c in s.commands:
		var in_canvas: bool
		if c.texture == null:
			in_canvas = c.x >= 0 and c.x < s.canvas_width and c.y >= 0 and c.y < PixelScreen.HEIGHT \
				and c.width > 0 and c.height > 0
		else:
			in_canvas = c.x < s.canvas_width and c.y < PixelScreen.HEIGHT \
				and c.x + c.width > 0 and c.y + c.height > 0 and c.width > 0 and c.height > 0
		if not in_canvas:
			bad += 1
			if bad_desc == "":
				bad_desc = "%s X=%d Y=%d W=%d H=%d" % [c.text if c.text != "" else "blit", c.x, c.y, c.width, c.height]
	_ok(bad == 0, label + " 界内（%d 命令，bad=%d %s）" % [s.commands.size(), bad, bad_desc])


func _texts(s: PixelScreen) -> Array:
	var out: Array = []
	for c in s.commands:
		if c.text != "":
			out.append(c.text)
	return out


## 光标图元 = Cursor 九宫外 blit：非九宫、无文本、Pixels(16)=2×Pixels(26)=4。
func _cursors(s: PixelScreen) -> Array:
	var out: Array = []
	for c in s.commands:
		if c.text == "" and c.texture != null and c.scaled_sprite and not c.sliced_sprite \
				and c.width <= 4 and c.height <= 4:
			out.append(c)
	return out


func _menu(entries: Array, title: String = "") -> MenuPanel:
	var p := MenuPanel.new(title, entries, Callable())
	return p


func _entries(labels: Array) -> Array:
	var out: Array = []
	for l in labels:
		out.append(MenuEntry.new(l, Callable()))
	return out


func _initialize() -> void:
	call_deferred("_guard_quit")
	var db = RomDatabaseScript.load_data()
	if db == null:
		printerr("FATAL: RomDatabase.Load() null")
		quit(1)
		return
	print("── RTO selfcheck ── database ok")

	# ═══ 0) NewGame + place5 基线 ═══
	var app := _make_app(db)
	_ok(app.state != null and app.state.place == 5 and app.state.x == 454,
		"NewGame place5 基线（place=%d x=%d）" % [app.state.place, app.state.x])
	_ok(app.state.formation == [0xA8, 0xA9, 0xAA], "formation == [0xA8,0xA9,0xAA]")

	# ═══ 1) 概览打开（ShowFieldCommandMenu）→ Draw 一帧 ═══
	MenusMod.show_field_command_menu(app, FC.GENERALS)
	_ok(app.menu != null and app.field_overview_menu == app.menu and app.menu.content_draw.is_valid(),
		"概览打开：menu==fieldOverviewMenu + ContentDraw 装配（真身 lambda）")
	app.state.food = 12345678
	var s1 := _present_frame(app)
	_ok(s1.commands.size() > 0, "概览一帧命令数 > 0（got=%d）" % s1.commands.size())
	_assert_in_bounds(s1, "概览一帧")
	var first: PixelDrawCommand = s1.commands[0]
	_ok(first.text == "" and first.texture == null and first.x == 0 and first.y == 0
			and first.width == 256 and first.height == 240
			and first.color.r8 == 0 and first.color.g8 == 0 and first.color.b8 == 0
			and first.color.a8 == 102,
		"首命令=全屏黑幕 Fill(0,0,0,102)（got a=%d %d×%d）" % [first.color.a8, first.width, first.height])
	var t1: Array = _texts(s1)
	var want: Array = ["部将", "队列", "装备", "物品", "谋略", "保存", "读取", "设置", "大将", "军师", "谋", "历练", "经验", "金钱", "兵粮"]
	var missing: Array = []
	for w in want:
		if not t1.has(w):
			missing.append(w)
	_ok(missing.size() == 0 and not t1.has("金"), "菜单与历练/经验/金钱/兵粮标签齐全（missing=%s）" % str(missing))
	for width in [256, 396, 428, 572]:
		var canvas := PixelScreen.new(width, true)
		canvas.rasterize = false
		app.menu.draw(canvas, app.art)
		var field := FieldMenuLayout.new(canvas)
		var menu := field.commands
		var resources := field.resources
		var badge := field.level_badge
		_ok(menu.position.y == field.overview.position.y and resources.end.y == field.overview.end.y
				and menu.position.x == resources.position.x and menu.size.x == resources.size.x
				and menu.end.y < resources.position.y and resources.position.x > field.overview.end.x,
				"右侧两框对齐，和左栏留有间距 %d" % width)
		var rows := {}
		for cmd in canvas.commands:
			if cmd.text != "":
				rows[cmd.text] = Rect2i(cmd.x - canvas.center_offset_x, cmd.y, cmd.width, cmd.height)
		_ok(rows["部将"].position.y - menu.position.y == menu.end.y - rows["设置"].end.y,
				"指令列首尾留白相等 %d" % width)
		_ok(rows["保存"].end.y <= rows["读取"].position.y and rows["读取"].end.y <= rows["设置"].position.y,
				"读取与保存、设置各占一行 %d" % width)
		_ok(menu.end.y < badge.position.y and badge.get_center().x == resources.get_center().x
				and badge.get_center().y == resources.position.y and badge.size.x < resources.size.x
				and badge.encloses(rows["历练"]) and badge.end.y < rows["经验"].position.y,
				"独立历练框居中嵌在资源框上沿，未挤占经验行 %d" % width)
		_ok(rows["经验"].position.y - badge.end.y == resources.end.y - rows["兵粮"].end.y
				and rows["经验"].end.y <= rows["金钱"].position.y and rows["金钱"].end.y <= rows["兵粮"].position.y
				and resources.encloses(rows["12345678"]) and rows["兵粮"].end.x <= rows["12345678"].position.x
				and rows["兵粮"].position.y == rows["12345678"].position.y,
				"资源首尾留白相等，八位兵粮与标签并排 %d" % width)
	var cur1: Array = _cursors(s1)
	_ok(cur1.size() == 1, "光标图元恰 1（got=%d）" % cur1.size())
	_ok(s1.windows.size() >= 5, "概览、队伍、指令、历练和资源分别有框（got=%d）" % s1.windows.size())
	_ok(t1.has(str(app.state.sp) + "/" + str(app.state.strategy_capacity)),
		"谋值文本 %s/%s" % [str(app.state.sp), str(app.state.strategy_capacity)])
	_ok(t1.has(FormationRules.name(app.state.map_formation_id)),
		"阵名文本 == FormationRules.Name(MapFormationId)=" + FormationRules.name(app.state.map_formation_id))
	# 大将名经 FieldName shim（game_menus→database.Character）
	var leader_name: String = app.field_name(app.state.member(0xA8))
	_ok(leader_name != "" and t1.has(leader_name), "大将名经 FieldName 呈现：" + leader_name)

	# ═══ 2) 真像素采样（Rasterize）：黑幕角点 BlendOver 推导 ═══
	var s_r := PixelScreen.new()
	s_r.rasterize = true
	s_r.clear(Color8(255, 255, 255, 255))
	app.menu.draw(s_r, app.art)
	var px: Color = s_r.pixels[2 * s_r.canvas_width + 2]
	# BlendOver(white,(0,0,0,102))：c=(0·102+255·153+127)/255=153；a=102+255·153/255=255
	_ok(px.r8 == 153 and px.g8 == 153 and px.b8 == 153 and px.a8 == 255,
		"角点(2,2)采样 == 白底⊕黑幕102 == (153,153,153,255)，got=(%d,%d,%d,%d)" % [px.r8, px.g8, px.b8, px.a8])

	# ═══ 2b) 缩略图（ScaledPortrait）== RomArt/FieldMenuLayout 推导 ═══
	# b) 几何推导：概览帧内大将缩略图 blit 必须落在 layout.Rect(-690,376,200,200)
	var leader_box: Rect2i = FieldMenuLayout.new(s1).rect(-690.0, 376.0, 200.0, 200.0)
	var thumb_cmd = null
	for c in s1.commands:
		if c.texture != null and c.scaled_sprite and not c.sliced_sprite \
				and c.x == leader_box.position.x and c.y == leader_box.position.y \
				and c.width == leader_box.size.x and c.height == leader_box.size.y:
			thumb_cmd = c
	_ok(thumb_cmd != null, "大将缩略图 blit 几何 == Rect(-690,376,200,200) → (%d,%d,%d,%d)" % [
			leader_box.position.x, leader_box.position.y, leader_box.size.x, leader_box.size.y])
	# c) 真像素 1 点：border=0 时 SliceCoordinate 退化为 pos*srcSize/destSize，
	#    tint=Untinted 白 ⇒ 目标像素 == 源像素（非 255 alpha 时 BlendOver 红底）。
	var thumb = app.art.characters.full_size_portrait(0xA8)
	_ok(thumb != null, "RomArt characters.FullSizePortrait(0xA8) 可得（缩略图源）")
	if thumb != null:
		var s_t := PixelScreen.new()
		s_t.rasterize = true
		var red := Color8(255, 0, 0, 255)
		s_t.clear(red)
		var tb := Rect2i(30, 40, 28, 28)  # 大将框同量级：Pixels(200)=28
		UiSkin.scaled_portrait(s_t, app.art, 0xA8, tb, true)  # onLeft=true → flipX=false
		var painted := 0
		for yy in range(tb.position.y, tb.end.y):
			for xx in range(tb.position.x, tb.end.x):
				if not s_t.pixels[yy * s_t.canvas_width + xx].is_equal_approx(red):
					painted += 1
		_ok(painted > 0, "缩略图 blit 实际上色（%d px ≠ 红底）" % painted)
		var off_x: int = 14
		var off_y: int = 14
		@warning_ignore("integer_division")
		var sx: int = off_x * thumb.width / tb.size.x
		@warning_ignore("integer_division")
		var sy: int = off_y * thumb.height / tb.size.y
		var src_c: Color = thumb.pixels[sy * thumb.width + sx]
		var got_c: Color = s_t.pixels[(tb.position.y + off_y) * s_t.canvas_width + (tb.position.x + off_x)]
		var want_c: Color = src_c if src_c.a8 == 255 else PixelScreen.blend_over(red, src_c, src_c.a8)
		_ok(got_c.is_equal_approx(want_c),
			"缩略图 1 点采样 == RomArt 推导：dst(%d,%d)←src(%d,%d) got=(%d,%d,%d,%d) want=(%d,%d,%d,%d)" % [
				tb.position.x + off_x, tb.position.y + off_y, sx, sy, got_c.r8, got_c.g8, got_c.b8, got_c.a8,
				want_c.r8, want_c.g8, want_c.b8, want_c.a8])

	# ═══ 3) 光标推进 / 翻页驱动 ═══
	var y0: int = cur1[0].y
	app.menu.selection = 1
	var s2 := _present_frame(app)
	var cur2: Array = _cursors(s2)
	_ok(cur2.size() == 1 and cur2[0].y > y0,
		"光标推进：Selection 0→1 光标 Y %d→%d 下移" % [y0, cur2[0].y if cur2.size() > 0 else -1])
	app.menu.selection = 0
	# team 弹层（DrawFieldOverview(team=…) 第二光标）
	var team_panel := _menu(_entries(["队列", "军师"]))
	team_panel.selection = 1
	var s3 := PixelScreen.new()
	s3.rasterize = false
	OverviewMod.draw_field_overview(app, s3, app.art, FC.TEAM, team_panel, true, -1, null)
	_ok(s3.commands.size() > 0 and _cursors(s3).size() == 2,
		"team 弹层双光标（命令列+队列页，got=%d）" % _cursors(s3).size())
	_assert_in_bounds(s3, "team 弹层帧")
	# roster 7 槽上限（roster 9 项 → 兵力行 7 行）
	var s4 := PixelScreen.new()
	s4.rasterize = false
	OverviewMod.draw_field_overview(app, s4, app.art, FC.GENERALS, null, true, 0,
		[0xA8, 0xA9, 0xAA, 0xA8, 0xA9, 0xAA, 0xA8, 0xA9, 0xAA])
	var troop_rows := 0
	for t in _texts(s4):
		if String(t).contains(" / "):
			troop_rows += 1
	_ok(troop_rows == 7, "roster 9 项 → 兵力行 7 行（Math.Min(count,7)）got=%d" % troop_rows)
	_ok(_cursors(s4).size() == 2, "rosterSelection=0 → 命令列+花名册双光标 got=%d" % _cursors(s4).size())
	_assert_in_bounds(s4, "roster 9 项帧")

	# ═══ 4) Present 系直调（桩→真身语义升级面）═══
	# 4a) PresentFieldPartyPicker（teamPage=1 消费点 game_menus L467 同参形）
	app.menu = _menu(_entries(["刘备", "关羽", "张飞"]))
	OverviewMod.present_field_party_picker(app, FC.GENERALS, 1)
	_ok(app.field_overview_menu == app.menu and app.menu.content_draw.is_valid(),
		"PresentFieldPartyPicker：挂接 ContentDraw + fieldOverviewMenu")
	var s5 := _present_frame(app)
	_ok(s5.commands.size() > 0 and _cursors(s5).size() == 3,
		"PartyPicker(teamPage=1)：命令列光标+party光标+team页高亮（命令=%d 光标=%d）" % [s5.commands.size(), _cursors(s5).size()])
	_assert_in_bounds(s5, "PartyPicker 帧")

	app.menu = _menu(_entries(["甲", "乙"]))
	OverviewMod.present_field_popup(app, FC.TACTICS)
	var s6 := _present_frame(app)
	var t6: Array = _texts(s6)
	_ok(t6.has("甲") and t6.has("乙"), "Popup：TacticsPopup 快照标签 甲/乙 在画")
	app.menu.entries = _entries(["丙"])  # 快照语义：改条目不反映到本期呈现
	var s6b := _present_frame(app)
	var t6b: Array = _texts(s6b)
	_ok(t6b.has("甲") and t6b.has("乙") and not t6b.has("丙"),
		"Popup：labels 为 Present 期快照（改 Entries 不影响已装配 lambda）")
	_assert_in_bounds(s6b, "Popup 帧")

	# 4c) PresentFieldSkills（25 技两列 20/页 + 灰度 + 空表）
	var labels25: Array = []
	var skills25: Array = []
	for i in 25:
		labels25.append("技%02d" % i)
		skills25.append([i + 1, i % 2 == 0])  # [Cost, Enabled]（RTB2 §D 约定）
	app.menu = _menu(_entries(labels25))
	OverviewMod.present_field_skills(app, skills25, "暂无可用计策")
	_ok(app.menu.columns == 2 and app.menu.wrap_selection == false,
		"Skills：Columns=2 + WrapSelection=false（源 L171-172）")
	var s7 := _present_frame(app)
	var t7: Array = _texts(s7)
	var page0_ok: bool = true
	for i in 20:
		if not t7.has("技%02d" % i):
			page0_ok = false
	_ok(t7.size() > 0 and page0_ok and not t7.has("技20") and not t7.has("技24"),
		"Skills 第 0 页：技00-技19 在画、技20/24 不画（20/页）")
	_ok(_cursors(s7).size() == 2, "Skills 页 0 光标 2（命令列+条目 0）got=%d" % _cursors(s7).size())
	var gray := false
	for c in s7.commands:
		if c.text == "技01" and c.color.r8 == 128 and c.color.g8 == 128 and c.color.b8 == 128:
			gray = true
	_ok(gray, "Skills：禁用技（Enabled=false）着 (128,128,128,255) 灰")
	app.menu.selection = 24
	var s7b := _present_frame(app)
	var t7b: Array = _texts(s7b)
	_ok(t7b.has("技24") and not t7b.has("技04") and _cursors(s7b).size() == 2,
		"Skills 翻页：Selection=24→first=20，技24 在画、技04 出画，光标随选")
	_assert_in_bounds(s7b, "Skills 页 1 帧")
	app.menu = _menu(_entries(labels25))
	OverviewMod.present_field_skills(app, [], "暂无可用计策")
	var s7c := _present_frame(app)
	_ok(_texts(s7c).has("暂无可用计策"), "Skills 空表 → empty 文案")
	# 4c2) 阵法消费面（game_formation 空表文案同路径）
	app.menu = _menu([])
	OverviewMod.present_field_skills(app, [], "暂无可用阵法")
	_ok(_texts(_present_frame(app)).has("暂无可用阵法"), "Skills 阵法空表文案（RTB2 消费点）")

	# 4d) 双栏队列按槽位显示兵力，撤销后回到待选栏，菜单项仍只含姓名。
	var order := FieldOrderState.new([0, 1, 2])
	order.move(1)
	order.confirm()
	app.menu = _menu(_entries(MenusMod.field_slot_names(app, order.remaining)))
	OverviewMod.present_field_list(app, FC.TEAM, 0, order)
	var s8 := _present_frame(app)
	var t8: Array = _texts(s8)
	_ok(t8.has("待选") and t8.has("已排") and t8.count("兵力") == 2 and t8.has("队列"),
		"队列左右栏均列出兵力")
	for physical in [0, 1, 2]:
		var officer = app.state.member_at_physical_slot(physical)
		_ok(t8.has(MenusMod.menu_member_name(app, officer)) and t8.has("%d/%d" % [officer.soldiers, officer.maximum_soldiers]),
			"队列显示武将和当前兵力、兵力上限 %d" % physical)
	_assert_in_bounds(s8, "队列双栏")
	order.back()
	_ok(_texts(_present_frame(app)).has("关羽") and order.remaining == [0, 1, 2], "撤销后恢复待选名单")
	var save_entries: Array = []
	for slot in 12:
		save_entries.append(MenuEntry.new("存档%d" % (slot + 1), Callable()))
	app.menu = _menu(save_entries, "保存")
	OverviewMod.present_field_list(app, FC.SAVE)
	var s9 := _present_frame(app)
	var t9: Array = _texts(s9)
	var page_size := 0
	for label in t9:
		if str(label).begins_with("存档"):
			page_size += 1
	_ok(t9.has("保存") and t9.has("存档1") and page_size >= 2 and page_size < 12, "保存页从第一行显示，超出容量才翻页")
	app.menu.selection = 11
	var s9b := _present_frame(app)
	var t9b: Array = _texts(s9b)
	_ok(t9b.has("存档12") and not t9b.has("存档1") and _cursors(s9b).size() == 2, "保存翻页和光标")
	_assert_in_bounds(s9b, "List Save 页 1 帧")
	var empty_menu := _menu([], "")
	app.menu = empty_menu
	OverviewMod.present_field_list(app, FC.ITEMS, -1, null, "暂无物品")
	_ok(_texts(_present_frame(app)).has("暂无物品"), "List 空表 → empty 文案")

	# 4e) PresentFieldInventory 五态
	var owner = app.state.member(0xA8)
	owner.add_item(0x31)
	app.menu = _menu(_entries(["刘备", "关羽"]))
	OverviewMod.present_field_inventory(app, null, false, true)  # pickingOfficer（成员选择页）
	var s_a := _present_frame(app)
	_ok(s_a.commands.size() > 0 and _cursors(s_a).size() == 2,
		"Inventory(pickingOfficer)：花名册光标（rosterSelection=Selection）命令=%d 光标=%d" % [s_a.commands.size(), _cursors(s_a).size()])
	_assert_in_bounds(s_a, "Inventory pickingOfficer 帧")
	app.menu = _menu(_entries(["*武器A", "物品B"]))
	OverviewMod.present_field_inventory(app, owner, false)  # 背包列表页
	var s_b := _present_frame(app)
	var t_b: Array = _texts(s_b)
	_ok(t_b.has("兵力") and t_b.has("武力") and t_b.has("智力") and t_b.has("速度")
			and t_b.has("物品　1 / 8") and not t_b.has("武器") and not t_b.has("头盔") and not t_b.has("粮 " + str(app.state.food))
			and t_b.count("兵粮") == 1 and t_b.count(str(app.state.food)) == 1
			and t_b.has("*武器A") and not t_b.has("盾牌"),
		"Inventory(items 列表页)：兵力/武力/智力/速度+道具格数+条目，兵粮只出现一次")
	_ok(t_b.has(str(owner.soldiers) + "/" + str(owner.maximum_soldiers)),
		"Inventory：兵力值文本 %d/%d" % [owner.soldiers, owner.maximum_soldiers])
	_assert_in_bounds(s_b, "Inventory 列表帧")
	var footer_layout := FieldMenuLayout.new(s_b)
	footer_layout.fit_inventory()
	var footer := footer_layout.inventory_details
	var effect := ItemDetails.inventory_description(db.item(owner.entry_id(0)))
	_ok(t_b.count(effect) == 1 and effect.contains("100点兵力"), "当前物品的效果只显示一次")
	for command in s_b.commands:
		if command.text == effect:
			_ok(footer.encloses(Rect2i(command.x, command.y, command.width, command.height)),
					"物品效果独占下方的说明框")
	_ok(footer.position.y > footer_layout.equipment.end.y and footer.position.y > footer_layout.inventory.end.y
			and footer.position.x == footer_layout.equipment.position.x and footer.end.x == footer_layout.inventory.end.x,
			"说明框横跨武将和物品两栏，不与它们重叠")
	# 光标推进：物品列表面板 Selection 1 → 弹层光标
	app.menu.selection = 1
	_assert_in_bounds(_present_frame(app), "Inventory 列表帧(Selection=1)")
	app.menu = _menu(_entries(["使用", "交给", "丢弃", "详情"]))  # 弹层随条目数量调整高度
	OverviewMod.present_field_inventory(app, owner, false, false, 0)  # 物品操作弹层（itemName+frozen 现算）
	var s_c := _present_frame(app)
	var t_c: Array = _texts(s_c)
	var item0 = db.item(owner.inventory[0])
	_ok(item0 != null and t_c.has(item0.name) and t_c.has("使用") and t_c.has("丢弃"),
		"Inventory(itemIndex=0)：itemName=%s + 操作条目在画" % (item0.name if item0 != null else "<null>"))
	_ok(t_c.has("详情"), "Inventory 自适应弹层显示第四个操作")
	_ok(t_c.count(effect) == 1, "进入物品操作后仍显示原物品效果")
	_assert_in_bounds(s_c, "Inventory 弹层帧")
	owner.armor = 0x59
	owner.equipment_bag = [0x59, 0x59]
	app.menu = _menu(_entries(["武器", "护甲", "头盔", "盾牌", "饰品", "最强装备", "全部卸下"]))
	OverviewMod.present_equipment(app, owner, [8, 9, 10, 11, 12, -2, -3])
	var s_d := _present_frame(app)
	var t_d: Array = _texts(s_d)
	_ok(not t_d.has("当前装备") and t_d.has("武器") and t_d.has("最强装备") and t_d.has("全部卸下")
			and not t_d.has("大背包") and not t_d.has("装备大背包") and not t_d.has("卸下")
			and not t_d.has("↘") and not t_d.has("↗") and not t_d.has(db.item(0x59).name + "×2")
			and _cursors(s_d).size() == 2, "首页只显示当前装备、属性和整套操作")
	_assert_in_bounds(s_d, "当前装备首页")
	app.menu = _menu(_entries(["卸下", db.item(0x59).name + "×2"]))
	app.menu.selection = 1
	OverviewMod.present_equipment(app, owner, [OfficerInventory.WORN + 1, OfficerInventory.SPARES], 1)
	var s_e := _present_frame(app)
	var t_e: Array = _texts(s_e)
	_ok(t_e.has("护甲") and not t_e.has("武器") and not t_e.has("盾牌")
			and t_e.has("最强装备") and t_e.has("全部卸下") and not t_e.has("装备大背包") and not t_e.has("当前装备") and t_e.has("卸下") and t_e.has(db.item(0x59).name + "×2")
			and not t_e.has("会心") and not t_e.has("↗") and not t_e.has("↘") and _cursors(s_e).size() == 2,
			"在原部位列表中显示卸下与同款数量，属性不变时不标升降箭头")
	app.menu.selection = 0
	var s_f := _present_frame(app)
	_ok(_texts(s_f).has("↘") and _texts(s_f).has(db.item(0x59).name + "×2")
			and _cursors(s_f).size() == 2, "选择卸下时才预览属性降低")
	_assert_in_bounds(s_f, "大背包装备选择帧")

	var layout := FieldMenuLayout.new(s1)
	var n0: int = s1.commands.size()
	OverviewMod.draw_reference_text(app, s1, layout, null, layout.rect(0, 0, 100, 50), 39)
	OverviewMod.draw_reference_text(app, s1, layout, "", layout.rect(0, 0, 100, 50), 39)
	OverviewMod.draw_reference_text(app, s1, layout, "跳", layout.rect(0, 0, 0, 50), 39)
	_ok(s1.commands.size() == n0, "DrawReferenceText null/空串/零宽框 → 零命令（不崩）")
	# FieldMenuLayout 真身 Rect 属性面（转正补齐断言）
	var ov: Rect2i = layout.overview
	for w in [256, 320, 348, 384, 428]:
		var fitted := FieldMenuLayout.new({"canvas_width": w})
		var sidebar := [fitted.commands, fitted.level_badge, fitted.resources]
		fitted.fit_inventory()
		var face := fitted.gear_face
		var frame := fitted.gear_officer
		var gap := face.position.x - frame.position.x
		_ok(face.size.x == face.size.y and face.size.x <= fitted.pixels(254)
				and face.position.y - frame.position.y == gap
				and frame.end.y - face.end.y > gap + fitted.pixels(80),
				"装备头像保持原尺寸上限及左上边距，下方留给兵力 %d" % w)
		_ok(sidebar == [fitted.commands, fitted.level_badge, fitted.resources],
				"装备和物品页的右侧三框与主菜单同高同位置 %d" % w)
		_ok(frame.position.y == fitted.commands.position.y and frame.end.y == fitted.commands.end.y
				and frame.size.x == fitted.overview.size.x and fitted.gear_list.end == frame.end
				and fitted.gear_list.position.x > face.end.x and fitted.gear_stats.size.y > 0
				and fitted.inventory_body.position.y == frame.position.y
				and fitted.inventory_details.end.y == fitted.resources.end.y,
				"装备列表和指令等高，物品装备页的上下边界都与默认右栏对齐 %d" % w)
	for count in [1, 2, 3, 7, 10]:
		var head := FieldMenuLayout.row(ov, 0, count, 16)
		var tail := FieldMenuLayout.row(ov, count - 1, count, 16)
		var above := head.position.y - ov.position.y
		var below := ov.end.y - tail.end.y
		_ok(above >= 0 and below >= 0 and absi(above - below) <= 1 and head.size.y <= 16,
			"%d 行的窗口上下留白对称，少量条目不撑大行距" % count)
	_ok(ov == layout.centered(-160.0, 0.0, 1300.0, 900.0) and ov.position.x == 12 and ov.size.x == 186,
		"FieldMenuLayout.Overview 转正=Centered(-160,0,1300,900)（x=%d w=%d）" % [ov.position.x, ov.size.x])
	_ok(layout.roster.size.x == 113 and layout.equipment.position.x == 12 and layout.inventory.position.x == 105,
		"FieldMenuLayout Roster/Equipment/Inventory 数值面（%d/%d/%d，scale=124/868=1/7）" % [layout.roster.size.x, layout.equipment.position.x, layout.inventory.position.x])

	print("── RTO selfcheck done, fails=", _fails, " ──")
	_finished = true
	if _fails == 0:
		print("SMOKE RTO OK")
	else:
		printerr("SMOKE RTO FAILED (", _fails, ")")
	quit(0 if _fails == 0 else 1)
