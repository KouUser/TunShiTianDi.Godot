extends RefCounted
class_name CampaignKeyEvents

const KONG_MING_WAIT_SUCCESS: int = 0x11000D
const KONG_MING_WAIT_INTERRUPTED: int = 0x11000E
const ACCEPT_BOMB: int = 0x11000F
const DECLINE_BOMB: int = 0x110010
const ANSWER_A6A8_YES: int = 0x110011
const ANSWER_A6A8_NO: int = 0x110012
const ANSWER_A995_YES: int = 0x110013
const ANSWER_A995_NO: int = 0x110014
const ANSWER_A7FB_YES: int = 0x110015
const ANSWER_A7FB_NO: int = 0x110016
const ANSWER_A7FB_SECOND_YES: int = 0x110017
const ANSWER_A7FB_SECOND_NO: int = 0x110018
const YUAN_SHU_SPARED: int = 0x110019
const YUAN_SHU_PURSUED: int = 0x11001A
const ACCEPT_PIRATE_REQUEST: int = 0x11001B
const DECLINE_PIRATE_REQUEST: int = 0x11001C
const ACCEPT_FLOOD_PLAN: int = 0x11001D
const DECLINE_FLOOD_PLAN: int = 0x11001E
const CLAIM_KONG_MING_PRESENT: int = 0x11001F
const CLAIM_KONG_MING_ABSENT: int = 0x110021
const ACCEPT_MA_BROTHERS: int = 0x110022
const DECLINE_MA_BROTHERS: int = 0x110023
const ACCEPT_NIGHT_REST: int = 0x110024
const DECLINE_NIGHT_REST_FIRST: int = 0x110025
const DECLINE_NIGHT_REST_SECOND: int = 0x110026
const ACCEPT_BROTHERS_GARRISON: int = 0x110027
const DECLINE_BROTHERS_GARRISON: int = 0x110028
const ANSWER_A6D6_YES: int = 0x110029
const ANSWER_A6D6_NO: int = 0x11002A
const KONG_MING_ENLISTED: int = 0x110031
const PANG_TONG_RECRUIT_FAILED: int = 0x110032
const MA_BROTHERS_FIRST_JOINED: int = 0x110033
const MA_BROTHERS_FIRST_FAILED: int = 0x110034
const MA_BROTHERS_SECOND_FAILED: int = 0x110035
const BOMB_GIVEN: int = 0x110038
const BOMB_FAILED: int = 0x110039
const PIRATE_GIFT_GIVEN: int = 0x11003C
const ANSWER_A497_YES: int = 0x11003E
const ANSWER_A497_NO: int = 0x11003F
const YES_RECRUIT: int = 0x110001
const NO_RECRUIT: int = 0x110005
const YES_KONG_MING_WAIT: int = 0x110006
const NO_KONG_MING_WAIT: int = 0x110007
const COURT_PLACES: Array = [0x7E, 0x6F, 0x6A, 0x66, 0x64, 0x5D, 0x57, 0x51]

var db = null
var active_npc: RomData.RomNpc
var recruit_item_to_consume = null  # 招募成功后才从原持有人的背包中移除信函。
var recruit_story_bit: int = -1
var yuan_shu_questions_remaining: int = 0


func _init(db_) -> void:
	db = db_


static func story_phase(context) -> int:
	var state = context if context is GameState else null
	return 1 if state == null else state.story_phase


func try_key_npc_visibility(npc, context) -> Array:
	# visible 仍携带其当前值（初值 true），照抄不可“顺手归零”。
	var visible := true
	if npc.place == 0x19:
		# $A9E9 switches all four deployments, including two overlapping D5 sprites.
		var phase := story_phase(context)
		if npc.slot == 2:
			visible = phase < 6
			return [true, visible]
		if npc.slot == 3:
			visible = false
			return [true, visible]
		if npc.slot == 0:
			visible = phase >= 6
			return [true, visible]
		if npc.slot == 1:
			visible = phase >= 6 and context.flag(CampaignContracts.CampaignFlags.place_changed(0x19)) and not context.flag(CampaignContracts.CampaignFlags.story_bit(0x10))
			return [true, visible]
	if npc.place == 0x1B and npc.slot == 0:
		visible = context.flag(CampaignContracts.CampaignFlags.story_bit(7)) and not context.flag(CampaignContracts.CampaignFlags.story_bit(0x10))
		return [true, visible]
	if npc.place == 0x1D and npc.general_id == 0xD5:
		visible = bit(context, 0x10) and not owns_officer(context, 0xD5)
		return [true, visible]
	if npc.place == 0x10 and npc.slot == 0:
		visible = not context.flag(CampaignContracts.CampaignFlags.story_bit(9))
		return [true, visible]
	return [false, visible]


