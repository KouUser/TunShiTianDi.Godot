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

# 按整身攻击动作中实际绘出的兵器分类，剧情分身和借用造型共用同一判据。
# 0x5C 是海贼的三叉戟，0x72 是张苞的蛇矛。
static func attack_family(clip_id: int) -> int:
	if clip_id >= 0x10 and clip_id <= 0x42:
		return SWORD
	if clip_id >= 0x45 and clip_id <= 0x4A:
		return AXE
	if (clip_id >= 0x4B and clip_id <= 0x64) or clip_id == 0x72:
		return SPEAR
	if clip_id >= 0x65 and clip_id <= 0x68:
		return BOW
	if clip_id >= 0x69 and clip_id <= 0x6F:
		return BLADE
	return 0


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
	# 固定专武和守将名器优先。其余人直接跟随当前小人的实际出招。
	var fixed := OfficerLoot.signature_weapon(officer_id)
	if fixed == 0:
		fixed = OfficerLoot.trophy_weapon(officer_id)
	if fixed != 0:
		return family(fixed)
	var category := attack_family(BattleAttackArt.get_shared().officer_clip_id(officer_id))
	if category != 0:
		return category
	var profile = NostalgicOfficer.get_entry(officer_id)
	return profile.weapons if profile != null and NAMES.has(profile.weapons) else SWORD


static func officer_label(officer_id: int, equipped: int = 0) -> String:
	var category := for_officer(officer_id)
	return NAMES.get(category if category != 0 else family(equipped), "无")


static func item_label(item: int) -> String:
	return NAMES.get(family(item), "无")
