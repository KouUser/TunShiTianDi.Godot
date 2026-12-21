class_name NostalgicOfficer
extends RefCounted

const ADVISER_INTELLIGENCE: int = 160
## The reference only defines ally lessons for its own playable cast. For a
## campaign recruit without an ally list, use the closest lower intellect
## band of a reference adviser. Individual lists keep their special tactics.
const ADVISER_TEMPLATES: Array = [0xA2, 0xAC, 0xA5, 0xA8, 0x52, 0x9F, 0xD4, 0x9B, 0xD5]
const ADVISER_BANDS: Array = [160, 175, 185, 195, 205, 235, 240, 245, 255]

static var _profiles: Array = []
static var _learnsets: Array = []
static var _troop_curves: Array = []
static var _party_scales: Dictionary[int, float] = {}

const FC1_FASTEST_GROWTH := 0x94 # 张飞、张苞

var has_reference: bool = false
var strength: int = 0
var intelligence: int = 0
var speed: int = 0
var style_name: String = ""
var weapons: int = 0
var terrain: int = 0
var enemy_level: int = 0
var learnset: int = 0
var curve: int = 0


func _init(reference: bool, strength: int, intelligence: int, speed: int, style_name: String,
		weapons: int, terrain: int, learnset_: int, curve_: int, enemy_level: int) -> void:
	has_reference = reference
	self.strength = strength
	self.intelligence = intelligence
	self.speed = speed
	self.style_name = style_name
	self.weapons = weapons
	self.terrain = terrain
	learnset = learnset_
	curve = curve_
	self.enemy_level = enemy_level


static func _make(reference: bool, strength: int, intelligence: int, speed: int, style_name: String,
		weapons: int, terrain: int, learnset_: int, curve_: int, enemy_level: int):
	return new(reference, strength, intelligence, speed, style_name, weapons, terrain, learnset_, curve_, enemy_level)


