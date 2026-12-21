extends SceneTree

## 从真实数据组装全部守军，覆盖武将属性、回合行动和旧档物品的迁移。
var database: RomDatabase
var state: GameState
var battle: BattleEngine
var failures := 0


func check(ok: bool, detail: String) -> void:
	if not ok:
		printerr("FAIL ", detail)
		failures += 1


func _initialize() -> void:
	database = RomDatabase.load_data()
	state = GameState.new_game(true)
	check_items()
	check_team_equipment()
	check_growth()
	check_large_army()
	check_growth_resume()
	check_campaign_limits()
	check_loadout()
	check_weapon_families()
	check_signature_weapons()
	check_lu_bu_recruitment()
	check_enemy_trophies()
	check_boss_drops()
	check_reinforcements()
	check_garrisons()
	print("FAILS=", failures)
	quit(1 if failures else 0)


func all_gear(team: GameState) -> Array:
	var items := team.equipment_bag.duplicate()
	for officer in team.party:
		for at in officer.worn_indices():
			items.append(officer.entry_id(at))
	items.sort()
	return items


func check_team_equipment() -> void:
	var team := GameState.new_game(true)
	check(team.recruit(0xD7, database)[0], "赵云入队")
	var zhao = team.member(0xD7)
	var liu = team.member(0xA8)
	team.equipment_bag = [0x59, 0x41, 0x59]
	check(team.take_spare(0x59) and liu.equipment_bag == [0x59, 0x41] and zhao.compatible_spares(1) == [OfficerInventory.SPARES],
			"整包替换后队员仍共用库存，移除同款不会改变其他装备行号")
	team.equipment_bag.clear()
	for item in [0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x30, 0x31, 0x32]:
		liu.add_item(item)
	liu.add_item(0x31)
	zhao.add_item(0x31)
	for item in [0x138, 0x138, 0x140, 0x12A, 0x12F, 0x137, OfficerLoot.TIGER_TALLY,
			OfficerLoot.MENGDE_BOOK, 0x2A9, 0x112, 0x113, 0x12C]:
		check(team.give_item(item), "全队装备不受道具八格限制")
	var original := all_gear(team)
	check(liu.quantity(0x31) == 2 and zhao.quantity(0x31) == 1 and liu.spare_indices().size() == 11,
			"同种道具分人计数，同种装备合并显示")
	check(zhao.toggle_equipment(OfficerInventory.SPARES + team.equipment_bag.find(OfficerLoot.TIGER_TALLY)),
			"任一队员可从共享背包取用饰品")
	var boosted: int = zhao.maximum_soldiers
	zhao.equip_best(database)
	check([zhao.weapon, zhao.armor, zhao.helmet, zhao.shield] == [0x140, 0x12A, 0x12F, 0x137]
			and zhao.accessory == OfficerLoot.TIGER_TALLY and zhao.maximum_soldiers == boosted,
			"自动装备按武器系别选强，忽略更高攻击的刀，不改饰品与兵力")
	liu.equip_best(database)
	check(liu.weapon == 0x138 and team.equipment_bag.count(0x138) == 1 and liu.accessory == 0
			and liu.armor == OfficerLoot.OPENING_ARMOR, "只取一件，不抢他人装备，不填空饰品栏")
	var same := team.to_dict()
	liu.equip_best(database)
	check(team.to_dict() == same, "反复最强装备不改库存或顺序")
	for cycle in 3:
		check(team.store_member(0xD7)[0] and team.equipment_bag.count(OfficerLoot.TIGER_TALLY) == 1
				and team.equipment_bag.has(0x140) and all_gear(team) == original, "进编卸下，饰品也回大背包")
		var encoded := SaveStore._to_dict(team)
		for entry in encoded.party + encoded.vacantSlots:
			check(entry.get("equipmentBag", []).is_empty(), "共享库存不写入个人或空槽")
		team = SaveStore._deserialize(JSON.stringify(encoded))
		check(team.validate() and team.withdraw_member(0, 500, database), "存档后从编成所取出")
		zhao = team.member(0xD7)
		check([zhao.weapon, zhao.armor, zhao.helmet, zhao.shield, zhao.accessory] == [0x140, 0x12A, 0x12F, 0x137, 0]
				and zhao.quantity(0x31) == 1 and team.member(0xA8).quantity(0x31) == 2
				and all_gear(team) == original, "出编只装备四件，反复存取总量守恒")
	zhao.unequip_all()
	check(team.member(0xA9).toggle_equipment(OfficerInventory.SPARES + team.equipment_bag.find(0x12A))
			and team.member(0xA9).armor == 0x12A and all_gear(team) == original,
			"全部卸下后另一人能立即使用同一件防具")


func check_items() -> void:
	var old := state.to_dict()
	var raw: Dictionary = old["party"][0]
	raw.erase("equipmentBag")
	raw.erase("itemCounts")
	raw["weapon"] = 0x46
	raw["inventory"] = [0xC6, 0x46, 0x31, 0x31, 0x31, 0x59, 0, 0]
	var loaded = GameState.from_dict(old)
	var owner = loaded.party[0]
	check(owner.weapon == 0x46 and owner.equipment_bag == [0x46, 0x59], "旧档同款备用装备")
	check(loaded.has_formation_item(0xC6) and loaded.remove_formation_item(0x46)
			and owner.weapon == 0x46, "剧情扣除备用不影响已穿装备")
	owner.equipment_bag.insert(0, 0x46)
	check(owner.inventory == [0x31] and owner.quantity(0x31) == 3, "旧档道具堆叠")
	for item in [0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x30, 0x32]:
		check(owner.add_item(item), "增加道具")
	check(owner.add_item(0x31) and not owner.add_item(0x33) and owner.inventory.size() == 8, "满包只接收同类")
	check(owner.add_item(0x41) and owner.add_item(0x41), "装备和八格物品分开")
	owner.toggle_equipment(OfficerInventory.SPARES + 2)
	check(owner.weapon == 0x41 and owner.equipment_bag.count(0x46) == 2, "换装不丢同名装备")
	owner.take_entry(OfficerInventory.SPARES + owner.equipment_bag.find(0x41))
	check(owner.weapon == 0x41, "出售备用不影响身上同款")
	owner.toggle_equipment(OfficerInventory.WORN)
	check(owner.weapon == 0 and owner.inventory.size() == 8 and owner.equipment_bag.has(0x41), "满包卸装")
	check(loaded.remove_physical_item_at(owner.physical_slot, 0, 0x31) and owner.quantity(0x31) == 3, "按格扣一件")
	owner.add_item(0x2C)
	check(loaded.try_pay_surrender_horse()[0] and owner.quantity(0x2C) == 1, "招降只扣一匹")
	var unit = BattleLoadout.from_party(database, loaded, owner)
	check(unit.consume_item(0x31) and unit.quantity(0x31) == 2 and owner.quantity(0x31) == 3, "战斗独立副本")
	owner.copy_items_from(unit)
	check(owner.equipment_bag.has(0x41) and owner.quantity(0x31) == 2, "战后保留装备")
	var restored = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(loaded)))
	check(restored.validate() and restored.party[0].bag_data() == owner.bag_data(), "存档数量往返")
	var injured = restored.party[1]
	injured.soldiers = 50
	injured.maximum_soldiers = 100
	restored.party[2].soldiers = 0
	restored.level = 50
	NostalgicOfficer.restore_party_caps(restored, database)
	check(injured.maximum_soldiers == 38_697 and abs(2 * injured.soldiers - injured.maximum_soldiers) <= 1, "关羽 50 级兵力与伤兵比例")
	check(restored.party[2].soldiers == 0, "兵力迁移不复活")


