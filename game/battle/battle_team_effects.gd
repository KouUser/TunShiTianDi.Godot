class_name BattleTeamEffects
extends RefCounted

## 单方临时状态。解除异常与驱散增益的范围不同。
var guard: bool = false
var fire_protection: bool = false
var water_protection: bool = false
var infiltrate: bool = false
var physical_immunity: int = 0
var tactic_immunity: int = 0
var reduced_tactic_damage: bool = false
var feigned_retreat: bool = false
var smoke_shield: bool = false
var haste: Array = []
var double_strike: Array = []
var ambush: Array = []
var defectors: Array = []
var bound_officers: Array = []
var taunted_officers: Array = []
var tactic_reflections: Array = []

# 结算整轮后才播放战报。清除时记下实际存在的状态，同一计影响多人只列一次。
func cleanse(army: Array) -> PackedStringArray:
	var removed := PackedStringArray()
	if tactic_immunity > 0:
		removed.append("封策")
	if reduced_tactic_damage:
		removed.append("减策")
	if feigned_retreat:
		removed.append("伪退")
	if not defectors.is_empty():
		removed.append("叛离")
	if not bound_officers.is_empty():
		removed.append("缚杀")
	if not taunted_officers.is_empty():
		removed.append("嘲骂")
	tactic_immunity = 0
	reduced_tactic_damage = false
	feigned_retreat = false
	defectors.clear()
	bound_officers.clear()
	taunted_officers.clear()
	for unit in army:
		if unit.suspicion_turns > 0 and not removed.has("疑心"):
			removed.append("疑心")
		if unit.confusion_turns > 0 and not removed.has("离间"):
			removed.append("离间")
		unit.suspicion_turns = 0
		unit.confusion_turns = 0
	return removed

func buff_names() -> PackedStringArray:
	var names := PackedStringArray()
	if guard:
		names.append("击柔")
	if fire_protection:
		names.append("防火")
	if water_protection:
		names.append("防水")
	if infiltrate:
		names.append("城内")
	if physical_immunity > 0:
		names.append("免击")
	if smoke_shield:
		names.append("烟盾")
	if not haste.is_empty():
		names.append("加速")
	if not double_strike.is_empty():
		names.append("倍击")
	if not ambush.is_empty():
		names.append("伏兵")
	if not tactic_reflections.is_empty():
		names.append("策返")
	return names

func has_buffs() -> bool:
	return not buff_names().is_empty()

func clear_buffs() -> void:
	guard = false
	fire_protection = false
	water_protection = false
	infiltrate = false
	physical_immunity = 0
	smoke_shield = false
	haste.clear()
	double_strike.clear()
	ambush.clear()
	tactic_reflections.clear()
