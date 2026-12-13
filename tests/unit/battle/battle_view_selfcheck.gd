extends SceneTree

const RomDatabaseScript := preload("res://game/data/rom_database.gd")


class FakeState extends RefCounted:
	var x: int = 100
	var y: int = 100


var _fails: int = 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("FAIL: " + what)


func _frame_ok(screen: PixelScreen, tag: String) -> void:
	_check(screen.commands.size() > 0, tag + "：命令流非空")
	var in_bounds := true
	var with_font := 0
	var printed := 0
	for c in screen.commands:
		var bad := false
		if c.text != "":
			if c.x + c.width <= 0 or c.x >= screen.canvas_width \
					or c.y + c.height <= 0 or c.y >= PixelScreen.HEIGHT:
				bad = false  # 文本界内 = 重叠守卫式（pixel_screen L200）
			if c.text_font != null:
				with_font += 1
		elif c.texture == null:
			if c.x < 0 or c.x + c.width > screen.canvas_width or c.y < 0 or c.y + c.height > PixelScreen.HEIGHT:
				bad = true
		if bad:
			in_bounds = false
			if printed < 4:
				printerr("  OUT: X=%d Y=%d W=%d H=%d layer=%s text=%d font=%d" % [
					c.x, c.y, c.width, c.height, c.layer, 1 if c.text != "" else 0,
					1 if c.text_font != null else 0])
				printed += 1
	_check(in_bounds, tag + "：像素命令坐标界内")
	_check(with_font > 0, tag + "：UiSkin 文本命令 Font 非空（%d 条）" % with_font)
	var pal_ok := true
	for v in screen.copy_palette_indices():
		var base: int = v & ~0x40 & ~0x80
		if base < 0 or base > 63:
			pal_ok = false
	_check(pal_ok, tag + "：调色板基索引 ∈[0,63]")