func check_growth() -> void:
	var checked := 0
	var recruitable := 0
	var peaks := PackedInt32Array()
	peaks.resize(Progression.MAXIMUM_LEVEL + 1)
	for source in database.data.characters:
		if source.recruit_enabled != 0:
			recruitable += 1
		elif source.id < 5 or source.id > 0xD8:
			continue
		checked += 1
		var last := 0
		for level in range(1, Progression.MAXIMUM_LEVEL + 1):
			var cap := NostalgicOfficer.army_cap(source, level)
			check(cap > last, "%s %02X 等级%d 兵力%d→%d" % [source.name, source.id, level, last, cap])
			peaks[level] = maxi(peaks[level], cap)
			last = cap
	check(peaks[1] == 314 and peaks[50] == 41_332 and peaks[99] == 139_332, "起兵、主线和通关后最高兵力")
	for level in range(23, Progression.MAXIMUM_LEVEL + 1):
		check(peaks[level] == SoldierCount.decode(0x94, level), "继续按一代成长码计算 %d 级上限" % level)
	check(checked > 0 and recruitable > 0, "覆盖可招降和剧情武将")
	print("growth records=", checked, " recruit flag=", recruitable, " max level=", Progression.MAXIMUM_LEVEL)
	var party := GameState.new_game(true)
	party.level = 42
	for id in [0x42, 0x30, 0xB0, 0x41]:
		check(party.recruit(id, database)[0], "加入队伍 %02X" % id)
	var projection = LevelUpRules.project(database, party, 43)
	party.party[3].soldiers = 0
	var previous := []
	for member in party.party:
		previous.append(member.maximum_soldiers)
	LevelUpRules.apply_maximums(party, projection)
	for i in party.party.size():
		var member = party.party[i]
		check(member.maximum_soldiers > previous[i] and member.maximum_soldiers ==
				NostalgicOfficer.army_cap(database.character(member.id), 43), "全队升级 %02X" % member.id)
	check(party.party[3].soldiers == 0, "升级不复活")


func check_large_army() -> void:
	var party := GameState.new_game(true)
	party.campaign_cleared = true
	party.level = 99
	NostalgicOfficer.restore_party_caps(party, database)
	var zhang = party.member(0xAA)
	zhang.accessory = OfficerLoot.TIGER_TALLY
	party.heal_party()
	check(zhang.soldiers == 167_198, "虎符在六位数基础兵力上加两成")
	zhang.soldiers -= 321
	var loaded = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(party)))
	NostalgicOfficer.restore_party_caps(loaded, database)
	zhang = loaded.member(0xAA)
	check(loaded.validate() and zhang.soldiers == 166_877 and zhang.maximum_soldiers == 167_198, "六位数伤兵存档往返")
	var unit = BattleLoadout.from_party(database, loaded, zhang)
	var enemy = BattleLoadout.from_character(database, 0x42, 1, true, 44)
	check(enemy.troop_scale == 1.0 and enemy.soldiers == 1317, "守将兵力独立")
	unit.attack = 140
	enemy.defense = 200
	var reference = BattleLoadout.from_party(database, loaded, zhang)
	reference.attack = unit.attack
	reference.troop_scale = 1.0
	for count in [166_877, 139_332, 70_000, 65_536, 30_000]:
		unit.soldiers = count
		reference.soldiers = count
		check(BattleRules.physical_damage(unit, enemy, 7) == BattleRules.physical_damage(reference, enemy, 7),
				"同一实兵数不受扩军倍率影响 %d" % count)
	check(FieldResourceRules.attrition(166_877, 0x80).damage == 1668, "毒地按实兵百分之一扣兵")
	GameMarch.recalculate_food_budget(loaded)
	var total := 0
	for member in loaded.party:
		total += roundi(member.soldiers * 9906.0 / 139_332)
	check(loaded.food_march_cost == total / 1000, "兵粮维持原消耗速度")


func check_campaign_limits() -> void:
	var party := GameState.new_game(true)
	var bank := Progression.next_level_experience(64) + 17
	party.experience = bank
	party.party[1].soldiers = 0
	var sequence := LevelUpSequence.new(database, party)
	while not sequence.finished:
		sequence.next()
	check(party.level == 50 and party.experience == bank, "开局可直练 50 级并保留经验")
	party = GameState.from_dict(party.to_dict())
	for chapter in range(1, 9):
		party.chapter = chapter
		check(LevelUpSequence.new(database, party).next().kind == LevelUpSequence.LevelUpStepKind.COMPLETE
				and party.level == 50 and party.experience == bank, "主线历练不分区域 %d" % chapter)
	GameProgression.unlock_postgame({"state": party, "database": database})
	check(party.campaign_cleared and party.level == 65 and party.experience == bank, "通关自动补足历练")
	check(party.party[1].soldiers == 0 and party.party[0].maximum_soldiers ==
			NostalgicOfficer.army_cap(database.character(party.party[0].id), 65), "补升兵力与阵亡状态")
	Progression.restore_level(party)
	check(party.level == 65 and party.experience == bank, "通关档正常读取")
	party.campaign_cleared = false
	party.experience = 0
	Progression.restore_level(party)
	check(party.level == 50 and party.experience == bank - 17, "老档保留超过 50 的历练")
	party.experience = Progression.MAXIMUM_EXPERIENCE
	GameProgression.unlock_postgame({"state": party, "database": database})
	check(party.level == 99 and Progression.remaining_experience(99, party.experience, true) == 0, "通关上限 99")


