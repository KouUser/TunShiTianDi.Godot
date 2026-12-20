# 运行：Godot --headless --path <proj> -s res://tests/unit/battle/battle1_selfcheck.gd
# 刻意不调用会 push_error 的非法入参路径（保持输出零 ERROR 行，EV 验收口径）。
extends "res://tests/unit/self_check.gd"

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const SiegeScript := preload("res://game/story/siege_rules.gd")
const Types := preload("res://game/battle/battle_types.gd")
const FR := preload("res://game/battle/formation_rules.gd")
const SC := preload("res://game/battle/soldier_count.gd")
const BR := preload("res://game/battle/battle_rules.gd")
const SPD := preload("res://game/battle/battle_speed_rules.gd")
const AM := preload("res://game/battle/battle_aftermath.gd")
const OP := preload("res://game/battle/battle_opening_rules.gd")
const BL := preload("res://game/battle/battle_loadout.gd")
const EN := preload("res://game/world/encounter_rules.gd")
const BF := preload("res://game/battle/battle_formations.gd")
const OL := preload("res://game/battle/battle_officer_loot.gd")
const FP := preload("res://game/battle/formation_presentation_rules.gd")


# battle_formations/battle_officer_loot 静态 mixin 的最小引擎替身（仅喂到
# 本批可独立验证的分支；BattleEngine 本体属后续波次）。
class FakeEngine extends RefCounted:
	var chapter := 4
	var is_fixed_battle := false
	var loot_roll := 0
	var formations: Array = []
	var effects: Array = []
	var pending: Dictionary = {}
	var enemies: Array = []
	var outcome: int = 0
	var round_number: int = 0
	var formation_level: int = 1
	var enemy_formation_break_immune: bool = false
	var formation_flat_terrain: bool = true

	func units(_side: int) -> Array:
		return []

	func next(_maximum: int) -> int:
		return loot_roll % _maximum


func _check_party_strategy(db: RomDatabase) -> void:
	var state := GameState.new_game(true)
	state.level = 46
	state.maximum_sp = 178
	for id in [176, 66, 214, 213, 212]:
		state.recruit(id, db)
	state.strategist_id = 214
	state.spent_sp = 144
	var app := {"database": db, "state": state}
	GameProgression.recalculate_strategy_capacity(app)
	# 刘备、关羽、徐庶、诸葛亮。徐庶和诸葛亮在后两位，姜维进编成所。
	_ok(state.reserve.has(212) and state.strategy_capacity == 153 + 149
			and state.sp == 158, "徐庶全额，其他三人合计 448 贡献 149，编成所不计")
	# 个人值 7、7、10 合计后贡献 8，若逐人除以 3 则只剩 7。
	state.maximum_sp = 10
	_ok(BL.party_strategy_capacity(db, state) == 8 + 8, "其他智将合计后再向下取整")
	state.maximum_sp = 178
	state.strategist_id = 213
	GameProgression.recalculate_strategy_capacity(app)
	_ok(state.sp == 175 and state.strategy_capacity == 319 and state.spent_sp == 144,
			"改任诸葛亮后徐庶转为辅助，消耗不变")
	var ma = state.member(176)
	ma.accessory = OfficerLoot.MENGDE_BOOK
	GameProgression.recalculate_strategy_capacity(app)
	_ok(state.strategy_capacity == 358 and state.sp == 214, "马超戴孟德新书后贡献 117 的三分之一")
	ma.accessory = 0
	state.member(169).soldiers = 0
	state.spent_sp = 300
	GameProgression.recalculate_strategy_capacity(app)
	_ok(state.strategy_capacity == 276 and state.sp == 0 and state.spent_sp == 300,
			"队员败退导致上限低于消耗时，保留已用点数")
	state.member(169).soldiers = 1
	GameProgression.recalculate_strategy_capacity(app)
	_ok(state.sp == 19, "复活恢复个人贡献，无法借此补满全队")
	state.strategist_id = -1
	GameProgression.recalculate_strategy_capacity(app)
	_ok(state.strategy_capacity == 0 and state.sp == 0 and state.spent_sp == 300
			and BL.party_strategy_capacity(db, state) == 0, "无军师不能使用其他智将的贡献")


func _check_pill_drop() -> void:
	var fight := FakeEngine.new()
	fight.outcome = BattleTypes.BattleOutcome.VICTORY
	var wise := BattleTypes.BattleUnit.new()
	wise.id = 0x1A
	wise.intelligence = 160
	var other := BattleTypes.BattleUnit.new()
	other.id = 0x30
	other.intelligence = 200
	fight.enemies = [wise, other]
	for chapter in range(1, 9):
		fight.chapter = chapter
		var pills := 0
		for roll in 256:
			fight.loot_roll = roll
			if OL.roll_officer_loot(fight)[0] == SupplementalItems.TACTICS_PILL:
				pills += 1
		_ok(pills == (8 if chapter >= 4 else 0), "智复丹每场概率 第%d章" % chapter)
	fight.loot_roll = 96
	other.has_fled = true
	_ok(OL.roll_officer_loot(fight) == [SupplementalItems.TACTICS_PILL, wise], "智复丹归属")
	wise.soldiers = 1
	_ok(OL.roll_officer_loot(fight) == [0, null], "未击败和逃跑不掉丹")
	wise.soldiers = 0
	wise.intelligence = 159
	_ok(OL.roll_officer_loot(fight) == [0, null], "低智力不掉丹")
	wise.intelligence = 200
	wise.id = 4
	_ok(OL.roll_officer_loot(fight) == [0, null], "兵士不掉丹")


