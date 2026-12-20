## 二代武将掉落表（28:B4BA、B4C0）。装备分组、物品和编号索引在第一次查询时构建。
class_name OfficerLoot
extends RefCounted

const RomDataScript := preload("res://game/data/rom_data.gd")
const SupplementalItemsScript := preload("res://game/data/supplemental_items.gd")

# FC II compares a byte to $15. The port raises only this threshold.
const DROP_THRESHOLD: int = 32
const BASE_ID: int = 0x100
const TIGER_TALLY := 0x170
const JADE_GUI := 0x171
const MENGDE_BOOK := 0x172
const TAIPING_ART := 0x173
const DUNJIA_BOOK := 0x174
const QINGLING_BOOK := 0x175
const QINGNANG_BOOK := 0x176
const BROCADE_BRACER := 0x177
const WHITE_FEATHER_FAN := 0x178
const FAQIU_SEAL := 0x179
const BENHU_TALLY := 0x17A
const IMPERIAL_SEAL := 0x17B
const CRITICAL_SPEAR := BASE_ID + 0x42

const TACTIC_DAMAGE_BONUSES := {TAIPING_ART: 5, WHITE_FEATHER_FAN: 10}

# 敌方独立配装。虎符按荆南四郡太守，玉圭按爵位，其余依人物故事分配。
const ACCESSORIES := {
	0x35: TIGER_TALLY, 0x3E: TIGER_TALLY, 0x40: TIGER_TALLY, 0xC7: TIGER_TALLY,
	0x57: JADE_GUI, 0x71: JADE_GUI, 0x26: JADE_GUI,
	0x70: MENGDE_BOOK, 0x95: MENGDE_BOOK, 0x97: MENGDE_BOOK,
	0x0C: TAIPING_ART,
	0x1A: FAQIU_SEAL, # 贾诩，第二章董卓战及野战
	0x2C: BENHU_TALLY, # 颜良
	0x66: WHITE_FEATHER_FAN,
	0x88: DUNJIA_BOOK, 0x9D: DUNJIA_BOOK,
	0x0D: QINGLING_BOOK, 0x0E: QINGLING_BOOK,
	0x65: QINGNANG_BOOK, 0x6D: QINGNANG_BOOK,
	0x5C: BROCADE_BRACER, 0xCF: BROCADE_BRACER, 0xCB: BROCADE_BRACER,
}
# 三位主君保留玉圭的战斗效果，掉落机会交给同阵营的守将，不加入野战。
const JADE_GARRISONS := {0x17: 0x27, 0x35: 0x59, 0x39: 0x72} # 袁尚、孙桓、曹仁

const ACCESSORY_INFO := {
	TIGER_TALLY: ["虎符", "兵力+20%"],
	JADE_GUI: ["玉圭", "计伤减10%"],
	MENGDE_BOOK: ["孟德新书", "智力+20"],
	TAIPING_ART: ["太平要术", "计伤加5%"],
	FAQIU_SEAL: ["发丘印", "全队掉率+20个百分点"],
	IMPERIAL_SEAL: ["传国玉玺", "野战必遇首领，免费招募率+30个百分点"],
	BENHU_TALLY: ["贲虎符", "奋战率+80%"],
	WHITE_FEATHER_FAN: ["白羽扇", "计伤加10%"],
	DUNJIA_BOOK: ["遁甲天书", "免疫五计"],
	QINGLING_BOOK: ["太平清领道", "回合回复5%"],
	QINGNANG_BOOK: ["青囊书", "战中复活一次"],
	BROCADE_BRACER: ["东方锦护臂", "物伤减5%"],
}

const SPEED_SHOES: int = BASE_ID + 0x52
const XIANG_YU_GLOVES: int = BASE_ID + 0x53
const SILVER_STONE: int = BASE_ID + 0x59
const GOLD_STONE: int = BASE_ID + 0x5A
const CRITICAL_STONE: int = BASE_ID + 0x5B
const FIRE_BOOK: int = BASE_ID + 0x66
const WATER_BOOK: int = BASE_ID + 0x67
const ROCK_BOOK: int = BASE_ID + 0x68
const STRATEGY_BOOK: int = BASE_ID + 0x69