func check_growth_resume() -> void:
	var party := GameState.new_game(true)
	party.level = 44
	for id in [0x41, 0x42, 0xB0, 0xD6]:
		check(party.recruit(id, database)[0], "旧档队员 %02X" % id)
	var wei = party.member(0x42)
	var xu = party.member(0xD6)
	var ma = party.member(0xB0)
	ma.accessory = OfficerLoot.TIGER_TALLY
	wei.maximum_soldiers = 4753
	wei.soldiers = 4752
	xu.maximum_soldiers = 3462
	xu.soldiers = 3462
	NostalgicOfficer.restore_party_caps(party, database)
	check(wei.maximum_soldiers == 21_733 and wei.soldiers == 21_728, "魏延读档保持伤兵比例")
	check(xu.maximum_soldiers == 17_883 and xu.soldiers == 17_883, "徐庶读档补足满兵")
	NostalgicOfficer.restore_party_caps(party, database)
	check(wei.soldiers == 21_728 and xu.soldiers == 17_883, "重复读档不叠加兵力")
	party.experience = Progression.next_level_experience(party.level)
	var sequence := LevelUpSequence.new(database, party)
	var reported := {}
	for i in 300:
		var step = sequence.next()
		if step.kind == LevelUpSequence.LevelUpStepKind.COMPLETE:
			break
		if step.dialogue_id == 0x02B:
			reported[step.actor_id] = step.amount
	check(sequence.finished and party.level == 45 and reported.size() == 7, "七人完整升级")
	check(reported.get(ma.id) == ma.maximum_soldiers and ma.maximum_soldiers > ma.base_soldiers,
			"升级提示包括虎符加成")
	for member in [wei, xu]:
		var expected := 24_043 if member == wei else 19_874
		var unit = BattleLoadout.from_party(database, party, member)
		check(reported.get(member.id) == expected and unit.max_soldiers == expected
			and unit.soldiers == expected - (5 if member == wei else 0), "兵力提示与出战一致 %02X" % member.id)
	check(NostalgicOfficer.army_cap(database.character(0x42), 44, true) == 1317
		and NostalgicOfficer.army_cap(database.character(0xD6), 44, true) == 643, "守军兵力独立")


func check_loadout() -> void:
	var owner := OfficerInventory.new()
	owner.weapon = 0x52
	owner.armor = 0x64
	owner.helmet = 0x6F
	owner.shield = 330
	var now := BattleLoadout.equipment_totals(database, owner)
	var swap := BattleLoadout.equipment_totals(database, owner, 0, 0x41)
	var remove := BattleLoadout.equipment_totals(database, owner, 1, 0)
	check(now == Vector2i(250, 255) and swap.x == database.item(0x41).attack and swap.y == 255, "换武器预览")
	check(remove == Vector2i(250, database.item(330).defense + database.item(0x6F).defense)
			and owner.armor == 0x64 and owner.weapon == 0x52, "卸甲预览考虑上限且不改变穿戴")


