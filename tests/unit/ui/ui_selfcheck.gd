# BlitUiSprite/字体接线/HpBar 裁剪重染/光标转置）、UguiQuadClip（裁剪几何手推
# 断言）、UguiCanvasLayout（数据壳 IsConfigured）。
# 运行：Godot --headless --path <proj> -s res://tests/unit/ui/ui_selfcheck.gd
# （-s 模式 PNG/OTF load 依赖 lead 已跑过一次 --import 的 .godot/imported 缓存；
extends SceneTree

var failures := 0

func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		push_error("FAIL: " + label)


func _make_entries(count: int) -> Array:
	var entries: Array = []
	for i in count:
		entries.append(MenuEntry.new("条目%d" % (i + 1), Callable()))
	return entries


## 所有命令矩形须落在画布内（本批面板全部整幅绘制，无越界源矩形）。
func _all_commands_in_canvas(screen: PixelScreen, label: String) -> void:
	var bad := ""
	for c in screen.commands:
		if c.x < 0 or c.y < 0 or c.x + c.width > screen.canvas_width or c.y + c.height > PixelScreen.HEIGHT:
			bad = str(c)
			break
	_check(bad == "" and not screen.commands.is_empty(), label + "（commands=%d%s）" % [
		screen.commands.size(), "" if bad == "" else " 首个越界: " + bad])


func _count_text_with_font(screen: PixelScreen, font_size: int) -> Array:
	var total := 0
	var with_font := 0
	for c in screen.commands:
		if c.text != "" and c.font_size == font_size:
			total += 1
			if c.text_font != null:
				with_font += 1
	return [total, with_font]


