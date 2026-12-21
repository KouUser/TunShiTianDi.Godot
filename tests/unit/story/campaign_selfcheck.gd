# 运行：Godot --headless --path <proj> -s res://tests/unit/story/campaign_selfcheck.gd
# 状态基线：RomDatabase.Load() + GameState.NewGame(false)
#   （flags = {0x6505,0x6528,0x6529,0x6543..0x6547,0x654E}，storyPhase=1，
#    party = A8/A9/AA，returns = [(311,121,0,2),(380,377,0x7F,2)]）。
extends "res://tests/unit/self_check.gd"

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const CampaignRuntimeScript := preload("res://game/story/campaign_runtime.gd")
const Contracts := preload("res://game/story/campaign_contracts.gd")
const SiegeScript := preload("res://game/story/siege_rules.gd")
const TransitionScript := preload("res://game/world/world_transition_rules.gd")
const FixedVictoryScript := preload("res://game/story/fixed_victory_rules.gd")


func _find_npc(db, place: int, slot: int):
	for npc in db.data.npcs:
		if npc.place == place and npc.slot == slot:
			return npc
	return null


func _has_action(actions: Array, kind: int, id: int, value: int) -> bool:
	for a in actions:
		if a.kind == kind and a.id == id and a.value == value:
			return true
	return false


func _sig(actions) -> Array:
	# CampaignAction → [kind,id,value,x,y,place,completeCallback]
	# （与 key_events_selfcheck.gd._sig 同形态，便于逐条对照 EV 期望值）
	var out: Array = []
	for a in actions:
		out.append([a.kind, a.id, a.value, a.x, a.y, a.place, a.complete_callback])
	return out


func _entrance_edges(db: RomDatabase) -> void:
	var s := GameState.new_game(false)
	s.place = 0
	s.returns.clear()
	s.y = 121
	for direction in [1, 3]:
		s.direction = direction
		s.x = 311 if direction == 1 else 310
		_ok(not TransitionScript.try_apply(s, db, 0x0E) and s.place == 0 and s.returns.is_empty(),
				"横跨楼桑村口不重复进村 %d" % direction)
		s.x = 310 if direction == 1 else 311
		_ok(TransitionScript.try_apply(s, db, 0x0E) and s.place == 127 and s.returns.size() == 1,
				"从外侧踏入楼桑村口 %d" % direction)
		TransitionScript.pop_parent(s)
	# 徐州入口右边是普通路面，入口表的坐标别名不能把它当成门。
	s.x = 295
	s.y = 123
	s.direction = 3
	_ok(TransitionScript.try_apply(s, db, 0x0E) and s.place == 126, "从右侧进入单格城门")


func _sishui(db) -> void:
	for direction in [0, 2]:
		var s := GameState.new_game(true)
		TransitionScript.travel_to_city(s, 292, 172)
		s.direction = direction
		_ok(TransitionScript.try_apply(s, db, 0x0E) and s.place == 32 and s.x == 119
				and s.y == (384 if direction == 2 else 398) and s.direction == direction, "汜水关外入口 %d" % direction)
		TransitionScript.pop_parent(s)
		_ok(s.place == 0 and s.y == (171 if direction == 2 else 173), "未破关退回原侧")
		s.story_phase = 2
		s.set_flag(SiegeScript.ownership_flag(6), true)
		s.y = 172
		s.direction = direction
		TransitionScript.try_apply(s, db, 0x0E)
		s.y = 391
		_ok(TransitionScript.try_apply(s, db, 0x0E) and s.place == 120 and s.x == 388
				and s.y == (48 if direction == 2 else 62) and s.direction == direction, "汜水关营地入口 %d" % direction)
		_ok(db.behavior_at(s.x, s.y, db.place(s.place).category, s.map_variants, s.place) < 0x0E, "营门落点可通行")
		s.x = 396
		s.y = 51
		_ok(TransitionScript.try_apply(s, db, 0x0E) and s.place == 118, "营帐入口不变")
		TransitionScript.pop_parent(s)
		_ok(s.place == 120 and s.x == 396 and s.y == 51, "营帐返回原位")
		s.y = 64 if direction == 2 else 46
		TransitionScript.pop_parent(s)
		_ok(s.place == 32 and s.direction == direction and s.y == 391, "穿营方向不变")
		s.y = 400 if direction == 2 else 382
		TransitionScript.pop_parent(s)
		_ok(s.place == 0 and s.direction == direction and s.y == 172 and s.returns.is_empty(), "穿关方向不变")
	var rt = CampaignRuntimeScript.new(db)
	var state := GameState.new_game(true)
	var npc = _find_npc(db, 120, 6)
	state.place = 120
	state.story_phase = 2
	rt.get_npc_interaction(npc, state)
	rt.resolve_callback(0xA463, state)
	var actions = rt.resolve_callback(rt.YES_RECRUIT, state)
	var join = actions.back()
	_ok(join.kind == Contracts.CampaignActionKind.TRY_JOIN_PARTY and join.id == 0xB9
			and state.recruit(join.id, db)[0] and db.character(join.id).name == "杨谨", "营地招募杨谨")