func check_weapon_families() -> void:
	var opening := {0xA8: "铜剑", 0xA9: "铜刀", 0xAA: "铜枪"}
	for member in state.party:
		var unit = BattleLoadout.from_party(database, state, member)
		check(member.can_equip(unit.weapon) and database.item(unit.weapon).name == opening[member.id]
				and unit.attack == 20 and unit.defense == 15 and BattleRules.weapon_coefficient(unit) == OfficerLoot.damage_coefficient(20),
				"开局初级套装实战 " + unit.name)
		print("Opening ", unit.name, " ", database.item(unit.weapon).name, " ATK=", unit.attack)
	# 逐帧核过的出招名单。同形象不同编号均计入，避免只核对主角或可招募武将。
	var expected := {}
	var by_type := {
		"斧": [0x38, 0x42, 0x6C, 0x73, 0x75, 0x87, 0x98, 0x99, 0xBA, 0xC5, 0xCE, 0xD0],
		"刀": [0x14, 0x15, 0x17, 0x1D, 0x25, 0x29, 0x2E, 0x59, 0x5A, 0x5B, 0x5C, 0x5E,
				0x5F, 0x61, 0x62, 0x64, 0x66, 0x6D, 0x6E, 0x72, 0x78, 0x7A, 0x7C, 0x83,
				0xA1, 0xA2, 0xA3, 0xA4, 0xA9, 0xAC, 0xAF, 0xB1, 0xB2, 0xBB, 0xBE, 0xBF,
				0xCA, 0xCB, 0xCC, 0xD1],
		"枪": [0x0F, 0x10, 0x16, 0x18, 0x24, 0x27, 0x28, 0x2C, 0x2D, 0x2F, 0x4C, 0x4E, 0x55,
				0x56, 0x58, 0x60, 0x6A, 0x79, 0x7E, 0x80, 0x8E, 0x96, 0xAA, 0xAD, 0xB0,
				0xB4, 0xB5, 0xB6, 0xB7, 0xBC, 0xBD, 0xC0, 0xC4, 0xD4, 0xD7],
		"弓": [0x0E, 0x2A, 0x41, 0x4F, 0x5D, 0x76, 0x7B, 0x8C, 0xC8, 0xCF],
		"剑": [0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x11, 0x12, 0x13, 0x19, 0x1A,
				0x1B, 0x1C, 0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23, 0x26, 0x2B, 0x30, 0x31, 0x32,
				0x33, 0x34, 0x35, 0x36, 0x37, 0x39, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F, 0x40,
				0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x4B, 0x4D, 0x50, 0x51, 0x52,
				0x53, 0x54, 0x57, 0x63, 0x65, 0x67, 0x68, 0x69, 0x6B, 0x6F, 0x70, 0x71, 0x74,
				0x77, 0x7D, 0x7F, 0x81, 0x82, 0x84, 0x85, 0x86, 0x88, 0x89, 0x8A, 0x8B,
				0x8D, 0x8F, 0x90, 0x91, 0x92, 0x93, 0x94, 0x95, 0x97, 0x9A, 0x9B, 0x9C, 0x9D,
				0x9E, 0x9F, 0xA0, 0xA5, 0xA6, 0xA7, 0xA8, 0xAB, 0xAE, 0xB3, 0xB8, 0xB9, 0xC1,
				0xC2, 0xC3, 0xC6, 0xC7, 0xC9, 0xCD, 0xD2, 0xD3, 0xD5, 0xD6, 0xD8],
	}
	for kind in by_type:
		for id in by_type[kind]:
			expected[id] = kind
	check(expected.size() == 211, "全体武将及剧情编号")
	var art := BattleAttackArt.get_shared()
	var weapons := []
	for item in database.items.values():
		if item.attack > 0:
			check(WeaponRules.family(item.id) != 0, "武器分类 " + item.name)
			weapons.append(item.id)
	for id in expected:
		var owner := GameState.PartyMember.new()
		owner.id = id
		check(WeaponRules.officer_label(id) == expected[id], "武将类型 %02X" % id)
		var enemy = BattleLoadout.from_character(database, id, 1, true)
		var clip := art.weapon_clip(enemy)
		check(owner.can_equip(enemy.weapon) and WeaponRules.item_label(enemy.weapon) == expected[id],
				"敌军实际穿戴 %02X" % id)
		if clip.replace_actor:
			var actual := WeaponRules.attack_family(clip.id)
			check(WeaponRules.NAMES.get(actual, "") == expected[id], "整身攻击武器 %02X" % id)
			check(clip.poses.size() == (3 if actual == WeaponRules.BOW else 2), "出招段数 %02X" % id)
			if clip.id != art.officer_clip_id(id):
				check(OfficerLoot.signature_weapon(id) != 0 or OfficerLoot.trophy_weapon(id) != 0,
						"无专武保留小人动作 %02X" % id)
				if actual == WeaponRules.BOW:
					# 只改兵器表而未重新生成图集时，第三帧会空白或仍是旧动作。
					var frames := []
					for pose in clip.poses.size():
						var image := ActorColors.weapon_pose(id, pose, 0).source_texture.get_image()
						check(not image.is_invisible() and not frames.has(image.get_data()),
								"弓将攻击帧缺失或重复 %02X/%d" % [id, pose])
						frames.append(image.get_data())
						image.flip_x()
						check(image.get_data() == ActorColors.weapon_pose(id, pose, 1).source_texture.get_image().get_data(),
								"弓将双方动作对应 %02X/%d" % [id, pose])
		if id in [0x42, 0x98, 0x99]:
			check(clip.id == art.officer_clip_id(id), "魏延、周仓使用原版斧系动作 %02X" % id)
		for item in weapons:
			owner.add_item(item)
			var before := owner.bag_data()
			var allowed: bool = WeaponRules.item_label(item) == expected[id]
			check(owner.toggle_equipment(OfficerInventory.SPARES) == allowed, "换装限制 %02X/%X" % [id, item])
			if allowed:
				check(owner.weapon == item and owner.toggle_equipment(OfficerInventory.WORN), "允许卸下")
			check(owner.bag_data() == before, "拒绝不改背包，换装可逆")
			owner.take_entry(OfficerInventory.SPARES)
		owner.add_item(0x59)
		check(owner.toggle_equipment(OfficerInventory.SPARES) and owner.armor == 0x59, "防具不限系")
	var legacy := SaveStore._to_dict(state)
	legacy.erase("equipmentBag")
	legacy["vacantSlots"][0]["equipmentBag"] = [0x59, OfficerLoot.TIGER_TALLY]
	legacy["vacantSlots"][0]["shield"] = 0x132
	var first: Dictionary = legacy["party"][0]
	first["weapon"] = 0x52
	first["inventory"] = [0x31]
	first["itemCounts"] = {"49": 3}
	first["equipmentBag"] = [0x52, 0x40]
	legacy["party"][1]["weapon"] = 0x52
	legacy["party"][1].erase("equipmentBag")
	legacy["party"][1]["inventory"] = [0xD2, 0x52, 0x59]
	legacy["party"][2]["weapon"] = 0x52
	var loaded = SaveStore._deserialize(JSON.stringify(legacy))
	check(loaded.party[0].weapon == 0 and loaded.party[0].quantity(0x31) == 3, "分栏旧档不合武器归袋，保留道具")
	check(loaded.party[1].weapon == 0 and loaded.party[2].weapon == 0x52, "旧档穿戴镜像只抵扣一次，合规武器不动")
	check(loaded.equipment_bag == [0x52, 0x40, 0x52, 0x52, 0x59, 0x52, 0x59, OfficerLoot.TIGER_TALLY, 0x132]
			and loaded.vacant_slots[0].shield == 0, "旧档全队和空槽的全部实物合并一次")
	var again = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(loaded)))
	check(again.equipment_bag == loaded.equipment_bag and again.validate(), "大背包再次存读档不重复")
	for i in loaded.party.size():
		check(again.party[i].bag_data() == loaded.party[i].bag_data(), "迁移不重复")
	var horseman := GameState.PartyMember.new()
	horseman.id = 0xB0
	horseman.weapon = 0x52
	loaded.equip_signature_weapon(horseman, true)
	loaded.equip_signature_weapon(horseman, true)
	check(horseman.weapon == 0x52 and loaded.equipment_bag.count(0x2B0) == 1, "旧档同系武器继续穿戴，名器只补一次")
	var stash = loaded.vacant_slots[0]
	stash.weapon = 0x52
	check(loaded.occupy_slot(0x71, stash.physical_slot, 100, 100) and loaded.member(0x71).weapon == 0x271
			and loaded.member(0x71).equipment_bag.has(0x52), "空槽继承也检查类型")
	var old_army := GameState.new_game(true)
	old_army.recruit(0x76, database)
	old_army.member(0x76).weapon = 0x276
	var migrated = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(old_army)))
	check(migrated.member(0x76).weapon == 0 and migrated.member(0x76).can_equip(0x311)
			and migrated.equipment_bag.count(0x276) == 1, "旧档曹休转弓后轩辕剑归袋一次")
	print("Weapon families=", WeaponRules.NAMES.size(), " weapons=", weapons.size(), " officers checked=", expected.size())