func _initialize() -> void:
	print("== PVU: UI 面板/图元装配层冒烟 ==")
	var t0 := Time.get_ticks_msec()
	var db = RomDatabase.load_data()
	_check(db != null, "RomDatabase.Load()")
	if db == null:
		print("SMOKE PVU FAILED failures=1 (数据库加载失败)")
		quit(1)
		return
	SongUiFont.database = db
	var art := RomArt.new(db)

	# ---- 1. MenuEntry + MenuPanel 默认布局（Box + art.Text + Focus + Cursor）----
	var panel := MenuPanel.new("军中议事", _make_entries(12), Callable())
	var s1 := PixelScreen.new()
	panel.draw(s1, art)
	_all_commands_in_canvas(s1, "默认布局命令流 >0 且全在画布内")
	_check(s1.windows.size() > 0, "默认布局 WindowBackdrop 入 windows 表")
	var pager := ""
	# art.Text 逐字入列 DrawText（rom_art.gd L310-322）→ 角标拼字回原文。
	for c in s1.commands:
		if c.text != "" and c.y == panel.y + panel.height - 18 and c.x >= panel.x + panel.width - 68:
			pager += c.text
	_check(pager == "1/12", "页数角标 1/12（12 条目 > VisibleRows=9，逐字命令拼接）")

	# ---- 2. SourceMenu 布局（UiSkin.Frame + ChoiceRow + RightCursor）----
	var arrow_source := UiSkin.CURSOR.get_image().get_data()
	var panel2 := MenuPanel.new("源菜单", _make_entries(3), Callable())
	panel2.source_menu = true
	var s2 := PixelScreen.new()
	panel2.draw(s2, art)
	_all_commands_in_canvas(s2, "SourceMenu 命令流 >0 且全在画布内")
	_check(s2.windows.size() > 0, "UiSkin.Frame(window:true) 入 windows 表")
	var board_hits := 0
	var flipped_cursor := false
	for c in s2.commands:
		if c.texture != null and c.scaled_sprite:
			board_hits += 1
			if c.flip_x == false and c.texture == UiSkin.BOARD and c.border == 11:
				flipped_cursor = true  # Board border=11 → ppu=100·11/6≈183.33
	_check(board_hits == 2, "Board 框 + 选中行光标 BlitUiSprite == 2（ChoiceRow 仅 selected 行出光标）")
	_check(flipped_cursor, "Board 九宫格边距 11")
	_check(UiSkin.FONT != null, "宋体子集已加载（UiSkin.FONT）")
	# ChoiceRow 字号 10 的 Text 命令必须带 Font（SongUiFont.Database 注入后由
	var pair: Array = _count_text_with_font(s2, 10)
	_check(pair[0] > 0 and pair[0] == pair[1],
		"UiSkin.Text(字号10) Text 命令 %d 条全部 Font 非 null" % pair[0])
	_check(s2.commands.size() > 0 and UiSkin.right_cursor is Texture2D,
		"RightCursor 转置图集已生成（TransposeCursor）")

	# ---- 3. UiSkin.Text 独立帧：唯一 Text 命令 Font 非 null ----
	var s3 := PixelScreen.new()
	UiSkin.text(s3, "测试文本", 10, 10, 120, 16, 12)
	var solo: Array = _count_text_with_font(s3, 12)
	_check(solo[0] == 1 and solo[1] == 1, "UiSkin.Text 独立命令 TextFont 非 null")

	# ---- 4. MenuPanel 导航/光标节拍 ----
	_check(panel2.visible_selection == panel2.selection, "SourceMenu T=0 光标可见（(0&16)==0）")
	panel2.tick_source_cursor(1.0 / 30.0)  # min(0.25,0.0333)*60=2
	panel2.tick_source_cursor(0.5)         # min(0.25,0.5)=0.25*60=15
	_check(panel2.source_cursor_ticks == 17, "TickSourceCursor 2+15=17（clamp+截断节拍）")
	panel2.tick_source_cursor(1.0 / 60.0)  # +1 → 18
	panel2.retain_source_cursor()
	_check(panel2.source_cursor_retained, "RetainSourceCursor 置位")
	var moves := MenuPanel.new("m", _make_entries(4), Callable())
	moves.move(-1)
	_check(moves.selection == 3, "Move(-1) 回绕 0→3")
	moves.move(2)
	_check(moves.selection == 1, "Move(+2) 回绕 3→1")
	moves.wrap_selection = false
	moves.move(-2)
	_check(moves.selection == 1, "不回绕时越界拒绝（1→拒绝）")

	# ---- 5. UiSkin 其余入口 ----
	_check(UiSkin.officer_name("张飞", true) == ":张飞" and UiSkin.officer_name("关羽", false) == "关羽",
		"OfficerName 堕落前缀 ':'（v1.0.5）")
	_check(UiSkin.soldier_bar_fill(30, 100, 50) == 15 and UiSkin.soldier_bar_fill(0, 100, 50) == 0
			and UiSkin.soldier_bar_fill(100, 100, 50) == 50,
		"SoldierBarFill(30,100,50)=15 / (0,·)=0 / 满=50（手推）")
	var s4 := PixelScreen.new()
	UiSkin.battle_hp(s4, 10, 10, 30, 100, false, 40)
	var bar_cmd: PixelDrawCommand = null
	for c in s4.commands:
		bar_cmd = c
	_check(s4.commands.size() == 1 and bar_cmd != null and bar_cmd.x == 10 and bar_cmd.y == 10
			and bar_cmd.width == 12 and bar_cmd.height == 8 and bar_cmd.flip_x,
		"BattleHp 命令 rect(10,10,12,8) flipX（fill=15 → displayFill=Round(40·15/50)=12）")
	UiSkin.battle_hp(s4, 10, 10, 30, 100, false, 40)
	_check(bar_cmd.texture is Texture2D and s4.commands.back().texture == bar_cmd.texture,
			"重复显示个人兵力时复用裁剪后的切片")
	UiSkin.draw_hp_slice(s4, 10, 20, 32, 64, false, 50, 8, 0x25)
	var normal_bar: Texture2D = s4.commands.back().texture
	UiSkin.draw_hp_slice(s4, 10, 30, 32, 64, false, 50, 8, 0x28)
	var terrain_bar: Texture2D = s4.commands.back().texture
	_check(normal_bar != terrain_bar and s4.commands.back().width == 25
			and normal_bar.get_image().get_data() != terrain_bar.get_image().get_data(),
			"同宽黄条和普通条的切片分开缓存")
	UiSkin.cursor(s4, 50, 50)
	UiSkin.get_left_cursor(s4, Rect2i(40, 50, 4, UiSkin.MENU_CURSOR_HEIGHT))
	var arrow := UiSkin.CURSOR.get_image()
	_check(arrow.get_size() == Vector2i(UiSkin.CURSOR.get_size()) and arrow.get_data() == arrow_source,
		"左右箭头生成后，向下箭头的尺寸和像素不变")
	var reflected := UiSkin.left_cursor.get_image().duplicate() as Image
	reflected.flip_x()
	_check(reflected.get_size() == Vector2i(arrow.get_height(), arrow.get_width())
			and reflected.get_data() == UiSkin.right_cursor.get_image().get_data(), "左右箭头互为镜像")
	UiSkin.cursor(s4, 60, 50, true)
	_all_commands_in_canvas(s4, "Cursor(down=false/true) 命令在画布内")

	# ---- 6. UguiQuadClip 裁剪几何（手推 2 例 + 2 辅助）----
	# 例 1（textured + flipX，越右边界）：canvas 256×240, dest(250,100,16,16),
	#   src(2,3), tex 16×16 → left=max(250,250+2+16-16=252), right=min(256,268)=256,
	#   top=max(100,97)=100, bottom=min(240,113)=113 → (252,100,4,13)；
	#   SourceX=2+16-(256-250)=12, SourceY=3+0=3；UV=(1.0, 0.0, -0.25, 0.8125)。
	var r1: Array = UguiQuadClip.try_clip(256, 240, 250, 100, 16, 16, true, 2, 3, 16, 16, true)
	var q1: UguiClippedQuad = r1[1]
	_check(r1[0] and q1.x == 252 and q1.y == 100 and q1.width == 4 and q1.height == 13
			and q1.source_x == 12 and q1.source_y == 3,
		"TryClip flipX 越界裁剪 (252,100,4,13,src 12,3)")
	var uv1: UguiTextureUv = UguiQuadClip.texture_uv(q1, 16, 16, true)
	_check(absf(uv1.x - 1.0) < 1e-6 and absf(uv1.y - 0.0) < 1e-6
			and absf(uv1.width + 0.25) < 1e-6 and absf(uv1.height - 0.8125) < 1e-6,
		"TextureUv flipX 负宽 UV (1.0,0,-0.25,0.8125)")
	# 例 2（转置）：内层 TryClip(240,256, 100,250, 16,16, src 2,3,16×16, 非flip)
	#   → left=max(100,98)=100, right=min(116,114)=114, top=250, bottom=256
	#   → swapped(100,250,14,6) → 外交换 (250,100,6,14), src(2,3)；
	#   TransposedTextureUv 再交换 W/H=(14,6) → UV=(0.125, 0.4375, 0.875, 0.375)。
	var r2: Array = UguiQuadClip.try_clip_transposed(256, 240, 250, 100, 16, 16, 2, 3, 16, 16, false)
	var q2: UguiClippedQuad = r2[1]
	_check(r2[0] and q2.x == 250 and q2.y == 100 and q2.width == 6 and q2.height == 14
			and q2.source_x == 2 and q2.source_y == 3,
		"TryClipTransposed 轴交换 (250,100,6,14,src 2,3)")
	var uv2: UguiTextureUv = UguiQuadClip.transposed_texture_uv(q2, 16, 16, false)
	_check(absf(uv2.x - 0.125) < 1e-6 and absf(uv2.y - 0.4375) < 1e-6
			and absf(uv2.width - 0.875) < 1e-6 and absf(uv2.height - 0.375) < 1e-6,
		"TransposedTextureUv (0.125,0.4375,0.875,0.375)")
	_check(q2.width == 6 and q2.height == 14, "TransposedTextureUv 不改入参（clone 值语义）")
	# 辅助：非 textured 左越界 + 全出界拒绝
	var r3: Array = UguiQuadClip.try_clip(256, 240, -10, 5, 20, 10, false, 0, 0, 0, 0, false)
	_check(r3[0] and r3[1].x == 0 and r3[1].y == 5 and r3[1].width == 10 and r3[1].height == 10,
		"TryClip 左越界 (0,5,10,10)")
	var r4: Array = UguiQuadClip.try_clip(256, 240, 300, 10, 16, 16, false, 0, 0, 0, 0, false)
	_check(not r4[0] and r4[1].width == 0, "TryClip 全出界 → false+零矩形")

	# ---- 7. UguiCanvasLayout 数据壳 ----
	var layout := UguiCanvasLayout.new()
	_check(not layout.is_configured, "IsConfigured 初始 false")
	layout.world_viewport = RefCounted.new()
	layout.interface_viewport = RefCounted.new()
	layout.transition_viewport = RefCounted.new()
	layout.frozen_wide = RefCounted.new()
	layout.frozen_center = RefCounted.new()
	layout.draw_run = RefCounted.new()
	layout.pixel_texture = PixelRawImage.new()
	layout.solid_rectangle = RefCounted.new()
	layout.song_text = RefCounted.new()
	_check(layout.is_configured and layout.world_viewport != null and layout.pixel_texture != null,
		"9 字段注满 → IsConfigured true（属性转发可用）")

	print("耗时 %d ms，failures=%d" % [Time.get_ticks_msec() - t0, failures])
	if failures == 0:
		print("SMOKE PVU OK")
		quit(0)
	else:
		print("SMOKE PVU FAILED failures=%d" % failures)
		quit(1)
