extends "res://tests/smoke/campaign_progress_smoke.gd"

## Godot --headless --fixed-fps 60 --path . -s res://tests/smoke/guan_yu_healing_smoke.gd
const Quest = preload("res://game/story/guan_yu_healing.gd")
const BOOK := OfficerLoot.QINGNANG_BOOK


func run() -> void:
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	db = app.database
	store = RecordStore.new(SaveStore.new("user://guan-yu-healing-smoke"))
	test_departure_and_treatment()
	test_late_save()
	Input.action_release("fc_confirm")
	print("GUAN YU checks=", checks, " FAILS=", failures)
	quit(1 if failures else 0)


func doctor():
	return app.world_actors.get_actor(state.place, Quest.DOCTOR_SLOT)


func visit_hall() -> void:
	enter(Quest.HALL, 488, 316, Quest.CHANGSHA)


func visit_house() -> void:
	enter(Quest.HOUSE, 168, 760, Quest.LINGLING)


func check_doctor() -> void:
	var actor = doctor()
	check(actor != null and actor.visible and not NpcMotionRules.can_wander(actor), "华佗在场且不游走")
	if actor:
		check(not app.world_actors.occupied(actor, state, actor.x, actor.y)
				and not app.navigation.can_enter(state, actor.x, actor.y) and face(Quest.DOCTOR_SLOT),
				"华佗不重叠，邻格可交谈")


func test_departure_and_treatment() -> void:
	fresh()
	visit_house()
	check(doctor() == null and face(0), "离队前不出现华佗，保留原猜谜人")
	state.detach_story_member(0xA8)
	state.story_phase = 6
	state.chapter = 5
	state.recruit(0xD5, db)
	state.recruit(0xD7, db)
	for bit in [4, 5, 0x0D, 0x0E, 0x10, 0x11, 0x1A, 0x1E]:
		state.set_flag(F.story_bit(bit), true)
	state.set_flag(F.TAO_QIAN_SUCCESSION, true)
	state.set_flag(0x607E5D, true)
	state.set_flag(0x607F5D, true)
	enter(0x24, 0, 0, 0x5D)
	talk(0)
	check(state.flag(F.story_bit(0x12)) and not state.owns_character(Quest.GUAN_YU), "实际触发关张离队")
	visit_hall()
	talk(0)
	check(state.flag(F.npc_spoken(Quest.HALL, 0)) and not state.flag(F.GUAN_YU_SEEKS_DOCTOR)
			and face(1), "首次拜见保留关兴与桂阳原剧情")
	for cancel in [false, true]:
		check(face(0) and app.try_field_interaction(), "再访关羽")
		for i in 600:
			if app.mode == ScreenMode.MENU:
				break
			tick(i % 6 < 3)
		tick(false)
		check(app.mode == ScreenMode.MENU, "寻医委托出现选择")
		if app.mode != ScreenMode.MENU:
			return
		if cancel:
			app.menu.back.call()
		else:
			app.menu.entries[1].selected.call()
		check(app.mode == ScreenMode.DIALOGUE and app.menu == null and app.dialogue.speaker == Quest.GUAN_YU
				and "军务要紧" in app.dialogue.current, "选否或取消后关羽回应")
		settle()
	check(not state.flag(F.GUAN_YU_SEEKS_DOCTOR), "拒绝不接任务")
	visit_house()
	check(doctor() == null, "拒绝后华佗不提前出现")
	visit_hall()
	talk(0)
	press_a()
	check(state.flag(F.GUAN_YU_SEEKS_DOCTOR) and not state.flag(F.HUA_TUO_CLUE), "接受后连按只重听线索")
	reload_record()
	enter(Quest.WULING, 447, 508)
	talk(0)
	check(state.flag(F.HUA_TUO_CLUE), "武陵守军指路")
	fill_party()
	fill_bags()
	state.give_item(BOOK)
	var roster := state.formation.duplicate()
	var items := state.equipment_bag.duplicate()
	state.zuo_ci_route.assign([Quest.LINGLING, 98, 101])
	enter(Quest.LINGLING, 440, 428)
	check(not GameSearch.has_search_tile(app, 440, 424, true), "见华佗前不能提前取得药囊")
	# 从南门绕过外墙，走实际地形和房门，包含编码行 416 到 414 的跳变。
	for leg in [[2, 1], [3, 7], [0, 15], [3, 10], [0, 5], [3, 2], [0, 2], [3, 1], [0, 1]]:
		for step in leg[1]:
			tick(false, 3)
			if not app.move_direction(leg[0]):
				check(false, "绕城路线受阻 %d,%d" % [state.x, state.y])
				return
			for frame in 240:
				tick(false)
				if app.mode == ScreenMode.WORLD and not app.moving:
					break
	check(state.place == Quest.HOUSE and face(0), "城外可走入民宅，猜谜人未被替换")
	check_doctor()
	talk(Quest.DOCTOR_SLOT)
	press_a()
	check(state.flag(F.HUA_TUO_LOST_BAG) and not state.flag(F.HUA_TUO_INVITED), "连按不能跳过寻药囊")
	reload_record()
	# 两封盟书会重置长沙宫内的对白，在任务中途推进主线再回访。
	fixed_win(0x28)
	fixed_win(0x29)
	check(state.flag(F.place_changed(Quest.HALL)) and state.flag(F.HUA_TUO_LOST_BAG), "收齐盟书保留药囊任务")
	enter(0x24, 0, 0, 0x5D)
	talk(0)
	press_a()
	press_a()
	check(state.map_variants[8] == 1 and state.story_phase == 7, "寻医中仍可入蜀")
	visit_hall()
	talk(0)
	check(state.flag(F.HUA_TUO_LOST_BAG) and not state.flag(F.GUAN_YU_HEALED), "入蜀后仍须找到药囊")

	var tile := Quest.BAG_TILE
	enter(Quest.LINGLING, tile.x, tile.y)
	var zuo_ci = app.world_actors.get_actor(state.place, ZuoCiTrial.SLOT)
	check(zuo_ci != null and Vector2i(zuo_ci.x, zuo_ci.y) != tile, "左慈与调查点共存")
	check(GameSearch.has_search_tile(app, tile.x, tile.y, true)
			and not GameSearch.has_search_tile(app, tile.x + 1, tile.y, true)
			and not GameSearch.has_search_tile(app, tile.x, tile.y, false), "只可在指定位置脚下找到")
	check(press_a() and state.flag(F.HUA_TUO_BAG_FOUND) and app.search_transaction == null,
			"满包按 A 找到药囊")
	press_a()
	reload_record()
	check(not GameSearch.has_search_tile(app, tile.x, tile.y, true) and state.equipment_bag == items,
			"读档不重复调查，不占装备袋")
	visit_house()
	talk(Quest.DOCTOR_SLOT)
	check(not doctor().visible and state.flag(F.HUA_TUO_INVITED), "交还后立即离开民宅")
	reload_record()
	visit_house()
	check(doctor() == null, "读档后华佗已动身")
	visit_hall()
	check_doctor()
	check(face(1), "关兴仍可交谈")
	talk(0)
	check(state.flag(F.GUAN_YU_HEALED) and not doctor().visible and count_item(BOOK) == 2,
			"关羽对弈疗伤，原有青囊书之外另得一本")
	press_a()
	reload_record()
	visit_hall()
	talk(0)
	check(doctor() == null and count_item(BOOK) == 2 and state.formation == roster
			and state.validate() and not state.owns_character(Quest.GUAN_YU), "读档连按不重领，守将不入队")
	for member in state.party:
		check(member.inventory.size() == 8, "满背包无损")


