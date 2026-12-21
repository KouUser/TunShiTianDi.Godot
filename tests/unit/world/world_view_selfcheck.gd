# 运行：Godot --headless --path <proj> -s res://tests/unit/world/world_view_selfcheck.gd
# （依赖 lead 已刷 class_name 缓存与 --import 导入缓存；本批禁跑 --import。）
#
# 断言面：
#  1. RomDatabase + GameState.NewGame → 出生点 returns[0] = (311,121,place0)；
#  2. EnterScene(place0)：演员数 == game_data place0 NPC 数（直算，=0）；
#     PartyVisibilityMask==7；领袖视觉初始坐标 == (311*16, TileYToPixelY(121))；
#  3. WorldView.Draw 一帧 → 命令数>0；抽样 ≥3 条命令坐标界内；地图 sprite 命令
#     纹理非 null；演员（Actor 层）命令数 == CollectActors 数 == 3（party）；
#  4. 4 tick 推进：GameMarch.PixelsPerFrame==1，步进 progress 4/16 领袖屏幕 x
#     +4；相机 visualX 走 4px 领袖屏幕 x -4。
#
extends "res://tests/unit/self_check.gd"

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const WorldNavigationScript := preload("res://game/world/world_navigation.gd")
const WorldActorsScript := preload("res://game/world/world_actors.gd")
const PartyTrailScript := preload("res://game/state/party_trail.gd")
const CampaignRuntimeScript := preload("res://game/story/campaign_runtime.gd")
const WorldViewScript := preload("res://game/world/world_view.gd")
const GameMarchScript := preload("res://game/world/game_march.gd")


