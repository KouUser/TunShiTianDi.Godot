#
#     TrySceneNpcVisibility(npc, context)          → [handled, visible]
#     TryKeyNpcVisibility(npc, context)（转派 keyEvents）→ [handled, visible]
#     GetNpcDeploymentDialogue(npc, context)       → [textId, oneTimeLine]
#     TryCourtProjection(npc, context)             → [handled, projection|null]
#        全部调用方仅在 handled=true 时读取 projection，语义不变。）
#     TryCourtDialogueNameIndex(id, context)       → [ok, index]
#   鸭子类型探测：`"属性名" in context` / `context.has_method("方法名")`。
#   （沿用工程先例；GDScript 无异常中止）。
#   Insert(0,x) → insert(0,x)；InsertRange(0,xs)（WithPendingCourt）→ 前插重建。
# - switch → if/elif 链（match 的裸标识符模式会形成变量绑定而非引用常量，
#   本文件 case 大量使用 YesRecruit 等 const，故不用 match）。
# - 位运算（y2 & 0x80、(text & 0x300)|…、flags &= ~0x08）逐行照抄；int 除法/
#   负数 % 无新增点位。
## Native story commands translated from documented ROM callbacks. No NES CPU,
## frame buffer, mapper or emulator participates in this runtime.
## Unsupported callbacks are explicit so a displayed line is never treated as
## proof that its quest logic was ported.
extends RefCounted
class_name CampaignRuntime

const Contracts := preload("res://game/story/campaign_contracts.gd")
const CampaignAction := Contracts.CampaignAction
const CampaignActionKind := Contracts.CampaignActionKind
const CampaignFlags := Contracts.CampaignFlags
const DialogueWaitRulesScript := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueWait := DialogueWaitRulesScript.DialogueWait
const SiegeRulesScript := preload("res://game/story/siege_rules.gd")
const FixedVictoryRulesScript := preload("res://game/story/fixed_victory_rules.gd")
const ChestMapRulesScript := preload("res://game/world/chest_map_rules.gd")
const CourtNoticeRulesScript := preload("res://game/story/court_notice_rules.gd")
const LuoGateRulesScript := preload("res://game/story/luo_gate_rules.gd")
const NpcMotionRulesScript := preload("res://game/world/npc_motion_rules.gd")
# （其外部依赖全部走全局 class_name：CampaignContracts/DialogueWaitRules/
# SiegeRules/ChestMapRules），故本 preload 无环。
const CampaignKeyEventsScript := preload("res://game/story/campaign_key_events.gd")

const YES_RECRUIT: int = 0x110001
const YES_SONG_BROTHERS: int = 0x110002
const YES_CHEN_DENG: int = 0x110003
const YES_TAO_QIAN: int = 0x110004
const NO_RECRUIT: int = 0x110005
const YES_KONG_MING_WAIT: int = 0x110006
const NO_KONG_MING_WAIT: int = 0x110007
const YES_KEY_PURCHASE: int = 0x110008
const NO_KEY_PURCHASE: int = 0x110009
const YES_HEAL: int = 0x11000A
const NO_HEAL: int = 0x11000B
const NO_TAO_QIAN: int = 0x11000C
const RECRUIT_SUCCEEDED: int = 0x11002B
const RECRUIT_FAILED: int = 0x11002C
const SONG_FIRST_JOINED: int = 0x11002D
const SONG_BOTH_JOINED: int = 0x11002E
const CHEN_DENG_JOINED: int = 0x110030
const INTRODUCTION_GIVEN: int = 0x110036
const INTRODUCTION_FAILED: int = 0x110037
const SISTER_LETTER_GIVEN: int = 0x11003A
const SILVER_KEY_FAILED: int = 0x11003B
const JOKE_WAIT_LATE: int = 0x11003D
const SILVER_KEY_GIVEN: int = 0x110040
const SILVER_KEY_PRICE: int = 4000

const COURT_PLACES: Array = [0x7E, 0x6F, 0x6A, 0x66, 0x64, 0x5D, 0x57, 0x51]
const GUARD_MOVED_FLAG: int = 0xA709
const SHUI_JING_HOME := 0x0E

var song_recruit_second: int = 0
var db = null
var key_events: CampaignKeyEvents
## 交谈和使用信函都能选中招募对象。回调必须读到同一名武将及其所在的场景和位置。
var active_npc: RomData.RomNpc:
	get: return key_events.active_npc
	set(value): key_events.active_npc = value
var court_scene_owner = null  # ICampaignContext（鸭子），可为 null
var court_scene_place: int = -1
var court_scene_projection = null  # CourtNoticeRules.CourtSceneProjection
var luo_gate_push_count: int = 0  # Original zero-page8C session state.


func _init(db_) -> void:
	if db_ == null:
		push_error("ArgumentNullException: db")
	db = db_
	key_events = CampaignKeyEventsScript.new(db)


## Original zero-page8C is session state, outside the saved6000+ area.



func npc_visible(npc, context) -> bool:
	if npc == null:
		return false
	if context.flag(CampaignFlags.npc_consumed(npc.place, npc.slot)):
		return false
	# E87D-E88E compares6300[general] with80 for EVERY deployment.
	# C0 (including reserve),90,98 and00 all suppress its loaded actor.
	# E891 still executes scene callbacks; OnSceneEntered deliberately
	# prepares court side effects even when this visibility gate fails.
	if scene_general_state(context, npc.general_id, db.character(npc.general_id)) != 0x80:
		return false
	var scene_hit: Array = try_scene_npc_visibility(npc, context)
	if scene_hit[0]:
		return scene_hit[1]
	var key_hit: Array = try_key_npc_visibility(npc, context)
	if key_hit[0]:
		return key_hit[1]
	# The two Tao Qian sprites occupy different states of the same room.
	if npc.place == 0x03:
		var brothers_defeated: bool = yellow_turbans_finished(context)
		if npc.slot == 0:
			return context.flag(CampaignFlags.TAO_QIAN_SUCCESSION)
		if npc.slot == 1:
			return not brothers_defeated
		if npc.slot == 2:
			return brothers_defeated and not context.flag(CampaignFlags.TAO_QIAN_SUCCESSION)
		if npc.slot == 9:
			return context.flag(CampaignFlags.story_bit(0)) and not context.has_character(0xAE)
	if npc.place == 0x04 and npc.slot < 4:
		return not yellow_turbans_finished(context)
	return true


func get_npc_interaction(npc, context, cached_dialogue: int = -1) -> Array:
	active_npc = npc
	if cached_dialogue >= 0:
		return [
			# Ordinary Talk returns8098->D43C->D442 after cached text;
			# the same A3 insideAB62's script has no such wait.
			act(CampaignActionKind.SHOW_DIALOGUE, cached_dialogue, DialogueWait.FRESH_FIELD_BUTTON),
		]
	if not npc_visible(npc, context):
		return []
	var deployment: Array = get_npc_deployment_dialogue(npc, context)
	return get_deployed_npc_interaction(npc, context, deployment[0], deployment[1])