func _chengdu_couriers(db: RomDatabase) -> void:
	var state := GameState.new_game(false)
	state.place = 0x24
	state.returns.back().place = 0x5D
	state.set_flag(Contracts.CampaignFlags.story_bit(0x12), true)
	var actors := WorldActors.new(db, PartyTrail.new())
	var campaign := CampaignRuntime.new(db)
	actors.enter_scene(state, campaign)
	_ok(actors.definition(actors.get_actor(0x24, 0)).general_id == 0xA8, "成都主位保留刘备")
	var reports := [0x226, 0x227, 0x229]
	for slot in range(1, 4):
		var actor = actors.get_actor(0x24, slot)
		var npc = actors.definition(actor)
		_ok(not actor.visible and actors.deployed_dialogues[slot] == reports[slot - 1],
				"成都第%d名传令兵候场并保留对应急报" % slot)
		actor.visible = true
		_ok(npc.general_id == 0xEE and not db.character(npc.general_id).has_portrait
				and actors.npc_at(0x24, actor.x, actor.y).general_id == 0xEE,
				"成都第%d名传令兵再次交谈不冒用武将身份" % slot)
		actor.visible = false
	state.place = 0x58
	actors.enter_scene(state, campaign)
	_ok(actors.definition(actors.get_actor(0x58, 1)).general_id == 0xCC, "晋都的吕蒙仍用本人身份")


