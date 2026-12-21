# 运行：Godot --headless --path <proj> -s res://tests/unit/story/key_events_selfcheck.gd
#
# 每条注释；不依赖 ROM 数据文件，context 全部用鸭子对象——非 GameState 实例，
#   1) ResolveKeyEvent 0xA576（WithPendingCourt 前插 8 条 pending-court + 自身 6 条）
#   2) AcceptNightRest(0x110024)（含 NightAmbush 静态序列，context 无关可精确断言）
#   3) 0xAA39 三顾茅庐·第三次到家（StoryBit0x10 分支 + Prompt yes/no 倒置语义）
#   4) 0xB1EB 水淹计划素材分支（三分支）+ AcceptFloodPlan 未含 FloodPlan 分支
#   5) 0xB169 AllianceLetter / WriteOriginalCityState（含 otherBit 双城连锁，28 条全等）
#   6) YuanShuPursued 追问计数（实例状态递减）+ 终局三连
#   7) 0xB360 / 0xA47C（pending-court 前插 + NpcExit 初始化器）
#   8) ResolveFieldItem 0x18 银钥匙坐标门 + UseBagEntry 物理槽位语义（0x1B 带槽）
#   9) TryKeyNpcVisibility / AdjustKeyNpcText（out 参数形态 + 文本改选）
extends "res://tests/unit/self_check.gd"

const KeyEventsScript := preload("res://game/story/campaign_key_events.gd")
const Contracts := preload("res://game/story/campaign_contracts.gd")

const K := Contracts.CampaignActionKind  # 简写；跨文件枚举本体在 campaign_contracts.gd


class DuckCtx extends RefCounted:
	# StoryPhase→1、`context as GameState`→null 分支。
	var flags: Array = []
	var items: Array = []
	var formation_items: Array = []
	var place: int = 0
	var x: int = 0
	var y: int = 0
	var direction: int = 0

	func flag(id: int) -> bool:
		return flags.has(id)

	func has_character(id: int) -> bool:
		return false

	func has_item(id: int) -> bool:
		return items.has(id)

	func has_formation_item(id: int) -> bool:
		return formation_items.has(id)


func _sig(actions: Array) -> Array:
	# CampaignAction → [kind,id,value,x,y,place,completeCallback]
	var out: Array = []
	for a in actions:
		out.append([a.kind, a.id, a.value, a.x, a.y, a.place, a.complete_callback])
	return out


func _eq(actions, expected: Array, label: String) -> void:
	if actions == null:
		printerr("  FAIL ", label, " -> got null")
		_fails += 1
		return
	var got := _sig(actions)
	if got == expected:
		print("  ok  ", label, " (", expected.size(), " actions 全等)")
	else:
		_fails += 1
		printerr("  FAIL ", label)
		printerr("    got      ", got)
		printerr("    expected ", expected)


func _pending_court(expected_town: int) -> Array:
	# key=0x607F00+town，value=(town==expected)。
	var out: Array = []
	for c in [0x7E, 0x6F, 0x6A, 0x66, 0x64, 0x5D, 0x57, 0x51]:
		out.append([K.SET_FLAG, 0x607F00 + c, 1 if c == expected_town else 0, 0, 0, 0, 0])
	return out


func _city_state_v3(place: int) -> Array:
	# WriteOriginalCityState：WriteOriginalCityByte(place,3) = PlaceChanged 写 3&1，
	# 位 2..0x80 逐个 ((0x6700+place)<<8)|bit 写 (3&bit)!=0；再 0x6780+place 写 0。
	var out: Array = []
	out.append([K.SET_FLAG, 0x6700 + place, 1, 0, 0, 0, 0])  # 3&1
	var bits := { 2: 1, 4: 0, 8: 0, 0x10: 0, 0x20: 0, 0x40: 0, 0x80: 0 }
	for bit in [2, 4, 8, 0x10, 0x20, 0x40, 0x80]:
		out.append([K.SET_FLAG, ((0x6700 + place) << 8) | bit, bits[bit], 0, 0, 0, 0])
	out.append([K.SET_FLAG, 0x6780 + place, 0, 0, 0, 0, 0])
	return out