## E83A/05D0 deployment projection; no spoken-bit or story mutations.
func get_npc_deployment_dialogue(npc, context) -> Array:
	if npc == null:
		push_error("ArgumentNullException: npc")
		return [0, false]
	var changed: bool = context.flag(CampaignFlags.place_changed(npc.place))
	var text_id: int = npc.text2 if changed else npc.text1
	# $E7EF-$E806 selects the appropriate y2 one-time bit; $8067-$8093
	# increments only the low text byte after the deployment was spoken to.
	var one_time_line: bool = (npc.y2 & (0x40 if changed else 0x80)) != 0
	var court: Array = try_court_projection(npc, context)
	var court_text: bool = court[0]
	if court_text:
		text_id = court[1].dialogue_id
		one_time_line = court[1].one_time_line
	if npc.place == 0x03 and npc.slot == 1:
		text_id = 0x099
	if npc.place == 0x03 and npc.slot == 2:
		text_id = 0x09B
	if npc.place == 0x7F and npc.slot == 1 and context.flag(CampaignFlags.STARTING_GIFT):
		# The gift flag also supports saves without the original spoken bit.
		# The cached line is already the repeat line, so do not increment it again.
		text_id = 0x08C
		one_time_line = false
	if npc.place == 0x08 and npc.slot == 1 and CampaignKeyEventsScript.owns_officer(context, 0x3B):
		text_id = 0x0B4
	if npc.place == 0x08 and npc.slot == 0 and not CampaignKeyEventsScript.owns_officer(context, 0x3B):
		text_id = 0x0B6
	if not court_text:
		text_id = adjust_key_npc_text(npc, context, adjust_scene_npc_text(npc, context, text_id))
	return [text_id, one_time_line]


## 8057-8095 consumes the current deployment's cached text and one-time bit.
func get_deployed_npc_interaction(npc, context, text_id: int, one_time_line: bool) -> Array:
	if npc == null:
		push_error("ArgumentNullException: npc")
		return []
	active_npc = npc
	if one_time_line and context.flag(CampaignFlags.npc_spoken(npc.place, npc.slot)):
		text_id = (text_id & 0x300) | ((text_id + 1) & 255)
	var result: Array = []
	if npc.place == 0x03 and npc.slot == 8 and not context.flag(CampaignFlags.XUZHOU_ENVOY_PRESENTED):
		result.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.XUZHOU_ENVOY_PRESENTED, 1))
	# 806E-8090 sets the persisted spoken bit before8095 calls D124.
	# A later retreat can discard a callback without undoing this talk.
	if one_time_line:
		result.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.npc_spoken(npc.place, npc.slot), 1))
	# 赵云所在酒馆的密室没有门。只有里面的酒客触发彩蛋，其余 000 仍是“那里没人”。
	if npc.place == 0x0D and npc.slot == 1 and GameplaySettings.walk_through_walls():
		if context.flag(CampaignFlags.TAVERN_FAN_RECEIVED):
			result.append(CampaignAction.new(CampaignActionKind.SHOW_DIALOGUE, -1, 0,
					"扇子都给你了，你倒是教教我怎么出去啊！"))
		else:
			result.append(act(CampaignActionKind.GIVE_ITEM, OfficerLoot.WHITE_FEATHER_FAN))
			result.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.TAVERN_FAN_RECEIVED, 1))
			result.append(CampaignAction.new(CampaignActionKind.SHOW_DIALOGUE, -1, 0,
					"哎呀！你、你是从墙里钻进来的？！\n如今科技都这么发达了，连墙都能穿了？\f这把白羽扇送你，教教我怎么出去吧！\n获得了白羽扇！"))
		return result
	var followup := followup_text(text_id, context)
	if not followup.is_empty():
		var line := CampaignAction.new(CampaignActionKind.SHOW_DIALOGUE, -1, 0, followup)
		if npc.general_id == 0xA4:
			line.dialogue_speaker_id = npc.general_id
		result.append(line)
		return result
	if npc.place == SHUI_JING_HOME and CampaignKeyEventsScript.owns_officer(context, 0xD5) \
			and CampaignKeyEventsScript.owns_officer(context, 0x9D):
		if npc.slot == 0:
			result.append_array(shui_jing_gift(context, npc.general_id))
			return result
		if npc.slot == 1 and text_id == 0x14C:
			# 错过介绍信的队伍也能回访，沿用书童让路的原事件。
			result.append(CampaignAction.new(CampaignActionKind.SHOW_DIALOGUE, -1, 0, "先生早有吩咐，若将军来访，请入内一叙。"))
			result.append_array(resolve_callback(GUARD_MOVED_FLAG, context))
			return result
	result.append(act(CampaignActionKind.SHOW_DIALOGUE, text_id))
	return result


## 同一场景中进度也会改变。交谈时再查一次，避免重复触发原对白的让路或伏兵回调。
static func followup_text(text_id: int, context) -> String:
	match text_id:
		0x163:
			if bit(context, 8):
				return "桥头的姑娘让开了，现在可以过河了。"
		0x16E, 0x16F:
			if bit(context, 8):
				return "将军，桥上请慢走。"
		0x1E3:
			if context.flag(CampaignFlags.map_variant(1)):
				return "山里的桥已搭好了，过了桥便是密道。"
			if CampaignKeyEventsScript.owns_officer(context, 0x38):
				return "让韩忠走在队伍最前面，他能叫对岸的守军搭桥。"
		0x2CF:
			if territory(context, 0x4E):
				return "将军果然破了司马懿的落雷计！"
		0x305:
			if CampaignKeyEventsScript.owns_officer(context, 0x9D):
				return "听说庞统大人已投到将军麾下了！"
			if territory(context, 0x4B):
				return "原来是场误会，庞统大人已经收兵了。"
	return ""


func shui_jing_gift(context, speaker: int) -> Array:
	var line := CampaignAction.new(CampaignActionKind.SHOW_DIALOGUE, -1)
	line.dialogue_speaker_id = speaker
	var actions := [line]
	if context.flag(CampaignFlags.DUNJIA_FOUND):
		line.text = "兵书虽好，亦须知人善任。望将军善用二贤。"
	elif context.flag(CampaignFlags.DUNJIA_CLUE):
		line.text = "那卷书就藏在东墙青瓮左边的地上。\n将军到那里仔细找找吧。"
	else:
		line.text = "昔日老夫曾言，伏龙、凤雏，得一可安天下。\n如今二人皆归将军麾下，实乃天意。\n老夫有一卷奇书，藏在东墙青瓮左边，赠予将军。"
		actions.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.DUNJIA_CLUE, 1))
	# 第一次拜访就带齐二贤时，仍由原回调收走介绍信。
	actions.append_array(resolve_callback(0xA71E, context))
	return actions


