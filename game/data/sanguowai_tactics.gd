## 计策、阵法和武将习得表。建表时按编组和武将编号建立索引，战斗和行军菜单共用。
class_name SanguowaiTactics
extends RefCounted

const RomDataScript := preload("res://game/data/rom_data.gd")
const NostalgicOfficerScript := preload("res://game/data/nostalgic_officer.gd")

const ID_OFFSET: int = 0x40
const DISPEL_FORMATION: int = 0x70
const IDENTIFY_FORMATION: int = 0x75
const DETOX: int = ID_OFFSET + 0x31
const SMOKE: int = ID_OFFSET + 0x32
const REVIVAL: int = ID_OFFSET + 0x34
const DETOX_DURATION: int = 128
const REFLECT := 0x6E
const TRAP := 0x6F
const ESCAPE := 0x1E
const GUARD := 0x10
const DISPEL := 0x19
const DOUBLE_STRIKE := 0x1B
const TAUNT := 0x69
const FEIGNED_RETREAT := 0x6A
# 保留吞一的战斗编号。习得表在吞二的 52 行之后续排，避免覆盖赤心计和一字阵。
const _FC1_SOURCES := [0x35, 0x36]
const REVIVAL_MIN := 400
const REVIVAL_MAX := 4000
const TRAP_CAP := 9000

# enum FormationId { Scatter, Crane, WhiteHorse, Square, Fish, Arrow, Line,
# Backwater, Silence, Bagua }）。
const _FORMATION_SCATTER: int = 0
const _FORMATION_BAGUA: int = 9

const _TACTIC_VARIANCE: Array = [153, 204, 204, 204, 256, 256, 256, 256, 256, 256, 256, 256, 307, 307, 358, 358]

static var _rows: Array = []
static var _schools: Array = []
static var _enemy_profiles: Array = []
static var _officer_schools: Array = []
static var _officer_profiles: Array = []
static var _officer_budgets: Array = []