## 惰性构建大表（幂等）。
static func build() -> void:
	if not _profiles.is_empty():
		return
	var learnsets: Array = [
	[],
	[1, 2, 3, 4, 6, 7, 8, 9, 11, 12, 13, 14, 16, 17, 18, 21, 22, 23, 24, 25, 26, 27, 28, 31, 36, 37, 41, 42, 43, 49, 50, 51],
	[1, 2, 3, 4, 6, 7, 8, 9, 11, 12, 13, 14, 16, 17, 18, 21, 22, 23, 24, 25, 26, 28, 31, 36, 37, 41, 42, 43, 49, 50, 51],
	[1, 2, 3, 4, 6, 7, 8, 11, 12, 13, 16, 17, 18, 21, 22, 23, 24, 25, 26, 36, 42, 43, 49, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 31, 32, 35, 36, 37, 38, 39, 41, 42, 43, 47, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 32, 34, 35, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 34, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 30, 31, 32, 34, 35, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 6, 7, 8, 11, 12, 13, 16, 17, 18, 21, 22, 23, 24, 25, 26, 36, 42, 43, 49, 51],
	[1, 2, 3, 4, 6, 7, 8, 9, 11, 12, 13, 14, 16, 17, 18, 19, 21, 22, 23, 24, 25, 26, 27, 28, 31, 36, 37, 39, 41, 42, 43, 46, 47, 49, 50, 51],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 31, 34, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 6, 7, 8, 9, 11, 12, 13, 14, 16, 17, 18, 19, 21, 22, 23, 24, 25, 26, 27, 28, 31, 36, 37, 39, 41, 42, 43, 47, 49, 50, 51],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 34, 35, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 33, 34, 36, 37, 38, 39, 41, 42, 43, 46, 47, 48, 49, 50, 51, 52],
	[1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 16, 17, 18, 19, 21, 22, 23, 24, 25, 26, 27, 28, 31, 36, 37, 39, 41, 42, 43, 47, 49, 50, 51],
	]
	var troop_curves: Array = [
	[140, 40, 50, 65, 85, 125, 130, 140, 150, 100, 80],
	[180, 45, 60, 76, 94, 110, 128, 140, 110, 90, 80],
	[160, 40, 62, 86, 110, 124, 148, 120, 100, 80, 64],
	[170, 60, 72, 84, 96, 108, 120, 132, 110, 80, 70],
	[200, 42, 52, 75, 97, 132, 142, 156, 122, 100, 60],
	[160, 37, 55, 70, 95, 115, 136, 155, 123, 95, 65],
	[200, 55, 68, 80, 116, 98, 124, 105, 90, 120, 85],
	[165, 64, 72, 80, 92, 105, 116, 125, 130, 105, 90],
	[140, 35, 46, 68, 90, 116, 136, 154, 120, 100, 90],
	[250, 60, 72, 84, 96, 108, 120, 132, 110, 80, 70],
	[190, 62, 84, 86, 92, 115, 135, 142, 100, 90, 75],
	[185, 35, 47, 78, 112, 136, 142, 136, 112, 86, 66],
	[180, 52, 61, 82, 100, 125, 155, 138, 115, 85, 72],
	[175, 40, 55, 70, 92, 132, 156, 116, 100, 97, 92],
	]
	# 首项为 true 时，RomDatabase 用本表的武力、智力、速度覆盖 ROM 原值。
	# 没有专属学技表的武将，智力达到军师门槛时用 -1 按智力选表，未达到用 0。
	# 第七列是单项地形专长，0 无、2 平、4 山、6 林、8 水。周仓的剧情和入队档案共用林战专长。
	var rows: Array = []
	rows.resize(256)
	rows[0x08] = _make(false, 140, 20, 91, "", 0, 0, 0, 2, 7) # 周超
	rows[0x09] = _make(false, 110, 40, 55, "", 0, 0, 0, 2, 7) # 王贵
	rows[0x0A] = _make(false, 80, 100, 44, "", 0, 0, 0, 0, 1) # 宋仁
	rows[0x0B] = _make(false, 60, 40, 30, "", 0, 0, 0, 0, 1) # 宋勇
	rows[0x0C] = _make(true, 93, 185, 90, "", 0, 0, -1, 7, 7) # 张角
	rows[0x0D] = _make(false, 68, 144, 40, "", 0, 0, 0, 0, 6) # 张宝
	rows[0x0E] = _make(false, 102, 34, 78, "", 0, 0, 0, 2, 5) # 张梁
	rows[0x0F] = _make(false, 76, 34, 90, "", 0, 0, 0, 2, 2) # 马元义
	rows[0x10] = _make(false, 85, 68, 50, "", 0, 0, 0, 2, 3) # 程远志
	rows[0x11] = _make(true, 135, 145, 105, "", 1, 0, 0, 2, 8) # 李肃
	rows[0x12] = _make(true, 165, 100, 105, "", 1, 2, 0, 2, 12) # 郭汜
	rows[0x13] = _make(true, 155, 120, 100, "稚然", 1, 2, 0, 7, 12) # 李傕
	rows[0x14] = _make(true, 205, 70, 140, "", 0, 0, 0, 2, 13) # 华雄
	rows[0x15] = _make(false, 153, 36, 110, "", 0, 0, 0, 2, 12) # 樊稠
	rows[0x16] = _make(false, 90, 45, 60, "文才", 0, 0, 0, 2, 8) # 胡轸
	rows[0x17] = _make(false, 18, 200, 100, "文优", 0, 0, -1, 9, 10) # 李儒
	rows[0x18] = _make(true, 117, 205, 100, "伯喈", 0, 0, -1, 9, 11) # 蔡邕
	rows[0x19] = _make(true, 145, 160, 105, "", 1, 0, -1, 0, 10) # 张济
	rows[0x1A] = _make(true, 75, 245, 145, "文和", 0, 0, -1, 9, 12) # 贾诩
	rows[0x1B] = _make(true, 190, 150, 115, "公路", 1, 2, 0, 10, 19) # 袁术
	rows[0x1C] = _make(true, 120, 35, 85, "", 1, 0, 0, 2, 17) # 张勋
	rows[0x1D] = _make(true, 195, 100, 125, "", 1, 2, 0, 2, 16) # 纪灵
	rows[0x1E] = _make(true, 175, 80, 80, "", 1, 0, 0, 2, 16) # 雷薄
	rows[0x1F] = _make(false, 85, 47, 63, "", 0, 0, 0, 2, 15) # 陈纪
	rows[0x20] = _make(true, 175, 55, 100, "", 2, 0, 0, 2, 16) # 梁兴
	rows[0x21] = _make(true, 140, 65, 75, "", 1, 2, 0, 2, 15) # 李丰
	rows[0x22] = _make(true, 85, 45, 45, "", 1, 0, 0, 2, 15) # 梁纲
	rows[0x23] = _make(true, 160, 60, 55, "", 1, 0, 0, 2, 14) # 陈兰
	rows[0x24] = _make(false, 114, 38, 96, "", 0, 0, 0, 2, 16) # 韩暹
	rows[0x25] = _make(true, 60, 165, 60, "", 1, 0, -1, 0, 16) # 袁胤
	rows[0x26] = _make(true, 170, 185, 161, "本初", 0, 0, -1, 3, 25) # 袁绍
	rows[0x27] = _make(false, 170, 140, 153, "显甫", 0, 0, 0, 10, 25) # 袁尚
	rows[0x28] = _make(false, 160, 130, 136, "显思", 0, 0, 0, 10, 24) # 袁谭
	rows[0x29] = _make(false, 140, 120, 112, "显弈", 0, 0, 0, 10, 24) # 袁熙
	rows[0x2A] = _make(true, 125, 100, 85, "", 4, 0, 0, 2, 20) # 马延
	rows[0x2B] = _make(false, 100, 90, 80, "", 0, 0, 0, 2, 20) # 张闿
	rows[0x2C] = _make(true, 245, 70, 136, "", 4, 4, 0, 12, 23) # 颜良
	rows[0x2D] = _make(true, 245, 65, 130, "", 4, 2, 0, 12, 23) # 文丑
	rows[0x2E] = _make(true, 75, 195, 100, "正南", 0, 0, -1, 0, 22) # 审配
	rows[0x2F] = _make(true, 236, 195, 165, "儁乂", 4, 4, -1, 4, 23) # 张郃
	rows[0x30] = _make(true, 60, 225, 120, "公与", 0, 0, -1, 6, 23) # 沮授
	rows[0x31] = _make(true, 80, 220, 105, "元皓", 1, 0, -1, 9, 22) # 田丰
	rows[0x32] = _make(true, 100, 210, 115, "子远", 1, 0, -1, 9, 22) # 许攸
	rows[0x33] = _make(true, 95, 165, 95, "公则", 1, 2, -1, 3, 23) # 郭图
	rows[0x34] = _make(false, 20, 170, 70, "孔璋", 0, 0, -1, 6, 22) # 陈琳
	rows[0x35] = _make(true, 130, 95, 30, "", 1, 0, 0, 2, 29) # 刘度
	rows[0x36] = _make(false, 126, 126, 140, "", 0, 0, 0, 10, 27) # 刘贤
	rows[0x37] = _make(true, 190, 180, 130, "正方", 16, 0, -1, 10, 35) # 李严
	rows[0x38] = _make(false, 80, 30, 40, "", 0, 0, 0, 2, 3) # 韩忠
	rows[0x39] = _make(true, 85, 205, 115, "元龙", 1, 0, 1, 0, 1) # 陈登
	rows[0x3A] = _make(true, 50, 235, 95, "德操", 1, 0, 1, 0, 1) # 水镜先生
	rows[0x3B] = _make(true, 85, 205, 115, "元龙", 1, 0, 1, 0, 1) # 陈登
	rows[0x3C] = _make(true, 73, 170, 90, "子仲", 0, 0, -1, 0, 1) # 糜竺
	rows[0x3D] = _make(true, 73, 170, 90, "子仲", 0, 0, -1, 0, 1) # 糜竺
	rows[0x3E] = _make(true, 95, 105, 55, "元机", 1, 0, 0, 7, 27) # 金旋
	rows[0x3F] = _make(true, 85, 120, 45, "", 1, 0, 0, 0, 26) # 巩志
	rows[0x40] = _make(true, 85, 50, 80, "", 1, 0, 0, 2, 28) # 韩玄
	rows[0x41] = _make(true, 242, 182, 172, "汉升", 16, 4, 2, 1, 27) # 黄忠
	rows[0x42] = _make(true, 242, 155, 160, "文长", 8, 4, 0, 2, 27) # 魏延
	rows[0x43] = _make(true, 175, 120, 85, "", 1, 8, 0, 4, 26) # 杨龄
	rows[0x44] = _make(true, 150, 45, 125, "", 1, 0, 0, 2, 26) # 陈应
	rows[0x45] = _make(false, 110, 110, 115, "", 0, 0, 0, 7, 36) # 刘贵
	rows[0x46] = _make(false, 110, 110, 115, "", 0, 0, 0, 7, 36) # 刘贵
	rows[0x47] = _make(true, 115, 160, 80, "季玉", 1, 2, -1, 7, 38) # 刘璋
	rows[0x48] = _make(true, 180, 155, 185, "子度", 1, 4, 0, 3, 37) # 孟达
	rows[0x49] = _make(true, 220, 180, 155, "", 1, 6, -1, 1, 36) # 张任
	rows[0x4A] = _make(true, 140, 105, 100, "", 1, 4, 0, 2, 36) # 刘循
	rows[0x4B] = _make(true, 175, 105, 115, "", 1, 4, 0, 5, 35) # 杨怀
	rows[0x4C] = _make(true, 175, 140, 75, "子远", 4, 4, 0, 4, 37) # 吴懿
	rows[0x4D] = _make(true, 195, 105, 110, "", 4, 4, 0, 5, 35) # 吴兰
	rows[0x4E] = _make(true, 205, 95, 95, "", 4, 2, 0, 3, 36) # 雷铜
	rows[0x4F] = _make(true, 200, 160, 135, "", 4, 6, 3, 1, 36) # 严颜
	rows[0x50] = _make(true, 75, 210, 130, "子初", 1, 4, -1, 10, 34) # 刘巴
	rows[0x51] = _make(false, 44, 198, 180, "子乔", 0, 0, -1, 6, 36) # 张松
	rows[0x52] = _make(true, 110, 235, 185, "孝直", 1, 0, 4, 6, 35) # 法正
	rows[0x53] = _make(true, 80, 205, 125, "公衡", 1, 0, -1, 6, 34) # 黄权
	rows[0x54] = _make(true, 45, 170, 90, "", 1, 0, -1, 6, 35) # 王累
	rows[0x55] = _make(true, 240, 175, 195, "伯符", 0, 0, -1, 0, 39) # 孙策
	rows[0x56] = _make(true, 240, 175, 195, "伯符", 0, 0, -1, 0, 39) # 孙策
	rows[0x57] = _make(true, 228, 225, 228, "仲谋", 0, 0, -1, 10, 45) # 孙权
	rows[0x58] = _make(false, 210, 180, 168, "仲异", 0, 0, -1, 1, 44) # 孙瑜
	rows[0x59] = _make(false, 215, 115, 195, "叔武", 0, 0, 0, 10, 45) # 孙桓
	rows[0x5A] = _make(false, 172, 46, 165, "叔弼", 0, 0, 0, 12, 45) # 孙翊
	rows[0x5B] = _make(true, 210, 150, 143, "君理", 0, 0, 0, 12, 43) # 朱治
	rows[0x5C] = _make(true, 230, 140, 131, "幼平", 1, 8, 0, 5, 43) # 周泰
	rows[0x5D] = _make(true, 244, 135, 183, "子义", 4, 2, 0, 10, 45) # 太史慈
	rows[0x5E] = _make(true, 226, 175, 132, "公覆", 1, 8, -1, 10, 42) # 黄盖
	rows[0x5F] = _make(false, 185, 90, 161, "文珪", 0, 0, 0, 5, 39) # 潘璋
	rows[0x60] = _make(true, 215, 130, 180, "公绩", 0, 0, 0, 10, 40) # 凌统
	rows[0x61] = _make(false, 182, 115, 172, "公弈", 0, 0, 0, 3, 39) # 蒋钦
	rows[0x62] = _make(true, 195, 115, 154, "子烈", 0, 0, 0, 10, 39) # 陈武
	rows[0x63] = _make(false, 124, 192, 88, "子山", 0, 0, -1, 9, 41) # 步骘
	rows[0x64] = _make(true, 205, 130, 135, "义公", 0, 6, 0, 10, 40) # 韩当
	rows[0x65] = _make(true, 118, 242, 166, "子敬", 1, 0, 5, 8, 40) # 鲁肃
	rows[0x66] = _make(true, 201, 250, 164, "公瑾", 1, 8, 6, 7, 40) # 周瑜
	rows[0x67] = _make(true, 50, 235, 75, "子布", 1, 8, -1, 9, 42) # 张昭
	rows[0x68] = _make(true, 75, 230, 85, "子纲", 1, 0, -1, 9, 43) # 张纮
	rows[0x69] = _make(true, 175, 240, 180, "伯言", 0, 6, -1, 13, 43) # 陆逊
	rows[0x6A] = _make(true, 205, 210, 168, "德谋", 0, 0, -1, 6, 42) # 程普
	rows[0x6B] = _make(true, 69, 180, 110, "敬文", 0, 0, -1, 0, 42) # 薛综
	rows[0x6C] = _make(true, 85, 199, 143, "德润", 0, 0, -1, 10, 39) # 阚泽
	rows[0x6D] = _make(true, 69, 205, 176, "仲翔", 0, 0, -1, 6, 39) # 虞翻
	rows[0x6E] = _make(true, 69, 175, 80, "曼才", 0, 0, -1, 0, 43) # 严畯
	rows[0x6F] = _make(true, 57, 180, 80, "公纪", 0, 0, -1, 0, 43) # 陆绩
	rows[0x70] = _make(true, 224, 242, 180, "孟德", 1, 2, -1, 13, 50) # 曹操
	rows[0x71] = _make(true, 170, 190, 195, "子桓", 4, 0, -1, 3, 49) # 曹丕
	rows[0x72] = _make(true, 223, 175, 135, "子孝", 1, 4, -1, 5, 47) # 曹仁
	rows[0x73] = _make(true, 200, 110, 140, "子廉", 1, 0, 0, 5, 46) # 曹洪
	rows[0x74] = _make(true, 150, 145, 115, "子脩", 1, 0, 0, 10, 48) # 曹昂
	rows[0x75] = _make(true, 185, 135, 175, "子和", 8, 0, 0, 2, 47) # 曹纯
	rows[0x76] = _make(true, 185, 170, 110, "文烈", 4, 0, -1, 1, 48) # 曹休
	rows[0x77] = _make(true, 185, 185, 125, "子丹", 1, 0, -1, 10, 46) # 曹真
	rows[0x78] = _make(true, 250, 65, 155, "仲康", 4, 2, 0, 4, 49) # 许褚
	rows[0x79] = _make(true, 250, 82, 160, "", 4, 4, 0, 2, 49) # 典韦
	rows[0x7A] = _make(true, 243, 158, 152, "元让", 4, 2, 0, 4, 47) # 夏侯惇
	rows[0x7B] = _make(true, 233, 158, 205, "妙才", 4, 2, 0, 1, 46) # 夏侯渊
	rows[0x7C] = _make(true, 215, 125, 170, "文谦", 1, 0, 0, 2, 50) # 乐进
	rows[0x7D] = _make(true, 165, 185, 125, "曼成", 1, 6, -1, 2, 49) # 李典
	rows[0x7E] = _make(true, 190, 175, 120, "文则", 1, 0, -1, 7, 51) # 于禁
	rows[0x7F] = _make(true, 90, 220, 120, "子扬", 1, 0, -1, 0, 48) # 刘晔
	rows[0x80] = _make(true, 215, 80, 105, "", 4, 4, 0, 3, 49) # 牛金
	rows[0x81] = _make(true, 170, 105, 90, "", 1, 0, 0, 2, 50) # 魏续
	rows[0x82] = _make(true, 175, 110, 75, "", 1, 4, 0, 4, 48) # 侯成
	rows[0x83] = _make(true, 244, 214, 190, "文远", 2, 0, -1, 13, 47) # 张辽
	rows[0x84] = _make(true, 100, 80, 70, "子林", 1, 0, 0, 2, 48) # 夏侯楙
	rows[0x85] = _make(true, 170, 135, 110, "", 1, 4, 0, 10, 48) # 夏侯德
	rows[0x86] = _make(true, 175, 140, 100, "伯仁", 1, 2, 0, 10, 48) # 夏侯尚
	rows[0x87] = _make(false, 216, 48, 225, "", 0, 0, 0, 12, 49) # 王双
	rows[0x88] = _make(true, 215, 253, 222, "仲达", 1, 0, -1, 10, 52) # 司马懿
	rows[0x89] = _make(true, 75, 225, 65, "仲德", 1, 0, -1, 9, 50) # 程昱
	rows[0x8A] = _make(true, 40, 185, 105, "仲宣", 1, 0, -1, 9, 50) # 王粲
	rows[0x8B] = _make(true, 130, 180, 100, "孝先", 4, 0, -1, 2, 50) # 毛玠
	rows[0x8C] = _make(true, 150, 90, 100, "", 16, 0, 0, 2, 47) # 宋宪
	rows[0x8D] = _make(true, 120, 230, 155, "子上", 1, 0, -1, 6, 51) # 司马昭
	rows[0x8E] = _make(true, 100, 240, 175, "子元", 4, 0, -1, 8, 50) # 司马师
	rows[0x8F] = _make(false, 136, 180, 150, "子翼", 0, 0, -1, 6, 49) # 蒋干
	rows[0x90] = _make(true, 120, 230, 105, "长文", 1, 0, -1, 9, 50) # 陈群
	rows[0x91] = _make(true, 75, 225, 80, "德祖", 1, 0, -1, 9, 49) # 杨修
	rows[0x92] = _make(false, 168, 84, 168, "公山", 0, 0, 0, 5, 50) # 刘岱
	rows[0x93] = _make(true, 40, 190, 85, "景兴", 1, 0, -1, 0, 47) # 王朗
	rows[0x94] = _make(true, 50, 195, 95, "季弼", 1, 4, -1, 9, 46) # 陈矫
	rows[0x95] = _make(true, 40, 205, 95, "子建", 16, 0, -1, 9, 47) # 曹植
	rows[0x96] = _make(true, 235, 150, 175, "子文", 4, 2, 0, 10, 49) # 曹彰
	rows[0x97] = _make(true, 84, 250, 130, "奉孝", 1, 0, -1, 9, 47) # 郭嘉
	rows[0x98] = _make(true, 200, 80, 125, "元福", 8, 6, 0, 2, 20) # 周仓
	rows[0x99] = _make(true, 200, 80, 125, "元福", 8, 6, 0, 2, 20) # 周仓
	rows[0x9A] = _make(true, 85, 251, 151, "士元", 1, 4, 7, 8, 31) # 庞统
	rows[0x9B] = _make(true, 85, 251, 151, "士元", 1, 4, 7, 8, 31) # 庞统
	rows[0x9C] = _make(true, 85, 251, 151, "士元", 1, 4, 7, 8, 31) # 庞统
	rows[0x9D] = _make(true, 85, 251, 151, "士元", 1, 4, 7, 8, 31) # 庞统
	rows[0x9E] = _make(true, 42, 175, 105, "公佑", 0, 0, -1, 0, 1) # 孙乾
	rows[0x9F] = _make(true, 45, 235, 90, "季常", 1, 0, 5, 9, 23) # 马良
	rows[0xA0] = _make(true, 170, 210, 110, "幼常", 1, 4, 4, 10, 30) # 马谡
	rows[0xA1] = _make(true, 225, 160, 145, "维之", 2, 0, 8, 9, 45) # 关索
	rows[0xA2] = _make(true, 225, 160, 145, "维之", 2, 0, 8, 9, 45) # 关索
	rows[0xA3] = _make(true, 225, 160, 145, "维之", 2, 0, 8, 9, 45) # 关索
	rows[0xA4] = _make(true, 225, 160, 145, "维之", 2, 0, 8, 9, 45) # 关索
	rows[0xA5] = _make(true, 40, 185, 45, "机伯", 1, 0, 9, 6, 26) # 伊籍
	rows[0xA6] = _make(true, 144, 203, 100, "玄德", 1, 0, 10, 9, 6) # 刘备
	rows[0xA7] = _make(true, 144, 203, 100, "玄德", 1, 0, 10, 9, 6) # 刘备
	rows[0xA8] = _make(true, 144, 203, 100, "玄德", 1, 0, 10, 9, 6) # 刘备
	rows[0xA9] = _make(true, 250, 186, 170, "云长", 2, 2, 11, 11, 1) # 关羽
	rows[0xAA] = _make(true, 255, 115, 136, "益德", 4, 4, 0, 12, 5) # 张飞
	rows[0xAB] = _make(true, 35, 75, 45, "公嗣", 0, 0, 0, 0, 1) # 刘禅
	rows[0xAC] = _make(true, 235, 175, 150, "安国", 1, 4, 11, 11, 1) # 关兴
	rows[0xAD] = _make(true, 225, 90, 145, "", 4, 0, 0, 12, 5) # 张苞
	rows[0xAE] = _make(true, 190, 140, 135, "", 1, 6, 0, 7, 12) # 刘封
	rows[0xAF] = _make(true, 210, 145, 145, "坦之", 2, 6, 0, 10, 12) # 关平
	rows[0xB0] = _make(true, 250, 148, 196, "孟起", 4, 2, 0, 10, 36) # 马超
	rows[0xB1] = _make(true, 230, 170, 135, "", 4, 2, 8, 4, 36) # 马岱
	rows[0xB2] = _make(true, 245, 124, 147, "令明", 4, 2, 0, 2, 46) # 庞德
	rows[0xB3] = _make(false, 99, 220, 79, "", 0, 0, -1, 9, 29) # 零陵路人
	rows[0xB4] = _make(true, 60, 30, 5, "", 1, 0, 0, 0, 43) # 海贼
	rows[0xB5] = _make(true, 255, 68, 180, "奉先", 1, 2, 0, 4, 38) # 吕布
	rows[0xB6] = _make(true, 255, 68, 180, "奉先", 1, 2, 0, 4, 38) # 吕布
	rows[0xB7] = _make(true, 255, 68, 180, "奉先", 1, 2, 0, 4, 38) # 吕布
	rows[0xB8] = _make(false, 80, 175, 40, "", 0, 0, -1, 0, 4) # 火虎
	rows[0xB9] = _make(false, 125, 40, 48, "", 0, 0, 0, 2, 5) # 杨谨
	rows[0xBA] = _make(false, 93, 34, 55, "", 0, 0, 0, 2, 1) # 邓茂
	rows[0xBB] = _make(true, 185, 135, 135, "仲颖", 0, 0, 0, 5, 13) # 董卓
	rows[0xBC] = _make(true, 255, 68, 180, "奉先", 1, 2, 0, 4, 13) # 吕布
	rows[0xBD] = _make(false, 72, 36, 60, "叔颖", 0, 0, 0, 2, 11) # 董旻
	rows[0xBE] = _make(true, 165, 185, 135, "", 0, 0, -1, 7, 9) # 徐荣
	rows[0xBF] = _make(true, 110, 185, 110, "子衡", 0, 0, -1, 0, 18) # 吕范
	rows[0xC0] = _make(true, 255, 68, 180, "奉先", 1, 2, 0, 4, 16) # 吕布
	rows[0xC1] = _make(true, 170, 55, 95, "", 1, 0, 0, 2, 21) # 吕旷
	rows[0xC2] = _make(true, 200, 120, 130, "", 1, 0, 0, 2, 20) # 高览
	rows[0xC3] = _make(true, 150, 55, 100, "", 1, 2, 0, 2, 20) # 吕翔
	rows[0xC4] = _make(true, 255, 68, 180, "奉先", 1, 2, 0, 4, 23) # 吕布
	rows[0xC5] = _make(true, 180, 35, 115, "", 8, 2, 0, 2, 28) # 邢道荣
	rows[0xC6] = _make(true, 150, 115, 125, "", 1, 4, 0, 10, 32) # 泠苞
	rows[0xC7] = _make(true, 130, 95, 90, "", 1, 2, 0, 2, 29) # 赵范
	rows[0xC8] = _make(true, 125, 90, 115, "", 4, 0, 0, 2, 26) # 鲍隆
	rows[0xC9] = _make(true, 165, 105, 110, "", 1, 0, 0, 2, 35) # 高沛
	rows[0xCA] = _make(true, 215, 160, 204, "文向", 0, 0, -1, 3, 43) # 徐盛
	rows[0xCB] = _make(true, 210, 184, 175, "承渊", 0, 0, -1, 9, 45) # 丁奉
	rows[0xCC] = _make(true, 208, 235, 155, "子明", 1, 8, -1, 7, 44) # 吕蒙
	rows[0xCD] = _make(true, 125, 215, 150, "子瑜", 0, 0, -1, 6, 40) # 诸葛瑾
	rows[0xCE] = _make(true, 127, 210, 110, "元叹", 0, 0, -1, 9, 39) # 顾雍
	rows[0xCF] = _make(true, 243, 152, 185, "兴霸", 8, 0, 0, 10, 40) # 甘宁
	rows[0xD0] = _make(true, 240, 170, 152, "公明", 8, 4, -1, 5, 48) # 徐晃
	rows[0xD1] = _make(true, 170, 145, 115, "子恪", 4, 0, 0, 2, 49) # 吕虔
	rows[0xD2] = _make(true, 105, 248, 130, "文若", 1, 0, -1, 9, 50) # 荀彧
	rows[0xD3] = _make(true, 90, 242, 135, "公达", 1, 0, -1, 9, 48) # 荀攸
	rows[0xD4] = _make(true, 225, 245, 250, "伯约", 1, 4, 12, 10, 46) # 姜维
	rows[0xD5] = _make(true, 95, 255, 178, "孔明", 1, 2, 13, 8, 1) # 诸葛亮
	rows[0xD6] = _make(false, 73, 220, 171, "元直", 0, 0, -1, 8, 16) # 徐庶
	rows[0xD7] = _make(true, 250, 210, 204, "子龙", 4, 2, 14, 13, 3) # 赵云
	rows[0xD8] = _make(true, 75, 135, 100, "", 1, 0, 0, 0, 33) # 邓贤
	_learnsets = learnsets
	_troop_curves = troop_curves
	_profiles = rows