func get_kong_ming_standing_interaction(npc, context) -> Array:
	if npc == null or npc.place != 0x19 or npc.slot != 3 or npc.general_id != 0xD5:
		push_error("ArgumentException: Not the original standing Kong Ming deployment.")
		return []
	# Current scene cache, not the static reload predicate, owns this
	# visible actor. Keep its actualB9 and execute its AA39 callback.
	var text: int = npc.text2 if context.flag(CampaignFlags.place_changed(npc.place)) else npc.text1
	return get_npc_interaction(npc, context, text)


func resolve_callback(cpu_address: int, context) -> Array:
	# 下列显式转派地址均已有分支；default 分支未命中时由 Missing 兜底（`?? Missing` 语义）。
	if cpu_address == 0xA1A0:
		# F8 $A1A0 is a side-effecting inline command, not a text formatter.
		if context.flag(CampaignFlags.STARTING_GIFT):
			return empty()
		return [
			act(CampaignActionKind.GIVE_GOLD, 0, 200),
			act(CampaignActionKind.GIVE_FOOD, 0, 1000),
			act(CampaignActionKind.SET_FLAG, CampaignFlags.STARTING_GIFT, 1),
		]
	elif cpu_address == 0xA1F3:
		return prompt(YES_SONG_BROTHERS, NO_RECRUIT)
	elif cpu_address == 0xA311:
		return prompt(YES_CHEN_DENG, NO_RECRUIT)
	elif cpu_address == 0x9CE9:
		if active_npc == null or active_npc.general_id >= 0xD9:
			return missing(cpu_address, "Recruitment callback needs the interacting officer deployment.")
		if CampaignKeyEventsScript.owns_officer(context, active_npc.general_id):
			return empty()
		return prompt(YES_RECRUIT, NO_RECRUIT)
	elif cpu_address == YES_SONG_BROTHERS:
		# A1F8 recruits the talked-to brother first; A1FF XORs72.
		var first_brother: int = 0x0B if active_npc != null and active_npc.general_id == 0x0B else 0x0A
		song_recruit_second = 0x0B if first_brother == 0x0A else 0x0A
		return one_recruit(first_brother, SONG_FIRST_JOINED, 0, 0x7F, 3 if first_brother == 0x0A else 4)
	elif cpu_address == SONG_FIRST_JOINED:
		return one_recruit(song_recruit_second, SONG_BOTH_JOINED, 0, 0x7F, 3 if song_recruit_second == 0x0A else 4)
	elif cpu_address == SONG_BOTH_JOINED:
		return one(CampaignActionKind.SHOW_DIALOGUE, 0x08E)
	elif cpu_address == YES_CHEN_DENG:
		return one_recruit(0x3B, CHEN_DENG_JOINED, 0, 0x08, 0)
	elif cpu_address == CHEN_DENG_JOINED:
		var introduction_line = CampaignAction.new(CampaignActionKind.SHOW_DIALOGUE, 0x0B5)
		introduction_line.dialogue_speaker_id = 0x3B
		var retain_line = CampaignAction.new(CampaignActionKind.RETAIN_NPC_DIALOGUE, 1, 0x0B4)
		retain_line.place = 0x08
		# A316 selects the son's NPC slot before A31D displays the introduction.
		return [
			introduction_line,
			act(CampaignActionKind.SET_FLAG, CampaignFlags.place_changed(0x08), 1),
			retain_line,
		]
	elif cpu_address == YES_RECRUIT:
		if active_npc == null:
			return missing(cpu_address, "Missing officer deployment.")
		var try_recruit = one_recruit(active_npc.general_id, RECRUIT_SUCCEEDED, RECRUIT_FAILED, active_npc.place, active_npc.slot)
		# 9D07 sets the accepted story bit BEFORE9CEC attempts9C00.
		# A full travelling/reserve roster must not undo acceptance.
		if key_events.recruit_story_bit >= 0:
			try_recruit.insert(0, act(CampaignActionKind.SET_FLAG, CampaignFlags.story_bit(key_events.recruit_story_bit), 1))
		key_events.recruit_story_bit = -1
		return try_recruit
	elif cpu_address == RECRUIT_SUCCEEDED:
		var recruit_actions: Array = [
			act(CampaignActionKind.SHOW_DIALOGUE, 0x08E),
		]
		if active_npc != null and active_npc.general_id == 0xD6:
			recruit_actions.insert(0, act(CampaignActionKind.SET_FLAG, CampaignFlags.story_bit(0x1C), 1))
		if key_events.recruit_item_to_consume != null:  # ResolveFieldItem 0x22 赵云信物流写入
			recruit_actions.insert(0, key_events.recruit_item_to_consume)
		key_events.recruit_item_to_consume = null
		key_events.recruit_story_bit = -1
		return recruit_actions
	elif cpu_address == RECRUIT_FAILED:
		key_events.recruit_item_to_consume = null
		key_events.recruit_story_bit = -1
		return empty()
	elif cpu_address == NO_RECRUIT:
		key_events.recruit_item_to_consume = null
		key_events.recruit_story_bit = -1
		return one(CampaignActionKind.SHOW_DIALOGUE, 0x08F)
	elif cpu_address == 0xA279:
		if not yellow_turbans_finished(context):
			return one(CampaignActionKind.SHOW_DIALOGUE, 0x099)
		return prompt(YES_TAO_QIAN, NO_TAO_QIAN)
	elif cpu_address == NO_TAO_QIAN:
		return [act(CampaignActionKind.SHOW_DIALOGUE, 0x09E), prompt_action(YES_TAO_QIAN, NO_TAO_QIAN)]
	elif cpu_address == YES_TAO_QIAN:
		if context.flag(CampaignFlags.TAO_QIAN_SUCCESSION):
			return empty()
		var succession: Array = [
			act(CampaignActionKind.SHOW_DIALOGUE, 0x09D),
			act(CampaignActionKind.BEGIN_SCENE_CHANGE),
			act(CampaignActionKind.SET_FLAG, CampaignFlags.story_bit(0), 1),
			# 陶谦让徐州时，$A298 调用 $E397，按 $A30E 的名单开放野战招降。
			act(CampaignActionKind.SET_FLAG, 0x631090, 1),
			act(CampaignActionKind.SET_FLAG, 0x63BA90, 1),
			act(CampaignActionKind.SET_FLAG, SiegeRulesScript.ownership_flag(6), 0),
			act(CampaignActionKind.SET_FLAG, CampaignFlags.TAO_QIAN_SUCCESSION, 1),
			act(CampaignActionKind.SET_CHAPTER, 0, 1),
		]
		succession.append_array(court_actions(0x7E))
		write_original_city_state(succession, 0x05)
		succession.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.place_exited(0x20), 0))
		# $A2C0 calls $9E23 before removing Liu Bei; $A2FB
		# subsequently reaches $B492 to fill remaining survivors.
		succession.append(act(CampaignActionKind.HEAL_PARTY, 0, 2))
		succession.append(act(CampaignActionKind.REMOVE_PARTY, 0xA8))
		succession.append(act(CampaignActionKind.RECOVER_LIVING_PARTY, -1))
		var teleport = CampaignAction.new(CampaignActionKind.TELEPORT)
		teleport.x = 24
		teleport.y = 59
		teleport.place = 0x03
		succession.append(teleport)
		# A2FB deploys the court before A300 sets bit 1. The messenger remains in this loaded scene.
		succession.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.story_bit(1), 1))
		succession.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.XUZHOU_ENVOY_PRESENTED, 1))
		succession.append(act(CampaignActionKind.END_SCENE_CHANGE))
		var address_to_brothers := CampaignAction.new(CampaignActionKind.SHOW_DIALOGUE, 0x0CC)
		address_to_brothers.dialogue_speaker_id = 0xA8
		succession.append(address_to_brothers)
		return succession
	elif cpu_address == 0xA36A:
		return [
			act(CampaignActionKind.WAIT_DIALOGUE_INPUT, 0, DialogueWait.FRESH_AB),
			act(CampaignActionKind.START_BATTLE, 3),
			act(CampaignActionKind.SHOW_DIALOGUE, 0x0D6),
		]
	elif cpu_address == 0xA33A:
		return [
			act(CampaignActionKind.WAIT_DIALOGUE_INPUT, 0, DialogueWait.FRESH_AB),
			act(CampaignActionKind.START_BATTLE, 4),
			act(CampaignActionKind.SHOW_DIALOGUE, 0x0AD),
		]
	elif cpu_address == 0xADEB:
		var joke_wait = CampaignAction.new(CampaignActionKind.TIMED_DIALOGUE_INPUT, 0x110020, 255)
		joke_wait.complete_callback = JOKE_WAIT_LATE
		return [joke_wait]
	elif cpu_address == 0x110020:
		# Invoked only if A/B interrupts the first 255-frame joke wait.
		var impatient_joke: Array = [
			act(CampaignActionKind.SHOW_DIALOGUE, 0x1AA, DialogueWait.AUTOMATIC),
			act(CampaignActionKind.WAIT_FRAMES, 0, 300),
			act(CampaignActionKind.WAIT_DIALOGUE_INPUT),
		]
		impatient_joke.append_array(joke_wait_tail())
		return impatient_joke
	elif cpu_address == JOKE_WAIT_LATE:
		return joke_wait_tail()
	elif cpu_address == 0x8E20:
		return open_shop(context, false)
	elif cpu_address == 0x8EAC:
		return open_shop(context, true)
	elif cpu_address == 0x9155:
		return one(CampaignActionKind.INN, 0, -1)
	elif cpu_address == 0x9254:
		return [CampaignAction.new(CampaignActionKind.OPEN_SHOP, -2, 0, "food")]
	elif cpu_address == 0x9E65:
		return one(CampaignActionKind.OPEN_RECORD_OFFICER)
	elif cpu_address == 0x92BA:
		return one(CampaignActionKind.OPEN_ROSTER)
	elif cpu_address == 0xA0EB:
		return pending_court_actions(0)
	elif cpu_address == 0xA534:
		return pending_court_actions(0x6F)
	elif cpu_address == 0xA709:
		if context.flag(GUARD_MOVED_FLAG):
			return empty()
		return [act(CampaignActionKind.SET_FLAG, GUARD_MOVED_FLAG, 1), act(CampaignActionKind.WAIT_FRAMES, 0, 32)]
	elif cpu_address == 0xA569:
		var yuan_shu_commission: Array = [
			act(CampaignActionKind.SET_FLAG, CampaignFlags.YUAN_SHU_COMMISSION, 1),
			act(CampaignActionKind.SET_CHAPTER, 0, 2),
		]
		write_original_city_state(yuan_shu_commission, 0x71)
		return yuan_shu_commission
	elif cpu_address == 0xA6BD:
		return one_gift(0x1A, INTRODUCTION_GIVEN, INTRODUCTION_FAILED)
	elif cpu_address == INTRODUCTION_GIVEN:
		var introduction: Array = []
		write_original_city_byte(introduction, 0x0E, 3)
		return introduction
	elif cpu_address == INTRODUCTION_FAILED:
		var no_introduction: Array = []
		write_original_city_byte(no_introduction, 0x6B, 0)
		return no_introduction
	elif cpu_address == 0xA71E:
		return one(CampaignActionKind.TAKE_ITEM, 0x1A, 2) if has_physical_quest_item(context, 0x1A) else empty()
	elif cpu_address == 0xAABB or cpu_address == 0xAAD7 or cpu_address == 0xAA39 \
			or cpu_address == YES_KONG_MING_WAIT or cpu_address == NO_KONG_MING_WAIT:
		return resolve_key_event(cpu_address, context)
	elif cpu_address == 0xA8BC:
		return one_gift(0x22, SISTER_LETTER_GIVEN, 0)
	elif cpu_address == SISTER_LETTER_GIVEN:
		var sister_retain = CampaignAction.new(CampaignActionKind.RETAIN_NPC_DIALOGUE, 0, 0x2A9)
		sister_retain.place = 0x68
		var sister_letter: Array = [
			sister_retain,
			act(CampaignActionKind.SET_FLAG, CampaignFlags.story_bit(0x0B), 1),
		]
		write_original_city_state(sister_letter, 0x0D)
		return sister_letter
	elif cpu_address == 0xA6D6:
		# A6D6 is an answer, not9CE9's officer recruitment.
		return prompt(CampaignKeyEventsScript.ANSWER_A6D6_YES, CampaignKeyEventsScript.ANSWER_A6D6_NO)
	elif cpu_address == 0xAE81:
		if bit(context, 0x0A) or territory(context, 0x4B) or CampaignKeyEventsScript.owns_officer(context, 0x9D):
			return empty()
		return [
			act(CampaignActionKind.SET_FLAG, CampaignFlags.story_bit(0x0A), 1),
			act(CampaignActionKind.SET_FLAG, 0x639D98, 1),
		]
	elif cpu_address == 0xAEA8:
		return empty() if CampaignKeyEventsScript.owns_officer(context, 0x9D) else one_recruit(0x9D, 0, CampaignKeyEventsScript.PANG_TONG_RECRUIT_FAILED)
	elif cpu_address == CampaignKeyEventsScript.PANG_TONG_RECRUIT_FAILED:
		return one(CampaignActionKind.SET_FLAG, 0x639D90, 1)
	elif cpu_address == 0xAE95:
		var reopen_cottage: Array = []
		write_original_city_state(reopen_cottage, 0x19)
		reopen_cottage.append_array(pending_court_actions(0))  # AE9A -> A0EB.
		return reopen_cottage
	elif cpu_address == 0xAE62:
		var jingzhou_commission: Array = [
			act(CampaignActionKind.SET_FLAG, CampaignFlags.story_bit(5), 1),
		]
		write_original_city_state(jingzhou_commission, 0x16)
		write_original_city_state(jingzhou_commission, 0x1A)
		jingzhou_commission.append_array(pending_court_actions(0x64))
		jingzhou_commission.append(act(CampaignActionKind.SET_FLAG, 0x671D08, 0))
		return jingzhou_commission
	elif cpu_address == 0xA7A4:
		return prompt(YES_KEY_PURCHASE, NO_KEY_PURCHASE)
	elif cpu_address == YES_KEY_PURCHASE:
		if context.gold < SILVER_KEY_PRICE:
			return [act(CampaignActionKind.SHOW_DIALOGUE, 0x27F), act(CampaignActionKind.SET_FLAG, 0x67EA04, 0)]
		# 背包满时可以重试，只有银钥匙成功入包才能扣钱。
		return one_gift(0x18, SILVER_KEY_GIVEN, SILVER_KEY_FAILED)
	elif cpu_address == SILVER_KEY_GIVEN:
		return [
			act(CampaignActionKind.GIVE_GOLD, 0, -SILVER_KEY_PRICE),
			act(CampaignActionKind.SHOW_DIALOGUE, 0x2AE, DialogueWait.AUTOMATIC),
		]
	elif cpu_address == NO_KEY_PURCHASE:
		return [act(CampaignActionKind.SHOW_DIALOGUE, 0x2AF), act(CampaignActionKind.SET_FLAG, 0x67EA04, 0)]
	elif cpu_address == SILVER_KEY_FAILED:
		return one(CampaignActionKind.SET_FLAG, 0x67EA04, 0)
	elif cpu_address == 0xAD92:
		if context.flag(0x671C08):
			return one(CampaignActionKind.SHOW_DIALOGUE, 0x22D)
		return [
			act(CampaignActionKind.SET_FLAG, 0x671C08, 1),
			act(CampaignActionKind.SHOW_DIALOGUE, 0x22B, DialogueWait.HELD_AB_WITH_DELAY),
			act(CampaignActionKind.SHOW_DIALOGUE, 0x22C),
		]
	elif cpu_address == 0x8262 or cpu_address == 0xD59F or cpu_address == 0xD6F3 or cpu_address == 0xD565 \
			or cpu_address == 0xD549 or cpu_address == 0x99D8 or cpu_address == 0x9A38 or cpu_address == 0x9A61 \
			or cpu_address == 0x91B1 or cpu_address == 0x9F24 or cpu_address == 0xD58A \
			or cpu_address == 0x9000 \
			or cpu_address == 0xB445 or cpu_address == 0xB449 or cpu_address == 0xB44D or cpu_address == 0xB451 \
			or cpu_address == 0xB455 or cpu_address == 0xB459 or cpu_address == 0xB45D:
		# Formatting helpers have no story-side effects. UI substitutes their values.
		return empty()
	else:
		var resolved = resolve_key_event(cpu_address, context)
		return resolved if resolved != null \
			else missing(cpu_address, "Original event callback is inventoried but has not yet been translated to native commands.")