static func build() -> void:
	if not _rows.is_empty():
		return
	# Bank 28 $AD09, $A7F4/$A829. Bank 3C $BB0C, $BB66, $BB9B, $BBD0/$BBD5.
	var rows: Array = [
	null,
	row(0x01, 0x01, "炼火计", 0, 1, 2, 95, 128, 0),
	row(0x02, 0x02, "业火计", 0, 11, 4, 260, 128, 0),
	row(0x03, 0x03, "炎热计", 0, 20, 6, 510, 128, 0),
	row(0x04, 0x04, "大热计", 0, 32, 6, 950, 128, 0),
	row(0x05, 0x05, "火神计", 0, 40, 8, 1520, 128, 0),
	row(0x06, 0x06, "水途计", 1, 3, 3, 110, 128, 0),
	row(0x07, 0x07, "水星计", 1, 12, 5, 300, 128, 0),
	row(0x08, 0x08, "水雷计", 1, 22, 6, 570, 128, 0),
	row(0x09, 0x09, "洪水计", 1, 34, 8, 1030, 128, 0),
	row(0x0A, 0x0A, "水龙计", 1, 42, 10, 1640, 128, 0),
	row(0x0B, 0x4B, "落木计", 2, 4, 4, 125, 128, 0),
	row(0x0C, 0x4C, "流木计", 2, 13, 4, 340, 128, 0),
	row(0x0D, 0x4D, "落石计", 2, 24, 6, 640, 128, 0),
	row(0x0E, 0x4E, "投石计", 2, 35, 8, 1120, 128, 0),
	row(0x0F, 0x4F, "激石计", 2, 44, 10, 1740, 128, 0),
	row(0x10, 0x0B, "赤心计", 3, 2, 2, 170, 1, 128),
	row(0x11, 0x0C, "铜仙计", 3, 17, 4, 470, 1, 128),
	row(0x12, 0x0D, "银仙计", 3, 28, 6, 980, 1, 128),
	row(0x13, 0x0F, "完复计", 3, 38, 8, 1620, 1, 128),
	row(0x14, 0x0E, "金仙计", 3, 46, 8, 2360, 1, 128),
	row(0x15, 0x55, "散开阵", 4, 1, 0, 0, 0, 0),
	row(0x16, 0x56, "鹤翼阵", 4, 6, 8, 0, 0, 0),
	row(0x17, 0x57, "白马阵", 4, 16, 8, 0, 0, 0),
	row(0x18, 0x58, "冲方阵", 4, 10, 12, 0, 0, 0),
	row(0x19, 0x59, "鱼麟阵", 4, 21, 8, 0, 0, 0),
	row(0x1A, 0x5A, "锋箭阵", 4, 27, 16, 0, 0, 0),
	row(0x1B, 0x5B, "一字阵", 4, 37, 16, 0, 0, 0),
	row(0x1C, 0x5C, "背水阵", 4, 43, 24, 0, 0, 0),
	row(0x1D, 0x5D, "静寂阵", 4, 45, 32, 0, 0, 0),
	row(0x1E, 0x5E, "八卦阵", 4, 48, 48, 0, 1, 0),
	row(0x1F, 0x5F, "减策计", 5, 8, 8, 0, 0, 0),
	row(0x20, 0x14, "免击计", 5, 41, 12, 0, 0, 0),
	row(0x21, 0x13, "免策计", 5, 47, 16, 0, 0, 0),
	row(0x22, DISPEL, "解策计", 5, 31, 8, 0, 0, 0),
	row(0x23, 0x1A, "暗杀计", 5, 47, 12, 0, 128, 0),
	row(0x24, 0x16, "疑心计", 5, 15, 6, 0, 128, 0),
	row(0x25, 0x17, "离间计", 5, 26, 8, 0, 128, 0),
	row(0x26, 0x66, "叛离计", 5, 39, 16, 0, 128, 0),
	row(0x27, 0x67, "缚杀计", 5, 29, 12, 0, 128, 0),
	row(0x28, 0x68, "排击计", 5, 255, 8, 0, 0, 0),
	row(0x29, TAUNT, "嘲骂计", 5, 5, 4, 0, 128, 0),
	row(0x2A, FEIGNED_RETREAT, "伪退计", 5, 19, 8, 0, 0, 0),
	row(0x2B, 0x1E, "血路计", 5, 9, 8, 0, 0, 0),
	null, # 保留原表 0x2C 空位，后续计策沿用原编号。
	row(0x2D, 0x6D, "智复计", 5, 255, 20, 0, 0, 0),
	row(0x2E, 0x6E, "策返计", 5, 23, 8, 0, 1, 0),
	row(0x2F, 0x6F, "陷井计", 5, 33, 12, 0, 128, 0),
	row(0x30, 0x70, "解阵计", 5, 30, 16, 0, 0, 0),
	row(0x31, 0x71, "杀毒计", 5, 7, 4, 0, 0, 0),
	row(0x32, SMOKE, "烟盾计", 5, 18, 8, 0, 0, 128),
	row(0x33, 0x1D, "缩地计", 5, 14, 8, 0, 0, 0),
	row(0x34, 0x74, "招魂计", 5, 36, 20, 0, 1, 128),
	row(0x35, GUARD, "击柔计", 5, 17, 5, 0, 0, 128, 200),
	row(0x36, DOUBLE_STRIKE, "倍击计", 5, 18, 10, 0, 1, 128, 240),
	]
	# Bank 28 $AAEC/$AAF6. Level-FF placeholders have no selectable or learned entry.
	var schools: Array = [
	[],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 33, 34, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 30, 31, 32, 34, 35, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 32, 34, 35, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 31, 33, 34, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 31, 32, 35, 36, 37, 38, 39, 41, 42, 43, 47, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 31, 34, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 16, 17, 18, 19, 21, 22, 23, 24, 25, 26, 27, 28, 31, 36, 37, 39, 41, 42, 43, 47, 49, 50, 51],
	[1, 2, 3, 4, 6, 7, 8, 9, 11, 12, 13, 14, 16, 17, 18, 19, 21, 22, 23, 24, 25, 26, 27, 28, 31, 36, 37, 39, 41, 42, 43, 47, 49, 50, 51],
	[1, 2, 3, 4, 6, 7, 8, 9, 11, 12, 13, 14, 16, 17, 18, 21, 22, 23, 24, 25, 26, 28, 31, 36, 37, 41, 42, 43, 49, 50, 51],
	[1, 2, 3, 4, 6, 7, 8, 11, 12, 13, 16, 17, 18, 21, 22, 23, 24, 25, 26, 36, 42, 43, 49, 51],
	]
	# Bank 28 $AA27. Up to six fixed candidates per enemy profile.
	var enemy_profiles: Array = [
	[],
	[1, 6, 11, 16],
	[1, 6, 11, 16, 22, 31],
	[1, 11, 16, 22, 24, 31],
	[2, 7, 12, 17, 24, 50],
	[2, 12, 16, 23, 24, 36],
	[2, 16, 23, 24, 31, 50],
	[2, 17, 25, 31, 36, 50],
	[2, 17, 23, 24, 25, 36],
	[3, 8, 13, 17, 26, 37],
	[3, 8, 17, 26, 37],
	[3, 13, 17, 26, 34, 37],
	[3, 13, 17, 25, 26, 37],
	[3, 8, 17, 23, 24, 34],
	[3, 17, 25, 26, 34, 37],
	[3, 17, 26, 34, 37],
	[4, 9, 14, 18, 27, 32],
	[4, 9, 18, 28, 39, 47],
	[4, 14, 18, 27, 32, 38],
	[4, 9, 18, 27, 28, 47],
	[4, 14, 18, 32, 38, 47],
	[4, 18, 26, 27, 32, 39],
	[4, 18, 27, 32, 38, 39],
	[4, 18, 27, 38, 39, 47],
	[5, 10, 15, 19, 29, 46],
	[5, 10, 19, 29, 35, 46],
	[5, 15, 19, 29, 32, 35],
	[5, 10, 15, 19, 29, 35],
	[5, 19, 29, 32, 35, 46],
	[5, 10, 15, 19, 30, 46],
	[5, 19, 32, 34, 35, 48],
	[23, 26, 27, 29, 30, 32],
	[5, 19, 30, 32, 35, 48],
	]
	# Campaign officer IDs use the sourceId in SanguowaiArt/characters.json.
	# Bank 36 officer bytes 0B, 07 and 08. Bank 34 $B2E0 stores enemy budgets.
	var officer_schools: Array = [
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 9, 9, 9, 0, 0, 0, 0,
	0, 9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 10,
	0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 2, 2, 2, 0, 3,
	5, 10, 10, 10, 10, 8, 6, 6, 6, 8, 0, 0, 8, 0, 0, 0,
	0, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 4, 1, 5, 7, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	]
	var officer_profiles: Array = [
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 23, 0, 0, 0,
	0, 0, 0, 9, 0, 0, 0, 23, 0, 11, 28, 2, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 1, 0, 19, 0, 0, 0, 0, 0, 0, 0, 30,
	3, 3, 28, 2, 22, 8, 9, 21, 0, 0, 0, 0, 21, 21, 10, 0,
	0, 14, 13, 12, 0, 0, 0, 20, 0, 19, 17, 16, 16, 0, 0, 21,
	22, 0, 0, 17, 18, 6, 6, 22, 24, 1, 0, 0, 0, 0, 0, 0,
	12, 0, 0, 0, 0, 8, 0, 0, 0, 30, 30, 0, 4, 22, 23, 3,
	30, 28, 6, 12, 6, 0, 26, 24, 0, 0, 8, 25, 0, 0, 0, 26,
	0, 0, 0, 27, 0, 21, 22, 0, 32, 3, 6, 0, 0, 30, 31, 23,
	26, 25, 0, 31, 10, 25, 22, 29, 0, 0, 0, 0, 0, 0, 19, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 0, 0, 0, 0,
	15, 22, 0, 17, 0, 0, 0, 0, 22, 0, 0, 0, 0, 0, 0, 22,
	0, 0, 0, 0, 0, 0, 20, 8, 0, 0, 0, 0, 4, 0, 0, 0,
	21, 0, 29, 29, 25, 0, 0, 0, 17, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	]
	var officer_budgets: Array = [
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 220, 0, 0, 0,
	0, 0, 0, 100, 0, 0, 0, 200, 0, 130, 260, 40, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 40, 0, 100, 0, 0, 0, 0, 0, 0, 0, 160,
	100, 60, 240, 60, 180, 60, 80, 100, 0, 0, 0, 0, 170, 170, 80, 120,
	0, 100, 60, 80, 0, 0, 0, 160, 0, 160, 140, 100, 120, 0, 0, 160,
	200, 0, 0, 180, 180, 180, 180, 140, 160, 30, 0, 0, 40, 0, 40, 0,
	0, 0, 0, 0, 0, 110, 120, 110, 100, 180, 180, 0, 40, 180, 200, 40,
	300, 220, 180, 0, 180, 0, 180, 160, 0, 0, 200, 180, 0, 0, 0, 240,
	0, 0, 0, 240, 0, 140, 140, 0, 310, 60, 110, 0, 0, 280, 260, 200,
	290, 280, 0, 180, 250, 260, 140, 290, 0, 0, 0, 0, 0, 0, 140, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 120, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 180, 0, 0, 0, 0, 0, 0, 180,
	0, 0, 0, 0, 0, 0, 120, 60, 0, 0, 0, 0, 80, 110, 0, 40,
	120, 0, 300, 290, 0, 0, 0, 0, 160, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	]
	_rows = rows
	_schools = schools
	_enemy_profiles = enemy_profiles
	_officer_schools = officer_schools
	_officer_profiles = officer_profiles
	_officer_budgets = officer_budgets