func adjust_key_npc_text(npc, context, text: int) -> int:
	if npc.place == 0x19 and npc.slot == 0:
		if context.flag(CampaignContracts.CampaignFlags.story_bit(0x10)):
			return 0x1C3
		if context.flag(CampaignContracts.CampaignFlags.story_bit(0x0F)) and not context.flag(CampaignContracts.CampaignFlags.place_changed(0x19)):
			return 0x1B7
	if npc.place == 0x68 and npc.slot == 0 and context.flag(CampaignContracts.CampaignFlags.map_variant(0x0D)):
		return 0x2A8
	return text


func resolve_key_event(address: int, context):
	# 由 CM 主分派器保留（见文件头契约）。
	match address:
		0xA47C:
			# A47C moves actor3 west to screen X=F0, then marks the departure.
			var leave = CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.NPC_EXIT, 0, 2)
			leave.place = 0x74
			leave.x = 0xF0
			return [leave, act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x677408, 1)]
		0xA497:
			return prompt(ANSWER_A497_YES, ANSWER_A497_NO)
		ANSWER_A497_YES:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x0EA)
		ANSWER_A497_NO:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x0EB)
		0xA949:
			# The original relocates its code to RAM, switches to bank0E,
			# loads B680 + currentLevel*3 into total EXP, then enters E931.
			# -1 requests the shared native progression's next threshold;
			# it is not an instruction to increment the level directly.
			return one(CampaignContracts.CampaignActionKind.SET_EXPERIENCE, 0, -1)
		0xAF0E:
			if bit(context, 0x12):
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x222)
			var garrison = one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x22A, int(DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY))
			if not bit(context, 0x1A):
				garrison.append(act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x185))
				return garrison
			if not owns_officer(context, 0xD5):
				garrison.append(act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x2CD))
				return garrison
			garrison.append(act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x348, int(DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY)))
			garrison.append(act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x223))
			garrison.append(prompt_action(ACCEPT_BROTHERS_GARRISON, DECLINE_BROTHERS_GARRISON))
			return garrison
		DECLINE_BROTHERS_GARRISON:
			return [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x224), prompt_action(ACCEPT_BROTHERS_GARRISON, DECLINE_BROTHERS_GARRISON)]
		ACCEPT_BROTHERS_GARRISON:
			# AF62-B09F owns225, source fades/reload, physical-slot
			# departure, three reporting actors and final city commit.
			return one(CampaignContracts.CampaignActionKind.GUAN_ZHANG_DEPARTURE)
		0xA576:
			return with_pending_court([
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(6), 1),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.place_exited(0x0A), 0),
				_return_point_action(0x6F, 2, 475, 187),
				act(CampaignContracts.CampaignActionKind.HEAL_PARTY, 0, 1),
				_teleport_action(52, 21, 1),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x120),
			], 0x6F)
		0xA903:
			return [
				# E8CA redraws before battle. The caller token survives BeginBattle's cancel.
				act(CampaignContracts.CampaignActionKind.NIGHT_BATTLE_REDRAW),
				act(CampaignContracts.CampaignActionKind.START_BATTLE, 0x17, address),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x17C, int(DialogueWaitRules.DialogueWait.AUTOMATIC)),
				act(CampaignContracts.CampaignActionKind.YUAN_SHANG_DEPARTURE),
			]
		0xAADF:
			return prompt(ACCEPT_NIGHT_REST, DECLINE_NIGHT_REST_FIRST)
		DECLINE_NIGHT_REST_FIRST:
			return [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x1A1), prompt_action(ACCEPT_NIGHT_REST, DECLINE_NIGHT_REST_SECOND)]
		ACCEPT_NIGHT_REST:
			var sleeping_ambush: Array = [
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x19F), act(CampaignContracts.CampaignActionKind.NIGHT_REST),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x1A0), act(CampaignContracts.CampaignActionKind.NIGHT_BATTLE_REDRAW),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x0D), 1),
			]
			sleeping_ambush.append_array(night_ambush(context))
			return sleeping_ambush
		DECLINE_NIGHT_REST_SECOND:
			var waking_ambush: Array = [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x1A2),
				act(CampaignContracts.CampaignActionKind.NIGHT_BATTLE_REDRAW), act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x0D), 1)]
			waking_ambush.append_array(night_ambush(context))
			return waking_ambush
		0xAB55:
			return night_ambush(context)
		0xB11E:
			if context.flag(0x673108):
				if territory(context, 0x27) and context.flag(CampaignContracts.CampaignFlags.place_entered(0x31)):
					return [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x216), act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x1A), 1)]
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x215)
			var iron = take_material(context, 0x1D)
			if iron == null:
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x213)
			return [
				iron, act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x673108, 1),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.place_entered(0x31), 0),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x214, int(DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY)), act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x215),
			]
		0xAABB:
			return one(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(7), 1)
		0xAAD7:
			return one(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x0F), 1)
		0xAA39:
			if context.flag(CampaignContracts.CampaignFlags.story_bit(0x10)):
				return kong_ming_reply(0x1BF)
			return [
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x1BA),
				# The question asks whether to wake him. NO is the patient choice.
				prompt_action(NO_KONG_MING_WAIT, YES_KONG_MING_WAIT),
			]
		NO_KONG_MING_WAIT:
			return kong_ming_reply(0x1BB)
		YES_KONG_MING_WAIT:
			var wait = CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.KONG_MING_PATIENT_WAIT, KONG_MING_WAIT_INTERRUPTED, 400)
			wait.complete_callback = KONG_MING_WAIT_SUCCESS
			return [wait]
		KONG_MING_WAIT_INTERRUPTED:
			return kong_ming_reply(0x1BD)
		KONG_MING_WAIT_SUCCESS:
			var awakened: Array = [
				act(CampaignContracts.CampaignActionKind.KONG_MING_WAKE, 0x1BE),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x10), 1),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x671D08, 0),
				act(CampaignContracts.CampaignActionKind.INCREMENT_CITY_BYTE, 0x1D),
			]
			awakened.append_array(pending_court_actions(0x64))
			awakened.append_array(court_actions(0x64))
			awakened.append(act(CampaignContracts.CampaignActionKind.KONG_MING_RETURN_WAIT))
			return awakened
		0xAD55:
			if owns_officer(context, 0xD5):
				return empty()
			if not context.flag(CampaignContracts.CampaignFlags.story_bit(0x10)):
				return missing(address, "Zhuge Liang's Jingzhou arrival requires the completed patient third visit.")
			return one_recruit(0xD5, KONG_MING_ENLISTED, 0, context.place, -1 if active_npc == null else active_npc.slot)
		KONG_MING_ENLISTED:
			var enlist_kong_ming: Array = []
			write_original_city_state(enlist_kong_ming, 0x33)
			enlist_kong_ming.append(act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x1E), 1))
			enlist_kong_ming.append_array(pending_court_actions(0))
			return enlist_kong_ming
		0xA3B6:
			var han_state = context if context is GameState else null
			if han_state == null or han_state.formation.size() == 0 or han_state.formation[0] != 0x38:
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x26C)
			if context.flag(CampaignContracts.CampaignFlags.map_variant(1)):
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x26A)
			return [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x268), act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.map_variant(1), 1)]
		0xA878:
			return prompt(ACCEPT_BOMB, DECLINE_BOMB)
		ACCEPT_BOMB:
			var bomb: Array = [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x174, int(DialogueWaitRules.DialogueWait.AUTOMATIC))]
			bomb.append_array(one_gift(0x1B, BOMB_GIVEN, BOMB_FAILED))
			return bomb
		BOMB_GIVEN:
			return one(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(9), 1)
		BOMB_FAILED:
			var no_bomb: Array = []
			write_original_city_byte(no_bomb, 0x10, 0)
			return no_bomb
		DECLINE_BOMB:
			var decline_bomb: Array = [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x172)]
			write_original_city_byte(decline_bomb, 0x10, 0)
			return decline_bomb
		0xA8EE:
			# 徐庶确认加入后才关闭洞窟招募。拒绝或招募失败都允许再次询问。
			return prompt(YES_RECRUIT, NO_RECRUIT)
		0xA8D7:
			return one(CampaignContracts.CampaignActionKind.ZHOU_CANG_PASSAGE)
		0xA463, 0xA4D8:
			recruit_story_bit = 2 if address == 0xA463 else 3
			return prompt(YES_RECRUIT, NO_RECRUIT)
		0xA971:
			return with_pending_court([act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(4), 1), act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x671D08, 0)], 0x64 if bit(context, 5) else 0x66)
		0xA83F:
			return one(CampaignContracts.CampaignActionKind.OPEN_BOHAI_BRIDGE_PASS)
		0xA73E:
			var retreat: Array = [
				act(CampaignContracts.CampaignActionKind.SET_CHAPTER, 0, 3),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.map_variant(4), 4),
			]
			write_original_city_state(retreat, 0x0B)
			write_original_city_state(retreat, 0x6D)
			write_original_city_state(retreat, 0x6E)
			var retreat_state = context if context is GameState else null
			var zhang_fei = null if retreat_state == null else retreat_state.member(0xAA)
			if retreat_state != null and retreat_state.is_alive(zhang_fei):
				yuan_shu_questions_remaining = 4
				retreat.append(act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x159, int(DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY)))
				retreat.append(act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x15A))
				retreat.append(prompt_action(YUAN_SHU_SPARED, YUAN_SHU_PURSUED))
			return with_pending_court(retreat, 0x6A)
		YUAN_SHU_SPARED:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x15B)
		YUAN_SHU_PURSUED:
			yuan_shu_questions_remaining -= 1
			if yuan_shu_questions_remaining > 0:
				return [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x15A), prompt_action(YUAN_SHU_SPARED, YUAN_SHU_PURSUED)]
			return [
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x15D),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.general_available(0x1B), 0),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.YUAN_SHU_EXECUTED, 1),
			]
		0xA449:
			return [act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x677804, 1),
				_npc_exit_action(0, 3, context.place, 0)]
		0xA4F1:
			return [act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x677104, 1),
				_npc_exit_action(0, 3, context.place, 0)]
		0xA50B:
			return [act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x67F102, 1),
				_npc_exit_action(6, 3, context.place, 0)]
		0xAC1F:
			if not context.flag(CampaignContracts.CampaignFlags.story_bit(4)):
				if context.flag(0x671D08):
					return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x2A4)
				return [act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x671D08, 1), act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x2A3)]
			if context.flag(CampaignContracts.CampaignFlags.story_bit(0x11)):
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x187)
			if not owns_officer(context, 0xD6):
				if context.flag(0x671D08):
					return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x187)
				return [act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x671D08, 1), act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x186)]
			return [
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x11), 1),
				CampaignContracts.CampaignAction.officer_status(OfficerStatus.Id.XU_SHU, OfficerStatus.STATIONED),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x676402, 0),
				act(CampaignContracts.CampaignActionKind.SET_CHAPTER, 0, 5),
				# $AC98 removes6090 entry before311; $ACB2 clears
				# physical identity/status afterwards, without unequipping.
				act(CampaignContracts.CampaignActionKind.REMOVE_FROM_FORMATION, 0xD6),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x671D08, 1),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x311),
				act(CampaignContracts.CampaignActionKind.REMOVE_PARTY, 0xD6, int(CampaignContracts.CampaignDepartureInventory.PRESERVE)),
			]
		0xAD3E:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x316 if context.flag(CampaignContracts.CampaignFlags.story_bit(0x1E)) else 0x315)
		0xAD09:
			if context.flag(CampaignContracts.CampaignFlags.story_bit(0x13)) and context.flag(CampaignContracts.CampaignFlags.story_bit(0x14)):
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x279)
			if context.flag(0x679D08):
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x22E)
			return [act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x679D08, 1), act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x22B, int(DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY)), act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x22E)]
		0xAD6C:
			# $AD77-$AD7C clears the deployed NPC and writes63D6=00.
			# Clear the older boolean90 alias as well as replacing any
			# exact80/C0 state left by earlier recruitment/departure.
			return [
				_npc_exit_action(6, 1, context.place, 0),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.general_available(0xD6), 0),
				CampaignContracts.CampaignAction.officer_status(OfficerStatus.Id.XU_SHU, OfficerStatus.ABSENT),
			]
		0xAEDE:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x20A if context.flag(CampaignContracts.CampaignFlags.story_bit(0x15)) else 0x209)
		0xAF06:
			return pending_court_actions(0x5D)
		0xB0AE:
			var enter_shu: Array = [
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x265, int(DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY)),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x266, int(DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY)),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x267, int(DialogueWaitRules.DialogueWait.AUTOMATIC)),
				act(CampaignContracts.CampaignActionKind.WAIT_FRAMES, 0, 300), act(CampaignContracts.CampaignActionKind.WAIT_DIALOGUE_INPUT),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x27E),
				act(CampaignContracts.CampaignActionKind.SET_CHAPTER, 0, 6), act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.map_variant(8), increment_map_variant(context, 8)),
			]
			enter_shu.append_array(pending_court_actions(0))
			return enter_shu
		0xB169:
			return alliance_letter(context, 0x13, 0x63, 0x14)
		0xB18A:
			return alliance_letter(context, 0x14, 0x62, 0x13)
		0xB1A8:
			return prompt(ACCEPT_MA_BROTHERS, DECLINE_MA_BROTHERS)
		ACCEPT_MA_BROTHERS:
			var ma_brothers: Array = [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x08E, int(DialogueWaitRules.DialogueWait.AUTOMATIC))]
			ma_brothers.append_array(one_recruit(0xB0, MA_BROTHERS_FIRST_JOINED, MA_BROTHERS_FIRST_FAILED))
			return ma_brothers
		MA_BROTHERS_FIRST_JOINED:
			return one_recruit(0xB1, 0, MA_BROTHERS_SECOND_FAILED)
		MA_BROTHERS_FIRST_FAILED:
			return [
				CampaignContracts.CampaignAction.unlock(OfficerStatus.Id.MA_CHAO),
				CampaignContracts.CampaignAction.unlock(OfficerStatus.Id.MA_DAI),
			]
		MA_BROTHERS_SECOND_FAILED:
			return [
				CampaignContracts.CampaignAction.unlock(OfficerStatus.Id.MA_DAI),
			]
		DECLINE_MA_BROTHERS:
			return [
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x08F),
				CampaignContracts.CampaignAction.unlock(OfficerStatus.Id.MA_CHAO),
				CampaignContracts.CampaignAction.unlock(OfficerStatus.Id.MA_DAI),
			]
		0xB1E3:
			return [CampaignContracts.CampaignAction.officer_status(OfficerStatus.Id.LU_BU_AMBUSH, OfficerStatus.ABSENT)]
		0xB1EB:
			if context.flag(CampaignContracts.CampaignFlags.story_bit(0x16)):
				return finish_flood_plan(context)
			var materials: Array = []
			var branch = take_material(context, 0x1E)
			var nitrate = take_material(context, 0x1F)
			# 旧档可能已交掉唯一的老树枝。仅在原采集点已领取且所有背包均无树枝时认作已交。
			var branch_delivered: bool = branch == null and context is GameState and context.flag(
				ChestMapRules.hidden_flag_key(ChestMapRules.find_hidden_at(324, 451).slot))
			if nitrate != null and (branch != null or branch_delivered):
				if branch != null:
					materials.append(branch)
				materials.append(nitrate)
				materials.append(act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x16), 1))
			materials.append(act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x236))
			materials.append(prompt_action(ACCEPT_FLOOD_PLAN, DECLINE_FLOOD_PLAN))
			return materials
		ACCEPT_FLOOD_PLAN:
			var flood: Array = [act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x675C20, 1), act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x237)]
			if context.flag(CampaignContracts.CampaignFlags.story_bit(0x16)):
				flood.append(act(CampaignContracts.CampaignActionKind.WAIT_DIALOGUE_INPUT))
				flood.append_array(finish_flood_plan(context))
			return flood
		DECLINE_FLOOD_PLAN:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x264)
		0xB2C7:
			return prompt(ACCEPT_PIRATE_REQUEST, DECLINE_PIRATE_REQUEST)
		ACCEPT_PIRATE_REQUEST:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x257)
		DECLINE_PIRATE_REQUEST:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x258)
		0xB2DC:
			if context.flag(0x675820):
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x25A)
			var pirate_gift: Array = [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x349, int(DialogueWaitRules.DialogueWait.AUTOMATIC))]
			pirate_gift.append_array(one_gift(0x51, PIRATE_GIFT_GIVEN, 0))
			return pirate_gift
		PIRATE_GIFT_GIVEN:
			return one(CampaignContracts.CampaignActionKind.SET_FLAG, 0x675820, 1)
		0xB30F:
			var pirate_fight: Array = [
				act(CampaignContracts.CampaignActionKind.WAIT_DIALOGUE_INPUT, 0, int(DialogueWaitRules.DialogueWait.FRESH_AB)), act(CampaignContracts.CampaignActionKind.START_BATTLE, 0x32),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x255, int(DialogueWaitRules.DialogueWait.AUTOMATIC)),
			]
			pirate_fight.append(_npc_exit_action(1, 3, context.place, 0))
			pirate_fight.append(act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x18), 1))
			return pirate_fight
		0xB360:
			return with_pending_court(one(CampaignContracts.CampaignActionKind.SET_CHAPTER, 0, 7), 0x57)
		0xB36D:
			var pirate_battle: Array = [
				act(CampaignContracts.CampaignActionKind.WAIT_DIALOGUE_INPUT, 0, int(DialogueWaitRules.DialogueWait.FRESH_AB)),
				act(CampaignContracts.CampaignActionKind.START_BATTLE, 0x4C), act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x25F),
			]
			write_original_city_state(pirate_battle, 0x58)
			write_original_city_state(pirate_battle, 0x34)
			var retain = CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.RETAIN_NPC_DIALOGUE, 0, 0x25E)
			retain.place = 0x34
			pirate_battle.append(retain)
			return pirate_battle
		0xB391:
			return prompt(CLAIM_KONG_MING_PRESENT, CLAIM_KONG_MING_ABSENT)
		CLAIM_KONG_MING_PRESENT:
			return [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x2B3), prompt_action(YES_RECRUIT, NO_RECRUIT)]
		CLAIM_KONG_MING_ABSENT:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x2B4)
		0xB40D:
			return with_pending_court(one(CampaignContracts.CampaignActionKind.SET_FLAG,
					CampaignContracts.CampaignFlags.GUAN_SUO_INTRODUCED, 1), 0)
		0xB41D:
			return [
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.map_variant(2), 1),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.map_variant(7), 1),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.map_variant(10), 1),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, SiegeRules.ownership_flag(0x43), 0),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, SiegeRules.ownership_flag(0x44), 0),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, SiegeRules.ownership_flag(0x45), 0),
				act(CampaignContracts.CampaignActionKind.SET_FLAG, SiegeRules.ownership_flag(0x46), 0),
			]
		0xB438:
			return with_pending_court(one(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x1D), 1), 0x51)
		0xA6A8:
			return prompt(ANSWER_A6A8_YES, ANSWER_A6A8_NO)
		ANSWER_A6A8_YES:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x13E)
		ANSWER_A6A8_NO:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x13F)
		ANSWER_A6D6_YES:
			return [
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x149, int(DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY)),
				act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x14A, int(DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON)),
			]
		ANSWER_A6D6_NO:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x08F)
		0xA995:
			return prompt(ANSWER_A995_YES, ANSWER_A995_NO)
		ANSWER_A995_YES:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x18B)
		ANSWER_A995_NO:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x18C)
		0xA7FB:
			return prompt(ANSWER_A7FB_YES, ANSWER_A7FB_NO)
		ANSWER_A7FB_YES:
			return [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x166), prompt_action(ANSWER_A7FB_SECOND_YES, ANSWER_A7FB_SECOND_NO)]
		ANSWER_A7FB_NO:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x169)
		ANSWER_A7FB_SECOND_YES:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x167)
		ANSWER_A7FB_SECOND_NO:
			return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x168)
		_:
			return null