func dialogue_finished(id: int, context) -> Array:
	# Inline F8/F9 callbacks are authoritative. In particular 1A9 must not
	# trigger ADEB twice through an additional dialogue-ID shortcut.
	return empty()


func can_trigger_battle(battle_id: int, context) -> bool:
	if battle_id < 0 or battle_id >= 80:
		return false
	var b = db.data.battles[battle_id]
	return b.has_position and SiegeRulesScript.can_trigger_battle(context, battle_id)


func on_battle_won(battle_id: int, context) -> Array:
	var actions: Array = []
	if battle_id <= 2 and all_other_initial_battles_won(battle_id, context):
		actions.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.map_variant(0), 1))
		actions.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.general_available(0x10), 0))
		actions.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.general_available(0xBA), 0))
		actions.append(act(CampaignActionKind.SET_FLAG, 0x631080, 1))
		actions.append(act(CampaignActionKind.SET_FLAG, 0x63BA80, 1))
	if battle_id == 3 or battle_id == 5:
		actions.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.map_variant(0), 0))
		for town in [0x03, 0x7B, 0x7C, 0x7D]:
			write_original_city_state(actions, town)
	if battle_id == 4:
		write_original_city_byte(actions, 0x7D, 0x82)
	if battle_id == 0x1F:
		# B0A9-B0AE enables the two actual Changsha deployments (80),
		# not random encounters90. Their recruit-enabled bits are zero.
		actions.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.general_available(0x41), 0))
		actions.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.general_available(0x42), 0))
		actions.append(act(CampaignActionKind.SET_FLAG, 0x634180, 1))
		actions.append(act(CampaignActionKind.SET_FLAG, 0x634280, 1))
	var ownership = SiegeRulesScript.victory_ownership_actions(battle_id, context)
	for action in ownership:
		if action.kind != CampaignActionKind.START_BATTLE:
			actions.append(action)
	var fixed_victory: int = FixedVictoryRulesScript.dialogue_id(battle_id)
	if fixed_victory >= 0:
		actions.append(act(CampaignActionKind.SHOW_DIALOGUE, fixed_victory))
	# Original $A398/$A38D starts the second army only AFTER the first
	# army's victory message and its inline story callbacks return.
	for action in ownership:
		if action.kind == CampaignActionKind.START_BATTLE:
			actions.append(action)
	return actions