static func rows() -> Array:
	build()
	return _rows


static func schools() -> Array:
	build()
	return _schools


static func enemy_profiles() -> Array:
	build()
	return _enemy_profiles


static func officer_schools() -> Array:
	build()
	return _officer_schools


static func officer_profiles() -> Array:
	build()
	return _officer_profiles


static func officer_budgets() -> Array:
	build()
	return _officer_budgets


static func row(source: int, game: int, tactic_name: String, family: int, level: int,
		cost: int, power: int, cursor: int, recovery: int, minimum_intelligence: int = 0):
	var row = RomDataScript.RomTactic.new()
	row.sanguowai_id = source
	row.id = game
	row.name = tactic_name
	row.category = family
	row.power = power
	row.sp_cost = cost
	row.cursor_attribute = cursor
	row.recovery_attribute = recovery
	row.minimum_intelligence = minimum_intelligence
	row.offset = -1
	var levels: Array[int] = []
	if level != 255:
		levels.append(level)
	row.learned_at_levels = levels
	return row


# 3C:$BC10, mapped to campaign IDs by the same source officer identity as the schools.
static func assassination_immune(officer: int) -> bool:
	return officer == 12 or officer == 71 \
		or officer == 112 or officer == 113 or officer == 136 or officer == 141 or officer == 142


