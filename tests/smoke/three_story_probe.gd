extends SceneTree

const Flags = CampaignContracts.CampaignFlags
var app
var fails := 0

func _initialize():
	run.call_deferred()

func check(value, label):
	print("PASS " if value else "FAIL ", label, " party=", app.state.formation, " chapter=", app.state.chapter)
	if not value:
		fails += 1

func trigger(address):
	GameDialogue.prepend_actions(app, app.campaign.resolve_callback(address, app.state))
	GameDialogue.pump_actions(app)

func run():
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var s := GameState.new_game()
	s.place = 0x1D
	s.chapter = 4
	s.recruit(0xD6, app.database)
	s.strategist_id = 0xD6
	s.set_flag(Flags.story_bit(4), true)
	NativeSmokeDriver.validation_use_fixture_state(app, s)
	check(s.formation.has(0xD6), "徐庶在队")
	trigger(0xAC1F)
	check(s.flag(Flags.story_bit(0x11)) and s.story_phase == 6 and not s.formation.has(0xD6), "徐庶离队剧情")
	for i in 300:
		if s.member(0xD6) == null:
			break
		if app.dialogue != null:
			app.dialogue.complete_typing_for_validation()
			app.dialogue.continue_page()
		await process_frame
	check(not s.owns_character(0xD6) and s.strategist_id != 0xD6 and s.validate(), "徐庶离队并解除军师")
	var wake = app.campaign.resolve_callback(CampaignKeyEvents.KONG_MING_WAIT_SUCCESS, s)
	for action in wake:
		if action.kind == CampaignContracts.CampaignActionKind.SET_FLAG:
			s.set_flag(action.id, action.value != 0)
	check(s.flag(Flags.story_bit(0x10)), "孔明等候成功标记")
	trigger(0xAD55)
	check(s.formation.has(0xD5) and s.flag(Flags.story_bit(0x1E)) and s.validate(), "诸葛亮入队")
	trigger(0xAE81)
	check(s.flag(Flags.story_bit(0x0A)) and s.general_state(0x9D, app.database.character(0x9D)) == 0x98, "庞统遭遇开启")
	trigger(0xAEA8)
	check(s.formation.has(0x9D) and s.validate(), "庞统入队")
	var saved := GameState.from_dict(s.to_dict())
	check(saved.formation.has(0xD5) and saved.formation.has(0x9D) and not saved.owns_character(0xD6) and saved.validate(), "读档")
	print("FAILS=", fails)
	quit(fails)
