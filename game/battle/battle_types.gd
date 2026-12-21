#
#    class_name BattleTypes + 顶层 enum ×3 + inner class ×5（RomData 先例：
#    [Serializable] class → inner class extends RefCounted）。
#    外部引用形态：BattleTypes.BattleUnit / BattleTypes.BattleActionKind.Attack。
#    BattleActionKind Attack=0..Formation=6；BattleOutcome Ongoing=0..Escaped=3；
#    BattleInteractionStage SevenStarGift=0/SevenStarJoin=1。
#    （成员名保留 PascalCase；调用侧按属性访问，不加括号）。
#    StrikesTwice 三目优先级照抄：LootWeaponId==0 时看 WeaponIndex==8/12，
#    否则看 LootWeaponStrikesTwice。
#    静态工厂 Attack/Defend/Tactic/Item/Retreat/ChangeFormation 保留原名；
#    ChangeFormation 的 (int)formation 强转在 GDScript 为恒等（enum=int）。
#    readonly List → var Array（GDScript 无 readonly，消费侧只读约定）。
# 6. List<int> Inventory / int[] TacticIds → 无类型标注 Array：跨文件消费方
#    （battle_loadout.gd 的 duplicate()/赋值）传普通 Array，Array[int] 会在运行时
# 7. 字段初始值逐字节：Level=1；AttackDeclarationDialogueId/SourceDialogueId=-1；

extends RefCounted
class_name BattleTypes

enum BattleActionKind { ATTACK, DEFEND, TACTIC, ITEM, RETREAT, NOTICE, FORMATION }
enum BattleOutcome { ONGOING, VICTORY, DEFEAT, ESCAPED }
enum BattleInteractionStage { SEVEN_STAR_GIFT, SEVEN_STAR_JOIN }


class BattleInteraction extends RefCounted:
	var stage: int = 0  # BattleInteractionStage
	var actor_index: int = 0
	var target_index: int = 0
	var speaker_id: int = 0
	var dialogue_id: int = 0
	var prompt: String = ""


class BattleUnit extends OfficerInventory:
	var name: String = ""
	var level: int = 1
	var strength: int = 0
	var intelligence: int = 0
	var agility: int = 0
	var soldiers: int = 0
	# Source609C can retain80/C0 at current0. Only explicit imports or
	# a real zero-maximum revival set this narrow exception; old fixtures
	# continue to use Soldiers>0 by default. Completed damage clears it.
	var zero_soldier_alive: bool = false
	var max_soldiers: int = 0
	# 随我方实际兵力成长。左慈的镜像沿用同一比例，普通守军和野战敌人保持 1。
	var troop_scale := 1.0
	# WeaponIndex is the original $60C0 index (0 = unarmed, 1 = club).
	var weapon_index: int = 0
	var loot_weapon_id: int = 0
	var loot_weapon_strikes_twice: bool = false
	var is_veteran: bool = false
	var is_spirit := false
	var can_reappear_in_field: bool = false
	var attack: int = 0
	var defense: int = 0
	var armor_defense: int = 0
	var helmet_defense: int = 0
	var tactic_ids: Array = []
	var critical_streak: int = 0
	var defending: bool = false
	var suspicion_turns: int = 0
	var confusion_turns: int = 0
	var has_fled: bool = false

	var strikes_twice: bool:
		get:
			return (weapon_index == 8 or weapon_index == 12) if loot_weapon_id == 0 else loot_weapon_strikes_twice

	var is_alive: bool:
		get:
			return not has_fled and (soldiers > 0 or soldiers == 0 and zero_soldier_alive)


class BattleCommand extends RefCounted:
	const ALL_TARGETS: int = -1
	var kind: int = 0  # BattleActionKind
	var target_index: int = 0
	var data_id: int = 0

	func _init(kind_: int = 0, target_index_: int = 0, data_id_: int = 0) -> void:
		kind = kind_
		target_index = target_index_
		data_id = data_id_

	static func attack(target: int):
		return new(BattleTypes.BattleActionKind.ATTACK, target)

	static func defend():
		return new(BattleTypes.BattleActionKind.DEFEND)

	static func tactic(tactic: int, target: int):
		return new(BattleTypes.BattleActionKind.TACTIC, target, tactic)

	static func item(item: int, target: int):
		return new(BattleTypes.BattleActionKind.ITEM, target, item)

	static func retreat():
		return new(BattleTypes.BattleActionKind.RETREAT)

	static func change_formation(formation, gate: int = -1):
		return new(BattleTypes.BattleActionKind.FORMATION, gate, formation)


class BattleEvent extends RefCounted:
	# 群体施计的首条事件记录本次施计的范围，包括反弹提示。
	var group_event_count := 0
	var side: int = 0
	var actor_index: int = 0
	var target_side: int = 0
	var target_index: int = 0
	var kind: int = 0  # BattleActionKind
	var data_id: int = 0
	var amount: int = 0
	var critical: bool = false
	# A28C uses033E for the6230 follow-up, replacing the normal32/33
	# declaration. Negative keeps every existing attack caller unchanged.
	var attack_declaration_dialogue_id: int = -1
	var forced_attack_tactic: int = 0
	# 有单体演出的计策分两段播放，结果按出手时的目标和兵力保存。
	var tactic_result: String = ""
	var source_dialogue_id: int = -1
	var source_hold_frames: int = 0
	var failed: bool = false
	var target_left_battle: bool = false
	# Captured when this event resolves, before subsequent turns mutate
	# the same target. Counts alone cannot distinguish live0 from dead0.
	var has_target_life: bool = false
	var target_alive: bool = false
	var has_formation_change: bool = false
	var formation_side: int = 0
	var active_formation: int = 0  # FormationId
	var formation_turns: int = 0
	var formation_gate: int = -1
	var continues_strike: bool = false
	var physical_gate_blocked: bool = false
	var physical_miss: bool = false
	var text: String = ""


class BattleRoundResult extends RefCounted:
	var round_number: int = 0
	var outcome: int = 0  # BattleOutcome
	var logs: Array = []
	var events: Array = []