static func is_wood(source: int) -> bool:
	return source >= 0x0B and source <= 0x0F


static func group_selectable(source: int) -> bool:
	return source >= 1 and source <= 0x14


## 预览和出手时分别按当时尚在场的目标数分摊。
static func group_divisor(living_targets: int) -> int:
	return maxi(1, living_targets - 1)


## 使用战斗编号。木石计的战斗编号不同于习得表的行号。
static func is_damage_tactic(id: int) -> bool:
	return (id >= 1 and id <= 10) or (id >= 0x4B and id <= 0x4F) or id == TRAP


static func _formation_is_known(id: int) -> bool:
	return id >= 0 and id <= _FORMATION_BAGUA


# 28:$A45B-$A519, $A6B5. The defending command reduces physical damage.
static func elemental_damage(row, intelligence: int, variance: int, divisor: int, reduced: bool) -> int:
	var damage: int = BattleRules.multiply_q8(row.power, intelligence)
	damage = BattleRules.multiply_q8(damage, _TACTIC_VARIANCE[variance & 15])
	damage = int(damage / max(1, divisor))
	if reduced:
		damage >>= 1
	return damage + 1


static func trap_damage(troops: int, reduced: bool) -> int:
	if troops <= 0:
		return 0
	@warning_ignore("integer_division")
	var damage := clampi(troops * 3 / 10, 1, TRAP_CAP)
	return maxi(1, damage >> 1) if reduced else damage


## 招魂计的恢复量独立于招魂丹及青囊书。
static func revival_soldiers(maximum: int) -> int:
	@warning_ignore("integer_division")
	return mini(maximum, clampi(maximum / 10, REVIVAL_MIN, REVIVAL_MAX))


static func dunjia_blocks(target, tactic_id: int) -> bool:
	return target.accessory == OfficerLoot.DUNJIA_BOOK and tactic_id in [0x1A, 0x16, 0x17, 0x66, 0x67]


static func healing(tactic, strength: int, intelligence: int, divisor: int = 1, troop_scale: float = 1.0) -> int:
	var base := int(BattleRules.multiply_q8(tactic.power, max(strength, intelligence)) / max(1, divisor))
	return roundi(base * troop_scale)


static func battle_healing(tactic, caster, divisor: int = 1) -> int:
	return healing(tactic, caster.strength, caster.intelligence, divisor, caster.troop_scale)


static func school(officer: int) -> int:
	build()
	if officer < 0 or officer >= _officer_schools.size():
		return 0
	return _officer_schools[officer]


static func lessons(officer: int) -> Array:
	build()
	var profile = NostalgicOfficerScript.get_entry(officer)
	if profile == null:
		return _schools[school(officer)]
	# 模板由多名武将共用。按武将的基础智力补入吞一计策，读旧档时同样生效。
	var result: Array = profile.lessons().duplicate()
	_append_fc1_lessons(result, profile.intelligence)
	return result


static func _append_fc1_lessons(sources: Array, intelligence: int) -> void:
	for source in _FC1_SOURCES:
		if intelligence >= _rows[source].minimum_intelligence:
			sources.append(source)