static var _groups: Array = []
static var _officer_groups: Array = []
static var _items: Array = []
static var _by_id: Dictionary = {}
static var _slot_limits: Array = []
static var _attack_scale: Array = []
static var _coefficients: Array = []


# 仅新游戏穿戴。铜剑、铜刀、铜枪均为攻击 20，防具合计 15。
const OPENING_WEAPONS := {0xA8: 0x109, 0xA9: 0x11D, 0xAA: 0x113}
const OPENING_ARMOR := 0x124
const OPENING_HELMET := 0x12C
const OPENING_SHIELD := 0x131

# 以武将的固定编号分配物品编号，调序和增删条目都不会改变旧存档的装备。
# 名称、战斗动作类别、面板攻击。弓按已有双击规则折算单击攻击。
const SIGNATURE_WEAPONS := {
	0xB0: ["虎头湛金枪", "spear", 180], # 马超
	0x41: ["八宝麒麟弓", "bow", 110], # 黄忠
	# FC2 我方档案中周仓 0C、魏延 45 的兵器字节均为 02（斧）。廖化 E6 在本作没有独立档案。
	0x42: ["金背大斧", "axe", 145], # 魏延
	0xD4: ["九曲麒麟枪", "spear", 245], # 姜维
	0xD5: ["七星剑", "sword", 150], # 诸葛亮
	0x9B: ["凤鸣剑", "sword", 138], # 庞统
	0xD6: ["青锋剑", "sword", 115], # 徐庶
	0x52: ["定军剑", "sword", 161], # 法正
	0x4F: ["铁胎弓", "bow", 123], # 严颜
	0x99: ["铁背斧", "axe", 100], # 周仓
	0xA2: ["花关刀", "blade", 195], # 关索
	0xAC: ["青龙战刀", "blade", 200], # 关兴
	0xAD: ["点钢蛇矛", "spear", 200], # 张苞
	0xAF: ["赤龙刀", "blade", 110], # 关平
	0xB1: ["泼风刀", "blade", 170], # 马岱
	0xB2: ["截头大刀", "blade", 238], # 庞德

	0x71: ["飞景剑", "sword", 235], # 曹丕，沿用原物品编号 0x271
	0x72: ["镇山刀", "blade", 232], # 曹仁
	0x96: ["黄须戟", "spear", 233], # 曹彰
	0x79: ["双铁戟", "spear", 244], # 典韦
	0x78: ["火云刀", "blade", 243], # 许褚
	0x7A: ["麒麟牙", "blade", 240], # 夏侯惇
	0x7B: ["落雁弓", "bow", 168], # 夏侯渊
	0x83: ["钩镰刀", "blade", 241], # 张辽
	0xD0: ["开山斧", "axe", 242], # 徐晃
	0x2F: ["飞龙枪", "spear", 110], # 张郃
	0x7C: ["双刃刀", "blade", 230], # 乐进
	0x7E: ["镇军枪", "spear", 230], # 于禁
	0x87: ["流星锤", "axe", 235], # 王双
	0x88: ["狼顾剑", "sword", 250], # 司马懿
	0x97: ["天机剑", "sword", 235], # 郭嘉
	0xD2: ["王佐剑", "sword", 232], # 荀彧
	0x1A: ["藏锋剑", "sword", 45], # 贾诩
	0xD1: ["吕虔刀", "blade", 232], # 吕虔

	0x56: ["霸王枪", "spear", 212], # 孙策
	0x57: ["白虹剑", "sword", 225], # 孙权
	0x66: ["荡寇刀", "blade", 215], # 周瑜
	0x69: ["连营剑", "sword", 204], # 陆逊
	0xCC: ["渡江刀", "blade", 202], # 吕蒙
	0x5D: ["神亭弓", "bow", 135], # 太史慈
	0xCF: ["锦帆弓", "bow", 136], # 甘宁
	0x5C: ["幼平刀", "blade", 195], # 周泰
	0x5E: ["铁鞭", "blade", 194], # 黄盖
	0x64: ["韩当大刀", "blade", 194], # 韩当
	0x61: ["司马刀", "blade", 191], # 蒋钦
	0x5B: ["安国刀", "blade", 190], # 朱治
	0x5F: ["固陵刀", "blade", 195], # 潘璋
	0x60: ["凌风枪", "spear", 194], # 凌统
	0xCB: ["雪中刀", "blade", 192], # 丁奉
	0xCA: ["破军刀", "blade", 192], # 徐盛

	0xBC: ["方天画戟", "spear", 240], # 吕布
	0x14: ["凤嘴刀", "blade", 50], # 华雄
	0x26: ["思召剑", "sword", 120], # 袁绍
	0x2D: ["盘龙枪", "spear", 115], # 文丑
	0x30: ["沧浪剑", "sword", 105], # 沮授
	0xC5: ["梨花开山斧", "axe", 130], # 邢道荣
	0xC8: ["射虎弓", "bow", 36], # 鲍隆
}

