extends "res://tests/smoke/campaign_progress_smoke.gd"

## Godot --headless --fixed-fps 60 --path . -s res://tests/smoke/npc_dialogue_smoke.gd
const FAN := OfficerLoot.WHITE_FEATHER_FAN
const TAVERN := 0x0D
var output := ""


func run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	db = app.database
	store = RecordStore.new(SaveStore.new("user://npc-dialogue-smoke"))
	output = OS.get_environment("DIALOGUE_OUTPUT")
	if not output.is_empty() and DisplayServer.get_name() != "headless":
		app.ui_scene.frozen = true
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1152, 648)
		await process_frame
	for instant in [false, true]:
		GameplaySettings.settings.instant_dialogue = instant
		await _tavern(instant)
		await _revisits()
		print("NPC instant=", instant, " checks=", checks, " failures=", failures)
	Input.action_release("fc_confirm")
	quit(1 if failures else 0)


func _capture(tag: String) -> void:
	if not output.is_empty() and DisplayServer.get_name() != "headless" and GameplaySettings.instant_dialogue():
		app.late_update()
		await RenderingServer.frame_post_draw
		await app.capture_frame_async(output.path_join(tag + ".png"))


func _read() -> String:
	for frame in 500:
		var panel: DialoguePanel = app.field_talk_body
		if panel != null and not panel.is_typing and app.field_dialogue_delay_frames == 0:
			return panel.current
		tick(false)
	check(false, "等不到交谈正文")
	return ""


func _walk(direction: int, steps: int) -> void:
	for i in steps:
		if not app.move_direction(direction):
			check(false, "酒馆行走受阻 (%d, %d)" % [state.x, state.y])
			return
		for frame in 130:
			tick(false)
			if not app.moving and app.mode == ScreenMode.WORLD:
				break


func _approach_guest() -> bool:
	var guest = app.world_actors.get_actor(TAVERN, 1)
	# 酒客能走到紧贴北墙的位置，不能照着出生点一直向上走。
	for step in 16:
		var dx: int = guest.x - state.x
		var dy: int = guest.y - state.y
		var direction := 0 if dy < 0 else 2
		if dx != 0:
			direction = 1 if dx > 0 else 3
		if absi(dx) + absi(dy) == 1:
			state.direction = direction
			return true
		_walk(direction, 1)
	return false


func _tavern(instant: bool) -> void:
	fresh()
	if instant:
		state.story_phase = 5
		state.set_flag(F.story_bit(0x0B), true)
		state.recruit(0xD7, db)
		state.give_item(FAN)
	fill_bags()
	var initial := count_item(FAN)
	GameplaySettings.settings.walk_through_walls = false
	enter(0, 188, 178)
	_walk(0, 1)
	check(state.place == TAVERN, "从大地图进入酒馆")
	if state.place != TAVERN:
		return
	_walk(0, 1)
	_walk(1, 1)
	_walk(0, 7)
	_walk(1, 3)
	check(npc_reply(1).id == 0 and not app.move_direction(0), "普通模式隔墙不能领奖")
	GameplaySettings.settings.walk_through_walls = true
	check(_approach_guest() and state.y <= 532, "穿过酒馆北墙找到酒客")
	check(count_item(FAN) == initial, "走到酒客面前不会自动领奖")
	check(app.try_field_interaction(), "面向密室酒客交谈")
	var first := _read()
	check(first.contains("科技") and first.contains("穿") and first.contains("墙"), "首次见面 " + first)
	await _capture("tavern")
	tick(true)
	tick(false)
	var gift := _read()
	check(gift.ends_with("\n获得了白羽扇！"), "赠扇提示 " + gift)
	await _capture("fan")
	tick(true, 90)
	tick(false)
	settle()
	check(state.flag(F.TAVERN_FAN_RECEIVED) and count_item(FAN) == initial + 1, "满背包只领一把白羽扇")
	check(face(1) and app.try_field_interaction(), "再次交谈")
	check(_read().contains("扇子都给你了"), "密室再次交谈不重播赠礼")
	await _capture("again")
	settle()
	reload_record()
	enter(TAVERN, 490, 530)
	check(face(1) and app.try_field_interaction(), "读档后再访")
	check(_read().contains("扇子都给你了"), "存档保留已赠扇标志")
	settle()
	check(count_item(FAN) == initial + 1, "读档后不重复赠扇")
	GameplaySettings.settings.walk_through_walls = false


func _text(slot: int) -> String:
	var action := npc_reply(slot)
	if action.id < 0:
		return str(action.text)
	var ctx: RomTextContext = GameDialogue.create_rom_dialogue_context(app, action.id)
	ctx.speaker_id = app.world_actors.definition(app.world_actors.get_actor(state.place, slot)).general_id
	return app.format_rom_text(db.dialogue(action.id), ctx)


