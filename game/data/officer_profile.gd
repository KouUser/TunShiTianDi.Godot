class_name OfficerProfile
extends Resource

## 静态人物资料。队伍兵力、背包和阵亡状态只属于存档中的成员。
## 编号用于关联剧情、存档和图鉴，不随显示名或排列顺序变化。
@export_storage var id: int = 0
@export var name: String = ""

@export_group("基础能力")
@export var strength: int = 0
@export var intelligence: int = 0
@export var agility: int = 0
@export var chapter: int = 0

@export_group("地图形象")
@export var sprite_id: int = 0
@export var palette: int = 0

@export_group("战斗配置")
@export var weapon_id: int = 0
@export var defense_index: int = 0
@export var enemy_soldier_code: int = 0
@export var ally_soldier_code: int = 0
@export var tactic_profile: int = 0
@export var attack: int = 0
@export var defense: int = 0

@export_group("头像与身份")
@export var portrait_index: int = 0
@export var portrait_slices: Array[int] = []
@export var has_portrait: bool = false
@export var npc_template: bool = false

@export_group("野战与招降")
## 初始可在野外出现。此项不等同于可招降。
@export_range(0, 1) var initial_encounter: int = 0
## 固定战胜利后是否允许随机招降。剧情解锁另由事件控制。
@export_range(0, 1) var recruit_enabled: int = 0

## 仅供资料核对，加载时从原始记录关联，不复制到编辑资源。
var original_name: String = ""
var offset: int = 0
var raw: Array[int] = []