static func formation(id: int):
	build()
	return _rows[0x15 + id]


static func knows_formation(officer: int, level: int, id: int) -> bool:
	if id == _FORMATION_SCATTER:
		return true
	if not _formation_is_known(id):
		return false
	var row = formation(id)
	return level >= row.learned_at_levels[0] and lessons(officer).find(row.sanguowai_id) >= 0


static func learned_at(officer: int, level: int) -> Array:
	var out: Array = []
	for source in lessons(officer):
		var row = rows()[source]
		if row.learned_at_levels[0] == level:
			out.append(row)
	return out


# 辅助计中只有伪退替换嘲骂。四种控制计的持续时间和限制不同，学会后各自保留。
static func _apply_siege_upgrade(ids: Array[int]) -> void:
	var lower := ids.find(TAUNT)
	var upper := ids.find(FEIGNED_RETREAT)
	if lower >= 0 and upper >= 0:
		ids[lower] = FEIGNED_RETREAT
		ids.remove_at(upper)


static func player_tactics(officer: int, level: int, field: bool = false) -> Array[int]:
	var tiers := [0, 0, 0, 0]
	var result: Array[int] = []
	for source in lessons(officer):
		var row = rows()[source]
		if row.learned_at_levels[0] > level:
			continue
		if row.category < 4:
			tiers[row.category] = row.id
		elif row.category == 5 and (field or (source != 0x31 and source != 0x33)):
			result.append(row.id)
	var ids: Array[int] = []
	for tier in tiers:
		if tier != 0:
			ids.append(tier)
	_apply_siege_upgrade(result)
	ids.append_array(result)
	return ids


# 沿用军师智力门槛。文武方向决定辅助计种类，智力决定阶数，战斗等级决定解锁时机。
const ENEMY_FORMATION_INT := [0, 130, 150, 140, 160, 170, 180, 190, 215, 235]


static func _enemy_intelligence(officer: int, intelligence: int) -> int:
	if officer <= 4:
		return 0
	if intelligence >= 0:
		return intelligence
	var profile = NostalgicOfficerScript.get_entry(officer)
	return profile.intelligence if profile != null else 0


static func enemy_knows_formation(officer: int, level: int, id: int, intelligence: int = -1) -> bool:
	if id == _FORMATION_SCATTER:
		return true
	return _formation_is_known(id) and _enemy_intelligence(officer, intelligence) >= ENEMY_FORMATION_INT[id] \
			and unlocked(formation(id), level)


static func unlocked(row, level: int) -> bool:
	return row.learned_at_levels.size() > 0 and level >= row.learned_at_levels[0]


static func enemy_tactics(officer: int, level: int, intelligence: int = -1, strength: int = -1) -> Array[int]:
	var result: Array[int] = []
	var wisdom := _enemy_intelligence(officer, intelligence)
	if wisdom < NostalgicOfficerScript.ADVISER_INTELLIGENCE:
		return result
	if strength < 0:
		var profile = NostalgicOfficerScript.get_entry(officer)
		strength = profile.strength if profile != null else 0
	var spells := rows()
	var max_tier := 5 if wisdom >= 220 else (4 if wisdom >= 190 else 3)
	for first in [0x01, 0x06, 0x0B, 0x10]:
		for source in range(first + max_tier - 1, first - 1, -1):
			if unlocked(spells[source], level):
				result.append(spells[source].id)
				break
	var support := [0x24, 0x32] if strength >= wisdom else [0x24, 0x1F]
	if wisdom >= 180:
		support.append_array([0x25, 0x22, 0x30])
	if wisdom >= 205:
		support.append_array([0x2F, 0x20] if strength >= wisdom else [0x34, 0x2E])
	if wisdom >= 225:
		support.append_array([0x26, 0x21])
	if wisdom >= 240:
		support.append(0x23)
	_append_fc1_lessons(support, wisdom)
	for source in support:
		if unlocked(spells[source], level):
			result.append(spells[source].id)
	_apply_siege_upgrade(result)
	return result


static func enemy_strategy_points(officer: int, level: int, intelligence: int = -1) -> int:
	var wisdom := _enemy_intelligence(officer, intelligence)
	if wisdom < ENEMY_FORMATION_INT[1]:
		return 0
	if wisdom < NostalgicOfficerScript.ADVISER_INTELLIGENCE:
		return 0 if level < 6 else mini(16, 8 + level - 6)
	return mini(wisdom - 100, 10 + 4 * maxi(0, level - 1))


# （BT2 归一）原 _MultiplyQ8 逐行副本已删除：与 BattleRules.MultiplyQ8 逐式一致