func _initialize() -> void:
	var ke = KeyEventsScript.new(null)

	# --- 1) 0xA576 徐州回朝：8 条 pending-court(0x6F) 前插 + 自身 6 条 ---
	var ctx = DuckCtx.new()
	var exp1: Array = _pending_court(0x6F)
	exp1.append([K.SET_FLAG, 0x10006, 1, 0, 0, 0, 0])            # StoryBit(6)
	exp1.append([K.SET_FLAG, 0x670A04, 0, 0, 0, 0, 0])           # PlaceExited(0x0A)=((0x6700+0x0A)<<8)|4
	exp1.append([K.SET_RETURN_POINT, 0x6F, 2, 475, 187, 0, 0])
	exp1.append([K.HEAL_PARTY, 0, 1, 0, 0, 0, 0])
	exp1.append([K.TELEPORT, 0, 0, 52, 21, 1, 0])
	exp1.append([K.SHOW_DIALOGUE, 0x120, 0, 0, 0, 0, 0])
	_eq(ke.resolve_key_event(0xA576, ctx), exp1, "0xA576 WithPendingCourt(0x6F)+回朝6步")

	# --- 2) AcceptNightRest 0x110024：安歇→伏兵（NightAmbush context 无关） ---
	var exp2: Array = [
		[K.SHOW_DIALOGUE, 0x19F, 0, 0, 0, 0, 0],
		[K.NIGHT_REST, 0, 0, 0, 0, 0, 0],
		[K.SHOW_DIALOGUE, 0x1A0, 0, 0, 0, 0, 0],
		[K.NIGHT_BATTLE_REDRAW, 0, 0, 0, 0, 0, 0],
		[K.SET_FLAG, 0x1000D, 1, 0, 0, 0, 0],                     # StoryBit(0x0D)
	]
	exp2.append_array([
		[K.NIGHT_BATTLE_REDRAW, 0, 0, 0, 0, 0, 0],                 # NightAmbush(context)
		[K.START_BATTLE, 0x1B, 0, 0, 0, 0, 0],
		[K.NIGHT_VICTORY_POSITION, 0, 0, 0, 0, 0, 0],
		[K.SHOW_DIALOGUE, 0x1A3, 4, 0, 0, 0, 0],                  # Automatic=4
		[K.NIGHT_VICTORY_STEP, 0, 0, 0, 0, 0, 0],
		[K.INCREMENT_CITY_BYTE, 0x64, 0, 0, 0, 0, 0],
		[K.SET_FLAG, 0x1000E, 1, 0, 0, 0, 0],                     # StoryBit(0x0E)
	])
	_eq(ke.resolve_key_event(0x110024, ctx), exp2, "AcceptNightRest 12 步（含 NightAmbush）")

	# --- 3) 0xAA39 三顾茅庐第三次：未醒→问话；已醒→KongMingReply(0x1BF) ---
	var exp3a: Array = [
		[K.SHOW_DIALOGUE, 0x1BA, 0, 0, 0, 0, 0],
		[K.PROMPT_YES_NO, 0x110007, 0x110006, 0, 0, 0, 0],         # yes=NoKongMingWait(耐心)，no=YesKongMingWait(叫醒)
	]
	_eq(ke.resolve_key_event(0xAA39, ctx), exp3a, "0xAA39 未醒→问话（yes/no 倒置语义）")
	var ctx_awake = DuckCtx.new()
	ctx_awake.flags = [0x10010]                                    # StoryBit(0x10)
	_eq(ke.resolve_key_event(0xAA39, ctx_awake), [
		[K.SHOW_DIALOGUE, 0x1BF, 0, 0, 0, 0, 0],
		[K.KONG_MING_RETURN_WAIT, 0, 0, 0, 0, 0, 0],
	], "0xAA39 已醒→KongMingReply(0x1BF)")

	# --- 4) 0xB1EB 水淹素材三分支 ---
	var exp4tail: Array = [
		[K.SHOW_DIALOGUE, 0x236, 0, 0, 0, 0, 0],
		[K.PROMPT_YES_NO, 0x11001D, 0x11001E, 0, 0, 0, 0],
	]
	var mat_a: Array = exp4tail.duplicate(true)
	_eq(ke.resolve_key_event(0xB1EB, ctx), mat_a, "0xB1EB 无素材→仅问话")
	var ctx_mat = DuckCtx.new()
	ctx_mat.formation_items = [0x1E, 0x1F]
	var mat_b: Array = [
		[K.TAKE_ITEM, 0x1E, 1, 0, 0, 0, 0],
		[K.TAKE_ITEM, 0x1F, 1, 0, 0, 0, 0],
		[K.SET_FLAG, 0x10016, 1, 0, 0, 0, 0],                     # StoryBit(0x16)
	]
	mat_b.append_array(exp4tail)
	_eq(ke.resolve_key_event(0xB1EB, ctx_mat), mat_b, "0xB1EB 双素材→收料置位+问话")
	var ctx_done = DuckCtx.new()
	ctx_done.flags = [0x10016]
	_eq(ke.resolve_key_event(0xB1EB, ctx_done), [[K.FLOOD_PLAN, 0, 0, 0, 0, 0, 0]], "0xB1EB 已备料→FloodPlan")
	# AcceptFloodPlan：备料未置→无 WaitDialogueInput/FloodPlan 尾巴
	_eq(ke.resolve_key_event(0x11001D, ctx), [
		[K.SET_FLAG, 0x675C20, 1, 0, 0, 0, 0],
		[K.SHOW_DIALOGUE, 0x237, 0, 0, 0, 0, 0],
	], "AcceptFloodPlan 未备料→2 步")

	# --- 5) 0xB169 AllianceLetter(0x13, 0x63, 0x14) ---
	var exp5: Array = [[K.SET_FLAG, 0x10013, 1, 0, 0, 0, 0]]       # StoryBit(0x13)
	exp5.append_array(_city_state_v3(0x63))
	_eq(ke.resolve_key_event(0xB169, ctx), exp5, "0xB169 无 otherBit→1+9 条")
	var ctx_allied = DuckCtx.new()
	ctx_allied.flags = [0x10014]                                    # StoryBit(0x14) 已盟
	var got5 = ke.resolve_key_event(0xB169, ctx_allied)
	var exp5b: Array = [[K.SET_FLAG, 0x10013, 1, 0, 0, 0, 0]]
	exp5b.append_array(_city_state_v3(0x63))
	exp5b.append_array(_city_state_v3(0x1C))
	exp5b.append_array(_city_state_v3(0x24))
	_eq(got5, exp5b, "0xB169 otherBit→28 条全等（0x63/0x1C/0x24 三城 commit）")

	# --- 6) YuanShuPursued 追问递减 ---
	ke.yuan_shu_questions_remaining = 2
	_eq(ke.resolve_key_event(0x11001A, ctx), [
		[K.SHOW_DIALOGUE, 0x15A, 0, 0, 0, 0, 0],
		[K.PROMPT_YES_NO, 0x110019, 0x11001A, 0, 0, 0, 0],
	], "YuanShuPursued 剩余>0→再问")
	_ok(ke.yuan_shu_questions_remaining == 1, "追问计数 2→1")
	_eq(ke.resolve_key_event(0x11001A, ctx), [
		[K.SHOW_DIALOGUE, 0x15D, 0, 0, 0, 0, 0],
		[K.SET_FLAG, 0x631B, 0, 0, 0, 0, 0],                      # GeneralAvailable(0x1B)=0x6300+0x1B
		[K.SET_FLAG, 0x631B00, 1, 0, 0, 0, 0],
	], "YuanShuPursued 终局三连")
	_ok(ke.yuan_shu_questions_remaining == 0, "追问计数 1→0")

	# --- 7) 0xB360 迁都/章节 + 0xA47C 关张撤离 ---
	var exp7: Array = _pending_court(0x57)
	exp7.append([K.SET_CHAPTER, 0, 7, 0, 0, 0, 0])
	_eq(ke.resolve_key_event(0xB360, ctx), exp7, "0xB360 pending-court(0x57)+SetChapter7")
	_eq(ke.resolve_key_event(0xA47C, ctx), [
		[K.NPC_EXIT, 0, 2, 0xF0, 0, 0x74, 0],                     # {place=0x74,x=0xF0}
		[K.SET_FLAG, 0x677408, 1, 0, 0, 0, 0],
	], "0xA47C NpcExit 初始化器+离场旗")
	_ok(ke.resolve_key_event(0x9999, ctx) == null, "default→null")

	# --- 8) ResolveFieldItem：银钥匙/物理槽 UseBagEntry ---
	var st_key = DuckCtx.new()
	st_key.items = [0x18]
	st_key.x = 316
	st_key.y = 21
	_eq(ke.resolve_field_item(0x18, st_key), [[K.SILVER_KEY, 0x18, 0, 0, 0, 0, 0]], "0x18 银钥匙坐标正确→SilverKey")
	st_key.x = 100
	_eq(ke.resolve_field_item(0x18, st_key), [[K.SHOW_DIALOGUE, 0x00A, 0, 0, 0, 0, 0]], "0x18 坐标错误→0x00A")
	var st_quake = DuckCtx.new()
	st_quake.items = [0x1B]
	st_quake.x = 23
	st_quake.y = 519
	_eq(ke.resolve_field_item(0x1B, st_quake, 5, 7), [
		[K.TAKE_ITEM, 0x1B, 3, 5, 7, 0, 0],                       # UseBagEntry 物理槽：value=3,x=槽,y=索引
		[K.FIELD_QUAKE, 5, 0, 0, 0, 0, 0],
	], "0x1B 带物理槽→消费条目+FieldQuake")
	var st_empty = DuckCtx.new()
	_eq(ke.resolve_field_item(0x18, st_empty), [], "未持有→Empty")
	var st_ord = DuckCtx.new()
	st_ord.items = [0x77]
	_ok(ke.resolve_field_item(0x77, st_ord) == null, "0x77 持有但非任务道具→null（普通背包逻辑）")

	# --- 9) TryKeyNpcVisibility / AdjustKeyNpcText ---
	var n19s2 = _Npc.new(0x19, 2, 0)
	_eq_arr(ke.try_key_npc_visibility(n19s2, ctx), [true, true], "0x19 slot2 鸭子 phase=1<6→可见")
	var n19s3 = _Npc.new(0x19, 3, 0)
	_eq_arr(ke.try_key_npc_visibility(n19s3, ctx), [true, false], "0x19 slot3 恒不可见")
	var n19s1 = _Npc.new(0x19, 1, 0)
	_eq_arr(ke.try_key_npc_visibility(n19s1, ctx), [true, false], "0x19 slot1 phase=1<6→ok=true, visible=false(计算值)")
	var n19s5 = _Npc.new(0x19, 5, 0)
	_eq_arr(ke.try_key_npc_visibility(n19s5, ctx), [false, true], "0x19 slot5 越出 0..3→ok=false 且 visible 保持初值 true")
	var n1_bs0 = _Npc.new(0x1B, 0, 0)
	_eq_arr(ke.try_key_npc_visibility(n1_bs0, ctx), [true, false], "0x1B slot0 未访茅庐→不可见")
	var ctx_vis = DuckCtx.new()
	ctx_vis.flags = [0x10007]                                      # StoryBit(7)
	_eq_arr(ke.try_key_npc_visibility(n1_bs0, ctx_vis), [true, true], "0x1B slot0 已访茅庐→可见")
	_ok(ke.adjust_key_npc_text(_Npc.new(0x19, 0, 0), ctx_awake, 0x111) == 0x1C3, "AdjustKeyNpcText 0x19/0 StoryBit0x10→0x1C3")
	_ok(ke.adjust_key_npc_text(_Npc.new(0x68, 0, 0), _ctx_with(0x6570 + 0x0D), 0x111) == 0x2A8, "AdjustKeyNpcText 0x68 MapVariant(0x0D)→0x2A8")
	_ok(ke.adjust_key_npc_text(_Npc.new(0x05, 0, 0), ctx, 0x111) == 0x111, "AdjustKeyNpcText 未命中→原样")

	if _fails == 0:
		print("SMOKE EV OK")
		quit(0)
	else:
		printerr("SMOKE EV FAILS=", _fails)
		quit(1)


class _Npc extends RefCounted:
	var place: int = 0
	var slot: int = 0
	var general_id: int = 0

	func _init(place_: int, slot_: int, general_id_: int) -> void:
		place = place_
		slot = slot_
		general_id = general_id_


func _ctx_with(flag: int) -> DuckCtx:
	var c = DuckCtx.new()
	c.flags = [flag]
	return c


func _eq_arr(got: Array, expected: Array, label: String) -> void:
	if got == expected:
		print("  ok  ", label)
	else:
		_fails += 1
		printerr("  FAIL ", label, " got=", got, " expected=", expected)