# 以物品编号登记，和敌将的配装表分开。换持有人不会改动已有存档。
const TROPHY_ITEMS := {
	0x139: ["倚天剑", "sword", 245],
	0x276: ["轩辕剑", "sword", 255],
	0x228: ["青铜戟", "spear", 102],
	0x259: ["环首刀", "blade", 192],
	0x26A: ["铁脊蛇矛", "spear", 220],
	0x21D: ["三尖两刃刀", "blade", 85],
	0x121: ["青釭剑", "sword", 240],
	0x122: ["古锭刀", "blade", 205, 12000],
	CRITICAL_SPEAR: ["会心枪", "spear", 200, 40000],

	# 《越绝书》《列子》等典籍中的名称。守关武将为游戏安排。
	0x300: ["湛卢剑", "sword", 176],
	0x301: ["纯钧剑", "sword", 170],
	0x302: ["胜邪剑", "sword", 155],
	0x303: ["鱼肠剑", "sword", 105],
	0x304: ["巨阙剑", "sword", 112],
	0x305: ["龙渊剑", "sword", 185],
	0x306: ["泰阿剑", "sword", 175],
	0x307: ["工布剑", "sword", 75],
	0x308: ["含光剑", "sword", 130],
	0x309: ["承影剑", "sword", 135],
	0x30A: ["宵练剑", "sword", 140],
	0x30B: ["定秦剑", "sword", 95],
	0x30C: ["赤霄剑", "sword", 244],
	0x30D: ["繁弱弓", "bow", 80],
	0x30E: ["吴钩", "blade", 198],
	0x30F: ["项羽刀", "blade", 60],
	0x310: ["昆吾剑", "sword", 40],
	0x311: ["铜雀弓", "bow", 241],
}

# 只在敌军出场时装备。纪灵与程普可招降，分别保留袁胤与孙瑜作为后续来源。
const ENEMY_TROPHIES := {
	0xBB: 0x30F, # 董卓
	0xBE: 0x30F, # 徐荣
	0x1D: 0x21D, # 纪灵
	0x25: 0x21D, # 袁胤
	0x20: 0x307, # 梁兴
	0x28: 0x228, # 袁谭
	0xC2: 0x304, # 高览
	0x2A: 0x30D, # 马延
	0x2B: 0x303, # 张闿
	0x2C: CRITICAL_SPEAR, # 颜良
	0x35: 0x308, # 刘度
	0x36: 0x309, # 刘贤
	0x3E: 0x30A, # 金旋
	0x40: 0x302, # 韩玄
	0x49: 0x305, # 张任
	0x48: 0x300, # 孟达
	0x53: 0x301, # 黄权
	0x37: 0x306, # 李严
	0x4D: 0x30B, # 吴兰
	0x62: 0x30E, # 陈武
	0x6A: 0x26A, # 程普
	0x58: 0x26A, # 孙瑜
	0x5A: 0x122, # 孙翊
	0x59: 0x259, # 孙桓
	0x77: 0x139, # 曹真
	0x95: 0x30C, # 曹植
	0x74: 0x276, # 曹昂接替曹休，保留轩辕剑的魏地野战来源
	0x76: 0x311, # 曹休
	0x85: 0x121, # 夏侯德
}

const HAN_XUAN_SIEGE := 0x1F