func check_signature_weapons() -> void:
	var weapons := {}
	for id in OfficerLoot.SIGNATURE_WEAPONS:
		var spec: Array = OfficerLoot.SIGNATURE_WEAPONS[id]
		var enemy = BattleLoadout.from_character(database, id, 1, true)
		var item = database.item(enemy.weapon)
		check(item != null and item.name == spec[0] and item.kind == spec[1] and enemy.attack == spec[2],
				"名将装备及攻击 %02X" % id)
		check(enemy.strikes_twice == (item.kind == "bow") and FieldInventoryRules.equipment_group(item.id) == 0,
				"沿用武器类别规则 " + item.name)
		check(not weapons.has(item.id), "武器编号唯一 " + item.name)
		weapons[item.id] = true
	for id in OfficerLoot.SIGNATURE_ALIASES:
		var enemy = BattleLoadout.from_character(database, id, 1, true)
		check(enemy.weapon == OfficerLoot.signature_weapon(OfficerLoot.SIGNATURE_ALIASES[id]), "剧情编号 %02X" % id)
	check(OfficerLoot.signature_weapon(0x71) == 0x271 and database.item(0x271).name == "飞景剑"
			and OfficerLoot.signature_weapon(0x08) == 0, "曹丕使用原编号的飞景剑，普通守军不变")
	for item in [0x22C, 0x2A8, 0x2A9, 0x2AA, 0x2D7]:
		check(database.item(item) != null and not weapons.has(item) and not OfficerLoot.ENEMY_TROPHIES.values().has(item),
				"旧档专用武器不进掉落表 %X" % item)
	check(OfficerLoot.damage_coefficient(250) == 4096, "保留原武器伤害曲线")
	for power in range(251, 256):
		check(OfficerLoot.damage_coefficient(power) > OfficerLoot.damage_coefficient(power - 1), "高攻区间 %d" % power)
	var party := GameState.new_game(true)
	check(party.recruit(0xD7, database)[0] and not party.member(0xD7).holds(0x2D7), "赵云入队不赠枪")
	check(party.recruit(0xD6, database)[0] and party.member(0xD6).weapon == 0x2D6, "其余武将入队仍自带")
	var legacy := SaveStore._to_dict(party)
	legacy.erase("issuedWeapons")
	for i in 3:
		legacy["party"][i]["weapon"] = 0x52
	legacy["party"][4]["weapon"] = 0x52
	party = SaveStore._deserialize(JSON.stringify(legacy))
	for member in party.party:
		party.equip_signature_weapon(member)
	for id in [0xA8, 0xA9, 0xAA, 0xD7]:
		check(not party.member(id).holds(0x200 + id), "旧档不补发限定战利品 %02X" % id)
	var owner = party.member(0xD6)
	check(owner.weapon == 0x2D6 and owner.equipment_bag.has(0x52), "旧档保留原武器")
	var before: Dictionary = owner.bag_data()
	check(not owner.toggle_equipment(OfficerInventory.SPARES + owner.equipment_bag.find(0x52))
			and owner.bag_data() == before, "徐庶不能用矛，原武器和备用不变")
	owner.add_item(0x46)
	owner.toggle_equipment(OfficerInventory.SPARES + owner.equipment_bag.find(0x46))
	party = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(party)))
	owner = party.member(0xD6)
	party.equip_signature_weapon(owner)
	check(owner.weapon == 0x46 and owner.equipment_bag.count(0x2D6) == 1 and party.validate(), "读档保留手动换装")
	check(party.store_member(0xD7)[0] and party.withdraw_member(0, 500, database) and not party.member(0xD7).holds(0x2D7), "赵云出库不补发")
	owner.toggle_equipment(OfficerInventory.SPARES + owner.equipment_bag.find(0x2D6))
	check(party.store_member(0xD6)[0] and party.equipment_bag.count(0x2D6) == 1
			and party.recruit(0x08, database)[0] and not party.member(0x08).holds(0x2D6), "入库卸下名器，新人不继承")
	party = GameState.from_dict(party.to_dict())
	check(party.withdraw_member(0, 500, database) and party.member(0xD6).weapon == 0x2D6, "换位出库保留武器")
	print("signature weapons=", weapons.size(), " aliases=", OfficerLoot.SIGNATURE_ALIASES.size())


func check_lu_bu_recruitment() -> void:
	var halberd := OfficerLoot.signature_weapon(0xBC)
	for full in [false, true]:
		var team := GameState.new_game(true)
		if full:
			for id in [0x20, 0x21, 0x22, 0x23]:
				team.recruit(id, database)
		var before := all_gear(team)
		check(team.recruit(0xBC, database) == [true, full], "吕布招募去向正确")
		if full:
			check(team.store_member(0x23)[0], "腾出吕布出阵的位置")
			check(team.withdraw_member(team.reserve.find(0xBC), 100, database), "从编成所调出吕布")
		check(all_gear(team) == before and not team.issued_weapons.has(halberd), "吕布加入不增加方天画戟")
		var loaded: GameState = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(team)))
		var lu = loaded.member(0xBC)
		loaded.equip_signature_weapon(lu, true)
		check(lu.weapon != halberd and not loaded.equipment_bag.has(halberd), "读档不补发方天画戟")
		check(BattleLoadout.from_party(database, loaded, lu).weapon != halberd, "我方吕布按实际装备出战")