func test_late_save() -> void:
	fresh()
	state.detach_story_member(Quest.GUAN_YU)
	state.detach_story_member(0xAA)
	state.set_flag(F.story_bit(0x12), true)
	state.set_flag(F.place_changed(Quest.HALL), true)
	state.set_flag(F.GUAN_SUO_INTRODUCED, true)
	visit_hall()
	reload_record()
	talk(0)
	check(state.flag(F.GUAN_YU_SEEKS_DOCTOR), "盟书剧情已过的存档可补接")
	var first: Vector2i = Quest.HOUSE_SPOTS[0]
	enter(Quest.HOUSE, first.x, first.y, Quest.LINGLING)
	check_doctor()
	check(Vector2i(doctor().x, doctor().y) != first, "队伍占位时华佗换位")
	talk(Quest.DOCTOR_SLOT)
	enter(Quest.LINGLING, 440, 424)
	GameSearch.search(app)
	settle()
	check(state.flag(F.HUA_TUO_BAG_FOUND), "菜单调查也能取得药囊")
	visit_house()
	talk(Quest.DOCTOR_SLOT)
	visit_hall()
	reload_record()
	check_doctor()
	check(face(0) and face(1) and face(2), "关羽、关兴与关索均可交谈")
	talk(Quest.DOCTOR_SLOT)
	check(count_item(BOOK) == 1 and state.flag(F.GUAN_YU_HEALED) and face(2), "也可以找华佗触发，关索仍在")
	state.remove_item(BOOK)
	visit_hall()
	talk(0)
	check(count_item(BOOK) == 0 and doctor() == null, "丢弃奖励后不会再发")