static func kong_ming_reply(dialogue_id: int) -> Array:
	return [act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, dialogue_id), act(CampaignContracts.CampaignActionKind.KONG_MING_RETURN_WAIT)]


static func write_original_city_state(actions: Array, place: int) -> void:
	# Original9C95 writes03 (not OR03), and zeros its notification byte.
	write_original_city_byte(actions, place, 3)
	actions.append(act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x6780 + place, 0))


static func write_original_city_byte(actions: Array, place: int, value: int) -> void:
	actions.append(act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.place_changed(place), value & 1))
	var bit := 2
	while bit <= 0x80:
		actions.append(act(CampaignContracts.CampaignActionKind.SET_FLAG, ((0x6700 + place) << 8) | bit, 1 if (value & bit) != 0 else 0))
		bit <<= 1


static func night_ambush(context) -> Array:
	return [
		# E8FF/E90C redraws once more before9B75, includingAB55 retry.
		act(CampaignContracts.CampaignActionKind.NIGHT_BATTLE_REDRAW),
		act(CampaignContracts.CampaignActionKind.START_BATTLE, 0x1B),
		act(CampaignContracts.CampaignActionKind.NIGHT_VICTORY_POSITION),
		act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x1A3, int(DialogueWaitRules.DialogueWait.AUTOMATIC)),
		act(CampaignContracts.CampaignActionKind.NIGHT_VICTORY_STEP),
		act(CampaignContracts.CampaignActionKind.INCREMENT_CITY_BYTE, 0x64),
		act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(0x0E), 1),
	]