func _initialize() -> void:
	var db = RomDatabaseScript.load_data()
	var state = GameStateScript.new_game(false)
	var fid := FR.FormationId

	# ── A. BattleTypes ─────────────────────────────────────────────
	_ok(Types.BattleActionKind.FORMATION == 6 and Types.BattleActionKind.NOTICE == 5, "A1 ActionKind 值")
	_ok(Types.BattleOutcome.ESCAPED == 3, "A2 Outcome 值")
	_ok(Types.BattleInteractionStage.SEVEN_STAR_JOIN == 1, "A3 InteractionStage 值")
	var u := Types.BattleUnit.new()
	_ok(u.level == 1 and not u.is_alive and u.tactic_ids == [] and u.name == "", "A4 BattleUnit 默认值")
	u.weapon_index = 8
	_ok(u.strikes_twice, "A5 StrikesTwice 武器8")
	u.weapon_index = 12
	_ok(u.strikes_twice, "A6 StrikesTwice 武器12")
	u.weapon_index = 7
	_ok(not u.strikes_twice, "A7 StrikesTwice 武器7")
	u.loot_weapon_id = 0x91
	u.loot_weapon_strikes_twice = true
	_ok(u.strikes_twice, "A8 StrikesTwice 战利品覆盖")
	u.soldiers = 0
	_ok(not u.is_alive, "A9 0兵默认死")
	u.zero_soldier_alive = true
	_ok(u.is_alive, "A10 ZeroSoldierAlive 例外")
	u.has_fled = true
	_ok(not u.is_alive, "A11 HasFled 判死")
	var cmd = Types.BattleCommand.change_formation(fid.SQUARE, 2)
	_ok(cmd.kind == 6 and cmd.target_index == 2 and cmd.data_id == 3, "A12 ChangeFormation 打包")
	_ok(Types.BattleCommand.change_formation(fid.FISH).target_index == -1, "A13 ChangeFormation 无门=-1")
	_ok(Types.BattleCommand.ALL_TARGETS == -1, "A14 AllTargets")
	_ok(Types.BattleEvent.new().formation_gate == -1 and Types.BattleEvent.new().attack_declaration_dialogue_id == -1, "A15 Event -1 哨兵")

	# ── B. FormationRules ──────────────────────────────────────────
	_ok(fid.BAGUA == 9 and FR.BREAK_TACTIC_ID == 0x70 and FR.IDENTIFY_TACTIC_ID == 0x75 and FR.SLOT_COUNT == 5, "B1 常量")
	_ok(not FR.is_known(-1) and not FR.is_known(10) and FR.is_known(0) and FR.is_known(9), "B2 IsKnown uint 等价展开")
	_ok(FR.name(fid.SCATTER) != "" and FR.name(fid.BAGUA) != "", "B3 阵名（SanguowaiTactics.Formation 接线）")
	_ok(FR.can_carry(fid.SQUARE) and not FR.can_carry(fid.BACKWATER) and not FR.can_carry(fid.BAGUA), "B4 CanCarry")
	_ok(FR.can_maintain(fid.SCATTER, 1) and not FR.can_maintain(fid.BAGUA, 4) and FR.can_maintain(fid.BAGUA, 5) and not FR.can_maintain(fid.CRANE, 3) and FR.can_maintain(fid.CRANE, 4), "B5 CanMaintain")
	_ok(FR.reflection_gate(4) == 0 and FR.reflection_gate(1) == 2, "B6 ReflectionGate")
	_ok(FR.white_horse_counter(fid.WHITE_HORSE, fid.SQUARE) and not FR.white_horse_counter(fid.SQUARE, fid.WHITE_HORSE), "B7 白马御Square")
	_ok(FR.attack_multiplier(fid.WHITE_HORSE, fid.SQUARE, 0, false) == 256, "B8 被克制攻回 256")
	_ok(FR.attack_multiplier(fid.CRANE, fid.SCATTER, 2, false) == 345, "B9 鹤翼凶地攻 384*230/256")
	_ok(FR.attack_multiplier(fid.CRANE, fid.SCATTER, 2, true) == 384, "B10 鹤翼平地攻 384")
	_ok(FR.defense_multiplier(fid.SQUARE, fid.CRANE, 1, false) == 183, "B11 方円凶地防 153*307/256")
	_ok(FR.defense_multiplier(fid.SQUARE, fid.CRANE, 1, true) == 153, "B12 方円平地防 153")
	_ok(FR.castle_multiplier(fid.SQUARE, fid.CRANE, 0, 128) == 192 and FR.castle_multiplier(fid.SQUARE, fid.WHITE_HORSE, 0, 128) == 128 and FR.castle_multiplier(fid.SQUARE, fid.CRANE, 1, 128) == 128, "B13 攻城折半回升")
	_ok(FR.speed(fid.SQUARE, 0, 250, false) == 14 and FR.speed(fid.SQUARE, 0, 250, true) == 24, "B14 Speed 236/F6 回绕")
	_ok(FR.speed(fid.FISH, 1, 250, true) == 4 and FR.speed(fid.ARROW, 1, 250, true) == 0, "B15 Speed 鱼鳞零行+F6=246/雁行251不受")
	_ok(FR.hit_threshold(fid.ARROW, fid.SCATTER, 8) == 11, "B16 HitThreshold 锋箭+3")
	_ok(FR.hit_threshold(fid.SCATTER, fid.FISH, 5) == 2 and FR.hit_threshold(fid.WHITE_HORSE, fid.SCATTER, 5) == 5, "B17 鱼麟减半，白马不减命中")
	_ok(FR.blocks_retreat(fid.BACKWATER) and not FR.blocks_retreat(fid.LINE), "B18 BlocksRetreat")
	_ok(FR.blocks_tactic(fid.BACKWATER, fid.SCATTER, 0x0A) and not FR.blocks_tactic(fid.BACKWATER, fid.SCATTER, 0x0B) and FR.blocks_tactic(fid.SILENCE, fid.CRANE, 0x13) and not FR.blocks_tactic(fid.SILENCE, fid.SILENCE, 0x13), "B19 BlocksTactic 表")
	_ok(FR.timed_rounds(fid.BACKWATER, 7) == 4 and FR.timed_rounds(fid.SILENCE, 13) == 2 and FR.timed_rounds(fid.CRANE, 99) == 0, "B20 TimedRounds")
	_ok(FR.MENU_ORDER.size() == 10 and FR.MENU_ORDER[9] == fid.BAGUA and FR.MENU_ORDER[3] == fid.WHITE_HORSE, "B21 MenuOrder")

	# ── C. SoldierCount ────────────────────────────────────────────
	_ok(SC.FIXED_COUNTS.size() == 128 and SC.FIXED_COUNTS[28] == 362 and SC.FIXED_COUNTS[63] == 1929, "C1 FixedCounts 表")
	_ok(SC.enemy(255) == 40972 and SC.enemy(0) == 0, "C2 Enemy &127")
	_ok(SC.ally_cap(0x80, 240) == 410552 and SC.ally_cap(0x80, 55) == 40552, "C3 AllyCap 增长码 0x80（&65535 截断链）")
	_ok(SC.ally_cap(28, 240) == 8966 and SC.ally_cap(28, 1) == 362, "C4 AllyCap 固定码 +1/10")
	_ok(SC.ally_cap(0x80, 1) == 100 and SC.ally_cap(0x85, 1) == 100 and SC.ally_cap(0x85, 12) == 387, "C5 AllyCap level1/MultiplyQ8")
	_ok(SC.ally_cap(127, 1) == SC.enemy(255), "C6 AllyCap 固定码走 FixedCap")
	_ok(SC.fixed_cap(28, 2) == 398 and SC.fixed_cap(28, 11) == 722, "C7 FixedCap 每级+base/10")
	_ok(SC.fixed_cap(127, 100000) == 0xFFFFFF, "C8 FixedCap 24 位封顶")

	# ── D. BattleRules ─────────────────────────────────────
	_ok(BR.multiply_q8(180, 0xD7) == 151 and BR.multiply_q8(100, 0x100) == 100 and BR.multiply_q8(100, 292) == 114 and BR.multiply_q8(0, 5) == 0, "D1 MultiplyQ8 仿真对表")
	_ok(BR.physical_q8(65535, 256) == 65535 and BR.physical_q8(255, 256) == 255, "D2 吞二定点乘法")
	var atk := Types.BattleUnit.new()
	atk.strength = 250
	atk.soldiers = 59340
	atk.attack = 244
	atk.level = 60
	var tgt := Types.BattleUnit.new()
	tgt.defense = 180
	_ok(BR.physical_damage(atk, tgt, 7) == 27254, "D3 吞二攻击先计算完整伤害，再在扣兵时截断")
	tgt.defending = true
	_ok(BR.physical_damage(atk, tgt, 7) == 13627, "D4 守半后加一")
	tgt.defending = false
	_ok(BR.physical_damage(atk, tgt, 7, false, 256, false, true) == 54507, "D5 倍击后加一")
	_ok(BR.temper_burst(10000, 20000) == 10000, "半兵以内保持原值")
	_ok(BR.temper_burst(15000, 20000) == 12500 and BR.temper_burst(999999, 20000) < 15000, "重击递减且低于四分之三")
	_ok(BR.tactic_damage(256, 100, 0) == 60, "D6 TacticDamage 100→59+1")
	_ok(BR.tactic_damage(256, 100, 0, true, true, true) == 8, "D7 TacticDamage 三重半 7+1")
	_ok(BR.retreat_threshold(true, 0) == 4 and BR.retreat_threshold(false, 1) == 30 and BR.retreat_threshold(false, 3) == 27 and BR.retreat_threshold(false, 5) == 24 and BR.retreat_threshold(false, 9) == 20, "D8 RetreatThreshold")
	_ok(BR.WEAPON_COEFFICIENTS.size() == 20 and BR.WEAPON_COEFFICIENTS[7] == 435 and BR.WEAPON_COEFFICIENTS[19] == 4096, "D9 武器系数表")

	# ── E. BattleSpeedRules ────────────────────────────────
	_ok(SPD.has_story_growth(0x41) and SPD.has_story_growth(0xD7) and not SPD.has_story_growth(0x42) and not SPD.has_story_growth(-1), "E1 成长名单")
	_ok(SPD.resolve(0xD7, 180, 0, null) == 151, "E2 phase0 因子 0xD7")
	_ok(SPD.resolve(0x41, 100, 1, [0, 0x21]) == 150, "E3 赤兔马 +50%")
	_ok(SPD.resolve(0x41, 100, 1, [0, 0x22]) == 100, "E4 非 0x21 不加速")
	_ok(SPD.resolve(0x9D, 200, 6, null) == 163, "E5 phase6 因子 0x219 截 8 位")
	_ok(SPD.resolve(0x01, 300, 0, null) == 44 and SPD.resolve(0x41, 100, 8, null) == 200, "E6 &255 与 0x200 因子")

	# ── F. BattleAftermath ─────────────────────────────────
	_ok(AM.revives_on_defeat(0xD5) and AM.revives_on_defeat(0xA8) and AM.revives_on_defeat(0xAD) and not AM.revives_on_defeat(0xA7) and not AM.revives_on_defeat(0xAE) and not AM.revives_on_defeat(0), "F1 保护名单区间")
	_ok(AM.soldiers_after_defeat(0xD5, 0, 500) == 500 and AM.soldiers_after_defeat(0x01, 123, 500) == 123, "F2 败兵恢复/保留")
	var au := Types.BattleUnit.new()
	au.id = 0xD5
	au.soldiers = 0
	au.max_soldiers = 500
	au.has_fled = true
	var bu := Types.BattleUnit.new()
	bu.id = 0x01
	bu.soldiers = 5
	bu.max_soldiers = 9
	AM.apply_defeat_recovery([au, bu])
	_ok(au.soldiers == 500 and not au.has_fled and not au.zero_soldier_alive and bu.soldiers == 5, "F3 ApplyDefeatRecovery 就地修改")

	# ── G. BattleOpeningRules ──────────────────────────────
	_ok(OP.taunt_dialogue(0) == 166 and OP.taunt_dialogue(2) == 174 and OP.taunt_dialogue(79) == -1 and OP.taunt_dialogue(-1) == -1 and OP.taunt_dialogue(80) == -1, "G1 骂阵表（80 项）")
	_ok(OP.taunt_speaker(0x4D, 5) == 0x57 and OP.taunt_speaker(3, 5) == 5, "G2 骂阵说话人")
	_ok(OP.forces_enemy_surprise(0x39) and OP.forces_enemy_surprise(0x3D) and OP.forces_enemy_surprise(0x4E) and OP.forces_enemy_surprise(0x48) and not OP.forces_enemy_surprise(0), "G3 强制突袭")
	_ok(OP.is_special_music_battle(54) and OP.is_special_music_battle(0x1000000 + 54) and not OP.is_special_music_battle(55) and not OP.is_special_music_battle(-5), "G4 特殊音乐 &255")
	_ok(OP.music_id(-1, 0) == 0x23 and OP.music_id(-1, 9) == 0x24 and OP.music_id(13, 0) == 0x25 and OP.music_id(0x100D, 0) == 0x25 and OP.music_id(0x7F, 0) == 0x26 and OP.music_id(0x80, 0) == 0x23, "G5 MusicId 分支全")
	var ai_units: Array = []
	for pair in [[5, 1], [5, 1], [6, 1], [6, 1], [6, 1], [7, 1]]:
		var eu := Types.BattleUnit.new()
		eu.id = pair[0]
		ai_units.append(eu)
	_ok(OP.appearance_indices(ai_units) == [0, 2, 5], "G6 AppearanceIndices 去重")
	var dl = OP.DefeatDestination.resolve(0, false)
	_ok(dl.table_row == 0 and dl.place == 5 and dl.x == 454 and dl.y == 18 and dl.town_place == 127 and dl.town_x == 380 and dl.town_y == 377 and dl.world_x == 311 and dl.world_y == 121 and dl.location_stack.size() == 16, "G7 败走表 row0 字段布局")
	_ok(OP.DefeatDestination.resolve(81, true).table_row == 8 and OP.DefeatDestination.resolve(81, true).place == 53, "G8 败走表 court 检索 row8")
	_ok(OP.DefeatDestination.resolve(100, true).place == 29 and OP.DefeatDestination.resolve(999, true).table_row == 0, "G9 败走表检索失败回落 row0")
	var dl2 = OP.DefeatDestination.resolve(127, false)
	dl2.location_stack[0] = 42
	_ok(OP.DefeatDestination.resolve(127, false).location_stack[0] == 0, "G10 Resolve 返回栈副本（§2.5 duplicate）")

	# ── H. EncounterRules ──────────────────────────────────
	_ok(EN.chapter_at_world_position(295, 101) == 1 and EN.chapter_at_world_position(311, 121) == 1 and EN.chapter_at_world_position(16, 64) == 0 and EN.chapter_at_world_position(32, 80) == 0, "H1 章表半字节")
	_ok(EN.resolve_battle_chapter(4, 295, 101, 0) == 1 and EN.resolve_battle_chapter(4, 295, 101, 7) == 4, "H2 ResolveBattleChapter")
	_ok(EN.should_encounter(2, 0, 0) and not EN.should_encounter(2, 1, 0) and not EN.should_encounter(2, 0, 5) and not EN.should_encounter(1, 0, 0) and not EN.should_encounter(6, 0, 0), "H3 ShouldEncounter 双掩码")
	_ok(not EN.should_encounter(2, 0, 0, 1, 0) and EN.should_encounter(2, 0, 0, 1, 1) and not EN.should_encounter(2, 0, 0, 0, 0, true), "H4 室内 depth1type0/烟")
	var nb := [1]
	_ok(not EN.should_encounter_seed(2, nb) and nb[0] == 67634689, "H5 ShouldEncounterSeed 33,1 且种子态 1→270369→67634689")
	var xb := [1]
	var chain: Array = [EN.next(xb, 256), EN.next(xb, 256), EN.next(xb, 256), EN.next(xb, 256)]
	_ok(chain == [33, 1, 197, 79] and xb[0] == 307599695, "H6 xorshift 链（独立仿真钉死）")
	var xb2 := [295]
	_ok(EN.next(xb2, 16) == 5 and EN.next(xb2, 256) == 176 and xb2[0] == -1794678864, "H7 seed=295 int32 符号回绕")
	_ok(SiegeScript.find_triggered_battle(state, db, 295, 101) == 0 and SiegeScript.find_triggered_battle(state, db, 295, 100) == -1, "H8 与 Siege 章接线交叉对照")
	var cand = EN.candidate_ids(db, 1)
	_ok(not cand.is_empty(), "H9 CandidateIds ch1 新档非空")
	var descending := true
	for i in range(1, cand.size()):
		if cand[i] >= cand[i - 1]:
			descending = false
	var all_ch1 := true
	for cid in cand:
		if db.character(cid) == null or db.character(cid).chapter != 1:
			all_ch1 = false
	_ok(descending and all_ch1, "H10 CandidateIds 降序+章过滤")
	if not cand.is_empty():
		var c2 = EN.candidate_ids(db, 1, null, [cand[0]])
		_ok(not c2.has(cand[0]) and c2.size() == cand.size() - 1, "H11 excludedIds 剔除")
	var gs_all := func(_id: int) -> int: return 0x10
	_ok(EN.candidate_ids(db, 1, gs_all).size() >= cand.size(), "H12 generalState 0x10 位过滤")
	_ok(EN.special_ambush(5, null) == -1 and EN.special_ambush(1, gs_all) == -1, "H13 SpecialAmbush null/章外")
	var gs98 := func(id: int) -> int: return 0x98 if id == 0x9D else 0x80
	var gs80 := func(_id: int) -> int: return 0x80
	var gs_zero := func(_id: int) -> int: return 0
	_ok(EN.special_ambush(5, gs98) == 0x4B and EN.special_ambush(5, gs80) == -1 and EN.special_ambush(6, gs80) == 0x4F and EN.special_ambush(6, gs98) == 0x4F and EN.special_ambush(6, gs_zero) == -1, "H14 SpecialAmbush 管亥/黄巾伏兵")
	var tb := [295]
	var troop = EN.create_troop(db, 3, 1, tb)
	_ok(troop != null and troop.id == 3 and troop.level == 1 and troop.strength == 35 and troop.intelligence == 23 and troop.agility == 4 and troop.weapon_index == 3 and troop.defense == 10 and troop.armor_defense == 10 and troop.helmet_defense == 0 and troop.soldiers == 101 and troop.tactic_ids == [] and troop.name != "", "H15 CreateTroop 黄巾 ch1 全字段")
	_ok(BattleLoadout.reinforcements(10, 0) == 24 and BattleLoadout.reinforcements(10, 0, true) == 8, "预备兵按守军与野战编制分配")
	for lv in range(1, 100):
		var extra := BattleLoadout.reinforcements(lv, 20020)
		_ok(extra > 0 and extra >= BattleLoadout.reinforcements(lv - 1, 20020), "增兵不随历练回退 %d" % lv)
	_ok(tb[0] == -1596098104, "H16 CreateTroop 种子链 %16,%16,%4")
	var rbp = db.item(0x3F + 3)
	_ok(troop.attack == (0 if rbp == null else rbp.attack), "H17 CreateTroop 武器攻击接线")
	var pb1 := [295]
	var party1 = EN.build_party(db, 1, 2, pb1)
	_ok(party1.size() == 5, "H18 BuildParty count=FormationSizes[5]→5")
	var pb2 := [295]
	var party2 = EN.build_party(db, 1, 2, pb2)
	var ids1: Array = []
	var ids2: Array = []
	for pu in party1:
		ids1.append(pu.id)
	for pu in party2:
		ids2.append(pu.id)
	_ok(ids1 == ids2 and party1[0].soldiers >= 0, "H19 BuildParty 同种子确定性")
	var started := false
	var order_ok := true
	for pu in party1:
		if pu.id > 7:
			if started:
				order_ok = false
		else:
			started = true
	_ok(order_ok, "H20 文官只在天兵前（ROM 结构）")
	var party6 = EN.build_party(db, 6, 2, [1])
	_ok(party6.size() >= 2 and party6.size() <= 5, "H21 章6 只出叛军")
	var pex = EN.build_party_excluded(db, 1, [], 295)
	_ok(pex.size() == 5, "H22 BuildPartyExcluded 短重载可达")

	# ── I. BattleLoadout ───────────────────────────────────────────
	_ok(BL.restored_strategy_points(159, 10) == 0 and BL.restored_strategy_points(160, 10) == 6 and BL.restored_strategy_points(255, 314) == 314, "I1 RestoredStrategyPoints（world_selfcheck 同基线）")
	_ok(BL.available_strategy_points(100, 40) == 60 and BL.available_strategy_points(100, 200) == 0
			and BL.available_strategy_points(0, 0) == 0, "I2 换军师保留已耗点数，余额不为负")
	_check_party_strategy(db)
	var fc = BL.from_character(db, 0x08, 1, true)
	var prof8 = NostalgicOfficer.get_entry(0x08)
	_ok(fc != null and fc.level == (1 if prof8 == null else prof8.enemy_level)
			and fc.soldiers == NostalgicOfficer.army_cap(db.character(0x08), fc.level, true)
			and fc.soldiers > 0 and fc.name == db.character(0x08).name
			and fc.weapon == 0x108 and fc.weapon_index == 7 and fc.attack == 10,
			"I3 周超按挥剑动作使用同档短剑")
	_ok(fc.tactic_ids.size() == SanguowaiTactics.enemy_tactics(0x08, fc.level).size(), "I4 enemy 计表 = EnemyTactics")
	var fp0 = BL.from_character(db, 0xA8, 10, false)
	_ok(fp0.soldiers == NostalgicOfficer.army_cap(db.character(0xA8), 10) and fp0.tactic_ids.size() == SanguowaiTactics.player_tactics(0xA8, 10).size(), "I5 FromCharacter(player) ArmyCap/PlayerTactics")
	_ok(BL.available_tactics(db, 0xA8, 30) == SanguowaiTactics.player_tactics(0xA8, 30) and BL.available_field_tactics(0xA8, 30) == SanguowaiTactics.player_tactics(0xA8, 30, true), "I6 Available*Tactics 直传")
	var no_profile := -1
	for pid in range(1, 0xF0):
		var pc = db.character(pid)
		if pc != null and not pc.npc_template and NostalgicOfficer.get_entry(pid) == null and pc.ally_soldier_code > 0 and pc.ally_soldier_code < 128:
			no_profile = pid
			break
	_ok(no_profile > 0 and NostalgicOfficer.army_cap(db.character(no_profile), 1) == mini(314, SC.FIXED_COUNTS[db.character(no_profile).ally_soldier_code]), "I7 无档案武将按我军起兵上限折算（id=%d）" % no_profile)
	var np_unit = BL.from_character(db, no_profile, 1, true)
	_ok(np_unit.level == 1, "I8 无档案 enemy 回落 level1")
	var member = state.party[0]
	var pu1 = BL.from_party(db, state, member)
	_ok(pu1 != null and pu1.id == member.id and pu1.level == state.level and pu1.soldiers == member.soldiers and pu1.max_soldiers == member.maximum_soldiers, "I9 FromParty 身份/兵数")
	_ok(pu1.weapon_index == (0 if member.weapon == 0 else member.weapon - 0x3F), "I10 FromParty 武器姿态")
	_ok(pu1.agility == BL.initial_speed(db, state, member.id, member.physical_slot), "I11 FromParty 初速=InitialSpeed(物理袋)")
	pu1.inventory.append(0x01)
	_ok(not member.inventory.has(0x01), "I12 Inventory 显式拷贝（§2.5）")
	_ok(BL.initial_speed(db, state, 0xA8, 7) == db.character(0xA8).agility & 255, "I13 sharedItemSlots 7..11 别名路径（空袋=原敏）")
	var vs_boost = GameStateScript.VacantPartySlot.new()
	vs_boost.physical_slot = 5
	vs_boost.inventory = [0x21, 0, 0, 0, 0, 0, 0, 0]
	state.vacant_slots.append(vs_boost)
	var agi8 = db.character(0xA8).agility & 255
	_ok(BL.initial_speed(db, state, 0xA8, 5) == min(255, agi8 + agi8 >> 1), "I14 空位袋 0x21 装备赤兔加速")
	var vs_alias = GameStateScript.VacantPartySlot.new()
	vs_alias.physical_slot = 6
	vs_alias.inventory = [0x21, 0, 0, 0, 0, 0, 0, 0]
	vs_alias.weapon = 0x21
	state.vacant_slots.append(vs_alias)
	_ok(BL.initial_speed(db, state, 0xA8, 6) == agi8, "I15 raw==weapon → |128 遮蔽 0x21（alias）")

	# ── J. BattleFormations mixin（FakeEngine）────────────────────
	var eng := FakeEngine.new()
	eng.formations = BF.create_formation_states()
	eng.effects = [{ "tactic_immunity": 0, "reduced_tactic_damage": false }, { "tactic_immunity": 0, "reduced_tactic_damage": false }]
	_ok(BF.ALL_GATES == 31 and BF.POSITIVE_TACTIC_THRESHOLDS == [6, 8, 12, 15] and BF.NEGATIVE_TACTIC_THRESHOLDS == [5, 4, 3, 2], "J1 阈值表")
	_ok(eng.formations.size() == 2 and eng.formations[0].gate == -1 and eng.formations[1].gate_candidates == 0, "J2 CreateFormationStates 默认")
	_ok(BF.tactic_threshold(eng, 0, 100, 90, 0x0B) == 8 and BF.tactic_threshold(eng, 0, 90, 100, 0x0B) == 4 and BF.tactic_threshold(eng, 0, 150, 90, 0x0B) == 12 and BF.tactic_threshold(eng, 0, 190, 90, 0x0B) == 15 and BF.tactic_threshold(eng, 0, 95, 90, 0x0B) == 6, "J3 TacticThreshold 桶（99→桶2/100→桶3 边界）")
	eng.formations[1].id = fid.BAGUA
	_ok(BF.tactic_threshold(eng, 0, 100, 90, 7) == 4, "J4 对方八卦命中阈值半")
	eng.formations[1].id = 0
	_ok(BF.tactic_power_multiplier(eng, 0, 5) == 256 and BF.tactic_power_multiplier(eng, 0, 7) == 256, "J5 TacticPowerMultiplier 默认")
	eng.formations[0].id = fid.WHITE_HORSE
	eng.formations[1].id = fid.BACKWATER
	for id in [1, 5, 6, 7, 10, 0x4B, 0x4F, 0x6F]:
		_ok(BF.tactic_power_multiplier(eng, 0, id) == 512, "J6 背水承受双倍计伤 %d" % id)
		_ok(BF.tactic_power_multiplier(eng, 1, id) == 384, "J6 白马承受一点五倍计伤 %d" % id)
	for id in [0x0B, 0x16, 0x1A, 0x6E, 0x74]:
		_ok(BF.tactic_power_multiplier(eng, 0, id) == 256 and BF.tactic_power_multiplier(eng, 1, id) == 256, "J6 非伤害计不受影响 %d" % id)
	eng.formations[1].id = 0
	_ok(BF.tactic_power_multiplier(eng, 0, 7) == 256 and BF.tactic_threshold(eng, 0, 100, 90, 7) == 8, "J7 白马水计威力和命中正常")
	eng.formations[1].id = fid.FISH
	_ok(BF.tactic_threshold(eng, 0, 100, 90, 7) == 4, "J7 白马水计仍受鱼麟抵抗")
	eng.formations[1].id = 0
	eng.formations[0].id = 0
	_ok(BF.tactic_formation_error(eng, 0, 0x70) == "对方没有阵势可解。" and BF.tactic_formation_error(eng, 0, 0x75) == "对方没有可识别的阵门。", "J8 解阵/识阵无对象文案")
	eng.effects[0].tactic_immunity = 3
	_ok(BF.tactic_formation_error(eng, 0, 0x70) == "封策时无法使用此计。", "J9 封策拦截")
	eng.effects[0].tactic_immunity = 0
	eng.formations[0].id = fid.BACKWATER
	_ok(BF.tactic_formation_error(eng, 0, 0x0A) == "当前阵势无法使用此计。", "J10 背水阵禁用水计")
	eng.formations[0].id = 0
	eng.formations[1].gate_candidates = 0
	_ok(not BF.formation_gate_known(eng, 0), "J11 未知门")
	eng.formations[1].gate_candidates = 4
	_ok(BF.formation_gate_known(eng, 0), "J12 单候选=已识")
	eng.formations[1].gate_candidates = 3
	_ok(not BF.formation_gate_known(eng, 0), "J13 多候选=未识")
	eng.formations[1].gate_candidates = 0
	_ok(BF.set_initial_formation(eng, 0, fid.SCATTER) and BF.formation(eng, 0) == 0 and BF.formation_turns(eng, 0) == 0 and BF.formation_gate(eng, 0) == -1, "J14 SetInitialFormation 散开")
	_ok(not BF.set_initial_formation(eng, 0, fid.BAGUA) and BF.formation(eng, 0) == 0, "J15 不足五人无法预置八卦")
	eng.formations[0].changed_this_round = true
	BF._start_formation_round(eng)
	_ok(not eng.formations[0].changed_this_round, "J16 StartFormationRound 清旗")
	eng.formations[0].id = fid.SILENCE
	eng.formations[0].turns = 1
	var fres = Types.BattleRoundResult.new()
	BF._finish_formation_round(eng, fres)
	_ok(eng.formations[0].id == fid.SCATTER and fres.logs.size() == 1 and fres.logs[0] == "我方" + FR.name(fid.SILENCE) + "时限已到，队伍散开。" and fres.events[0].kind == Types.BattleActionKind.NOTICE and fres.events[0].has_formation_change, "J17 时限到期散开+事件")
	eng.formations[0].turns = 0
	eng.formations[0].id = fid.SILENCE
	var fres2 = Types.BattleRoundResult.new()
	BF._finish_formation_round(eng, fres2)
	_ok(fres2.logs.size() == 1 and fres2.logs[0] == "我方" + FR.name(fid.SILENCE) + "人数不足，队伍散开。", "J18 人数不足散开")
	eng.formations[1].id = fid.BAGUA
	eng.formations[1].gate = 2
	eng.formations[1].gate_candidates = BF.ALL_GATES
	_ok(BF._resolve_physical_gate(eng, 0, 1, 2) == 0 and eng.formations[1].gate_candidates == 4, "J19 命中生门")
	eng.formations[1].gate_candidates = BF.ALL_GATES
	_ok(BF._resolve_physical_gate(eng, 0, 1, 3) == 1 and eng.formations[1].gate_candidates == 4, "J20 反弹位→前一门")
	eng.formations[1].gate_candidates = BF.ALL_GATES
	_ok(BF._resolve_physical_gate(eng, 0, 1, 0) == -1 and eng.formations[1].gate_candidates == 14, "J21 排除两位候选")
	_ok(BF._resolve_physical_gate(eng, 1, 1, 0) == 0 and BF._resolve_physical_gate(eng, 0, 0, 0) == 0, "J22 非八卦/同侧直返")
	eng.formations[1].id = 0
	_ok(OL.roll_officer_loot(eng) == [0, null], "J23 RollOfficerLoot 非胜场")
	_check_pill_drop()

	# ── K. BattleOfficerLoot 常量 ──────────────────────────────────
	_ok(OL.BOOK_SPELLS == [0x24, 0x30, 0x2E, 0, 0x14, 0x20, 0x21, 0x13], "K1 BookSpells 表")

	# ── L. FormationPresentationRules ──────────────────────────────
	_ok(FP.anchor(0, fid.CRANE, 2, false) == Vector2i(96, 65) and FP.anchor(0, fid.CRANE, 2, true) == Vector2i(104, 65), "L1 Anchor 行距/总攻列")
	_ok(FP.horizontal_anchor(1, fid.ARROW, 0) == 176 and FP.horizontal_anchor(0, fid.BAGUA, 2) == 64 and FP.horizontal_anchor(1, fid.SQUARE, 3) == 176, "L2 镜像 240-x")
	_ok(FP.horizontal_anchor(0, 12, 1) == 80, "L3 未知阵回落散开")
	_ok(FP.command_anchor(0, fid.LINE, 4) == Vector2i(112, 113) and FP.command_anchor(1, fid.LINE, 4) == Vector2i(128, 113), "L4 指挥位 ±16")
	_ok(FP.slot_transition_ticks(fid.SCATTER, fid.ARROW, 0) == 8 and FP.slot_transition_ticks(fid.SCATTER, fid.ARROW, 0, true) == 16, "L5 SlotTransitionTicks")
	_ok(FP.transition_ticks(fid.SCATTER, fid.ARROW, 31) == 8, "L6 TransitionTicks 掩码最大")
	_ok(FP.transition_ticks(fid.SCATTER, fid.SILENCE, 31) == 209 and
			FP.transition_ticks(fid.SILENCE, fid.SCATTER, 31) == 190 and
			FP.transition_ticks(fid.SCATTER, fid.SILENCE, 31, 0) == 217 and
			FP.transition_ticks(fid.SILENCE, fid.LINE, 31) == 198, "静寂阵显隐和走位分段播放")
	var silent_view := BattleViewState.new()
	silent_view.allied_formation = fid.SILENCE
	_ok(FP.army_hidden(silent_view, 0) and not FP.army_hidden(silent_view, 1), "静寂阵只隐去布阵一方")
	silent_view.enemy_formation = fid.SILENCE
	_ok(FP.army_hidden(silent_view, 0) and FP.army_hidden(silent_view, 1), "双方的静寂演出互相独立")
	silent_view.phase = BattlePhase.ACTION
	silent_view.action = BattleTypes.BattleEvent.new()
	silent_view.action.has_formation_change = true
	silent_view.formation_move_frames = 217
	for pair in [[0, false], [7, false], [8, true], [27, true], [28, false], [46, false],
			[47, true], [214, false], [215, true], [217, true]]:
		silent_view.formation_move_frame = pair[0]
		_ok(FP.army_hidden(silent_view, 0) == pair[1] and FP.army_hidden(silent_view, 1),
				"静寂阵布阵 %d 帧" % pair[0])
	silent_view.formation_from = fid.SILENCE
	silent_view.enemy_formation = fid.SCATTER
	silent_view.action.formation_side = 1
	silent_view.formation_move_frames = 190
	for pair in [[0, false], [1, true], [2, true], [3, false], [5, false], [6, true],
			[170, true], [171, false], [190, false]]:
		silent_view.formation_move_frame = pair[0]
		_ok(FP.army_hidden(silent_view, 1) == pair[1] and FP.army_hidden(silent_view, 0),
				"静寂阵解阵 %d 帧" % pair[0])
	silent_view.outcome_animation = BattleOutcomeRules.BattleOutcomeAnimation.VICTORY
	_ok(not FP.army_hidden(silent_view, 0), "胜利结算恢复显示")
	_ok(FP.total_attack_slot_ticks(fid.ARROW, 0) == 20 and FP.total_attack_ticks(fid.ARROW, 31) == 20, "L7 总攻节拍")
	_ok(FP.move_x(80, 64, 3) == 74 and FP.move_x(80, 64, 99) == 64 and FP.move_x(64, 64, 5) == 64, "L8 MoveX 钳制")
	_ok(FP.total_attack_x(0, fid.ARROW, 0, true, 20) == 104 and FP.total_attack_x(0, fid.ARROW, 0, false, 0) == 104, "L9 TotalAttackX 进/退")
	_ok(FP.position_x(0, fid.SCATTER, fid.ARROW, 0, false, 16, 0) == 64, "L10 换阵指挥位起跳")
	_ok(FP.position_x(0, fid.SCATTER, fid.ARROW, 0, true, 999, 0) == 104, "L11 总攻直读锚点")

	# ── M. Progression（W 批文件，本批消费方交叉）─────────
	_ok(Progression.MAXIMUM_LEVEL == 99 and Progression.EXPERIENCE_THRESHOLDS.size() == 50, "M1 经验表 50 项")
	_ok(Progression.next_level_experience(1) == 20 and Progression.next_level_experience(50) == 999999 and Progression.next_level_experience(51) == 1186882, "M2 51 级线性外推")
	_ok(Progression.level_for_experience(20) == 2 and Progression.level_for_experience(19) == 1, "M3 升级判据")
	_ok(Progression.remaining_experience(99, 0) == 0 and Progression.remaining_experience(1, 5) == 15 and Progression.clamp_experience(-5) == 0 and Progression.clamp_experience(20000000) == 0xFFFFFF, "M4 TX 消费接口")

	print("BT1 selfcheck: %s (%d fails)" % ["OK" if _fails == 0 else "FAILED", _fails])
	if _fails == 0:
		print("SMOKE BT1 OK")
	quit(0 if _fails == 0 else 1)