# 战斗编号 → [实际持有人, 名器]。黄巾复战的两个入口互斥，陈留前阵的剑在后阵获胜后结算。
const BOSS_DROPS := {
	0x03: [0x0D, 0x310], # 张宝 · 昆吾剑
	0x05: [0x0D, 0x310],
	0x0D: [0xBB, 0x30F], # 董卓 · 项羽刀
	0x0F: [0x1D, 0x21D], # 纪灵 · 三尖两刃刀
	0x13: [0x1B, 0x30B], # 袁术 · 定秦剑
	0x1A: [0x26, 0x226], # 袁绍 · 思召剑
	HAN_XUAN_SIEGE: [0x40, 0x302], # 韩玄仍持胜邪剑，攻城时只交出虎符。
	0x27: [0x47, 0x305], # 刘璋 · 龙渊剑
	0x2B: [0x66, 0x266], # 周瑜 · 荡寇刀
	0x2E: [0x6A, 0x26A], # 程普 · 铁脊蛇矛
	0x36: [0x57, 0x257], # 孙权 · 白虹剑
	0x39: [0x71, 0x271], # 曹丕 · 飞景剑
	0x4E: [0x88, 0x288], # 司马懿反计战 · 狼顾剑
	0x46: [0x8D, 0x276], # 司马昭 · 轩辕剑
}

# 同一人物的剧情、守关、入队编号共用一件装备。
const SIGNATURE_ALIASES := {
	0x98: 0x99, 0x55: 0x56,
	0x9A: 0x9B, 0x9C: 0x9B, 0x9D: 0x9B, 0xA1: 0xA2, 0xA3: 0xA2, 0xA4: 0xA2,
	0xB5: 0xBC, 0xB6: 0xBC, 0xB7: 0xBC, 0xC0: 0xBC, 0xC4: 0xBC,
}


## 行军时传入即将出战的武将，战后传入本战的我军。装备袋和后备队不参与。
static func has_imperial_seal(deployed: Array) -> bool:
	for member in deployed:
		if member.accessory == IMPERIAL_SEAL:
			return true
	return false


static func enemy_accessory(officer_id: int, battle_id: int = -1) -> int:
	if JADE_GARRISONS.get(battle_id) == officer_id:
		return JADE_GUI
	return ACCESSORIES.get(officer_id, 0)


static func trophy_weapon(officer_id: int) -> int:
	return ENEMY_TROPHIES.get(officer_id, 0)


static func boss_weapon(battle_id: int, officer_id: int) -> int:
	if not BOSS_DROPS.has(battle_id):
		return 0
	var drop: Array = BOSS_DROPS[battle_id]
	return drop[1] if drop[0] == officer_id else 0


static func signature_weapon(officer_id: int) -> int:
	var id: int = SIGNATURE_ALIASES.get(officer_id, officer_id)
	return 0x200 + id if SIGNATURE_WEAPONS.has(id) else 0


## 方天画戟只供敌方吕布使用。兵器类型和敌军装备仍按各剧情身份的专武判定。
static func recruit_weapon(officer_id: int) -> int:
	var weapon := signature_weapon(officer_id)
	return 0 if weapon == signature_weapon(0xBC) else weapon