func _initialize() -> void:
	var database = RomDatabaseScript.load_data()
	_ok(database != null, "RomDatabase.Load")
	if database == null:
		printerr("SMOKE PVW FAILS=1 (no database)")
		quit(1)
		return
	var state = GameStateScript.new_game()
	var spawn = state.returns[0]
	_ok(spawn.x == 311 and spawn.y == 121 and spawn.place == 0,
		"NewGame returns[0] = (311,121,place 0)")
	state.x = spawn.x
	state.y = spawn.y
	state.place = spawn.place
	state.direction = spawn.direction

	var trail = PartyTrailScript.new()
	trail.attach(state)
	var campaign = CampaignRuntimeScript.new(database)
	var navigation = WorldNavigationScript.new(database)
	var art = RomArt.new(database)
	var actors = WorldActorsScript.new(database, trail)
	actors.enter_scene(state, campaign)

	# ── 1. EnterScene(place0)：演员数 + 初始坐标 ──
	var expected_actors: int = 0
	for npc in database.data.npcs:
		if npc.place == 0:
			expected_actors += 1
	_ok(actors.actors.size() == expected_actors and expected_actors == 0,
		"EnterScene(place 0) 演员数 %d == place0 NPC 直算 %d（世界大地图无 NPC）" % [actors.actors.size(), expected_actors])
	_ok(trail.visibility_mask == 7 and actors.party_visibility_mask == 7,
		"EnterScene 重置 PartyVisibilityMask==7")
	var leader_pixel: Vector2 = trail.pixel_position(state, 0, 1.0)
	_ok(leader_pixel.x == float(311 * 16) \
			and leader_pixel.y == float(ViewportRules.tile_y_to_pixel_y(121)),
		"领袖初始视觉坐标 (%d,%d) == (311*16, TileYToPixelY(121))" % [int(leader_pixel.x), int(leader_pixel.y)])

	# ── 2. WorldView 渲染一帧（命令流；Rasterize=false 仅记录命令，与逐像素路径同命令）──
	var view = WorldViewScript.new(database, navigation, art, actors, trail)
	var screen := PixelScreen.new()
	screen.rasterize = false
	screen.clear(Color8(0, 0, 0, 255))
	CanvasReference.draw_world(view, screen, state, leader_pixel.x, leader_pixel.y, 0.0, 1.0)
	_ok(screen.commands.size() > 0, "WorldView.Draw 一帧命令数 %d > 0" % screen.commands.size())

	# 抽样 3 条地图层 sprite 命令：坐标界内 + 纹理非 null
	var sampled := 0
	var sample_note := ""
	var map_texture_ok := true
	for c in screen.commands:
		if sampled >= 3:
			break
		if c.layer != "Map" or c.texture == null:
			continue
		if not (c.x >= 0 and c.y >= 0 and c.x + c.width <= screen.canvas_width \
				and c.y + c.height <= PixelScreen.HEIGHT):
			continue  # 只抽完全落画的
		sample_note = "cmd(%d,%d %dx%d src(%d,%d))" % [c.x, c.y, c.width, c.height, c.source_x, c.source_y]
		if c.texture == null:
			map_texture_ok = false
		sampled += 1
	_ok(sampled == 3 and map_texture_ok,
		"抽样 3 条地图 sprite 命令坐标界内 + 纹理非 null（%s）" % sample_note)

	# 演员命令：Actor 层 == CollectActors 计数 == 3（party 三人，无 NPC）
	var draws: Array = []
	view.collect_actors(screen.canvas_width, state, leader_pixel.x, leader_pixel.y, 1.0, draws)
	_ok(draws.size() == 3, "CollectActors：place0 party 3 人（mask 7, MapDrawingIds 无 -1）")
	var actor_cmds: Array = []
	for c in screen.commands:
		if c.layer == "Actor":
			actor_cmds.append(c)
	_ok(actor_cmds.size() == draws.size(),
		"Actor 层命令 %d == 演员绘制 %d" % [actor_cmds.size(), draws.size()])
	var actor_on_screen := true
	var actor_ids := {}
	for i in actor_cmds.size():
		var c: PixelDrawCommand = actor_cmds[i]
		if not (c.x >= 0 and c.y >= 0 and c.x + c.width <= screen.canvas_width and c.y + c.height <= PixelScreen.HEIGHT):
			actor_on_screen = false
	for d in draws:
		actor_ids[d.id] = true
	_ok(actor_on_screen and actor_ids.size() == 3 \
			and actor_ids.has(0xA8) and actor_ids.has(0xA9) and actor_ids.has(0xAA),
		"3 名角色 sprite 命令坐标界内，id == NewGame party {A8,A9,AA}")

	# 角色直接使用原图集中的行走帧。
	var walk_tex_ok := true
	for id in [0xA8, 0xA9, 0xAA]:
		var sheet: PixelImage = art.characters.field_walk(id)
		if sheet == null or sheet.source_texture == null:
			walk_tex_ok = false
	_ok(walk_tex_ok, "角色 sprite 源图集纹理非 null（characters.FieldWalk(A8/A9/AA).SourceTexture）")
	var actor_cmd_texture_ok := true
	for c in actor_cmds:
		if c.texture == null or c.width != 16 or c.height != 16:
			actor_cmd_texture_ok = false
	_ok(actor_cmd_texture_ok,
		"角色纹理非空且尺寸与原图的 16×16 帧一致")

	# ── 3. 移动 4 tick：视觉坐标推进（GameMarch.PixelsPerFrame=1）──
	var per: int = GameMarchScript.pixels_per_frame(state)
	_ok(per == 1, "GameMarch.PixelsPerFrame(NewGame)==1")
	var leader_before: int = actor_cmds[actor_cmds.size() - 1].x  # 领袖 OAM0 最后入列
	trail.begin_step(state, state.x + 1, state.y, 1)  # 向右一步（16px）
	var screen2 := PixelScreen.new()
	screen2.rasterize = false
	screen2.clear(Color8(0, 0, 0, 255))
	CanvasReference.draw_world(view, screen2, state, leader_pixel.x, leader_pixel.y, 0.0, float(4 * per) / 16.0)
	var leader_after := -1
	for c in screen2.commands:
		if c.layer == "Actor":
			leader_after = c.x
	_ok(leader_after - leader_before == 4,
		"4 tick（progress 4/16，相机不动）领袖 x %+d == PixelsPerFrame*4" % (leader_after - leader_before))
	var screen3 := PixelScreen.new()
	screen3.rasterize = false
	screen3.clear(Color8(0, 0, 0, 255))
	CanvasReference.draw_world(view, screen3, state, leader_pixel.x + float(4 * per), leader_pixel.y, 0.0, 0.0)
	var leader_cam := -1
	for c in screen3.commands:
		if c.layer == "Actor":
			leader_cam = c.x
	_ok(leader_cam - leader_before == -4,
		"相机 4 tick 推进（visualX+4）领袖屏幕 x %+d（视觉坐标随 1px/帧前进）" % (leader_cam - leader_before))

	# ── 4. NativeWorldSceneView（命令流适配层）：可见窗/键公式/簿记 ──
	var nview = NativeWorldSceneView.new(database, art, actors, trail)
	nview.render(state, navigation.category(state.place), leader_pixel.x, leader_pixel.y,
			0.0, 1.0, false, true)
	_ok(nview.root == null and nview.map == null and nview.water == null,
		"uGUI/Tilemap 面 == null（TODO-port [D4]，API 面如实）")
	_ok(nview.active_actor_count == 3 and nview.actor_pool_count == 3,
		"RenderActors 簿记：ActiveActorCount==3 pool==3（NPC 0 + party 3，C# 无 mask 过滤照抄）")
	_ok(nview.map_bounds.size.x == 19 and nview.map_bounds.size.y == 18,
		"可见窗 %d×%d == ceil(256/16)+3 × 18" % [nview.map_bounds.size.x, nview.map_bounds.size.y])
	_ok(nview.map_tile_rect(0, 4) == Rect2(64, 0, 16, 16),
		"tile 源矩形 ((b&15)*16,(b>>4)*16) == RomArt.MapBlock Blit 源同式")
	_ok(nview.actor_frames.has(0xA8 * 6),
		"演员帧缓存键 == generalId*6+atlasFrame（RomSpriteAnimator 同式，dir2→帧0）")
	nview.dispose()
	nview.render(state, 0, leader_pixel.x, leader_pixel.y, 0.0, 1.0, false, true)
	_ok(nview.actor_pool.is_empty(), "Dispose 清表 + disposed 后 Render 拒绝（push_error 已发）")

	if _fails == 0:
		print("SMOKE PVW OK")
		quit(0)
	else:
		printerr("SMOKE PVW FAILS=", _fails)
		quit(1)
