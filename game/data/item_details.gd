class_name ItemDetails
extends RefCounted

const SEAL_INSCRIPTION := "小篆刻「受命于天，既寿永昌」。磕缺一角，以金镶补。"

## 道具说明与野外、战斗的回复量共用数值。
static func healing_amount(id: int) -> int:
	match id:
		0x30: return 400
		0x31: return 100
		0x32: return 500
		0x33, OfficerLoot.SILVER_STONE: return 1000
		0x34, OfficerLoot.GOLD_STONE: return 4500
	return 0


static func gear_power(item) -> String:
	if item == null:
		return ""
	if OfficerLoot.ACCESSORY_INFO.has(item.id):
		return OfficerLoot.ACCESSORY_INFO[item.id][1]
	match item.id:
		OfficerLoot.SPEED_SHOES: return "速度 +%d" % BattleLoadout.ACCESSORY_BONUS
		OfficerLoot.XIANG_YU_GLOVES: return "武力 +%d" % BattleLoadout.ACCESSORY_BONUS
	match FieldInventoryRules.equipment_group(item.id):
		0: return "攻击 %d" % item.attack
		1, 2, 3: return "防御 %d" % item.defense
	return ""


static func weapon_effect(item, compact := false) -> String:
	if item != null and item.two_attacks:
		return "双击" if compact else "连续攻击两次"
	if item != null and item.id == OfficerLoot.CRITICAL_SPEAR:
		return "提高会心率" if compact else "提高会心一击概率"
	return ""


## 行军物品栏将窄框的分行说明合成一句，堆叠数量只在清单中显示。
static func inventory_description(item) -> String:
	if item == null:
		return ""
	var id: int = item.id
	var text: String
	if OfficerLoot.is_healing_stone(id):
		text = "单人恢复%d兵，使用后有1/4概率消耗" % healing_amount(id)
	elif id == OfficerLoot.CRITICAL_STONE:
		text = "发动会心攻击，使用后有1/3概率消耗"
	elif id == 0x28 or (id >= 0x31 and id <= 0x38) or OfficerLoot.is_book(id):
		text = "".join(effects(id))
	elif id == 0x21:
		text = "携带者战斗速度提高一半，上限255"
	else:
		text = "，".join(effects(id))
	return item.name + "　" + text


## 行军菜单的装备说明。换行后的器物题记单列一行。
static func equipment_description(item, compact := false) -> String:
	if item == null:
		return "暂无装备"
	var effect := gear_power(item)
	match item.id:
		OfficerLoot.TIGER_TALLY:
			effect = "兵力上限提高20%，现有兵力按比例调整"
		OfficerLoot.FAQIU_SEAL:
			effect = "上阵时全队掉率增加20个百分点，多枚不叠加"
		OfficerLoot.IMPERIAL_SEAL:
			effect = ("首领战，免费招募+30%" if compact else effect) + "\n" + SEAL_INSCRIPTION
		OfficerLoot.TAIPING_ART, OfficerLoot.WHITE_FEATHER_FAN:
			effect = "造成的计策伤害提高%d%%" % OfficerLoot.TACTIC_DAMAGE_BONUSES[item.id]
		OfficerLoot.JADE_GUI:
			effect = "受到的计策伤害降低10%"
		OfficerLoot.BROCADE_BRACER:
			effect = "受到的物理伤害降低5%"
		OfficerLoot.BENHU_TALLY:
			effect = "会心率增加80个百分点，上限100%"
		OfficerLoot.DUNJIA_BOOK:
			effect = "".join(effects(item.id))
		OfficerLoot.QINGNANG_BOOK:
			effect = "回合末复活并恢复%d兵，每战一次" % healing_amount(0x30)
		OfficerLoot.QINGLING_BOOK:
			effect = "每回合结束时恢复兵力上限的5%"
		_:
			if FieldInventoryRules.equipment_group(item.id) == 0:
				effect = WeaponRules.item_label(item.id) + "类　" + effect
				var extra := weapon_effect(item, compact)
				if not extra.is_empty():
					effect += "　" + extra
	return item.name + "　" + effect


static func change_label(delta: int) -> String:
	return ("+" if delta > 0 else "") + str(delta)


static func change_color(delta: int) -> Color:
	if delta == 0:
		return UiSkin.muted
	return Color8(124, 231, 153) if delta > 0 else Color8(255, 139, 124)


## 每行适合战斗指令旁的窄框，野外菜单和商店展示同一组说明。
static func effects(id: int) -> Array:
	if id == OfficerLoot.BENHU_TALLY:
		return ["奋战率+80%", "配会心枪时", "命中必奋战"]
	if id == OfficerLoot.FAQIU_SEAL:
		return ["上阵全队掉率", "加20个百分点", "多枚不叠加"]
	if id == OfficerLoot.IMPERIAL_SEAL:
		return ["野战必遇首领", "免费招募率", "加30个百分点"]
	if id == OfficerLoot.DUNJIA_BOOK:
		return ["免疫暗杀、疑心、", "离间、叛离、缚杀"]
	if id == OfficerLoot.QINGNANG_BOOK:
		return ["阵亡下回合复活", "恢复%d兵" % healing_amount(0x30), "每战限一次"]
	if OfficerLoot.ACCESSORY_INFO.has(id):
		return [OfficerLoot.ACCESSORY_INFO[id][1]]
	if OfficerLoot.is_healing_stone(id):
		return ["单人恢复%d兵" % healing_amount(id), "每次有1/4概率", "消耗此石"]
	if id == 0x30:
		return ["复活一名败将", "恢复%d兵" % healing_amount(id)]
	if healing_amount(id) > 0:
		return ["恢复一名武将", "%d点兵力" % healing_amount(id)]
	if id >= 0x35 and id <= 0x38:
		return ["战斗中发动", "一次会心攻击"]
	match id:
		0x18: return ["开启地牢的锁"]
		0x19: return ["战斗中赠予吕布", "有机会招降"]
		0x1A, 0x1C: return ["拜访时出示", "用于引荐"]
		0x1B: return ["炸开挡路的巨石"]
		0x1D: return ["交给铁匠铸造"]
		0x1E, 0x1F: return ["制作火药的材料"]
		0x20: return ["剧情信物"]
		0x21: return ["携带者战斗速度", "提高一半", "上限255"]
		0x22: return ["交给赵云"]
		0x23: return ["开启藏宝处的锁"]
		0x28: return ["传送至已到过", "的城池"]
		0x2A: return ["加快行军速度", "持续%d步" % FieldResourceRules.EFFECT_DURATION]
		0x2B: return ["减少野外遇敌", "持续%d步" % FieldResourceRules.EFFECT_DURATION]
		0x2C: return ["战后招降武将", "可作为赠礼"]
		SupplementalItems.CAMPING_TENT: return ["野外扎营", "恢复全军兵力", "补满策略点"]
		SupplementalItems.TACTICS_PILL: return ["恢复%d策略点" % SupplementalItems.STRATEGY_RESTORE_LIMIT, "需要军师"]
		OfficerLoot.CRITICAL_STONE: return ["发动会心攻击", "每次有1/3概率", "消耗此石"]
		OfficerLoot.FIRE_BOOK: return ["战斗中施展", "火神计"]
		OfficerLoot.WATER_BOOK: return ["战斗中施展", "水龙计"]
		OfficerLoot.ROCK_BOOK: return ["战斗中施展", "激石计"]
		OfficerLoot.STRATEGY_BOOK: return ["战斗中随机", "施展计策或落雷"]
	return ["剧情道具", "在特定事件使用"] if id < 0x28 else ["无法直接使用"]