static func build() -> void:
	if not _groups.is_empty():
		return
	# FC II, bank $28:$B4BA/$B4C0. Officer record byte $0D selects a six-slot row.
	var groups: Array = [
	[0x54, 0x00, 0x00, 0x1C, 0x00, 0x00], # 00
	[0x54, 0x24, 0x31, 0x00, 0x00, 0x00], # 01
	[0x24, 0x2C, 0x08, 0x12, 0x00, 0x00], # 02
	[0x54, 0x2D, 0x00, 0x5E, 0x62, 0x00], # 03
	[0x54, 0x25, 0x00, 0x00, 0x09, 0x00], # 04
	[0x08, 0x32, 0x5E, 0x00, 0x25, 0x00], # 05
	[0x2D, 0x09, 0x54, 0x32, 0x00, 0x00], # 06
	[0x55, 0x5E, 0x13, 0x2E, 0x33, 0x00], # 07
	[0x25, 0x1D, 0x55, 0x33, 0x0E, 0x26], # 08
	[0x55, 0x26, 0x62, 0x5E, 0x18, 0x5D], # 09
	[0x09, 0x2E, 0x5E, 0x62, 0x34, 0x58], # 0A
	[0x5E, 0x58, 0x13, 0x55, 0x5D, 0x27], # 0B
	[0x55, 0x0A, 0x62, 0x27, 0x14, 0x66], # 0C
	[0x55, 0x0F, 0x5E, 0x2F, 0x19, 0x66], # 0D
	[0x5E, 0x14, 0x55, 0x34, 0x27, 0x67], # 0E
	[0x5E, 0x1E, 0x62, 0x35, 0x0A, 0x67], # 0F
	[0x62, 0x19, 0x5E, 0x5D, 0x58, 0x59], # 10
	[0x62, 0x27, 0x55, 0x14, 0x0F, 0x68], # 11
	[0x56, 0x2F, 0x35, 0x5D, 0x0B, 0x59], # 12
	[0x55, 0x34, 0x0A, 0x1E, 0x59, 0x68], # 13
	[0x56, 0x0B, 0x28, 0x5A, 0x69, 0x37], # 14
	[0x56, 0x10, 0x36, 0x30, 0x69, 0x29], # 15
	[0x5E, 0x38, 0x59, 0x37, 0x3A, 0x48], # 16
	[0x5E, 0x23, 0x59, 0x45, 0x3B, 0x5A], # 17
	[0x62, 0x4D, 0x59, 0x29, 0x44, 0x52], # 18
	[0x62, 0x22, 0x69, 0x59, 0x43, 0x53], # 19
	[0x58, 0x39, 0x5A, 0x1B, 0x49, 0x5B], # 1A
	[0x58, 0x1A, 0x69, 0x2A, 0x4A, 0x47], # 1B
	[0x57, 0x39, 0x66, 0x5B, 0x4B, 0x40], # 1C
	[0x57, 0x4D, 0x67, 0x5A, 0x3D, 0x3E], # 1D
	[0x62, 0x46, 0x68, 0x2B, 0x42, 0x21], # 1E
	[0x62, 0x44, 0x69, 0x5A, 0x41, 0x3C], # 1F
	]
	# Indexed by this campaign's officer IDs. FC I exclusives use chapter peers.
	var officer_groups: Array = [
	0x01, 0x00, 0x00, 0x00, 0x02, 0x01, # 00 , 海贼, 山贼, 盗贼, 兵士, 残党
	0x03, 0x04, 0x01, 0x02, 0x03, 0x04, # 06 周超, 周超, 周超, 王贵, 宋仁, 宋勇
	0x05, 0x04, 0x03, 0x01, 0x01, 0x08, # 0C 张角, 张宝, 张梁, 马元义, 程远志, 李肃
	0x07, 0x06, 0x07, 0x04, 0x05, 0x06, # 12 郭汜, 李傕, 华雄, 樊稠, 胡轸, 李儒
	0x03, 0x08, 0x1B, 0x05, 0x04, 0x03, # 18 蔡邕, 张济, 贾诩, 袁术, 张勋, 纪灵
	0x04, 0x07, 0x17, 0x02, 0x02, 0x02, # 1E 雷薄, 陈纪, 梁兴, 李丰, 梁纲, 陈兰
	0x04, 0x03, 0x08, 0x09, 0x06, 0x07, # 24 韩暹, 袁胤, 袁绍, 袁尚, 袁谭, 袁熙
	0x17, 0x09, 0x00, 0x00, 0x08, 0x19, # 2A 马延, 张闿, 颜良, 文丑, 审配, 张郃
	0x00, 0x05, 0x1A, 0x06, 0x06, 0x07, # 30 沮授, 田丰, 许攸, 郭图, 陈琳, 刘度
	0x0C, 0x16, 0x01, 0x00, 0x00, 0x00, # 36 刘贤, 李严, 韩忠, 陈登, 陈登, 陈登
	0x01, 0x02, 0x08, 0x00, 0x07, 0x0B, # 3C 糜竺, 糜竺, 金旋, 巩志, 韩玄, 黄忠
	0x0B, 0x08, 0x09, 0x0E, 0x10, 0x10, # 42 魏延, 杨龄, 陈应, 刘贵, 刘贵, 刘璋
	0x00, 0x16, 0x13, 0x11, 0x14, 0x13, # 48 孟达, 张任, 刘循, 杨怀, 吴懿, 吴兰
	0x15, 0x16, 0x14, 0x00, 0x00, 0x11, # 4E 雷铜, 严颜, 刘巴, 张松, 法正, 黄权
	0x12, 0x15, 0x16, 0x1A, 0x14, 0x15, # 54 王累, 孙策, 孙策, 孙权, 孙瑜, 孙桓
	0x16, 0x0F, 0x00, 0x00, 0x00, 0x18, # 5A 孙翊, 朱治, 周泰, 太史慈, 黄盖, 潘璋
	0x14, 0x15, 0x16, 0x18, 0x14, 0x00, # 60 凌统, 蒋钦, 陈武, 步骘, 韩当, 鲁肃
	0x1B, 0x00, 0x00, 0x1B, 0x16, 0x18, # 66 周瑜, 张昭, 张纮, 陆逊, 程普, 薛综
	0x14, 0x15, 0x16, 0x18, 0x1E, 0x1E, # 6C 阚泽, 虞翻, 严畯, 陆绩, 曹操, 曹丕
	0x0A, 0x09, 0x08, 0x17, 0x1E, 0x1F, # 72 曹仁, 曹洪, 曹昂, 曹纯, 曹休, 曹真
	0x1C, 0x19, 0x0A, 0x1A, 0x06, 0x04, # 78 许褚, 典韦, 夏侯惇, 夏侯渊, 乐进, 李典
	0x05, 0x1D, 0x09, 0x03, 0x18, 0x1F, # 7E 于禁, 刘晔, 牛金, 魏续, 侯成, 张辽
	0x18, 0x1C, 0x1E, 0x1A, 0x1E, 0x07, # 84 夏侯楙, 夏侯德, 夏侯尚, 王双, 司马懿, 程昱
	0x0A, 0x1A, 0x1C, 0x1E, 0x1F, 0x1A, # 8A 王粲, 毛玠, 宋宪, 司马昭, 司马师, 蒋干
	0x1B, 0x1B, 0x19, 0x1A, 0x08, 0x1F, # 90 陈群, 杨修, 刘岱, 王朗, 陈矫, 曹植
	0x1F, 0x1B, 0x00, 0x00, 0x00, 0x00, # 96 曹彰, 郭嘉, 周仓, 周仓, 庞统, 庞统
	0x00, 0x00, 0x03, 0x00, 0x00, 0x00, # 9C 庞统, 庞统, 孙乾, 马良, 马谡, 关索
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, # A2 关索, 关索, 关索, 伊籍, 刘备, 刘备
	0x00, 0x00, 0x00, 0x04, 0x00, 0x00, # A8 刘备, 关羽, 张飞, 刘禅, 关兴, 张苞
	0x00, 0x00, 0x11, 0x10, 0x19, 0x0B, # AE 刘封, 关平, 马超, 马岱, 庞德, 零陵路人
	0x00, 0x0B, 0x0B, 0x0B, 0x01, 0x02, # B4 海贼, 吕布, 吕布, 吕布, 火虎, 杨谨
	0x03, 0x08, 0x0B, 0x04, 0x05, 0x07, # BA 邓茂, 董卓, 吕布, 董旻, 徐荣, 吕范
	0x0B, 0x07, 0x16, 0x06, 0x0B, 0x0B, # C0 吕布, 吕旷, 高览, 吕翔, 吕布, 邢道荣
	0x10, 0x07, 0x09, 0x12, 0x16, 0x18, # C6 泠苞, 赵范, 鲍隆, 高沛, 徐盛, 丁奉
	0x14, 0x15, 0x16, 0x0A, 0x1D, 0x04, # CC 吕蒙, 诸葛瑾, 顾雍, 甘宁, 徐晃, 吕虔
	0x1B, 0x1B, 0x00, 0x00, 0x03, 0x00, # D2 荀彧, 荀攸, 姜维, 诸葛亮, 徐庶, 赵云
	0x0D, # D8 邓贤
	]
	var items: Array = [
	_item(0x08, "短剑", "sword", 10, 100),
	_item(0x09, "铜剑", "sword", 20, 300),
	_item(0x0A, "铁剑", "sword", 40, 800),
	_item(0x0B, "闪电剑", "sword", 80, 2000),
	_item(0x0E, "铜斧", "axe", 20, 200),
	_item(0x0F, "铁斧", "axe", 40, 500),
	_item(0x10, "钢斧", "axe", 80, 1500),
	_item(0x12, "木枪", "spear", 10, 80),
	_item(0x13, "铜枪", "spear", 20, 200),
	_item(0x14, "铁枪", "spear", 40, 500),
	_item(0x18, "铜弓", "bow", 12, 400),
	_item(0x19, "铁弓", "bow", 24, 1000),
	_item(0x1A, "钢弓", "bow", 50, 2888),
	_item(0x1B, "火焰弓", "bow", 70, 6000),
	_item(0x1C, "石刀", "blade", 10, 80),
	_item(0x1D, "铜刀", "blade", 20, 150),
	_item(0x1E, "铁刀", "blade", 40, 400),
	_item(0x23, "紫鲨刀", "blade", 200, 30000),
	_item(0x24, "布服", "armor", 5, 100),
	_item(0x25, "皮甲", "armor", 10, 300),
	_item(0x26, "铜甲", "armor", 15, 600),
	_item(0x27, "铁甲", "armor", 25, 1500),
	_item(0x28, "钢甲", "armor", 40, 4000),
	_item(0x29, "火焰甲", "armor", 60, 10000),
	_item(0x2A, "青龙甲", "armor", 65, 40000),
	_item(0x2B, "藤甲", "armor", 75, 0),
	_item(0x2C, "头带", "helmet", 5, 50),
	_item(0x2D, "皮帽", "helmet", 10, 100),
	_item(0x2E, "铜盔", "helmet", 15, 200),
	_item(0x2F, "铁盔", "helmet", 20, 2000),
	_item(0x30, "钢盔", "helmet", 30, 4000),
	_item(0x31, "木盾", "shield", 5, 50),
	_item(0x32, "皮盾", "shield", 10, 100),
	_item(0x33, "鳞盾", "shield", 15, 500),
	_item(0x34, "铜盾", "shield", 25, 1000),
	_item(0x35, "铁盾", "shield", 40, 2000),
	_item(0x36, "钢盾", "shield", 50, 4000),
	_item(0x37, "火焰盾", "shield", 60, 30000),
	_item(0x38, "怒龙剑", "sword", 200, 25000),
	_item(0x3A, "白虎斧", "axe", 150, 10000),
	_item(0x3B, "连打剑", "sword", 90, 10000),
	_item(0x3C, "胜宗刀", "blade", 235, 0),
	_item(0x3D, "诸刃斧", "axe", 120, 10000),
	_item(0x3E, "落雷斧", "axe", 235, 0),
	_item(0x40, "黑龙枪", "spear", 220, 0),
	_item(0x41, "真空枪", "spear", 150, 35000),
	_item(0x43, "蛇戟", "spear", 235, 0),
	_item(0x44, "偃月刀", "blade", 220, 0),
	_item(0x45, "冰弓", "bow", 90, 15000),
	_item(0x46, "养由弓", "bow", 132, 0),
	_item(0x47, "李广弓", "bow", 140, 0),
	_item(0x48, "风盔", "helmet", 40, 0),
	_item(0x49, "天空盔", "helmet", 50, 0),
	_item(0x4A, "伏龙盾", "shield", 110, 0),
	_item(0x4B, "雷神盾", "shield", 80, 60000),
	_item(0x4D, "薄刃斧", "axe", 220, 0),
	_item(0x52, "速攻鞋", "accessory", 0, 0),
	_item(0x53, "项羽护手", "accessory", 0, 0),
	_item(0x59, "银仙石", "consumable", 0, 0),
	_item(0x5A, "金仙石", "consumable", 0, 0),
	_item(0x5B, "会心石", "consumable", 0, 0),
	_item(0x66, "火神书", "consumable", 0, 0),
	_item(0x67, "水龙书", "consumable", 0, 0),
	_item(0x68, "激石书", "consumable", 0, 0),
	_item(0x69, "兵法书", "consumable", 0, 0),
	# 仅供旧档兼容，不发给新建队伍。
	_item(0x12C, "断岳刀", "blade", 115, 0),
	_item(0x1A8, "雌雄双股剑", "sword", 255, 0),
	_item(0x1A9, "青龙偃月刀", "blade", 255, 0),
	_item(0x1AA, "丈八蛇矛", "spear", 255, 0),
	_item(0x1D7, "龙胆亮银枪", "spear", 253, 0),
	]
	for id in ACCESSORY_INFO:
		items.append(_item(id - BASE_ID, ACCESSORY_INFO[id][0], "accessory", 0, 0))
	for id in SIGNATURE_WEAPONS:
		var spec: Array = SIGNATURE_WEAPONS[id]
		items.append(_item(signature_weapon(id) - BASE_ID, spec[0], spec[1], spec[2], 0))
	for id in TROPHY_ITEMS:
		var spec: Array = TROPHY_ITEMS[id]
		items.append(_item(id - BASE_ID, spec[0], spec[1], spec[2], spec[3] if spec.size() > 3 else 0))
	# Bank $28:$B4BA stores cumulative weights out of 64.
	var slot_limits: Array = [32, 48, 56, 60, 62, 64]
	# Map the sequel's displayed attack onto the host game's Q8 weapon damage curve.
	var attack_scale: Array = [0, 10, 15, 20, 30, 50, 70, 100, 120, 140, 150, 170, 190, 240, 250, 255]
	var coefficients: Array = [12, 25, 38, 56, 84, 128, 192, 435, 655, 1024, 1280, 1536, 1792, 2048, 4096, 4608]
	var by_id: Dictionary = {}
	for item in items:
		if by_id.has(item.id):
			push_error("Duplicate loot item id: %d" % item.id)
			continue
		by_id[item.id] = item
	_groups = groups
	_officer_groups = officer_groups
	_items = items
	_by_id = by_id
	_slot_limits = slot_limits
	_attack_scale = attack_scale
	_coefficients = coefficients