func _revisits() -> void:
	fresh()
	enter(0x7E)
	var warning := _text(6)
	check(warning.contains("张梁") and _text(0).contains("陶谦"), "初到徐州保留原有军情")
	state.set_flag(SiegeRules.ownership_flag(0), true)
	check(_text(6).contains("换下来"), "青州初胜后原地再问")
	state.set_flag(F.map_variant(0), true)
	check(_text(6).contains("又丢") and _text(7).contains("三兄弟"), "反攻时不能提前报捷")
	state.set_flag(F.map_variant(0), false)
	state.set_flag(SiegeRules.ownership_flag(3), true)
	check(_text(5).contains("报了仇") and _text(0).contains("陶谦"), "平黄巾并不等于接掌徐州")
	state.set_flag(F.TAO_QIAN_SUCCESSION, true)
	check(_text(0).contains("托付") and not _text(7).contains("占了"), "让位后徐州百姓改口")
	check(face(0) and app.try_field_interaction(), "徐州百姓对话")
	check(_read().contains("托付"), "实显新对白")
	await _capture("xuzhou")
	settle()
	reload_record()
	enter(0x7E)
	check(_text(0).contains("托付"), "读档重返徐州")
	enter(0x7F)
	talk(3)
	check(state.owns_character(0x0A) and state.owns_character(0x0B), "迟招宋家兄弟仍能入队")
	fresh()
	enter(0x7E)
	check(_text(6) == warning, "开新局不继承上局对白")

	enter(0x71)
	check(_text(4).contains("两池之间"), "保留发丘印线索")
	state.set_flag(F.FAQIU_SEAL_FOUND, true)
	check(_text(4).contains("找到了"), "发丘印领取后原地再问")
	enter(0x6A)
	check(_text(5).contains("投奔"), "放袁术")
	state.set_flag(F.YUAN_SHU_EXECUTED, true)
	check(_text(5).contains("报仇"), "斩袁术")
	state.set_flag(SiegeRules.ownership_flag(0x48), true)
	check(_text(5).contains("退去"), "击退袁军后仍须平冀州")
	state.set_flag(F.story_bit(4), true)
	check(_text(5).contains("袁绍败了"), "平冀州后停止报敌情")
	enter(0x62)
	check(_text(2).contains("拿下长沙"), "冀州已定，长沙尚未攻下")
	state.set_flag(SiegeRules.ownership_flag(0x1F), true)
	check(_text(2).contains("打下来了"), "长沙战后")

	fresh()
	enter(CaoCaoTomb.CHENGDU)
	check(_text(5).contains("病得很重") and not CaoCaoTomb.open(state), "成都报丧前只谈曹操病情")
	state.set_flag(F.story_bit(0x12), true)
	check(_text(5).contains("病得很重") and not CaoCaoTomb.open(state), "关张离队不提前泄露墓址")
	state.set_flag(F.place_changed(CaoCaoTomb.CHENGDU), true)
	enter(CaoCaoTomb.CHENGDU)
	check(_text(5).contains("摸金校尉") and _text(5).contains("冀州城"), "成都报丧后改说冀州墓道")
	state.set_flag(F.CAO_CAO_JOINED, true)
	check(_text(5).contains("马蹄声") and not _text(5).contains("封门石"), "曹操入队后改说冀州来信")

	fresh()
	state.set_flag(F.story_bit(0x12), true)
	state.set_flag(F.place_changed(0x64), true)
	enter(0x64)
	check(_text(4).contains("零陵、武陵"), "吴军占两城")
	state.set_flag(F.story_bit(0x13), true)
	check(_text(4).contains("武陵还在"), "先夺回零陵")
	state.set_flag(F.story_bit(0x13), false)
	state.set_flag(F.story_bit(0x14), true)
	check(_text(4).contains("零陵还在"), "先夺回武陵")
	state.set_flag(F.story_bit(0x13), true)
	check(_text(4).contains("都收复"), "原地收齐两城的消息")
	enter(0x64)
	check(npc_reply(4).id == 0x1CA, "重进场景仍使用原有战后对白")
	enter(0x5C)
	check(_text(5).contains("渡不过去"), "建安水路未通")
	state.set_flag(F.place_changed(0x5C), true)
	check(_text(5).contains("堵住了"), "水口堵住后")
	enter(0x52)
	check(_text(1).contains("集结") and _text(4).contains("设伏"), "未开放的终战不能算已胜")
	state.set_flag(F.story_bit(0x1D), true)
	check(_text(1).contains("捷报") and not _text(6).contains("只要"), "终战后回访")