func _initialize() -> void:
	var db = RomDatabaseScript.load_data()
	_entrance_edges(db)
	_sishui(db)
	_chengdu_couriers(db)
	_ok(db != null and db.data != null, "RomDatabase.Load()")
	var state = GameStateScript.new_game(false)
	var rt = CampaignRuntimeScript.new(db)
	var k := Contracts.CampaignActionKind
	var f := Contracts.CampaignFlags

	#        L263-269、L149-171） =====
	_ok(CampaignRuntimeScript.story_phase(state) == 1, "StoryPhase(NewGame)==1（静态转派 key_events 真实现）")
	var yuan_shu: Array = rt.resolve_callback(0xA569, state)
	_ok(_has_action(yuan_shu, k.SET_CHAPTER, 0, 2), "0xA569 袁术受印 → SetChapter(0→2)（章节推进）")
	_ok(_has_action(yuan_shu, k.SET_FLAG, f.YUAN_SHU_COMMISSION, 1), "0xA569 → YuanShuCommission=1")
	var tao_qian: Array = rt.resolve_callback(0x110004, state)  # YesTaoQian
	_ok(_has_action(tao_qian, k.SET_CHAPTER, 0, 1), "YesTaoQian → SetChapter(0→1)（章节推进）")
	_ok(_has_action(tao_qian, k.SET_FLAG, f.TAO_QIAN_SUCCESSION, 1), "YesTaoQian → TaoQianSuccession=1")

	_ok(not rt.npc_visible(null, state), "NpcVisible(null)==false（CampaignRuntime.cs L48）")
	var n3s0 = _find_npc(db, 0x03, 0)
	_ok(n3s0 != null and n3s0.general_id == 0xA8, "样本存在：place3/slot0 general=A8")
	# L54 门：A8 在 party → GeneralState=0xC0 ≠ 0x80 → false（E87D：C0 抑制演员）
	_ok(rt.npc_visible(n3s0, state) == false, "NpcVisible(3/0,刘备替身 C0)==false（L54 门）")
	var n3s1 = _find_npc(db, 0x03, 1)
	_ok(n3s1 != null and n3s1.general_id == 0xE9, "样本存在：place3/slot1 general=E9")
	# 门：E9 未拥有、无 0x63xx 旗、initialEncounter=0 → 0x80 通过；
	# L63 slot1 → !YellowTurbansFinished = !Flag(0x6503)=!false → true
	_ok(rt.npc_visible(n3s1, state) == true, "NpcVisible(3/1)==true（L63：黄巾未灭，0x6503 未置）")
	var n3s8 = _find_npc(db, 0x03, 8)
	_ok(n3s8 != null and n3s8.general_id == 0xE7, "样本存在：place3/slot8 general=E7")
	# NpcConditions L58-66：slot8 = Flag(PlaceChanged(0x03)=0x6703)&&… → NewGame 无 0x6703 → false
	_ok(rt.npc_visible(n3s8, state) == false, "NpcVisible(3/8)==false（NpcConditions：0x6703 未置）")
	var n5s0 = _find_npc(db, 0x05, 0)
	# 无特例 → L68 默认 true（general E8=232, initialEncounter=0 → 门 0x80 通过）
	_ok(n5s0 != null and rt.npc_visible(n5s0, state) == true, "NpcVisible(5/0)==true（默认可见）")
	var dep1: Array = rt.get_npc_deployment_dialogue(n3s1, state)
	# y2=0x83、changed=false → 0x83&0x80≠0 → oneTime=true；文本被强制 0x099
	_ok(dep1[0] == 0x099 and dep1[1] == true, "3/1 文本强制 0x099、oneTime=true（y2&0x80）")

	# ===== 3) WorldTransitionRules：已知入口坐标非空 =====
	# 入口表 id0：src=(310,121)→dst(390,396) place=0x7F；NewGame returns[0]=(311,121,0)
	# FindOrdinaryEntry 含 sourceX+1 别名 → (311,121) 与 (310,121) 均命中
	var entry = TransitionScript.find_ordinary_entry(db, 311, 121)
	_ok(entry != null, "FindOrdinaryEntry(311,121) 非空（returns[0] 邻格命中 sourceX+1 别名）")
	if entry != null:
		_ok(entry.id == 0 and entry.place == 0x7F and entry.destination_x == 390 and entry.destination_y == 396,
			"入口 id0 place=0x7F dst=(390,396)")
	_ok(TransitionScript.find_ordinary_entry(db, 310, 121) != null, "FindOrdinaryEntry(310,121) 非空（sourceX 直配）")
	# 阶梯表 id229：src=(24,53)→dst(120,53) place=3（>229 段）
	var stair = TransitionScript.find_stair(db, 24, 53)
	_ok(stair != null, "FindStair(24,53) 非空（id229）")
	if stair != null:
		_ok(stair.id == 229 and stair.place == 0x03, "阶梯 id229 place=0x03")
	_ok(TransitionScript.find_stair(db, 311, 121) == null, "FindStair(311,121)==null（id0 属入口段，L 语义核对）")
	_ok(TransitionScript.from_nes_direction(1) == 2 and TransitionScript.from_nes_direction(3) == 1 \
			and TransitionScript.from_nes_direction(0) == 0 and TransitionScript.from_nes_direction(2) == 3,
		"FromNesDirection 序变换 0/2/3/1")
	# TryApply 0x0E：站在入口 (311,121)（NewGame returns[0] 落点）→ 压 returns 进 0x7F
	var s2 = GameStateScript.new_game(false)
	s2.x = 311
	s2.y = 121
	s2.place = 0
	_ok(TransitionScript.try_apply(s2, db, 0x0E) and s2.place == 0x7F and s2.x == 390 and s2.y == 396 and s2.returns.size() == 3,
		"TryApply(0x0E) 入口进入 0x7F + push return")
	_ok(TransitionScript.pop_parent(s2) and s2.place == 0 and s2.returns.size() == 2,
		"PopParent 弹出回 field(place0)")

	# ===== 4) SiegeRules.FindTriggeredBattle 城门坐标命中 =====
	# battle0=(295,101) 与 battle5=(295,101) 同格；NewGame 已拥有 0x6505(battle5)
	# 扫描自 0x4F 降序、先过所有权门 → 返回 0（演示所有权跳过）
	_ok(SiegeScript.is_owned(state, 5) and not SiegeScript.is_owned(state, 0), "基线：battle5 已拥有、battle0 未拥有")
	_ok(SiegeScript.find_triggered_battle(state, db, 295, 101) == 0, "FindTriggeredBattle(295,101)==0（同格 battle5 已拥有被跳过）")
	var s3 = GameStateScript.new_game(false)
	s3.x = 294
	s3.y = 101
	_ok(SiegeScript.find_triggered_battle_dir(s3, db, 1) == 0, "方向版 dir=1(右) 邻格(295,101) 命中 battle0")
	s3.x = 295
	s3.y = 100
	_ok(SiegeScript.find_triggered_battle_dir(s3, db, 2) == 0, "方向版 dir=2(下) OffsetTileY 命中 battle0")
	_ok(SiegeScript.find_triggered_battle(state, db, 295, 100) == -1, "空位 (295,100) == -1")
	_ok(rt.can_trigger_battle(0, state) and not rt.can_trigger_battle(5, state) and not rt.can_trigger_battle(3, state),
		"CampaignRuntime.CanTriggerBattle 0/5已占/3无坐标")
	# 胜利所有权动作（含 FixedVictory 表联查）：battle0 胜利 → 0x6500=1 + 固定对白 202
	var won: Array = rt.on_battle_won(0, state)
	_ok(_has_action(won, k.SET_FLAG, 0x6500, 1), "OnBattleWon(0) → SetFlag(0x6500)=1")
	_ok(_has_action(won, k.SHOW_DIALOGUE, 202, 0), "OnBattleWon(0) → ShowDialogue 202（FixedVictory 表 [0]）")
	_ok(FixedVictoryScript.dialogue_id(0x4D) == 609 and FixedVictoryScript.speaker_id(0x4D, 5) == 0x57 \
			and FixedVictoryScript.dialogue_id(3) == -1 and FixedVictoryScript.dialogue_id(80) == -1,
		"FixedVictory: [0x4D]=609/Speaker=0x57/[3]=-1/越界=-1")

	# ===== 5) LuoGate（PollLuoGate 属主：CampaignLuoGate 分部） =====
	var s4 = GameStateScript.new_game(false)
	s4.place = 0x23
	var prisoner = _find_npc(db, s4.place, 0)
	_ok(rt.npc_visible(prisoner, s4) and rt.resolve_callback(0xAEDE, s4)[0].id == 0x209,
		"撞门前刘璋仍在牢内，提示撞门")
	s4.x = 196
	s4.y = 710
	var opened := false
	for i in 6:
		opened = rt.poll_luo_gate(s4, 8)  # Up 键 6 次
	_ok(opened, "门前 6 次 Up → PollLuoGate==true")
	_ok(s4.flag(f.story_bit(0x15)) and s4.map_variants[9] == 1 and s4.direction == 0,
		"开门后 StoryBit(0x15)=1、mapVariants[9]=1、direction=0")
	_ok(rt.luo_gate_push_count == 0, "开门后 pushCount 归零")
	_ok(rt.npc_visible(prisoner, s4) and rt.resolve_callback(0xAEDE, s4)[0].id == 0x20A,
		"开门刷新后刘璋仍可交谈，切换为获救对白")

	#        key_events_selfcheck.gd 的 EV 推导，_sig 形态两边一致可直接全等比较） =====
	_ok(rt.key_events != null, "keyEvents 伴生实例已注入（_init → CampaignKeyEventsScript.new(db)）")
	# GetNpcInteraction 入口先赋值，任何可见性门都拦不住同步）。
	rt.get_npc_interaction(n3s1, state)
	_ok(rt.active_npc == n3s1 and rt.key_events.active_npc == n3s1,
		"GetNpcInteraction 同步 keyEvents.activeNpc == activeNpc（3/1 样本）")
	# 0xA576 徐州回朝：8 条 pending-court(0x6F) 前插 + 自身 6 步 = 14 条（context 无关）。
	var exp_a576: Array = []
	for c in [0x7E, 0x6F, 0x6A, 0x66, 0x64, 0x5D, 0x57, 0x51]:
		exp_a576.append([k.SET_FLAG, 0x607F00 + c, 1 if c == 0x6F else 0, 0, 0, 0, 0])
	exp_a576.append([k.SET_FLAG, 0x10006, 1, 0, 0, 0, 0])       # StoryBit(6)
	exp_a576.append([k.SET_FLAG, 0x670A04, 0, 0, 0, 0, 0])      # PlaceExited(0x0A)
	exp_a576.append([k.SET_RETURN_POINT, 0x6F, 2, 475, 187, 0, 0])
	exp_a576.append([k.HEAL_PARTY, 0, 1, 0, 0, 0, 0])
	exp_a576.append([k.TELEPORT, 0, 0, 52, 21, 1, 0])
	exp_a576.append([k.SHOW_DIALOGUE, 0x120, 0, 0, 0, 0, 0])
	var got_a576 = rt.resolve_key_event(0xA576, state)
	_ok(got_a576 != null and got_a576.size() == 14, "runtime 转派 ResolveKeyEvent(0xA576) → 14 条")
	_ok(got_a576 != null and _sig(got_a576) == exp_a576,
		"0xA576 14 条与 key_events_selfcheck EV 期望值全等（首条=SetFlag(0x607F7E,0)，含 x/y/place/callback）")
	# 0xAA39 三顾茅庐第三次：NewGame 无 StoryBit(0x10) → 未醒分支 [0x1BA, PromptYesNo]
	# （yes=NoKongMingWait=0x110007 耐心，no=YesKongMingWait=0x110006 叫醒——EV 倒置语义）。
	var exp_aa39: Array = [
		[k.SHOW_DIALOGUE, 0x1BA, 0, 0, 0, 0, 0],
		[k.PROMPT_YES_NO, 0x110007, 0x110006, 0, 0, 0, 0],
	]
	_ok(_sig(rt.resolve_key_event(0xAA39, state)) == exp_aa39, "0xAA39 未醒 → [0x1BA, PromptYesNo(0x110007,0x110006)]")
	_ok(_sig(rt.resolve_callback(0xAA39, state)) == exp_aa39, "ResolveCallback(0xAA39) 显式转派分支同值")
	# 未知地址：key_events default→null；主分派 default 的 ?? Missing 兜底与 STUB 期一致。
	_ok(rt.resolve_key_event(0x9999, state) == null, "ResolveKeyEvent(0x9999) → null（C# default）")
	var miss: Array = rt.resolve_callback(0x9999, state)
	_ok(miss.size() == 1 and miss[0].kind == k.UNHANDLED and miss[0].id == 0x9999 \
			and miss[0].text == "Original event callback is inventoried but has not yet been translated to native commands.",
		"ResolveCallback(0x9999) → 1 条 Unhandled Missing 兜底（与改前一致）")

	if _fails == 0:
		print("SMOKE CM OK")
		quit(0)
	else:
		printerr("SMOKE CM FAILS=", _fails)
		quit(1)