static func alliance_letter(context, bit: int, town: int, other_bit: int) -> Array:
	var result: Array = [act(CampaignContracts.CampaignActionKind.SET_FLAG, CampaignContracts.CampaignFlags.story_bit(bit), 1)]
	write_original_city_state(result, town)
	if context.flag(CampaignContracts.CampaignFlags.story_bit(other_bit)):
		write_original_city_state(result, 0x1C)
		write_original_city_state(result, 0x24)
	return result


static func finish_flood_plan(context) -> Array:
	if context.flag(CampaignContracts.CampaignFlags.place_changed(0x5C)):
		return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x242)
	# B243-B2C4 owns movement, waits, palette/shake, reappearance and
	# final INC6573/9C95. The executor commits those at the source node.
	return one(CampaignContracts.CampaignActionKind.FLOOD_PLAN)


static func increment_map_variant(context, slot: int) -> int:
	var state = context if context is GameState else null
	var value: int = 0
	if state != null and state.map_variants != null and slot < state.map_variants.size():
		value = state.map_variants[slot]
	else:
		value = 1 if context.flag(CampaignContracts.CampaignFlags.map_variant(slot)) else 0
	return (value + 1) & 255


static func nearby_quest_item(state) -> int:
	# 各 case 的 (place,x,y) 三元组互斥，改写为顺序 if 不改变语义。
	if state.place == 0x22 and state.x == 76 and state.y == 418 and not state.flag(gold_cache_flag()):
		return 0x23
	if state.place == 0x68 and state.x == 316 and state.y == 21 and state.map_variants[0x28] == 0:
		return 0x18
	if state.place == 0x17 and state.x == 23 and (state.y == 518 or state.y == 519) and state.map_variants[5] == 0:
		return 0x1B
	if state.place == 0x28 and state.x == 135 and state.y == 521 and state.direction == 0 and not state.owns_character(0xD7):
		return 0x22
	return -1