func check_enemy_trophies() -> void:
	var required := {0x139: "倚天剑", 0x276: "轩辕剑", 0x228: "青铜戟", 0x259: "环首刀",
			0x26A: "铁脊蛇矛", 0x21D: "三尖两刃刀"}
	var party := GameState.new_game(true)
	var holders := {}
	var repeatable := {}
	var collected := {}
	for record in database.data.battles:
		for unit in GameBattle.build_garrison(self, record):
			var wanted := OfficerLoot.trophy_weapon(unit.id)
			if wanted == 0:
				continue
			var spec: Array = OfficerLoot.TROPHY_ITEMS[wanted]
			var item = database.item(unit.weapon)
			check(unit.weapon == wanted and item.name == spec[0] and unit.attack == spec[2]
					and unit.strikes_twice == (item.kind == "bow"), "守军装备与实际攻击 " + unit.name)
			check(OfficerLoot.signature_weapon(unit.id) == 0, "招降不另送 " + unit.name)
			var source = database.character(unit.id)
			if not source.recruit_enabled and EncounterRules.candidate_ids(database, source.chapter).has(unit.id):
				repeatable[wanted] = true
			holders[unit.id] = unit
	check(holders.size() == OfficerLoot.ENEMY_TROPHIES.size(), "所有持有者都能在守关战出场")
	for id in required:
		check(database.item(id).name == required[id] and repeatable.has(id), "可反复遇敌获得 " + required[id])
	for holder in holders.values():
		holder.soldiers = 0
		var fight := BattleEngine.new(GameBattle.build_allies(self), [holder])
		fight.chapter = database.character(holder.id).chapter
		var hits := 0
		var normal := 0
		var pills := 0
		# 这组种子让首个随机字节恰好覆盖 0..255。
		for seed in range(256, 512):
			fight.random_state = seed
			var result := fight.roll_officer_loot()
			if result[0] == holder.weapon:
				hits += 1
				check(result[1] == holder, "掉落归属 " + holder.name)
			elif result[0] == SupplementalItems.TACTICS_PILL:
				pills += 1
			elif result[0] != 0:
				normal += 1
		var rare: bool = holder.weapon == OfficerLoot.CRITICAL_SPEAR
		var gear_hits := 0 if holder.accessory == OfficerLoot.JADE_GUI else 32
		var expected_hits := 16 if rare else BattleOfficerLoot.trophy_points(fight.chapter, holder)
		check(expected_hits > 0 and hits == expected_hits and normal == gear_hits, "专武与普通装备掉落互斥 " + holder.name)
		var wise: bool = fight.chapter >= 4 and holder.intelligence >= NostalgicOfficer.ADVISER_INTELLIGENCE and gear_hits > 0
		check(pills == (8 if wise else 0), "名器降率不改变智复丹区间 " + holder.name)
		var drop_seed := 11 if rare else 1 # 首字节 107 命中会心枪，33 命中一般名器。
		fight.random_state = drop_seed
		var drop := fight.roll_officer_loot()
		check(drop[0] == holder.weapon and party.give_item(drop[0]), "战利品入包 " + holder.name)
		collected[drop[0]] = int(collected.get(drop[0], 0)) + 1
		holder.has_fled = true
		fight.random_state = drop_seed
		check(fight.roll_officer_loot()[0] == 0, "逃将不掉落 " + holder.name)
		holder.has_fled = false
		holder.soldiers = 1
		fight.random_state = drop_seed
		check(fight.roll_officer_loot()[0] == 0, "未击败不掉落 " + holder.name)
		holder.soldiers = 0
		holder.toggle_equipment(OfficerInventory.WORN)
		fight.random_state = drop_seed
		check(fight.roll_officer_loot()[0] == 0, "已卸下不掉落 " + holder.name)
	party = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(party)))
	check(party.validate(), "战利品存档可用")
	for item in OfficerLoot.ENEMY_TROPHIES.values():
		check(collected.has(item) and party.party[0].equipment_bag.count(item) == collected[item], "战利品存读档 %X" % item)
	print("Trophy items=", collected.size(), " holders=", holders.size(), " repeatable named items=", required.size())


