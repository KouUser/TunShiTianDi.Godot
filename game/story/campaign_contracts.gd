#
# 结构决策（跨文件引用形态，全工程统一）：
#   跨文件引用形态：CampaignContracts.CampaignActionKind.ShowDialogue
#                （或 preload 脚本 const 后 <Const>.CampaignActionKind.ShowDialogue）。
#   CampaignContracts.CampaignAction.new(...)（同 RomData.RomCharacter 先例）。
#   跨文件引用形态 CampaignContracts.CampaignFlags.NpcSpoken(place, slot)。
extends RefCounted
class_name CampaignContracts


## The game session owns state; campaign rules only read it and return commands.
##   HasItem/Flag/IsBattleWon —— 由 GameState 鸭子类型满足。）
##   HasPhysicalItem/RemovePhysicalItemReverse。）


enum CampaignActionKind {
	SHOW_DIALOGUE = 0,
	GIVE_GOLD = 1,
	GIVE_FOOD = 2,
	JOIN_PARTY = 3,
	REMOVE_PARTY = 4,
	GIVE_ITEM = 5,
	TAKE_ITEM = 6,
	SET_FLAG = 7,
	SET_CHAPTER = 8,
	START_BATTLE = 9,
	OPEN_SHOP = 10,
	INN = 11,
	HEAL_PARTY = 12,
	SAVE = 13,
	TELEPORT = 14,
	WAIT_FRAMES = 15,
	PROMPT_YES_NO = 16,
	UNHANDLED = 17,
	SET_RETURN_POINT = 18,
	SCALE_PARTY_SOLDIERS = 19,
	REMOVE_PHYSICAL_SLOT = 20,
	RECOVER_LIVING_PARTY = 21,
	SET_EXPERIENCE = 22,
	OPEN_ROSTER = 23,
	REMOVE_FROM_FORMATION = 24,
	OPEN_RECORD_OFFICER = 25,
	NIGHT_REST = 26,
	NIGHT_BATTLE_REDRAW = 27,
	NIGHT_VICTORY_POSITION = 28,
	NIGHT_VICTORY_STEP = 29,
	INCREMENT_CITY_BYTE = 30,
	YUAN_SHANG_DEPARTURE = 31,
	KONG_MING_PATIENT_WAIT = 32,
	KONG_MING_WAKE = 33,
	KONG_MING_RETURN_WAIT = 34,
	ZHOU_CANG_PASSAGE = 35,
	OPEN_BOHAI_BRIDGE_PASS = 36,
	TRY_JOIN_PARTY = 37,
	RETAIN_NPC_DIALOGUE = 38,
	TRY_GIVE_ITEM = 39,
	WAIT_DIALOGUE_INPUT = 40,
	FLOOD_PLAN = 41,
	NPC_EXIT = 42,
	TIMED_DIALOGUE_INPUT = 43,
	FIELD_QUAKE = 44,
	GUAN_ZHANG_DEPARTURE = 45,
	SILVER_KEY = 46,
	BEGIN_SCENE_CHANGE = 47,
	END_SCENE_CHANGE = 48,
}

enum CampaignDepartureInventory { UNEQUIP = 0, PRESERVE = 1 }


class CampaignAction extends RefCounted:
	var kind: int = 0  # CampaignActionKind 标量
	var id: int = 0
	var value: int = 0
	var x: int = 0
	var y: int = 0
	var place: int = 0
	var text = null
	var complete_callback: int = 0
	var dialogue_speaker_id: int = -1

	static func officer_status(id: int, status: int) -> CampaignAction:
		return CampaignAction.new(CampaignActionKind.SET_FLAG, OfficerStatus.key(id, status), 1)


	static func unlock(id: int) -> CampaignAction:
		return officer_status(id, OfficerStatus.RECRUITABLE)


	func _init(kind_: int, id_: int = 0, value_: int = 0, text_ = null) -> void:
		kind = kind_
		id = id_
		value = value_
		text = text_


class CampaignFlags extends RefCounted:
	const STARTING_GIFT: int = 0xA1A0
	const TAO_QIAN_SUCCESSION: int = 0xA279
	const XUZHOU_ENVOY_PRESENTED: int = 0xA300
	const YUAN_SHU_COMMISSION: int = 0xA569
	# 南阳四次拒绝求饶后写入的武将状态 $631B = 00。放走或未拦截时没有这个标记。
	const YUAN_SHU_EXECUTED: int = 0x631B00
	# 兵变后刘备引见关索，必须区分实际写入的 $63A4 和武将表缺省的 80。
	const GUAN_SUO_INTRODUCED: int = 0x63A480
	const KONG_MING_FIRST_VISIT: int = 0xAABB
	const KONG_MING_SECOND_VISIT: int = 0xAAD7
	const KONG_MING_JOINED: int = 0xAA39
	# 独立于原版的城内对话位、隐藏物品表和武将掉落。
	const DUNJIA_CLUE: int = 0x50000
	const DUNJIA_FOUND: int = 0x50001
	const FAQIU_SEAL_FOUND: int = 0x50002
	# 关羽寻医独立于长沙府的对话位，收齐盟书重置城内对白时也要保留。
	const GUAN_YU_SEEKS_DOCTOR := 0x50003
	const HUA_TUO_CLUE := 0x50004
	const HUA_TUO_LOST_BAG := 0x50005
	const HUA_TUO_BAG_FOUND := 0x50006
	const HUA_TUO_INVITED := 0x50007
	const GUAN_YU_HEALED := 0x50008
	const IMPERIAL_SEAL_RECEIVED := 0x50009
	const TAVERN_FAN_RECEIVED := 0x5000A
	const CAO_CAO_JOINED := 0x5000B

	static func place_changed(place: int) -> int:
		return 0x6700 + (place & 127)

	static func place_entered(place: int) -> int:
		return ((0x6700 + (place & 127)) << 8) | 2

	static func place_exited(place: int) -> int:
		return ((0x6700 + (place & 127)) << 8) | 4

	static func story_bit(bit: int) -> int:
		return 0x10000 + bit

	static func npc_consumed(place: int, slot: int) -> int:
		return 0x30000 + (place & 127) * 16 + slot

	static func npc_spoken(place: int, slot: int) -> int:
		return 0x40000 + (place & 127) * 16 + slot

	static func map_variant(slot: int) -> int:
		return 0x6570 + slot

	static func general_available(id: int) -> int:
		return 0x6300 + id


## Ported from bank 0D $9587-$95F3 and its $96F3-$9737 data, not guessed defaults.
class InitialGameSetup extends RefCounted:
	const SPAWN_X: int = 454
	const SPAWN_Y: int = 18
	const SPAWN_PLACE: int = 0x05
	const SPAWN_DIRECTION: int = 0
	const CHAPTER: int = 0
	const LEVEL: int = 1
	const GOLD: int = 0
	const FOOD: int = 0
	const SP: int = 0
	const MAXIMUM_SP: int = 10
	const PARTY_IDS: Array = [0xA8, 0xA9, 0xAA]

	static func soldiers_for(id: int) -> int:
		return 314 if id == 0xA8 else 100

	static func inventory_for(id: int) -> Array:
		return [0x41, 0x40 if id == 0xA8 else 0x59]

	static func opening(split_house_continuation: bool = false) -> Array:
		var actions: Array = [
			CampaignAction.new(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x080),
			CampaignAction.new(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x081),
		]
		# The selected translation splits the old combined house text at
		# F9/F12D. Keep its visible continuation without executing font code.
		if split_house_continuation:
			actions.append(CampaignAction.new(CampaignContracts.CampaignActionKind.SHOW_DIALOGUE, 0x082))
		return actions