func _initialize() -> void:
	var db = RomDatabaseScript.load_data()
	_check(db != null, "RomDatabase.Load() != null")
	if db == null:
		quit(1)
		return
	SongUiFont.database = db
	var art := RomArt.new(db)
	var enemies = EncounterRules.build_party(db, 1, 2, [20261204])
	var allies = EncounterRules.build_party(db, 1, 2, [987654321])
	var engine = BattleEngine.new(allies, enemies, 1337)
	engine.database = db
	_check(engine.allies.size() >= 1 and engine.enemies.size() >= 1, "双方装载")
	var view := BattleView.new(db, art)

	var totals_screen := PixelScreen.new()
	totals_screen.rasterize = false
	var totals := BattleViewState.new()
	totals.summary_level = 12
	totals.summary_gold = 502
	totals.summary_experience = 7001
	totals.summary_food = 16777215
	view.draw_post_victory_summary(totals_screen, totals)
	var texts: Array = []
	for cmd in totals_screen.commands:
		if cmd.text != "":
			texts.append(cmd.text)
	_check(texts == ["等级", "12", "经验", "7001", "金钱", "502", "兵粮", "16777215"],
			"战后结算显示等级、经验、金钱和兵粮")

	# 帧 1：首命令相位（无全景，散阵读数列）。
	var screen := PixelScreen.new()
	var state := BattleViewState.new()
	state.phase = BattlePhase.FIRST_COMMAND
	state.actor_index = 0
	state.selection = 0
	view.draw(screen, engine, state)
	_frame_ok(screen, "首命令帧")

	# 帧 2：战报消息相位（含源闪烁提示半帧判定，固定 ticks 步长确定）。
	var scr2 := PixelScreen.new()
	var st2 := BattleViewState.new()
	st2.phase = BattlePhase.MESSAGE
	st2.message = "火计发动\n敌军营寨尽焚"
	st2.speaker_id = allies[0].id
	st2.message_side = 0
	view.draw(scr2, engine, st2)
	_frame_ok(scr2, "消息帧")
	var scr_b := PixelScreen.new()
	BattleView.draw_source_confirmation_prompt(scr_b, 20, 2, 8)
	var blink_on: int = scr_b.commands.size()
	BattleView.draw_source_confirmation_prompt(scr_b, 20, 2, 24)
	_check(blink_on == 3, "闪烁亮半帧 3 横画（实际 %d）" % blink_on)
	_check(scr_b.commands.size() == blink_on, "闪烁暗半帧不追加（ticks&16）")

	# 帧 3：统计相位（鹤翼阵统计条）+ 帧 4：Plains 全景布阵。
	var scr3 := PixelScreen.new()
	var st3 := BattleViewState.new()
	st3.phase = BattlePhase.STATISTICS
	st3.stats_side = 0
	st3.stats_index = 0
	st3.allied_formation = FormationRules.FormationId.CRANE
	view.draw(scr3, engine, st3)
	_frame_ok(scr3, "统计帧")
	var scr4 := PixelScreen.new()
	var st4 := BattleViewState.new()
	st4.phase = BattlePhase.FIRST_COMMAND
	st4.backdrop = BattleBackdrop.BackdropTerrain.PLAINS
	view.draw(scr4, engine, st4)
	_frame_ok(scr4, "Plains 全景帧")
	for command in scr4.commands:
		if command.layer == "Actor":
			_check(command.color == Color.WHITE, "战斗背景调暗不影响角色原色")

	# 超宽画布会跨过全景图边界，镜像区和中间区域应使用同一亮度。
	for terrain in BattleBackdrop.TERRAIN_COUNT:
		var panorama_screen := PixelScreen.new(1152, true)
		panorama_screen.rasterize = false
		BattleBackdrop.draw(panorama_screen, terrain)
		# 检查三段横向拼接及每一段内的纵向接缝。山口分开绘制门拱、门槛和补齐的地面。
		var is_pass := terrain == BattleBackdrop.BackdropTerrain.MOUNTAIN_PASS
		var strips_ok := panorama_screen.commands.size() == (9 if is_pass else 3)
		var x := 0
		var y := 0
		for strip in panorama_screen.commands:
			strips_ok = strips_ok and strip.x == x and strip.y == y and strip.height > 0
			if is_pass:
				match y:
					0: strips_ok = strips_ok and strip.source_y == 0 and strip.height == 24
					24: strips_ok = strips_ok and strip.source_y == 36 and strip.height == 204
					228: strips_ok = strips_ok and strip.source_y % 8 == 0 and strip.height == 12
					_: strips_ok = false
			y += strip.height
			if y == PixelScreen.HEIGHT:
				x += strip.width
				y = 0
			var tint: Color = strip.color
			if terrain == BattleBackdrop.BackdropTerrain.CAVE:
				strips_ok = strips_ok and tint == Color.WHITE
			else:
				strips_ok = strips_ok and tint == panorama_screen.commands[0].color \
					and tint.r == tint.g and tint.g == tint.b and tint.a == 1.0 \
					and tint.r > 0.0 and tint.r <= 0.61
		_check(strips_ok and x == panorama_screen.canvas_width and y == 0,
				"全景亮度和拼接一致 " + BattleBackdrop.TERRAIN_NAMES[terrain])
		panorama_screen.dispose()

	# 冻结契约面：DrawSurrenderMenu 7 参静态。
	var scr5 := PixelScreen.new()
	BattleView.draw_surrender_menu(scr5, art, ["降  伏", "逃  走"], 40, 60, 160, 0)
	_check(scr5.commands.size() > 0, "DrawSurrenderMenu 出命令")

	# SoldierBarFill 边界（零兵/满兵/最少 1 格）。
	_check(BattleView.soldier_bar_fill(0, 100, 48) == 0 \
			and BattleView.soldier_bar_fill(10, 0, 48) == 0 \
			and BattleView.soldier_bar_fill(10, 100, 0) == 0, "SoldierBarFill 零值界")
	_check(BattleView.soldier_bar_fill(1, 1000, 48) == 1, "SoldierBarFill 存活必占 1 格")
	_check(BattleView.soldier_bar_fill(100, 100, 48) == 48, "SoldierBarFill 满血满格")

	# 计略动画：固定 dt 推进（age 逐帧 +1 两次同序 → 命令数逐帧相等）+ 界外零画。
	var total := BattleTacticAnimation.frames(0x01)
	_check(total > 0 and total < 200, "Frames(0x01)=%d" % total)
	_check(BattleTacticAnimation.bottom(0x01) > 0, "Bottom(0x01) > 0")
	_check(BattleTacticAnimation.frames(0x33) == 0, "未映射 id 帧数 0")
	var seq_a: Array[int] = []
	var seq_b: Array[int] = []
	for age in total:
		var a := PixelScreen.new()
		BattleTacticAnimation.draw(a, 0x01, Vector2i(128, 120), age, false)
		seq_a.append(a.commands.size())
		var b := PixelScreen.new()
		BattleTacticAnimation.draw(b, 0x01, Vector2i(128, 120), age, true)
		seq_b.append(b.commands.size())
	_check(seq_a.size() == total, "推进帧数 = total")
	var mirror_same := true
	for i in total:
		if seq_a[i] != seq_b[i]:
			mirror_same = false
	_check(mirror_same, "同 age 镜像/非镜像命令数一致（帧号确定）")
	var oob := PixelScreen.new()
	BattleTacticAnimation.draw(oob, 0x01, Vector2i(128, 120), total, false)
	BattleTacticAnimation.draw(oob, 0x01, Vector2i(128, 120), -1, false)
	_check(oob.commands.size() == 0, "age 界外零命令")

	# 择景规则 3 例（0x4C 水寨 / category2 洞窟 / 0x01 大兴山）。
	var fs := FakeState.new()
	_check(BattleBackdrop.select(db, fs, 0x4C, 0, 0) \
			== BattleBackdrop.BackdropTerrain.WATER, "0x4C → Water")
	_check(BattleBackdrop.select(db, fs, 0x07, 2, 0) \
			== BattleBackdrop.BackdropTerrain.CAVE, "category2 → Cave")
	_check(BattleBackdrop.select(db, fs, 0x01, 0, 0) \
			== BattleBackdrop.BackdropTerrain.HILLS, "0x01 → Hills")

	if _fails == 0:
		print("SMOKE BT3C OK")
	quit(0 if _fails == 0 else 1)