func check_boss_drops() -> void:
	# 按章节核对武器店，连弩和弓按完整两次攻击比较。
	var shops := [[], [0], [2, 4], [6, 8], [10, 13], [15, 19], [21, 24], [28, 30], [32, 34]]
	var attack := [0]
	var power := [0]
	var stock := {}
	for shop in database.data.shops:
		for item in shop.item_ids:
			stock[item] = true
	for chapter in range(1, shops.size()):
		attack.append(0)
		power.append(0)
		for shop in shops[chapter]:
			for id in database.data.shops[shop].item_ids:
				var item = database.item(id)
				if item.attack > 0:
					attack[chapter] = maxi(attack[chapter], item.attack)
					power[chapter] = maxi(power[chapter], item.damage_coefficient * (2 if item.two_attacks else 1))
	var party := GameState.new_game(true)
	for member in party.party:
		for item in [0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x30, 0x31, 0x32]:
			member.add_item(item)
	var chapters := {}
	var won := {}
	var last_attack := 0
	for id in OfficerLoot.BOSS_DROPS:
		var enemies := GameBattle.build_garrison(self, database.data.battles[id])
		var slot := enemies.find_custom(func(u): return u.id == OfficerLoot.BOSS_DROPS[id][0])
		check(slot >= 0, "首领奖励持有人在场 %02X" % id)
		if slot < 0:
			continue
		var leader = enemies[slot]
		var weapon: int = leader.weapon
		var prize: int = OfficerLoot.TIGER_TALLY if id == 0x1F else weapon
		check(WeaponRules.for_officer(leader.id) == WeaponRules.family(weapon), "奖励匹配武将兵器类型 " + leader.name)
		var chapter: int = database.character(leader.id).chapter
		var next := mini(chapter + 1, 8)
		var label := "%02X %s %s" % [id, leader.name, database.item(weapon).name]
		var prize_label := "%02X %s %s" % [id, leader.name, database.item(prize).name]
		chapters[chapter] = true
		check(leader.attack > last_attack or (id == 5 and leader.attack == last_attack), "奖励攻击按剧情递增 " + label)
		last_attack = leader.attack
		check(weapon == OfficerLoot.boss_weapon(id, leader.id) and not stock.has(weapon), "首领实装非卖品 " + label)
		check(leader.attack * 4 >= attack[chapter] * 5 and leader.attack > attack[next]
				and BattleRules.weapon_coefficient(leader) > maxi(power[chapter], power[next]), "跨章强度 " + label)
		var fight := BattleEngine.new(GameBattle.build_allies(self), enemies)
		fight.is_fixed_battle = true
		fight.fixed_battle_id = id
		fight.chapter = chapter
		for outcome in [BattleTypes.BattleOutcome.ONGOING, BattleTypes.BattleOutcome.ESCAPED, BattleTypes.BattleOutcome.DEFEAT]:
			fight.outcome = outcome
			check(fight.roll_officer_loot()[0] == 0, "未获胜不发奖 " + label)
		for enemy in enemies:
			enemy.soldiers = 0
		var repeatable := EncounterRules.candidate_ids(database, chapter).has(leader.id)
		check(repeatable == (id in [0x0F, 0x1F, 0x2B, 0x2E]), "可重复遇敌的首领 " + label)
		for subdued in [false, true]:
			if subdued:
				leader.soldiers = 1
				fight.effects[1].bound_officers.append(slot)
			fight.update_outcome()
			var hits := 0
			for seed in range(256, 512):
				fight.random_state = seed
				if id == 0x1F:
					var rewards := BattleOfficerLoot.roll_rewards(fight)
					check(fight.random_state == seed, "韩玄攻城必掉虎符不消耗乱数")
					hits += int(rewards == [[prize, leader]])
					continue
				var loot := fight.roll_officer_loot()
				if loot[0] != 0:
					check(loot == [weapon, leader], "首领掉落归属 " + label)
					hits += 1
				if not repeatable:
					check(fight.random_state == seed, "必掉不占随机抽取 " + label)
			var expected: int = {0x0F: 12, 0x2B: 64, 0x2E: 64}.get(id, 256)
			check(hits == expected, "首领掉落次数 %s %d/256" % [prize_label, hits])
			if not subdued:
				print("Boss drop ", prize_label, " ", hits, "/256")
		leader.has_fled = true
		check(fight.roll_officer_loot()[0] == 0, "逃将不交装备 " + label)
		leader.has_fled = false
		leader.toggle_equipment(OfficerInventory.WORN + FieldInventoryRules.equipment_group(prize))
		if id == 0x1F:
			check(BattleOfficerLoot.roll_rewards(fight).is_empty(), "卸下虎符后不补发胜邪剑")
		else:
			check(fight.roll_officer_loot()[0] == 0, "未穿戴不发奖 " + label)
		check(party.give_item(prize), "八格已满仍获装备 " + prize_label)
		won[prize] = true
		print("Boss ", label, " ATK=", database.item(weapon).attack, " shop=", attack[chapter], " next=", attack[next])
	check(chapters.size() == 8 and won.size() == OfficerLoot.BOSS_DROPS.size() - 1, "覆盖八章，仅黄巾复战共用掉落")
	check(OfficerLoot.boss_weapon(3, 0x0D) == 0x310 and OfficerLoot.boss_weapon(5, 0x0D) == 0x310
			and OfficerLoot.boss_weapon(2, 0x0C) == 0, "黄巾复战张宝交出昆吾剑")
	check(OfficerLoot.boss_weapon(0x39, 0x71) == 0x271 and OfficerLoot.trophy_weapon(0x77) == 0x139
			and OfficerLoot.ENEMY_TROPHIES.values().count(0x139) == 1, "曹丕用飞景，曹真用倚天")
	for id in [0x3D, 0x48, 0x4D]:
		check(not OfficerLoot.BOSS_DROPS.has(id), "跳过战利品结算的剧情战不挂奖励 %02X" % id)
	party = SaveStore._deserialize(JSON.stringify(SaveStore._to_dict(party)))
	check(party.validate() and party.party[0].inventory.size() == 8, "首领奖励不占道具格")
	for prize in won:
		check(party.has_item(prize), "保存首领奖励 %X" % prize)


func check_reinforcements() -> void:
	var allies := GameBattle.build_allies(self)
	for record in [[0xA9, 250, 186, 170], [0xD7, 250, 210, 204], [0x83, 244, 214, 190],
			[0x66, 201, 250, 164], [0x88, 215, 253, 222]]:
		for side in [true, false]:
			var officer = BattleLoadout.from_character(database, record[0], 20, side)
			check([officer.strength, officer.intelligence, officer.agility] == record.slice(1), "名将敌我共用 " + officer.name)
	for chapter in range(1, 9):
		var encounters := 0
		for seed in range(100, 200):
			var enemies := EncounterRules.build_party_excluded(database, chapter, [], seed)
			var count := 0
			for unit in enemies:
				if not unit.is_veteran:
					continue
				count += 1
				encounters += 1
				check(unit.id <= 4 and unit.shield > 0 and unit.can_equip(unit.weapon), "精锐配装")
				var fight := BattleEngine.new(allies, [unit], seed)
				fight.chapter = chapter
				unit.soldiers = 0
				fight.update_outcome()
				var loot = fight.roll_officer_loot()
				check(loot[1] == unit and loot[0] in [unit.weapon, unit.shield], "精锐只掉身上装备")
				unit.has_fled = true
				check(fight.roll_officer_loot()[0] == 0, "逃跑不掉落")
			check(count <= 1, "一队至多一名精锐")
		check(encounters == 0 if chapter == 1 else encounters > 0, "章节精锐 %d" % chapter)
	var guards := GameBattle.build_garrison(self, database.data.battles[54])
	check(guards.size() == 5 and guards[1].name == "近卫兵" and guards[1].attack >= 150
			and guards[1].soldiers > 1300, "孙权近卫")


