class_name OfficerStatus
extends RefCounted

## 名单来自同一份资源，运行时只读。
const POLICY: RosterPolicy = preload("res://assets/data/roster_policy.tres")

enum Id {
	YUAN_SHU = 0x1B,
	XU_SHU = 0xD6,
	ZHUGE_LIANG = 0xD5,
	MA_CHAO = 0xB0,
	MA_DAI = 0xB1,
	LU_BU_AMBUSH = 0xB7,
	PANG_TONG = 0x9D,
	CAO_PI = 0x71,
	LU_BU_NANYANG = 0xC0,
	LU_BU = 0xBC,
	YUAN_SHANG = 0x27,
}

## 编码值沿用旧存档。驻守、可招降、只遇敌是三个不同状态。
const ABSENT := 0x00
const STATIONED := 0x80
const RECRUITABLE := 0x90
const ENCOUNTER_ONLY := 0x98
const ALLIED := 0xC0
const FALLEN_RESERVE := 0xE0
const _BASE := 0x630000
const _OFFICER_MASK := 0xFFFF00
const _FIELD_ENCOUNTER_BIT := 0x10
const _NANYANG_BETRAYAL := 0x48
const _JIZHOU_SIEGE := 0x1A


static func key(id: int, status: int) -> int:
	return _BASE + (id << 8) + status


## 同一武将只能有一个显式状态。保留其他旗标的原有次序。
static func clear_previous(flags: Array, incoming: int) -> void:
	if incoming < _BASE or incoming >= _BASE + 0x10000:
		return
	var prefix := incoming & _OFFICER_MASK
	for i in range(flags.size() - 1, -1, -1):
		if flags[i] >= prefix and flags[i] <= prefix + 255:
			flags.remove_at(i)


static func initial(source) -> int:
	return ENCOUNTER_ONLY if source != null and source.initial_encounter != 0 else STATIONED


static func resolve(context, id: int, source) -> int:
	if context.has_character(id):
		return ALLIED
	var prefix := key(id, ABSENT)
	if context is GameState:
		for entry in context.flags:
			if entry >= prefix and entry <= prefix + 255:
				return entry & 255
	else:
		# 剧情预演只暴露单个旗标的查询接口。
		for value in 256:
			if context.flag(prefix + value):
				return value
	if context.flag(CampaignContracts.CampaignFlags.general_available(id)):
		return RECRUITABLE
	return initial(source)


static func can_encounter(status: int) -> bool:
	return (status & _FIELD_ENCOUNTER_BIT) != 0


static func is_lu_bu(id: int) -> bool:
	return POLICY.lu_bu_identities.has(id)


## 入队与寄存优先于旧档中残留的野战标记。吕布的多个敌方身份共用我方归属。
static func encounter(state: GameState, id: int, database: RomDatabase) -> int:
	if state.owns_character(id) or (is_lu_bu(id) and state.owns_character(Id.LU_BU)):
		return ABSENT
	return resolve(state, id, database.character(id))


## 南阳的叛变战开场先让友方吕布离队，因此允许特定的敌方身份出场。
static func can_field_lu_bu(state: GameState, db: RomDatabase, battle_id: int, id: int) -> bool:
	if battle_id == _NANYANG_BETRAYAL and id == Id.LU_BU_NANYANG and state.owns_character(Id.LU_BU):
		return true
	var status := encounter(state, id, db)
	return status > ABSENT and status <= ENCOUNTER_ONLY


## 普通士兵不检查武将归属，冀州需排除已被处决的袁术。
static func can_defend(state: GameState, db: RomDatabase, battle_id: int, id: int) -> bool:
	if id <= 4:
		return id != 0
	if state.owns_character(id):
		return false
	if battle_id == _JIZHOU_SIEGE and id == Id.YUAN_SHU \
			and state.flag(CampaignContracts.CampaignFlags.YUAN_SHU_EXECUTED):
		return false
	return not is_lu_bu(id) or can_field_lu_bu(state, db, battle_id, id)