func dialogue_text(id: int, context) -> String:
	var line = db.dialogue(id)
	if line == null:
		return ""
	return line.text


func resolve_shop_index(context) -> int:
	if not ("global_x" in context and "parent_place" in context):
		return -1
	var table_name: String = "shopLookupEarly" if (context.global_x >> 4) < 7 else "shopLookupLate"
	var values = table(table_name)
	if values == null or context.parent_place < 0 or context.parent_place >= values.size():
		return -1
	var result: int = values[context.parent_place]
	for shop in db.data.shops:
		if shop.id == result:
			return result
	return -1


func inn_cost(context) -> int:
	if not ("parent_place" in context and "party_count" in context):
		return -1
	var values = table("innPriceByParentPlace")
	if values == null or context.parent_place < 0 or context.parent_place >= values.size():
		return -1
	return values[context.parent_place] * maxi(1, context.party_count)


static func food_cost(pack: int) -> int:
	match pack:
		0:
			return 100
		1:
			return 1000
		2:
			return 10000
		_:
			push_error("ArgumentOutOfRangeException: pack")
			return 0


static func food_amount(pack: int) -> int:
	match pack:
		0:
			return 300
		1:
			return 3000
		2:
			return 30000
		_:
			push_error("ArgumentOutOfRangeException: pack")
			return 0


func table(name: String):  # int[] → Array；缺失 → null
	if db.data.extra_tables == null:
		return null
	for table in db.data.extra_tables:
		if table.name == name:
			return table.values
	return null


static var strip_regex: RegEx = null


static func strip_control_codes(text) -> String:
	if text == null or text == "":
		return ""
	if strip_regex == null:
		strip_regex = RegEx.new()
		strip_regex.compile("<[^>]+>")
	return strip_regex.sub(text, "", -1).replace("\r", "")


func open_shop(context, supplies: bool) -> Array:
	# -1 asks the session to use its parent-town stack and original shop tables.
	return [CampaignAction.new(CampaignActionKind.OPEN_SHOP, -1, 1 if supplies else 0)]


static func yellow_turbans_finished(c) -> bool:
	return SiegeRulesScript.is_owned(c, 3)