static func gold_cache_flag() -> int:
	return ChestMapRules.hidden_flag_key(ChestMapRules.find_hidden_at(76, 418).slot)


## Returns null for items handled by ordinary inventory logic, and original quest commands otherwise.
func resolve_field_item(item_id: int, state, physical_slot: int = -1, item_index: int = -1):
	if not state.has_item(item_id):
		# 同伴离队后原背包仍在空槽。只允许现场互动指定的那一格用于剧情。
		if not (state is GameState) or physical_slot < 0 or item_index < 0 or nearby_quest_item(state) != item_id:
			return empty()
		var bag = state.vacant_bag_at(physical_slot)
		if bag == null or bag.entry_raw(item_index) != item_id:
			return empty()
	if (item_id == 0x22 or (state is GameState and item_id in [0x18, 0x1B, 0x23])) and nearby_quest_item(state) != item_id:
		return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x00A)
	match item_id:
		0x18:
			if state.x != 316 or state.y != 21:
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x00A)
			# 89F0-8A14 waits and redraws before consuming the chosen
			# bag entry, then writes05E3=A8 without redeploying actors.
			return [use_bag_entry(CampaignContracts.CampaignActionKind.SILVER_KEY, item_id, physical_slot, item_index)]
		0x1B:
			if state.x != 23 or (state.y != 518 and state.y != 519):
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x00A)
			# 8B15 consumes, D44C/CDDF then INC6575 BEFORE8B29's
			# thirty-two palette/shake frames. The executor owns waits.
			return [use_bag_entry(CampaignContracts.CampaignActionKind.TAKE_ITEM, item_id, physical_slot, item_index), act(CampaignContracts.CampaignActionKind.FIELD_QUAKE, 5)]
		0x22:
			# 赵云在两张地图都有部署，广宗交信只对应眼前这一个。
			for npc in db.data.npcs:
				if npc.place != state.place or npc.slot != 0 or npc.general_id != 0xD7:
					continue
				active_npc = npc
				recruit_item_to_consume = use_bag_entry(
					CampaignContracts.CampaignActionKind.TAKE_ITEM, item_id, physical_slot, item_index)
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x2AB)
			return missing(0x8B8F, "Zhao Yun deployment is missing from the ROM data.")
		0x23:
			if state.x != 76 or state.y != 418 or state.flag(gold_cache_flag()):
				return one(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x00A)
			return [use_bag_entry(CampaignContracts.CampaignActionKind.TAKE_ITEM, item_id, physical_slot, item_index), act(CampaignContracts.CampaignActionKind.GIVE_ITEM, 0x19), act(CampaignContracts.CampaignActionKind.SET_FLAG, gold_cache_flag(), 1), act(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x006)]
		_:
			return null


