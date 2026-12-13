class_name WeaponRules
extends RefCounted

## 与武将档案的兵器位一致。每名武将只用一系，0 留给空位和无固定兵器的杂兵。
const SWORD := 1
const BLADE := 2
const SPEAR := 4
const AXE := 8
const BOW := 16
const NAMES := {SWORD: "剑", BLADE: "刀", SPEAR: "枪", AXE: "斧", BOW: "弓"}
const KINDS := {"sword": SWORD, "blade": BLADE, "spear": SPEAR, "axe": AXE, "bow": BOW}

# 原版 0x40..0x52 的 kind 都是 weapon。按本作显示名分类，戟矛归枪，棍归斧，连弩归弓。
const ORIGINAL := [
	AXE, SWORD, AXE, SPEAR, SPEAR, SPEAR, SWORD, BOW, BLADE, SPEAR, SPEAR, BOW,
	SWORD, SWORD, SWORD, SWORD, SWORD, BLADE, SPEAR,
]

# 演义中有代表性的兵器优先。其余名将跟随本作名器，同一人物的剧情编号共用一系。
const OFFICERS := {
	0xA6: SWORD, 0xA7: SWORD, 0xA8: SWORD, 0xA9: BLADE, 0xAA: SPEAR, # 刘关张
	0xD7: SPEAR, 0xB0: SPEAR, 0x41: BOW, 0x42: BLADE, 0xD4: SPEAR, # 赵云、马超、黄忠、魏延、姜维
	0xBC: SPEAR, 0xD0: AXE, 0xC5: AXE, 0x6A: SPEAR, 0x1D: BLADE, # 吕布、徐晃、邢道荣、程普、纪灵
	0x06: SPEAR, 0x07: SPEAR, 0x08: SPEAR, 0x09: BLADE, 0x0A: BLADE, 0x0B: SPEAR,
	0x0E: SPEAR, 0x0F: SPEAR, 0x10: BLADE, 0x12: BLADE, 0x13: SPEAR, 0x15: SPEAR,
	0x16: SPEAR, 0x19: SPEAR, 0x1E: SPEAR, 0x1F: BLADE, 0x22: SPEAR, 0x24: AXE,
	0x27: BOW, 0x38: SPEAR, 0x43: BLADE, 0x44: SPEAR, 0x4B: BLADE, 0x73: BLADE,
	0x7D: SPEAR, 0x81: SPEAR, 0x82: SPEAR, 0xAE: SPEAR, 0xBA: SPEAR, 0xBD: BLADE,
	0xC1: SPEAR, 0xC3: SPEAR, 0xC6: SPEAR, 0xC8: BOW, 0xC9: BLADE, 0xD8: SPEAR,
}


static func family(raw: int) -> int:
	var item := OfficerLoot.inventory_id(raw)
	if item >= 0x40 and item < 0x40 + ORIGINAL.size():
		return ORIGINAL[item - 0x40]
	if OfficerLoot.is_extended(item):
		return KINDS.get(OfficerLoot.by_id()[item].kind, 0)
	return 0


static func for_officer(officer_id: int) -> int:
	if officer_id <= 5:
		return 0
	var id: int = OfficerLoot.SIGNATURE_ALIASES.get(officer_id, officer_id)
	if OFFICERS.has(id):
		return OFFICERS[id]
	var weapon := OfficerLoot.signature_weapon(id)
	if weapon == 0:
		weapon = OfficerLoot.trophy_weapon(id)
	if weapon != 0:
		return family(weapon)
	var profile = NostalgicOfficer.get_entry(id)
	return profile.weapons if profile != null and NAMES.has(profile.weapons) else SWORD


static func officer_label(officer_id: int, equipped: int = 0) -> String:
	var category := for_officer(officer_id)
	return NAMES.get(category if category != 0 else family(equipped), "无")


static func item_label(item: int) -> String:
	return NAMES.get(family(item), "无")