static func all_other_initial_battles_won(current: int, c) -> bool:
	for i in 3:
		if i != current and not SiegeRulesScript.is_owned(c, i):
			return false
	return true


func consume_npc():
	return act(CampaignActionKind.SET_FLAG, CampaignFlags.STARTING_GIFT if active_npc == null else CampaignFlags.npc_consumed(active_npc.place, active_npc.slot), 1)


static func act(k: int, id: int = 0, value: int = 0):
	return CampaignAction.new(k, id, value)


static func prompt_action(yes: int, no: int):
	return CampaignAction.new(CampaignActionKind.PROMPT_YES_NO, yes, no)


static func prompt(yes: int, no: int) -> Array:
	return [prompt_action(yes, no)]


static func one(k: int, id: int = 0, value: int = 0) -> Array:
	return [act(k, id, value)]


static func one_recruit(id: int, success: int, failure: int, place: int = -1, slot: int = -1) -> Array:
	var recruit = CampaignAction.new(CampaignActionKind.TRY_JOIN_PARTY, id, failure)
	recruit.complete_callback = success
	recruit.place = place
	recruit.x = slot
	return [recruit]


static func one_gift(id: int, success: int, failure: int) -> Array:
	var gift = CampaignAction.new(CampaignActionKind.TRY_GIVE_ITEM, id, failure)
	gift.complete_callback = success
	return [gift]


static func has_formation_quest_item(context, id: int) -> bool:
	if context.has_method("has_formation_item"):
		return context.has_formation_item(id)
	return context.has_item(id)


static func has_physical_quest_item(context, id: int) -> bool:
	if context.has_method("has_physical_item"):
		return context.has_physical_item(id)
	return context.has_item(id)


static func joke_wait_tail() -> Array:
	return [
		act(CampaignActionKind.SHOW_DIALOGUE, 0x1AB, DialogueWait.AUTOMATIC),
		act(CampaignActionKind.WAIT_FRAMES, 0, 180),
		act(CampaignActionKind.WAIT_DIALOGUE_INPUT),
		act(CampaignActionKind.SHOW_DIALOGUE, 0x1AC, DialogueWait.AUTOMATIC),
	]


static func empty() -> Array:
	return []


static func missing(address: int, reason: String) -> Array:
	return [CampaignAction.new(CampaignActionKind.UNHANDLED, address, 0, reason)]



static func pending_court(context) -> int:
	for town in COURT_PLACES:
		if context.flag(0x607F00 + town):
			return town
	return 0


static func pending_court_actions(town: int) -> Array:
	var result: Array = []
	for candidate in COURT_PLACES:
		result.append(act(CampaignActionKind.SET_FLAG, 0x607F00 + candidate, 1 if candidate == town else 0))
	return result


static func with_pending_court(actions: Array, town: int) -> Array:
	var pending = pending_court_actions(town)
	pending.append_array(actions)
	actions.clear()
	actions.append_array(pending)
	return actions


static func notify_court_actions(town: int) -> Array:
	return pending_court_actions(town)


static func relocate_court_actions(town: int) -> Array:
	return court_actions(town)


static func parent_court_town(context, room: int) -> int:
	if not ("parent_place" in context):
		return CourtNoticeRulesScript.town_for_room(room)
	return context.parent_place


func project_court_npc(npc, context):
	var changed: bool = context.flag(CampaignFlags.place_changed(npc.place))
	var text: int = npc.text2 if changed else npc.text1
	var one_time: bool = (npc.y2 & (0x40 if changed else 0x80)) != 0
	var state = context if context is GameState else null
	var cao_pi = null
	for character in db.data.characters:
		if character.id == 0x71:
			cao_pi = character
			break
	var cao_pi_state: int = (0 if context.flag(0x637100) else 0x80) if state == null else state.general_state(0x71, cao_pi)
	return CourtNoticeRulesScript.project(story_phase(context), parent_court_town(context, npc.place), current_court(context), pending_court(context),
			cao_pi_state, bit(context, 4), bit(context, 5), text, one_time)


func try_court_projection(npc, context) -> Array:
	if npc.general_id != 0xA8 or npc.condition_address != 0xA072:
		return [false, null]
	var projection = court_scene_projection if court_scene_owner == context and court_scene_place == npc.place and context.place == npc.place \
		else project_court_npc(npc, context)
	return [true, projection]


func prepare_court_scene(place: int, context, actions: Array) -> void:
	court_scene_owner = null
	court_scene_place = -1
	for npc in db.data.npcs:
		if npc.place != place or npc.general_id != 0xA8 or npc.condition_address != 0xA072:
			continue
		court_scene_projection = project_court_npc(npc, context)
		court_scene_owner = context
		court_scene_place = place
		if court_scene_projection.current_town_after_load != current_court(context):
			actions.append_array(court_actions(court_scene_projection.current_town_after_load))
		break


func try_court_dialogue_name_index(dialogue_id: int, context) -> Array:
	var index: int = -1
	if dialogue_id == 0x0CF:
		if court_scene_owner == context and context.place == court_scene_place:
			if court_scene_projection.dialogue_id == dialogue_id:
				index = court_scene_projection.name_table_index
		else:
			for npc in db.data.npcs:
				if npc.place != context.place or npc.general_id != 0xA8 or npc.condition_address != 0xA072:
					continue
				var projected = project_court_npc(npc, context)
				if projected.visible and projected.dialogue_id == dialogue_id:
					index = projected.name_table_index
				break
	#9EDD writes4D from pending, not from the record clerk's parent room.
	elif dialogue_id == 0x0CE:
		index = pending_court(context)
	return [index > 0 and CourtNoticeRulesScript.is_court_town(index), index]



func prepare_luo_gate_deployment(place: int, context) -> void:
	if place == 0x23:
		luo_gate_push_count = LuoGateRulesScript.on_guard_deployment(luo_gate_push_count,
				context.flag(CampaignFlags.story_bit(0x15)))


func poll_luo_gate(state, new_buttons: int) -> bool:
	var step = LuoGateRulesScript.step(luo_gate_push_count,
			state.flag(CampaignFlags.story_bit(0x15)), state.x, state.y, new_buttons, state.map_variants[9])
	luo_gate_push_count = step.push_count
	if not step.opened:
		return false
	state.set_flag(CampaignFlags.story_bit(0x15), true)
	state.map_variants[9] = step.map_variant9
	state.direction = 0
	return true



static func current_court(context) -> int:
	for town in COURT_PLACES:
		if context.flag(0x607E00 + town):
			return town
	return 0x7E if context.flag(CampaignFlags.TAO_QIAN_SUCCESSION) else 0x7F


static func court_actions(town: int) -> Array:
	var result: Array = []
	for court in COURT_PLACES:
		result.append(act(CampaignActionKind.SET_FLAG, 0x607E00 + court, 1 if court == town else 0))
	return result


static func with_court(actions: Array, town: int) -> Array:
	actions.append_array(court_actions(town))
	return actions