static func get_entry(id: int):
	build()
	if id < 0 or id >= _profiles.size():
		return null
	return _profiles[id]


static func can_advise(officer) -> bool:
	return officer != null and officer.intelligence >= ADVISER_INTELLIGENCE


func lessons() -> Array:
	build()
	if learnset >= 0:
		return _learnsets[learnset]
	for i in range(ADVISER_BANDS.size() - 1, -1, -1):
		if intelligence >= ADVISER_BANDS[i]:
			return _learnsets[_profiles[ADVISER_TEMPLATES[i]].learnset]
	return []


## 我方保留个人成长曲线与起兵差异，敌方只查一代固定兵力码。
static func army_cap(source, level: int, enemy: bool = false) -> int:
	var profile = get_entry(source.id)
	var curve: int = profile.curve if profile != null else 0
	if enemy:
		var fixed := SoldierCount.enemy(source.enemy_soldier_code)
		# 一代只有剧情身份的曹操等没有出战兵数，供通关挑战独立取值。
		return fixed if fixed > 0 else troops_at_level(curve, level)
	var first := troops_at_level(curve, 1)
	var opening := 314 if source.id == 0xA8 else first
	if profile == null:
		opening = clampi(SoldierCount.decode(source.ally_soldier_code, 1), 1, 314)
	var lv := clampi(level, 1, Progression.MAXIMUM_LEVEL)
	return roundi((opening + troops_at_level(curve, lv) - first) * party_scale(lv))


