## TSTD2 v1.0.5 计策音规则：施放音挂在技能上、受击音挂在动画上；水一(6/7)延迟半秒。
##
##   取名用 SequelTacticCue.keys()[cue]（值密集 0..8，声明序=数值序）。
##   Smoke=0x72、Revival=0x74、IsWood）、BattleTacticEffects（ApproachTicks=8）。

class_name SequelTacticAudio
extends RefCounted

enum SequelTacticCue {
	NONE = 0,
	SKILL = 1,
	FIRE = 2,
	WATER = 3,
	STONE = 4,
	HEAL = 5,
	RESURRECT = 6,
	ATTACK_PLAYER = 7,
	SUO_DI = 8,
}

# The supplied TSTD2 v1.0.5 stores the cast sound on the skill and the target
# sound on its animation. Water1 delays its PlaySE event by half a second.
static func cast(id: int) -> int:
	if id <= 0 or is_healing(id) or id == SanguowaiTactics.REVIVAL:
		return SequelTacticCue.NONE
	return SequelTacticCue.SKILL


static func target(id: int) -> int:
	if id >= 1 and id <= 5:
		return SequelTacticCue.FIRE
	if id >= 6 and id <= 10:
		return SequelTacticCue.WATER
	if is_healing(id):
		return SequelTacticCue.HEAL
	if SanguowaiTactics.is_wood(id - SanguowaiTactics.ID_OFFSET):
		return SequelTacticCue.STONE
	if id == SanguowaiTactics.ID_OFFSET + 0x2F:
		return SequelTacticCue.ATTACK_PLAYER
	return SequelTacticCue.RESURRECT if id == SanguowaiTactics.REVIVAL else SequelTacticCue.NONE


static func target_frame(id: int) -> int:
	return BattleTacticEffects.APPROACH_TICKS + (30 if id == 6 or id == 7 else 0)


static func field(id: int) -> int:
	if id == 0x1D:
		return SequelTacticCue.SUO_DI
	if is_healing(id) or id == SanguowaiTactics.REVIVAL or id == SanguowaiTactics.SMOKE \
			or id == SanguowaiTactics.DETOX:
		return SequelTacticCue.HEAL
	return SequelTacticCue.NONE


static func is_healing(id: int) -> bool:
	return id >= 0x0B and id <= 0x0F