static func territory(context, id: int) -> bool:
	return SiegeRulesScript.is_owned(context, id)


static func bit(context, bit: int) -> bool:
	return context.flag(CampaignFlags.story_bit(bit))


## E888's exact general-state gate for the one reviewed A903 deployment.
## Keep source defaults: an absent flag is not the same as byte00.
static func scene_general_state(context, id: int, source) -> int:
	if context is GameState:
		return context.general_state(id, source)
	if context.has_character(id):
		return 0xC0
	var prefix: int = 0x630000 + (id << 8)
	for value in 256:
		if context.flag(prefix + value):
			return value
	if context.flag(CampaignFlags.general_available(id)):
		return 0x90
	return 0x98 if source != null and source.initial_encounter != 0 else 0x80


func try_scene_npc_visibility(npc, context) -> Array:
	var visible: bool = true
	var slot: int = npc.slot
	if npc.general_id == 0xA8:
		var projection: Array = try_court_projection(npc, context)
		if projection[0]:
			return [true, projection[1].visible]
	match npc.place:
		0x03:  # A218 only clears flags; preserve the General80 gate.
			if slot >= 3 and slot <= 7:
				return [true, not (context.flag(CampaignFlags.place_changed(0x03)) and bit(context, 0))]
			if slot == 8:
				# Early saves made before the deployment-order fix never had the audience.
				var missed_audience: bool = context.flag(CampaignFlags.TAO_QIAN_SUCCESSION) and \
						not context.flag(CampaignFlags.XUZHOU_ENVOY_PRESENTED) and story_phase(context) == 2 and \
						current_court(context) == 0x7E and not territory(context, 6)
				visible = context.flag(CampaignFlags.place_changed(0x03)) and bit(context, 0) and \
						(not bit(context, 1) or missed_audience)
				return [true, visible]
		0x09:
			if slot <= 1:
				return [true, not territory(context, 0x0D)]  # A526
		0x0A:
			if slot == 5:
				return [true, bit(context, 6) and story_phase(context) < 3]  # A555
		0x0D:
			if slot == 0:
				return [true, story_phase(context) < 4]
			if slot == 3:
				return [true, story_phase(context) >= 4]  # A6F3
		0x17:
			if slot == 0:
				# 旧档拒绝招募也会置 1C，只有已拥有徐庶或确实读信离队才隐藏。
				return [true, not bit(context, 0x11) and not CampaignKeyEventsScript.owns_officer(context, 0xD6)]
		0x2A:
			if slot == 0:
				return [true, context.flag(ChestMapRulesScript.flag_key(0x2A, 0))]  # A690
		0x18:
			if slot == 0:
				return [true, not bit(context, 5)]  # A9AA
		0x1A:
			if slot == 1:
				return [true, bit(context, 5)]  # A9B9
		0x1C:
			if slot <= 1:
				return [true, bit(context, 0x12)]  # AD82
			if slot == 2:
				return [true, context.flag(CampaignFlags.GUAN_SUO_INTRODUCED)]
		0x1D:  # AB8A runs once for the complete castle deployment.
			if slot == 6:
				return [true, false]
			if slot == 8 or slot == 9:
				return [true, bit(context, 0x12)]
			if slot >= 1 and slot <= 4:
				return [true, not bit(context, 0x0D)]
			if slot == 5:
				return [true, not bit(context, 0x0E)]
			if slot == 7:
				return [true, bit(context, 0x10) and not CampaignKeyEventsScript.owns_officer(context, 0xD5)]
		0x20:
			if slot == 0:
				return [true, story_phase(context) != 1 and not context.flag(0x672004) and not context.flag(0x677804)]  # A418
		0x21:
			if slot == 0:
				return [true, not context.flag(0x677104) and not context.flag(0x672104)]  # A4DD
		0x23:
			if slot == 0:
				# 撞开牢门只改变刘璋的对白，平叛后再撤下牢内的演员。
				return [true, not bit(context, 0x15) or not territory(context, 0x27)]
		0x24:
			if slot >= 1 and slot <= 3:
				return [true, false]  # B0A2
		0x33:
			if slot == 0:
				return [true, not territory(context, 0x20)]  # AE9D
		0x4F:
			if slot == 0:
				return [true, not context.flag(CampaignFlags.place_changed(0x7B))]  # A35E
		0x50:
			if slot == 0:
				return [true, not territory(context, 0x27)]  # AEC1
		0x58:
			if slot == 1:
				return [true, not bit(context, 0x18)]  # B339
		0x59:
			if slot == 2:
				return [true, not bit(context, 0x18)]  # B353
		0x5A:
			if slot == 6:
				return [true, not bit(context, 0x18)]  # B346
		0x5E:
			if slot == 1 or slot == 2:
				return [true, not territory(context, 0x27)]  # B110
		0x5F:  # B0EF
			if slot == 0:
				return [true, bit(context, 0x15)]
			if slot == 3 or slot == 4:
				return [true, not bit(context, 0x15)]
			if slot == 2 or slot == 9:
				return [true, not bit(context, 0x15) or not territory(context, 0x27)]
		0x60:
			if slot == 1 or slot == 2 or slot == 5:
				return [true, not territory(context, 0x27)]  # AEF5
		0x63:
			if slot == 5:
				return [true, bit(context, 0x13)]  # B17D
		0x64:  # ABCC
			if slot == 0 or slot == 4:
				return [true, bit(context, 0x12)]
			if slot == 3:
				return [true, not bit(context, 0x12)]
			if slot == 6:
				return [true, bit(context, 0x0E) and bit(context, 0x11) and not bit(context, 0x10)]
		0x67:
			if slot == 4:
				# E888 requires80 before A93A.
				return [true, scene_general_state(context, 0x27, db.character(0x27)) == 0x80]
		0x68:
			if slot == 0:
				return [true, not bit(context, 0x0B)]  # A8AF
		0x6A:
			if slot == 6:
				return [true, not context.flag(CampaignFlags.YUAN_SHU_EXECUTED)]
		0x6E:
			if slot == 7:
				return [true, context.flag(CampaignFlags.place_changed(0x6E))]  # A69C
		0x6F:
			if slot == 11:
				return [true, bit(context, 3)]
			if slot == 7:
				return [true, bit(context, 6)]  # A53C
		0x71:
			if slot == 6:
				return [true, not context.flag(0x67F102) and not context.flag(CampaignFlags.place_changed(0x71))]
			if slot == 9:
				return [true, bit(context, 2)]  # A4B9
		0x74:
			if slot == 0:
				return [true, not context.flag(0x677408) and not context.flag(0x677004)]  # A468
		0x78:
			if slot == 4 or slot == 5:
				return [true, story_phase(context) < 2]  # A408
		0x7B:
			if slot == 1 or slot == 5:
				return [true, not context.flag(CampaignFlags.place_changed(0x7B))]  # A34F
	return [false, visible]


