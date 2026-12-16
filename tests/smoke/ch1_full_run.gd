# 第一章完整实玩驱动：新游戏 → 楼桑村 → 三攻城 → 黄巾复战 → 徐州 → 陶谦。
# 全程生产输入模拟（move_direction/talk/战斗指令），不传送、不改状态。
# 默认保留转场逐帧截图。快速复查用 --fixed-fps 60，脚本后传 -- --quick。
# 快速模式保留关键截图，战斗动作仍按固定步长结算。
extends SceneTree

const V := preload("res://tests/smoke/native_smoke_validation.gd")
const WorldNavigation := preload("res://game/world/world_navigation.gd")
const ViewportRules := preload("res://game/world/viewport_rules.gd")
const BattlePhase := preload("res://game/battle/battle_phase.gd")

var app = null
var out_dir := OS.get_user_data_dir().path_join("ch1run/")
var shot_index: int = 0
var trans_index: int = 0
var quick := OS.get_cmdline_user_args().has("--quick")
var skipped := 0
var failures: Array = []
var log_lines: Array = []

func logline(s: String) -> void:
	print("RUN ", s)
	log_lines.append(s)

func shot(tag: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if quick:
		app.late_update()
		await RenderingServer.frame_post_draw
	var img = root.get_texture().get_image()
	img.save_png(out_dir + "s%03d_" % shot_index + tag + ".png")
	shot_index += 1

func trans_shot() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var img = root.get_texture().get_image()
	img.save_png(out_dir + "trans/t%03d.png" % trans_index)
	trans_index += 1

func fail(name: String, detail: String = "") -> void:
	failures.append(name + " | " + detail)
	logline("FAIL " + name + " " + detail)

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	if not quick:
		DirAccess.make_dir_recursive_absolute(out_dir + "trans")
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	for i in 40:
		await process_frame
	if quick:
		app.set_process(false)
		if DisplayServer.get_name() != "headless":
			root.mode = Window.MODE_WINDOWED
			root.size = Vector2i(1280, 720)
	logline("boot")
	await run_route()
	var fw := FileAccess.open(out_dir + "report.txt", FileAccess.WRITE)
	for l in log_lines:
		fw.store_line(l)
	fw.store_line("FAILURES: " + str(failures.size()))
	for f in failures:
		fw.store_line("  " + f)
	fw.close()
	logline("done failures=" + str(failures.size()))
	quit(0 if failures.is_empty() else 1)

var last_place: int = -1

func frame() -> void:
	# 快速复查仍逐次执行更新，只合并中间画面的呈现。截图前单独提交完整一帧。
	if quick:
		app.update()
		skipped += 1
		if skipped < 60:
			return
		skipped = 0
		app.late_update()
	await process_frame
	if not quick and V.validation_is_transition(app):
		trans_shot()
	if app != null and app.state != null and app.state.place != last_place:
		logline("place-change " + str(last_place) + " -> " + str(app.state.place) + " pos " + str(app.state.x) + "," + str(app.state.y) + " mode " + str(int(app.mode)))
		last_place = app.state.place

func frames(n: int) -> void:
	for i in n:
		await frame()

# ---------- 模态处理 ----------

func pump_modals(limit: int = 2400, choices: Array = []) -> void:
	## 把对话/战斗全部按生产输入推进到回到世界且静止。choices 按序批准菜单选择。
	var i := 0
	var ci := 0
	while i < limit:
		i += 1
		if V.validation_is_transition(app):
			await frame()
			continue
		if V.validation_has_battle(app):
			await battle_round()
			continue
		if V.validation_is_menu(app):
			if ci < choices.size() and V.validation_menu_count(app) > 0:
				logline("menu-select " + str(choices[ci]) + " / " + V.validation_menu_labels(app))
				V.validation_select(app, choices[ci])
				ci += 1
			else:
				V.validation_confirm(app)
			await frame()
			continue
		if V.validation_is_dialogue(app):
			V.validation_confirm(app)
			await frame()
			continue
		break
	await frame()

func battle_round() -> void:
	if quick or DisplayServer.get_name() == "headless":
		for tick in 40:
			if not V.validation_has_battle(app) or V.validation_battle_phase(app) != BattlePhase.ACTION:
				break
			app.update()
	## 胜败结算期间战斗实例仍在，须处理分配物品和升级等界面。
	if app.battle_defeat_key_wait:
		fail("defeat", str(app.battle_id))
		Input.action_press("fc_confirm")
		await frames(4)
		Input.action_release("fc_confirm")
		await frame()
		return
	if app.menu != null and V.validation_is_menu(app):
		logline("battle-menu " + V.validation_menu_labels(app))
		# 领取战利品，婉拒路上投降的武将，避免自动改动出战队列。
		V.validation_select(app, 1 if V.validation_menu_labels(app) == "是|否" else 0)
		await frame()
		return
	if app.level_up_sequence != null:
		V.validation_confirm(app)
		await frame()
		return
	if V.validation_has_battle(app) and app.battle_controller != null \
			and V.validation_battle_phase(app) in [BattlePhase.FIRST_COMMAND, BattlePhase.COMMAND] \
			and not V.validation_total_attack(app):
		app.battle_controller.queue(choose_command(app.battle, app.battle_controller.actor))
		await frame()
		return
	if V.validation_is_dialogue(app):
		V.validation_confirm(app)
		await frame()
		return
	await frame()

func choose_command(battle, actor: int):
	if actor == 0 and battle.round_number == 0 and battle.formation(0) == 0:
		for formation in [FormationRules.FormationId.FISH, FormationRules.FormationId.CRANE]:
			if battle.can_form(0, formation, actor):
				return BattleTypes.BattleCommand.change_formation(formation)

	var skills = battle.tactic_ids_for(0, actor)
	var wisdom: int = battle.allies[actor].intelligence
	var points: int = battle.command_strategy_points
	# 保留最后一点策略值。已有人施救的武将不再重复分配赤心计。
	if wisdom >= 100 and skills.has(11) and points > app.database.tactic(11).sp_cost:
		for i in battle.allies.size():
			var ally = battle.allies[i]
			if not ally.is_alive or ally.soldiers * 5 >= ally.max_soldiers * 3:
				continue
			var covered: bool = battle.pending.values().any(func(command):
				return command.kind == BattleTypes.BattleActionKind.TACTIC and command.data_id == 11 \
						and command.target_index == i)
			if not covered:
				return BattleTypes.BattleCommand.tactic(11, i)

	var target: int = battle.enemies.find_custom(func(unit): return unit.is_alive)
	if app.battle_id in [2, 5] and wisdom >= 150:
		for fire in [2, 1]:
			if skills.has(fire) and points >= app.database.tactic(fire).sp_cost:
				return BattleTypes.BattleCommand.tactic(fire, target)
	return BattleTypes.BattleCommand.attack(target)


func fight_until_over(battle_id: int, tag: String, limit: int = 24000) -> bool:
	var captured_start := false
	var i := 0
	while i < limit:
		i += 1
		if i % 2000 == 0 and app.battle != null:
			logline("mode=" + str(app.mode) + " outcome=" + str(app.battle.outcome))
			logline("battle %d phase %d round %d" % [app.battle_id, V.validation_battle_phase(app), app.battle.round_number])
		if V.validation_is_transition(app):
			await frame()
			continue
		if V.validation_has_battle(app):
			# 等战斗指令界面就绪，避免把百叶窗全黑帧当作开战截图。
			if not captured_start and V.validation_battle_phase(app) in [BattlePhase.FIRST_COMMAND, BattlePhase.COMMAND]:
				if app.battle_id != battle_id:
					fail("wrong-battle-" + tag, str(app.battle_id))
					return false
				await shot("siege-start-" + tag)
				captured_start = true
			await battle_round()
			continue
		if V.validation_is_dialogue(app):
			V.validation_confirm(app)
			await frame()
			continue
		break
	if not captured_start:
		fail("missing-commands-" + tag)
		return false
	if i >= limit:
		fail("battle-overtime")
		return false
	var alive := 0
	for m in app.state.party:
		if m != null and m.soldiers > 0:
			alive += 1
	logline("hp=" + str(app.state.party.map(func(m): return m.soldiers)))
	logline("battle-end alive=" + str(alive) + " pos=" + str(app.state.x) + "," + str(app.state.y) + " p" + str(app.state.place))
	return true

# ---------- 导航 ----------

func can_enter(x: int, y: int) -> bool:
	return V.validation_can_enter(app, x, y)

func find_path(tx: int, ty: int):
	if not WorldNavigation.is_inside_map(tx, ty):
		return null
	var sx: int = app.state.x
	var sy: int = app.state.y
	var start: int = sy * 512 + sx
	var target: int = ty * 512 + tx
	var scy: int = ViewportRules.encoded_tile_y_to_continuous_tile_y(sy)
	var parents := {}
	var headings := {}
	var pending: Array = [start]
	parents[start] = start
	while not pending.is_empty():
		var current: int = pending.pop_front()
		if current == target:
			break
		var x: int = current % 512
		var y: int = int(current / 512)
		for heading in 4:
			var nx: int = x + WorldNavigation.DELTA_X[heading]
			var ny: int = WorldNavigation.neighbor_y(y, heading)
			var key: int = ny * 512 + nx
			# BFS 只看地形（忽略 NPC 动态占位——碰撞在踏步时重试/等待处理），
			# 门/楼梯格（behavior 14/15）除目标本身外阻挡，防止路径意外穿门。
			var behavior: int = app.database.behavior_at(nx, ny,
					app.navigation.category(app.state.place), app.state.map_variants, app.state.place)
			if absi(nx - sx) > 64 \
					or absi(ViewportRules.encoded_tile_y_to_continuous_tile_y(ny) - scy) > 64 \
					or parents.has(key) \
					or behavior >= 0x10:
				continue
			if (behavior == 14 or behavior == 15) and key != target:
				continue
			parents[key] = current
			headings[key] = heading
			pending.append(key)
	if not parents.has(target):
		return null
	var path: Array = []
	var cur: int = target
	while cur != start:
		path.append(headings[cur])
		cur = parents[cur]
	path.reverse()
	return path

func settle() -> void:
	## 等移动/转场结束。
	var i := 0
	while (V.validation_is_moving(app) or V.validation_is_transition(app)) and i < 900:
		i += 1
		await frame()

func world_idle() -> bool:
	return V.validation_is_world(app) and not V.validation_is_moving(app) \
		and not V.validation_is_transition(app) and not V.validation_has_battle(app) \
		and not V.validation_is_dialogue(app) and not V.validation_is_menu(app)

func walk_to(tx: int, ty: int, tag: String, max_steps: int = 600) -> bool:
	## 走到 (tx,ty)：BFS 重规划循环，处理遇敌/对话/转场。
	var steps := 0
	var start_place: int = app.state.place
	while steps < max_steps:
		if app.state.x == tx and app.state.y == ty:
			return true
		if app.state.place != start_place:
			logline("place-changed-during-" + tag + " -> " + str(app.state.place))
			return true
		if not world_idle():
			await pump_modals()
			if not world_idle():
				await frame()
				continue
		if app.state.x == tx and app.state.y == ty:
			return true
		var path = find_path(tx, ty)
		if path == null or path.is_empty():
			if app.state.x == tx and app.state.y == ty:
				return true
			fail("no-path-" + tag, str(app.state.x) + "," + str(app.state.y) + " p" + str(app.state.place))
			return false
		var direction: int = path[0]
		var ox: int = app.state.x
		var oy: int = app.state.y
		var accepted: bool = app.move_direction(direction)
		steps += 1
		if not accepted:
			# 被 NPC 等动态阻挡：等几帧让 NPC 散开再重试
			await frames(20)
			continue
		await settle()
		if absi(app.state.x - ox) + absi(ViewportRules.encoded_tile_y_to_continuous_tile_y(app.state.y) - ViewportRules.encoded_tile_y_to_continuous_tile_y(oy)) > 3:
			# 位置突变：踏上了同场景传送梯（behavior 15），目标达成
			logline("teleport-during-" + tag + " -> " + str(app.state.x) + "," + str(app.state.y))
			return true
		if app.state.x == ox and app.state.y == oy and world_idle():
			# 原地没动（碰撞）：等待后重规划
			await frames(16)
	logline("walk-overtime-" + tag)
	fail("walk-overtime-" + tag, str(app.state.x) + "," + str(app.state.y))
	return false

# ---------- 攻城 ----------

func siege(gx: int, gy: int, battle_id: int, tag: String) -> bool:
	## 走到城门邻格，朝门踏步触发攻城，打完继续。
	# 城门格不可入——BFS 到邻格：上下左右四个候选
	var candidates: Array = []
	for d in 4:
		var nx: int = gx + WorldNavigation.DELTA_X[d]
		var ny: int = WorldNavigation.neighbor_y(gy, d)
		if can_enter(nx, ny):
			candidates.append([nx, ny, d])
	if candidates.is_empty():
		fail("siege-no-approach-" + tag)
		return false
	var reached := false
	for c in candidates:
		# 可踏入的邻格可能在城墙另一边，先筛掉从当前地点无法抵达的候选。
		if (app.state.x != c[0] or app.state.y != c[1]) and not find_path(c[0], c[1]):
			logline("unreachable-candidate-" + tag + " " + str(c[0]) + "," + str(c[1]))
			continue
		if await walk_to(c[0], c[1], tag + "-approach"):
			reached = true
			break
	if not reached:
		fail("siege-approach-fail-" + tag)
		return false
	# 最后一步也可能遇敌。先结算野战，再确认走向城门的输入确实生效。
	if not world_idle():
		await pump_modals()
	if not world_idle() or app.state.place != 0:
		fail("siege-not-ready-" + tag, str(app.mode))
		return false
	# 朝城门方向踏步：方向是从邻格指向门格
	var cx: int = app.state.x
	var cy: int = app.state.y
	var step_dir := -1
	for d in 4:
		if cx + WorldNavigation.DELTA_X[d] == gx and WorldNavigation.neighbor_y(cy, d) == gy:
			step_dir = d
			break
	if step_dir < 0:
		fail("siege-not-adjacent-" + tag, str(cx) + "," + str(cy))
		return false
	logline("siege-step-" + tag + " from " + str(cx) + "," + str(cy))
	if battle_id in [2, 5]:
		await heal_party(60)
	if SiegeRules.find_triggered_battle_dir(app.state, app.database, step_dir) != battle_id:
		fail("siege-wrong-gate-" + tag)
		return false
	if not app.move_direction(step_dir):
		fail("siege-input-blocked-" + tag)
		return false
	await frames(6)
	if not (V.validation_is_transition(app) or V.validation_has_battle(app)):
		# 攻城探测可能在移动完成后触发
		await settle()
		await frames(4)
	if not (V.validation_is_transition(app) or V.validation_has_battle(app)):
		fail("siege-not-triggered-" + tag)
		return false
	if not await fight_until_over(battle_id, tag):
		return false
	await shot("siege-won-" + tag)
	logline("siege-won-" + tag + " won=" + str(app.state.is_battle_won(battle_id)))
	return app.state.is_battle_won(battle_id)

# ---------- 对话 ----------

func talk_slot(slot: int, tag: String, timeout: int = 900, choices: Array = []) -> bool:
	## 追踪活动 NPC 到邻格，面向并交谈。
	var i := 0
	while i < timeout:
		i += 1
		var target = null
		for a in app.world_actors.actors:
			if a != null and a.visible and a.slot == slot:
				target = a
				break
		if target == null:
			fail("talk-no-actor-" + tag)
			return false
		var ax: int = target.x
		var ay: int = target.y
		# 已在邻格？
		var cx: int = app.state.x
		var cy: int = app.state.y
		var facing_dir := -1
		for d in 4:
			if cx + WorldNavigation.DELTA_X[d] == ax and WorldNavigation.neighbor_y(cy, d) == ay:
				facing_dir = d
				break
		if facing_dir >= 0:
			app.move_direction(facing_dir)  # 面向 NPC（占位不可入，原地转向）
			await frames(3)
			app.talk()
			await frames(30)
			await shot("talk-" + tag)
			await pump_modals(2400, choices)
			return true
		# 走到邻格
		var reached := false
		for d in 4:
			var nx: int = ax + WorldNavigation.DELTA_X[d]
			var ny: int = WorldNavigation.neighbor_y(ay, d)
			if can_enter(nx, ny) and await walk_to(nx, ny, tag + "-chase", 120):
				reached = true
				break
		if not reached:
			await frames(30)
	fail("talk-timeout-" + tag)
	return false

# ---------- 路线 ----------

func expect(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		logline("ok " + name)
	else:
		fail(name, detail)

# 核对实际绘制的枕头区域，不能只检查逻辑坐标或能否交谈。
func check_west_bed() -> void:
	if quick:
		app.late_update()
	var patient = app.world_actors.get_actor(3, 2)
	expect(patient != null and patient.visible and patient.transpose_image
			and patient.x == 11 and patient.y == 57, "taoqian-on-west-bed")
	var pillow := Vector2(11 * 16 + 8, ViewportRules.tile_y_to_pixel_y(57) + 8 + WorldVisualRules.SPRITE_Y_OFFSET)
	# 卧床精灵与枕头都在地面上，使用同一镜头换算到画布坐标。
	var field = app.world_scene.hd_field
	if field != null and "projection" in field and app.world_scene.backdrop != null:
		var origin: Vector2 = app.world_scene.camera.position
		var point: Vector2 = field.projection.ground(pillow - origin)
		var output_scale: float = app.world_scene.scale.x
		pillow = origin + (point * output_scale).round() / output_scale
	var covered := false
	for actor: FieldActor in app.world_scene.actor_pool:
		if actor.visible and actor.position == pillow:
			var frame := actor.current_texture() as AtlasTexture
			covered = actor.flip_v and is_equal_approx(actor.rotation, PI / 2) and frame != null \
					and frame.region.size == Vector2(16, 8) and frame.get_size() == Vector2(16, 16)
	expect(covered, "taoqian-head-on-pillow")
	for x in [11, 12]:
		var target = app.find_talk_target(x, 57, 3, 0)[0]
		expect(target != null and target.slot == 2, "bedside-talk-%d" % x)


func heal_party(missing: int) -> void:
	for member in app.state.party:
		if member.soldiers + missing >= member.maximum_soldiers:
			continue
		if GameFieldTactics.check_field_tactic(app, 11, member.id)[0] == null:
			GameFieldTactics.commit_field_tactic(app, 11, member.id, app.return_to_world, app.return_to_world)
			await pump_modals()


func visit_inn() -> bool:
	if not await walk_to(295, 123, "xuzhou-rest"):
		return false
	await pump_modals()
	if app.state.place != 0x7E or not await walk_to(34, 137, "inn-door"):
		return false
	await pump_modals()
	if app.state.place != 1 or not await walk_to(58, 19, "inn-desk"):
		return false
	var gold: int = app.state.gold
	app.move_direction(0)
	await frames(3)
	app.talk()
	await frames(30)
	await pump_modals(2400, [0])
	if app.state.gold >= gold or not await walk_to(58, 25, "inn-exit"):
		return false
	await pump_modals()
	if app.state.place != 0x7E or not await walk_to(31, 144, "xuzhou-exit"):
		return false
	await pump_modals()
	return app.state.place == 0


func prepare_rematch() -> bool:
	# 张角会回复兵力。沿徐州南路往返，等刘备学会业火计再攻城。
	await heal_party(30)
	for trip in 45:
		if SanguowaiTactics.player_tactics(app.state.strategist_id, app.state.level).has(2):
			logline("rematch-ready level=%d patrols=%d" % [app.state.level, trip])
			return await visit_inn()
		if trip % 3 == 0 and not await visit_inn():
			return false
		if not await walk_to(292, 155, "training-south") or not await walk_to(295, 124, "training-return"):
			return false
	return false


func run_route() -> void:
	# 0. 从新游戏开始，按确认键推进开场。
	app.begin_new_game()
	var rounds := 0
	while rounds < 300 and not (int(app.mode) == 1 and app.visual_stages == null):
		rounds += 1
		if V.validation_is_dialogue(app):
			V.validation_confirm(app)
			await frame()
		else:
			Input.action_press("fc_confirm")
			await frames(8)
			Input.action_release("fc_confirm")
			await frames(6)
	# 开场对白可能是模态——全部确认掉
	await pump_modals()
	expect(int(app.mode) == 1, "reach-world", "mode=" + str(int(app.mode)))
	expect(app.state.place == 5, "newgame-place5", str(app.state.place))
	await shot("world-start")
	logline("newgame pos " + str(app.state.x) + "," + str(app.state.y) + " p" + str(app.state.place))

	# 1. 出父屋
	if await walk_to(456, 25, "house-exit"):
		await pump_modals()
		expect(app.state.place == 0x7F, "enter-lousang", str(app.state.place))
		await shot("lousang-arrive")
		logline("lousang pos " + str(app.state.x) + "," + str(app.state.y))

	# 2. 移动商人送钱
	if await talk_slot(1, "merchant"):
		expect(app.state.gold >= 200, "merchant-gold", str(app.state.gold))
		await shot("after-merchant")

	# 开局先在村内邀请宋氏兄弟。
	if await talk_slot(3, "song", 900, [0]):
		expect(app.state.party.size() == 5, "song-brothers")
	V.validation_commands(app)
	for label in ["队列", "军师", "刘备"]:
		expect(V.validation_select_label(app, label), "select-" + label)
	while V.validation_is_dialogue(app):
		V.validation_confirm(app)
		await frame()
	expect(app.state.strategist_id == 0xA8, "leader-strategist")
	V.validation_world(app)

	# 5. 村南出口：直接走上出口格（behavior 15），踏步即触发转场
	if await walk_to(390, 397, "lousang-south"):
		await pump_modals()
		expect(app.state.place == 0, "reach-overworld", str(app.state.place))
		await shot("overworld-arrive")
		logline("overworld pos " + str(app.state.x) + "," + str(app.state.y))

	# 6-8. 三攻城
	if not await siege(295, 101, 0, "zhang-liang"):
		fail("battle-zhang-liang")
		return
	if not await siege(274, 122, 1, "zhang-bao"):
		fail("battle-zhang-bao")
		return
	if not await visit_inn():
		fail("inn-before-zhang-jiao")
		return
	if not await siege(292, 156, 2, "zhang-jiao"):
		fail("battle-zhang-jiao")
		return
	if app.state.map_variants.size() > 0:
		expect(app.state.map_variants[0] == 1, "mapvariant-set")

	# 9. 黄巾复战
	if not await prepare_rematch():
		fail("prepare-rematch")
		return
	if not await siege(295, 101, 5, "yellow-turban-rematch"):
		fail("battle-yellow-turban-rematch")
		return

	# 10. 进徐州：直接走上城门格
	if await walk_to(295, 123, "xuzhou-gate"):
		await pump_modals()
		expect(app.state.place == 0x7E, "enter-xuzhou", str(app.state.place))
		await shot("xuzhou-arrive")
		logline("xuzhou pos " + str(app.state.x) + "," + str(app.state.y))

	# 11. 宫殿门：直接走上宫殿门格
	if await walk_to(28, 125, "palace-door"):
		await pump_modals()
		expect(app.state.place == 3, "enter-palace", str(app.state.place))
		await shot("palace-arrive")

	# 12. 徐州二代整殿，直接从正殿走进西厢，不经过一代楼梯。
	if await walk_to(17, 59, "palace-west-passage"):
		expect(app.state.place == 3 and app.state.x == 17 and app.state.y == 59, "west-passage")
		check_west_bed()
		await shot("west-chamber")

	# 13. 陶谦
	if await talk_slot(2, "taoqian", 900, [0]):
		expect(app.state.story_phase == 2, "chapter1-complete", "phase=" + str(app.state.story_phase))
		await shot("chapter1-end")
	logline("route-finished place=" + str(app.state.place) + " pos=" + str(app.state.x) + "," + str(app.state.y))