static func groups() -> Array:
	build()
	return _groups


static func officer_groups() -> Array:
	build()
	return _officer_groups


static func items() -> Array:
	build()
	return _items


static func by_id() -> Dictionary:
	build()
	return _by_id


static func is_extended(id: int) -> bool:
	return id >= BASE_ID and by_id().has(id)


static func inventory_id(raw: int) -> int:
	return raw if raw >= BASE_ID else raw & 0x7F


static func is_healing_stone(id: int) -> bool:
	return id == SILVER_STONE or id == GOLD_STONE


static func is_book(id: int) -> bool:
	return id >= FIRE_BOOK and id <= STRATEGY_BOOK


static func _item(source: int, name: String, kind: String, power: int, price: int):
	var weapon: bool = kind == "sword" or kind == "blade" or kind == "axe" or kind == "spear" or kind == "bow"
	var item = RomDataScript.RomItem.new()
	item.id = BASE_ID + source
	item.name = name
	item.kind = kind
	item.price = price
	item.display_price = price
	item.attack = power if weapon else 0
	item.defense = 0 if weapon else power
	item.offset = -1
	item.original_offset = -1
	item.two_attacks = kind == "bow" or source == 0x3B or source == 0x3D
	return item


static func equipment_group(id: int) -> int:
	if not by_id().has(id):
		return -1
	var item = by_id()[id]
	match item.kind:
		"armor":
			return 1
		"helmet":
			return 2
		"shield":
			return 3
		"accessory":
			return 4
		"consumable":
			return -1
		_:
			return 0