func adjust_scene_npc_text(npc, context, text: int) -> int:
	# A86D increments the deployed low text byte only for raw631B=00.
	if npc.place == 0x12 and npc.slot == 0 and context.flag(CampaignFlags.YUAN_SHU_EXECUTED):
		text = (text & 0x300) | ((text + 1) & 255)
	# ABCC is the whole-scene64 prefix; ABF2 writes only05E7.
	if npc.place == 0x64 and npc.slot == 4 and bit(context, 0x12) and bit(context, 0x13) and bit(context, 0x14):
		text = (text & 0x300) | 0xCA
	if npc.place == 0x69:
		if npc.slot == 5 and context.flag(CampaignFlags.YUAN_SHU_EXECUTED):
			text = (text & 0x300) | ((text + 1) & 255)
		if npc.slot == 6 and CampaignKeyEventsScript.owns_officer(context, 0xD6):
			text = (text & 0x300) | ((text + 1) & 255)
	if npc.place == 0x73 and npc.slot == 0 and bit(context, 0x0C):
		text = (text & 0x300) | 0xEE
	if npc.place == 0x0D and (npc.slot == 2 or npc.slot == 3):
		# 两个酒客共用获救进度。交信后一个恢复闲聊，另一个报平安。
		if bit(context, 0x0B) or CampaignKeyEventsScript.owns_officer(context, 0xD7):
			return npc.text1 if npc.slot == 2 else npc.text2
		if npc.slot == 2 and story_phase(context) >= 4:
			return npc.text2
	if npc.place == 0x65 and bit(context, 0x13) and bit(context, 0x14):
		if npc.slot == 1:
			text = (text & 0x300) | 0x96
		if npc.slot == 2:
			text = 0x27B
		if npc.slot == 5:
			text = 0x27C
	return text


## Apply source scene-load side effects once after an actual warp, before actor deployment.
func on_scene_entered(place: int, context) -> Array:
	prepare_luo_gate_deployment(place, context)
	var actions: Array = []
	# 旧档若已读信送走徐庶，不能再要求他回渤海开路。出城落点也读取此标记。
	if place == BohaiBridgeRules.PLACE and bit(context, 0x11) and not bit(context, 8):
		actions.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.story_bit(8), 1))
	if place == 0x20 and story_phase(context) == 1:
		actions.append(act(CampaignActionKind.SET_FLAG, SiegeRulesScript.ownership_flag(6), 1))
		actions.append(act(CampaignActionKind.SET_FLAG, 0x672004, 0))
		actions.append(act(CampaignActionKind.SET_FLAG, 0x677804, 0))
	if place == 0x19 and story_phase(context) >= 6 and bit(context, 0x0F) and not context.flag(CampaignFlags.place_changed(0x19)):
		actions.append(act(CampaignActionKind.SET_FLAG, CampaignFlags.place_changed(0x0C), 1))
		actions.append_array(pending_court_actions(0x6A))
	prepare_court_scene(place, context, actions)
	return actions


## Source condition-prefix writes applied once to the loaded actors.
func apply_npc_deployment_changes(actors, context) -> void:
	for actor in actors:
		if actor.place == BohaiBridgeRules.PLACE and actor.slot == BohaiBridgeRules.ACTOR_SLOT and bit(context, 8):
			# 读档和重进城不重播让路动画，按原规则避开队伍，绘制和碰撞一起移到桥侧。
			var tail_x: int = context.world_trail[2].x if context.world_trail.size() == 3 else context.x
			actor.x += BohaiBridgeRules.horizontal_delta(actor.x & 15, context.x & 15, tail_x & 15)
			actor.previous_x = actor.x
		# ABFC-AC09 frees the five guards only after story0E and a
		# real redeployment. Do not turn a pre-night blockade into AI.
		if actor.place == 0x64 and actor.slot >= 1 and actor.slot <= 5 and bit(context, 0x0E):
			actor.flags &= ~0x08
		# The sequel field atlas maps the original stand-in (Jiang Qin) to Liu Bei.
		# Use the blue-uniformed courier for this audience only.
		if actor.place == 0x03 and actor.slot == 8 and context.flag(CampaignFlags.place_changed(0x03)) and bit(context, 0):
			actor.appearance_id_override = 0xEE


## Scripted scene movement uses the same authoritative actor as collision and drawing.
func apply_npc_scripted_changes(actors, context) -> void:
	if not context.flag(GUARD_MOVED_FLAG):
		return
	for actor in actors:
		if actor.place == 0x0E and actor.slot == 1 and actor.x == 487 and actor.y == 22:
			NpcMotionRulesScript.begin_scripted_horizontal(actor, 1)


# （class_name CampaignKeyEvents，ResolveKeyEvent ~80 分支 match），运行时经
# _init 注入的伴生实例 keyEvents / 预加载常量 CampaignKeyEventsScript 转派。
# 五个共享 helper 与 key_events 实现逐行 diff 语义完全一致 ⇒ 删除本文件旧实现，
# 保留同名薄转派、调用点不动；形态说明：
# - StoryPhase / WriteOriginalCityState / WriteOriginalCityByte：两侧皆 static，
#   转派保持 static 签名（campaign_selfcheck 的静态调用点与未来静态调用方不破）。
# - TryKeyNpcVisibility / AdjustKeyNpcText / ResolveKeyEvent：两侧皆实例，转派
#   经 keyEvents 实例（activeNpc / recruit* 状态即在该实例上，见顶部字段注释）。
# - AnswerA6D6Yes / AnswerA6D6No / PangTongRecruitFailed：key_events 有同名同值


## 逐行 diff：GameState→storyPhase、否则 1，两侧语义完全一致（仅写法差）。
static func story_phase(context) -> int:
	return CampaignKeyEventsScript.story_phase(context)


## 逐行 diff：分支集合/判定顺序/各返回值完全一致（key_events 版多一个 visible
## 中间变量再返回，值路径逐条相等）。
func try_key_npc_visibility(npc, context) -> Array:
	return key_events.try_key_npc_visibility(npc, context)


## 逐行 diff：三处文本改选条件与返回值逐字节一致。
func adjust_key_npc_text(npc, context, text: int) -> int:
	return key_events.adjust_key_npc_text(npc, context, text)


## 调用侧（ResolveCallback 显式转派分支透传，default 分支以 Missing 补齐）。
func resolve_key_event(address: int, context):
	return key_events.resolve_key_event(address, context)


## 逐行 diff：WriteOriginalCityByte(place,3) + 0x6780+place 清零，两版一致。
static func write_original_city_state(actions: Array, place: int) -> void:
	CampaignKeyEventsScript.write_original_city_state(actions, place)


## 逐行 diff：PlaceChanged 写 value&1 + 位 2..0x80 逐个 SetFlag，两版一致。
static func write_original_city_byte(actions: Array, place: int, value: int) -> void:
	CampaignKeyEventsScript.write_original_city_byte(actions, place, value)


## 面对目标直接使用任务物品和从背包使用共用同一入口。
func resolve_field_item(item_id: int, state, physical_slot: int = -1, item_index: int = -1):
	return key_events.resolve_field_item(item_id, state, physical_slot, item_index)
