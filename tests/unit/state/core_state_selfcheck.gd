extends SceneTree

const GameStateScript := preload("res://game/state/game_state.gd")
const GameMarchScript := preload("res://game/world/game_march.gd")
const CampaignContractsScript := preload("res://game/story/campaign_contracts.gd")

var _fails := 0

func _ok(cond: bool, label: String) -> void:
	if cond:
		print("  ok  ", label)
	else:
		_fails += 1
		printerr("  FAIL ", label)

func _check_story_reserves() -> void:
	var db: RomDatabase = RomDatabase.load_data()
	var team := GameState.new_game()
	for id in [0xAC, 0xAD]:
		_ok(team.recruit(id, db)[0] and team.has_character(id), "关兴、张苞入队 %02X" % id)
	team.strategist_id = 0xAC
	for id in [0xAC, 0xAD]:
		_ok(team.store_member(id)[0] and team.is_in_reserve(id) and not team.has_character(id),
				"关兴、张苞可寄存 %02X" % id)
	_ok(team.strategist_id == -1, "寄存关兴时解除其军师任命")
	team = GameState.from_dict(team.to_dict())
	for id in [0xAD, 0xAC]:
		var index: int = team.reserve.find(id)
		_ok(index >= 0 and team.dismiss_reserve(index) == [false, 0x74], "寄存后仍不可遣散 %02X" % id)
		var cap := NostalgicOfficer.army_cap(db.character(id), team.level)
		_ok(index >= 0 and team.withdraw_member(index, cap, db) and team.has_character(id)
				and not team.is_in_reserve(id), "读档后可取回 %02X" % id)
	_ok(team.validate() and team.reserve.is_empty(), "关兴、张苞取回后队列有效")


func _initialize() -> void:
	_check_story_reserves()
	var state = GameStateScript.new_game(true)
	_ok(state.party.size() == 3, "party size 3")
	var ids := []
	for m in state.party:
		ids.append(m.id)
	_ok(ids == [0xA8, 0xA9, 0xAA], "party ids A8/A9/AA -> %s" % [ids])
	_ok(state.formation == [0xA8, 0xA9, 0xAA], "formation order 02,00,01 显示序")
	for i in 3:
		var m = state.party[i]
		_ok(m.inventory.is_empty() and m.equipment_bag.is_empty() and m.weapon == [0x109, 0x11D, 0x113][i]
				and m.armor == 0x124 and m.helmet == 0x12C and m.shield == 0x131 and m.accessory == 0,
			"member %d 开局仅穿戴本系初级套装" % i)
	_ok(state.party[0].physical_slot == 2 and state.party[1].physical_slot == 0 and state.party[2].physical_slot == 1,
		"physicalSlot 2/0/1")
	print("  info maximumSoldiers=", [state.party[0].maximum_soldiers, state.party[1].maximum_soldiers, state.party[2].maximum_soldiers],
		" soldiers=", [state.party[0].soldiers, state.party[1].soldiers, state.party[2].soldiers])
	_ok(state.flags.size() == 9 and state.flags[0] == 0x6505 and state.flags[8] == 0x654E,
		"initial flags 9 项 (0x6505..0x654E)")
	_ok(state.returns.size() == 2, "returns size 2")
	if state.returns.size() == 2:
		_ok(state.returns[0].x == 311 and state.returns[0].y == 121 and state.returns[0].place == 0 and state.returns[0].direction == 2,
			"return[0] (311,121,place0,dir2)")
		_ok(state.returns[1].x == 380 and state.returns[1].y == 377 and state.returns[1].place == 0x7F,
			"return[1] (380,377,place0x7F)")
	_ok(state.map_variants.size() == 256, "mapVariants 256")
	_ok(typeof(state.map_variants[0]) == TYPE_INT and state.map_variants[0] == 0
		and typeof(state.map_variants[255]) == TYPE_INT, "mapVariants 元素=int 0（非 null，§2.18）")
	_ok(state.shared_item_slots.size() == 0xC8 and typeof(state.shared_item_slots[0]) == TYPE_INT,
		"sharedItemSlots 200×int 0（非 null，§2.18）")
	_ok(GameMarchScript.pixels_per_frame(state) == 1, "默认行军 1px/frame（无加速旗）")
	var flags_cls = CampaignContractsScript.CampaignFlags
	_ok(flags_cls.place_entered(5) == ((0x6700 + 5) << 8) | 2, "CampaignFlags.PlaceEntered(5) 位布局")
	# Validate 对新档必须通过（注意 push_error 版 false 才算失败）
	var stderr_guard = state.validate()
	_ok(stderr_guard == true, "NewGame 状态通过 Validate()")
	if _fails == 0:
		print("SMOKE A OK")
		quit(0)
	else:
		printerr("SMOKE A FAILS=", _fails)
		quit(1)