func check_garrisons() -> void:
	var drops := 0
	var formations := 0
	var spells := 0
	var changes := 0
	var wise := 0
	var ordinary := 0
	check(BattleLoadout.GARRISON_SUPPLY.size() == database.data.battles.size(), "守军配装覆盖")
	check(BattleEngine.castle_factor(-1) == 256 and BattleEngine.castle_factor(80) == 256, "非攻城无城防")
	check(GameBattle.SITE_LEVELS.size() == database.data.battles.size(), "地点等级覆盖")
	check(GameBattle.GARRISON_LEVELS.size() == database.data.battles.size(), "关卡等级覆盖")
	check(GameBattle.SITE_REINFORCEMENTS.size() == database.data.battles.size(), "驻军增援覆盖")
	var previous := 256
	for id in [0, 5, 13, 19, 26, 28, 39, 43, 54, 61, 78, 71]:
		var defense := BattleEngine.castle_factor(id)
		check(defense < previous and defense >= 128, "主线城防递进 %d" % id)
		previous = defense
	for id in [4, 72, 73, 74, 75, 76, 79]:
		check(GameBattle.SITE_REINFORCEMENTS[id] == 0, "野外事件不增援 %d" % id)
		check(BattleEngine.castle_factor(id) == 256, "特殊事件无城防 %d" % id)
	for record in database.data.battles:
		var base_level: int = GameBattle.SITE_LEVELS[record.id]
		var level: int = GameBattle.GARRISON_LEVELS[record.id]
		var seed_before := state.random_seed
		check(level >= base_level, "守军历练下限 %d" % record.id)
		var enemies := GameBattle.build_garrison(self, record)
		var replay := GameState.new_game(true)
		replay.level = 50
		replay.random_seed = seed_before
		var other := GameBattle.build_garrison({"database": database, "state": replay}, record)
		var region: int = 7 if record.id == 76 else 1
		for id in record.general_ids:
			if id > 4 and database.character(id).chapter in range(1, 9):
				region = database.character(id).chapter
				break
		check(enemies.size() == other.size(), "历练不改变守军人数 %02X" % record.id)
		for i in enemies.size():
			var unit = enemies[i]
			check(unit.soldiers == unit.max_soldiers and unit.soldiers == other[i].soldiers,
					"满级不改变守军兵力 %02X" % record.id)
			var source = database.character(unit.id)
			var gain := NostalgicOfficer.army_cap(source, level) - NostalgicOfficer.army_cap(source, base_level)
			if unit.id <= 4:
				var valid := false
				for base in EncounterRules.TROOP_COUNTS[region]:
					if unit.soldiers == GameBattle.trained_soldiers(source, base, record.id, GameBattle.reserve_share(record)):
						valid = true
				check(valid and unit.soldiers > EncounterRules.TROOP_COUNTS[region].min(), "杂兵兵力 %02X" % record.id)
			else:
				var original := SoldierCount.enemy(source.enemy_soldier_code)
				var expected := GameBattle.trained_soldiers(source, original, record.id, GameBattle.reserve_share(record))
				check(unit.soldiers == expected and unit.soldiers > original + gain, "守将训练后兵力 %02X %s" % [record.id, unit.name])
		var allies := []
		for id in [0xA9, 0xAA, 0x41, 0xB0, 0xD7]:
			allies.append(BattleLoadout.from_character(database, id, level))
		battle = BattleEngine.new(allies, enemies, 832 + record.id)
		battle.database = database
		battle.is_fixed_battle = true
		battle.fixed_battle_id = record.id
		battle.chapter = clampi(database.character(enemies[0].id).chapter, 1, 8)
		battle.water_nearby = bool(record.id & 1)
		GameBattle.configure_enemy_battle(self, record.id, enemies)
		if battle.formation(1) != 0:
			formations += 1
			check(enemies.size() == 5 and battle.knows_formation(1, battle.formation(1)), "开阵资格 %02X" % record.id)
		var plan: Array = battle.plan_enemy_round()
		var planned_forms := 0
		for i in enemies.size():
			var enemy = enemies[i]
			check(enemy.can_equip(enemy.weapon), "敌将类型 " + enemy.name)
			check(enemy.level == level and enemy.soldiers > 0, "守关等级 %02X" % record.id)
			var defense := 0
			for piece in [enemy.armor, enemy.helmet, enemy.shield]:
				if piece:
					defense += database.item(piece).defense
			check(enemy.weapon != 0 and enemy.armor != 0 and enemy.attack == database.item(enemy.weapon).attack
					and enemy.defense == mini(255, defense), "按穿戴计算攻防 " + enemy.name)
			if enemy.id <= 4 or enemy.intelligence < NostalgicOfficer.ADVISER_INTELLIGENCE:
				ordinary += 1
				check(enemy.tactic_ids.is_empty(), "低智敌将或杂兵不施计 " + enemy.name)
			else:
				wise += 1
				check(not enemy.tactic_ids.is_empty() and battle.enemy_points(i) >= 2, "军师有可用计策 " + enemy.name)
			for id in enemy.tactic_ids:
				var tactic = database.tactic(id)
				check(tactic != null and SanguowaiTactics.unlocked(tactic, level) and tactic.sp_cost <= battle.enemy_points(i), "计策等级及消耗 " + enemy.name)
			if plan[i].kind == BattleTypes.BattleActionKind.FORMATION:
				planned_forms += 1
				check(battle.formation_error(1, i, plan[i].data_id, plan[i].target_index) == null, "换阵合法")
			elif plan[i].kind == BattleTypes.BattleActionKind.TACTIC:
				check(enemy.tactic_ids.has(plan[i].data_id), "只选已学计策")
				var tactic = database.tactic(plan[i].data_id)
				check(not (tactic.category == 0 and battle.water_nearby or tactic.category == 1 and not battle.water_nearby), "按地形选计")
		check(planned_forms <= 1, "一回合只换一次阵")
		var result = battle.advance_round(true)
		for event in result.events:
			if event.side == 1 and event.kind == BattleTypes.BattleActionKind.TACTIC:
				spells += 1
			if event.side == 1 and event.kind == BattleTypes.BattleActionKind.FORMATION:
				changes += 1
		for sp in battle.enemy_officer_sp:
			check(sp >= 0, "计策点不透支")
		for enemy in enemies:
			enemy.soldiers = 0
		battle.update_outcome()
		if enemies.size() > 1:
			enemies[0].has_fled = true
		for attempt in 32:
			var loot := battle.roll_officer_loot()
			if loot[0] != 0:
				drops += 1
				var owner = loot[1]
				check(enemies.has(owner) and not owner.has_fled and not owner.is_alive, "掉落来自击败的敌人")
				if loot[0] == SupplementalItems.TACTICS_PILL:
					check(battle.chapter >= 4 and owner.id > 4 and owner.intelligence >= 160, "中后期智将掉落智复丹")
				else:
					check(owner.is_equipped(loot[0]), "仅掉落实际穿戴的装备")
	check(drops > 0, "胜利掉落")
	print("drops=", drops)
	print("garrisons=", database.data.battles.size(), " deployed=", formations, " formation events=", changes,
		" tactic events=", spells, " casters=", wise, " others=", ordinary)
	check(formations > 0 and changes > 0 and spells > 0 and wise > 0 and ordinary > 0, "实战布阵、换阵及施计")
