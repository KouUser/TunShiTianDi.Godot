# BT3C 最小冒烟（SceneTree，禁 --import）：RomDatabase+BattleEngine 构造一战
# （开段同 battle2_smoke），BattleView 256×240 渲染三相位帧——命令流
# 非空 / 坐标界内 / 文本命令 TextFont 非空（SongUiFont.Database 注入）/ 调色板
# 基索引 ∈[0,63]（Actor 0x40、源 0x80 标志位掩去后）；BattleTacticAnimation
# 固定步长推进帧号确定性 + 界外 age 零命令；DrawSurrenderMenu 7 参冻结面；
# 闪烁半帧判定；BattleBackdrop.Select 择景 3 例。
# 运行：Godot --headless --path . -s res://tests/unit/battle/battle_view_selfcheck.gd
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


func _check_battle_gauge() -> void:
	const Terrain = BattleBackdrop.BackdropTerrain
	var fallen := {"max_soldiers": 0, "soldiers": 0}
	var deployed := [{"max_soldiers": 10, "soldiers": 1}, fallen]
	# FC2 $A0B6 以 500 为第二档起点，后面的分界从 2001、5001 等开始。
	for spec in [[499, 0, 10], [500, 1, 40], [2000, 1, 40], [2001, 2, 100],
			[5000, 2, 100], [5001, 3, 200], [10000, 3, 200], [10001, 4, 300],
			[15000, 4, 300], [15001, 5, 400], [65535, 5, 400]]:
		fallen.max_soldiers = spec[0]
		var tier := BattleGauge.tier(BattleGauge.army_peak(deployed))
		var step: int = spec[2]
		_check(tier == spec[1], "出战上限 %d 的兵力档位" % spec[0])
		_check(BattleGauge.fill(0, tier) == 0 and BattleGauge.fill(1, tier) == 1
				and BattleGauge.fill(step, tier) == 1 and BattleGauge.fill(step + 1, tier) == 2
				and BattleGauge.fill(64 * step, tier) == 64 and BattleGauge.fill(65535, tier) == 64,
				"每格 %d 兵，向上取整并防止高兵力溢出" % step)
		_check(BattleGauge.ink_index(0xA8, Terrain.PLAINS, false, tier) == 0x25 + tier
				and BattleGauge.ink_index(0xA8, Terrain.PLAINS, true, tier) == 0x21 + tier,
				"敌我共用档位并分别取色")
	for maximum in [25_600, 41_332, 139_332, 167_198]:
		fallen.max_soldiers = maximum
		var peak := BattleGauge.army_peak(deployed)
		var tier := BattleGauge.tier(peak)
		_check(peak == maximum and BattleGauge.fill(peak, tier, peak) == 64
				and BattleGauge.fill(peak / 2, tier, peak) == 32
				and BattleGauge.fill(1, tier, peak) == 1 and BattleGauge.fill(0, tier, peak) == 0,
				"兵力超过原版刻度后仍能显示战损 %d" % maximum)
	var samples := [[0xA9, Terrain.PLAINS], [0xAA, Terrain.HILLS], [0x66, Terrain.WATER]]
	# 张任、严颜、韩当、陆逊、李典、两份周仓、刘封、关平。
	for id in [0x49, 0x4F, 0x64, 0x69, 0x7D, 0x98, 0x99, 0xAE, 0xAF]:
		samples.append([id, Terrain.FOREST])
	for spec in samples:
		for terrain in range(Terrain.NONE, BattleBackdrop.TERRAIN_COUNT):
			for enemy in [false, true]:
				var expected := 0x28 if terrain == spec[1] else (0x21 if enemy else 0x25)
				_check(BattleGauge.ink_index(spec[0], terrain, enemy, 0) == expected,
						"地形匹配：%d 场景 %d 敌方 %s" % [spec[0], terrain, enemy])
	_check(BattleGauge.ink_index(-1, Terrain.WATER, false, 0) == 0x25, "没有武将档案时保留普通色")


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

	# 前六项刚好占满三行。奇数个计策时末行也要能收起下箭头。
	for sample in [[6, 0, 0], [7, 0, 1], [7, 6, 0], [10, 6, 1], [10, 9, 0]]:
		var tactics := BattleViewState.new()
		tactics.phase = BattlePhase.CHOICE_LIST
		tactics.tactic_menu_stage = BattleTacticMenuStage.SPECIAL
		tactics.choices = []
		for i in sample[0]:
			tactics.choices.append("计策" + str(i))
		tactics.choice_rows = (sample[0] + 1) >> 1
		tactics.choice_selection = sample[1]
		tactics.tactic_choice_effect = BattleTacticText.EFFECTS[SanguowaiTactics.DISPEL]
		var list := PixelScreen.new()
		list.rasterize = false
		view.draw_tactic_choices(list, tactics)
		var panels := list.commands.filter(func(c): return c.texture == UiSkin.BOARD)
		_check(panels.size() >= 2 and panels[1].y == 181 and panels[1].height == 54
				and panels[0].x == panels[1].x and panels[0].y + panels[0].height < panels[1].y,
				"效果框单独位于原计策栏上方")
		var rows := list.commands.filter(func(c): return c.text.begins_with("计策"))
		for i in rows.size():
			_check(rows[i].y == 184 + (i >> 1) * 16 and rows[i].height == 16, "计策三行原位显示")
		var hints := list.commands.filter(func(c): return c.text == tactics.tactic_choice_effect)
		_check(rows.size() >= 5 and hints.size() == 1 and hints[0].y + hints[0].height <= 181,
				"说明不占用计策行")
		var arrows := list.commands.filter(func(c): return c.texture == UiSkin.CURSOR)
		_check(arrows.size() == sample[2], "计策列表下箭头 %s" % str(sample))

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
	_check(texts == ["历练", "12", "经验", "7001", "金钱", "502", "兵粮", "16777215"],
			"战后结算显示历练、经验、金钱和兵粮")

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
		# 各地形都连续显示前 240 行。关隘的 24～35 行也有门楼，不能沿用旧图的跳行。
		var strips_ok := panorama_screen.commands.size() == 3
		var x := 0
		for strip in panorama_screen.commands:
			strips_ok = strips_ok and strip.x == x and strip.y == 0 and strip.source_y == 0 \
					and strip.height == PixelScreen.HEIGHT and strip.width > 0
			x += strip.width
			var tint: Color = strip.color
			if terrain == BattleBackdrop.BackdropTerrain.CAVE:
				strips_ok = strips_ok and tint == Color.WHITE
			else:
				strips_ok = strips_ok and tint == panorama_screen.commands[0].color \
					and tint.r == tint.g and tint.g == tint.b and tint.a == 1.0 \
					and tint.r > 0.0 and tint.r <= 0.61
		_check(strips_ok and x == panorama_screen.canvas_width,
				"全景亮度和拼接一致 " + BattleBackdrop.TERRAIN_NAMES[terrain])
		panorama_screen.dispose()

	# 冻结契约面：DrawSurrenderMenu 7 参静态。
	var scr5 := PixelScreen.new()
	BattleView.draw_surrender_menu(scr5, art, ["降  伏", "逃  走"], 40, 60, 160, 0)
	_check(scr5.commands.size() > 0, "DrawSurrenderMenu 出命令")

	_check_battle_gauge()
	# 详情界面继续按个人上限显示。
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