# itemIndex）→ 静态函数显式传参（任务约定）。
static func use_bag_entry(kind: int, item_id: int, physical_slot: int, item_index: int):
	var action = act(kind, item_id)
	if physical_slot >= 0 and item_index >= 0:
		action.value = 3
		action.x = physical_slot
		action.y = item_index
	return action


static func _npc_exit_action(id: int, value: int, place: int, x: int):
	var action = CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.NPC_EXIT, id, value)
	action.place = place
	action.x = x
	return action


static func _return_point_action(id: int, value: int, x: int, y: int):
	var action = CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.SET_RETURN_POINT, id, value)
	action.x = x
	action.y = y
	return action


static func _teleport_action(x: int, y: int, place: int):
	var action = CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.TELEPORT)
	action.x = x
	action.y = y
	action.place = place
	return action



static func act(kind: int, id: int = 0, value: int = 0):
	return CampaignContracts.CampaignAction.new(kind, id, value)


static func prompt_action(yes: int, no: int):
	return CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.PROMPT_YES_NO, yes, no)


static func prompt(yes: int, no: int) -> Array:
	return [prompt_action(yes, no)]


static func one(kind: int, id: int = 0, value: int = 0) -> Array:
	return [act(kind, id, value)]


## completeCallback=success，place/x=slot）。
static func one_recruit(id: int, success: int, failure: int, place: int = -1, slot: int = -1) -> Array:
	var action = CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.TRY_JOIN_PARTY, id, failure)
	action.complete_callback = success
	action.place = place
	action.x = slot
	return [action]