## 个人曲线决定各将的兵力差距。吞一的成长线超过当前最高兵力后才扩军。
## 通关后继续用同一兵力码逐级计算，虎符在此基础上另算。
static func party_scale(level: int) -> float:
	var lv := clampi(level, 1, Progression.MAXIMUM_LEVEL)
	if _party_scales.has(lv):
		return _party_scales[lv]
	var peak := _base_peak(lv)
	var target := SoldierCount.decode(FC1_FASTEST_GROWTH, lv)
	var scale := maxf(1.0, float(target) / peak)
	_party_scales[lv] = scale
	return scale


static func _base_peak(level: int) -> int:
	var liu_bei: int = get_entry(0xA8).curve
	var peak := 314 + troops_at_level(liu_bei, level) - troops_at_level(liu_bei, 1)
	for curve in _troop_curves.size():
		peak = maxi(peak, troops_at_level(curve, level))
	return peak


static func troops_at_level(curve_id: int, level: int) -> int:
	build()
	var data: Array = _troop_curves[curve_id]
	level = max(1, min(99, level))
	var maximum: int = data[0] - data[1]
	for block in range(level / 10):
		maximum += 10 * data[block + 1]
	return maximum + level % 10 * data[level / 10 + 1]


## 旧档保留剩余兵力的比例，阵亡成员仍为零。
static func restore_party_caps(state, database) -> void:
	for officer in state.party:
		var source = database.character(officer.id)
		if source == null:
			continue
		var base := army_cap(source, state.level)
		var cap := BattleLoadout.troop_limit(base, officer.accessory)
		if officer.maximum_soldiers == cap:
			continue
		if officer.soldiers > 0:
			officer.soldiers = clampi(roundi(float(officer.soldiers) * cap / maxi(1, officer.maximum_soldiers)), 1, cap)
		officer.maximum_soldiers = base