static func native_id(source: int) -> int:
	match source:
		0:
			return 0
		0x54, 0x55, 0x56, 0x57:
			return 0x31 + source - 0x54
		0x58:
			return 0x35
		0x5D:
			return SupplementalItemsScript.CAMPING_TENT
		0x5E:
			return 0x2B
		0x62:
			return 0x30
		_:
			return BASE_ID + source


static func roll(officer_id: int, gate: int, pick: int) -> int:
	build()
	if officer_id < 0 or officer_id >= _officer_groups.size() \
			or gate < 0 or gate >= DROP_THRESHOLD or pick < 0 or pick >= 64:
		return 0
	var slot := 0
	while pick >= _slot_limits[slot]:
		slot += 1
	return native_id(_groups[_officer_groups[officer_id]][slot])


static func weapon_pose(kind: String) -> int:
	match kind:
		"axe":
			return 3
		"spear":
			return 4
		"bow":
			return 8
		"blade":
			return 9
		_:
			return 7


static func damage_coefficient(power: int) -> int:
	build()
	for i in range(1, _attack_scale.size()):
		if power <= _attack_scale[i]:
			return _coefficients[i - 1] + (_coefficients[i] - _coefficients[i - 1]) \
				* (power - _attack_scale[i - 1]) / (_attack_scale[i] - _attack_scale[i - 1])
	return _coefficients[_coefficients.size() - 1]