## completeCallback=success）。
static func one_gift(id: int, success: int, failure: int) -> Array:
	var action = CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.TRY_GIVE_ITEM, id, failure)
	action.complete_callback = success
	return [action]


static func owns_officer(context, id: int) -> bool:
	return context.owns_character(id) if context is GameState else context.has_character(id)


## 优先按队列扣材料，剧情离队留下的空槽只作后备，保持普通背包逻辑不变。
static func take_material(context, id: int):
	if has_formation_quest_item(context, id):
		return act(CampaignContracts.CampaignActionKind.TAKE_ITEM, id, 1)
	if context is GameState and context.has_physical_item(id):
		return act(CampaignContracts.CampaignActionKind.TAKE_ITEM, id, 2)
	return null


static func has_formation_quest_item(context, id: int) -> bool:
	if context.has_method("has_formation_item"):
		return context.has_formation_item(id)
	return context.has_item(id)


static func empty() -> Array:
	return []


static func missing(address: int, reason: String) -> Array:
	return [CampaignContracts.CampaignAction.new(CampaignContracts.CampaignActionKind.UNHANDLED, address, 0, reason)]


static func bit(context, bit: int) -> bool:
	return context.flag(CampaignContracts.CampaignFlags.story_bit(bit))


static func territory(context, id: int) -> bool:
	return SiegeRules.is_owned(context, id)


static func court_actions(town: int) -> Array:
	var result: Array = []
	for court in COURT_PLACES:
		result.append(act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x607E00 + court, 1 if court == town else 0))
	return result


static func pending_court_actions(town: int) -> Array:
	var result: Array = []
	for candidate in COURT_PLACES:
		result.append(act(CampaignContracts.CampaignActionKind.SET_FLAG, 0x607F00 + candidate, 1 if candidate == town else 0))
	return result


static func with_pending_court(actions: Array, town: int) -> Array:
	var head := pending_court_actions(town)
	for i in range(head.size() - 1, -1, -1):
		actions.insert(0, head[i])
	return actions
