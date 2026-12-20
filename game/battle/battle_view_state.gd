#
# SuppressEnemyColumn/RetainCaptureMenu/CaptureMenuSelection/SummaryGold/Food/
# Experience/RetainedPortraitId/RetainedPortraitSide），声明序 = 源声明序。
#
#    元组二维数组）。GDScript 无 (int,bool)? → 内部类 FallenAnchorGrid：cells[side]
#    替换不原地改元素；消费侧 BattleView 同约定，访问器 Get/Set）。
# 3. TotalAttackAdvanceFrame/Frames 默认值 = BattleAttackAnimation.
# 4. 枚举字段（Phase/TacticMenuStage/OutcomeAnimation/Formation 系/Backdrop）→ int，
#    值序=源 enum 声明序）/ BattleOutcomeRules.BattleOutcomeAnimation
#    / FormationRules.FormationId / BattleBackdrop.BackdropTerrain
#    （None = -1 逐值）。
# 5. 值数组：AlliedSoldiers/EnemySoldiers/OutcomeLivingOrder = Array[int]，
#    构造方 BattleEngine 侧 Counts/Living/Fallen 已按类型化创建）；
#    Choices: Array[String|null]、FormationChoiceIds: Array[int]、
extends RefCounted
class_name BattleViewState

class FallenAnchorGrid:
	var cells: Array = []

	func _init() -> void:
		for side in 2:
			var row: Array = []
			row.resize(FormationRules.SLOT_COUNT)
			cells.append(row)

	func get_entry(side: int, slot: int) -> Variant:
		return cells[side][slot]

	func set_entry(side: int, slot: int, value: Variant) -> void:
		cells[side][slot] = value


var phase: int = 0
var backdrop: int = BattleBackdrop.BackdropTerrain.NONE
var actor_index: int = 0
# FirstCommand uses row-major order: fight/auto, tactic/retreat,
# defend/general, item. Later Command uses the four left entries.
var selection: int = 0
var selected_target: int = 0
var all_targets_selected: bool = false
var message: String = ""
var speaker_id: int = -1
var revealed_characters: int = -1
var message_side: int = 1
var action = null  # BattleTypes.BattleEvent
var group_cast: BattleTacticEffects.GroupCast
var hit_numbers: Array[HitNumber] = []
var action_progress: float = 0.0
var animation_frame: int = 0
var total_attack: bool = false
var total_attack_advance_frame: int = BattleAttackAnimation.TOTAL_ATTACK_ADVANCE_FRAMES
var total_attack_advance_frames: int = BattleAttackAnimation.TOTAL_ATTACK_ADVANCE_FRAMES
var total_attack_lead_actor: int = -1
var total_attack_return_frame: int = -1
var total_attack_allied_return_frames: int = 0
var hold_attack_position: bool = false
var attack_return_frame: int = -1
var attack_weapon_frames: int = 0
var choices = null
var choice_title = null  # String | null
var choice_selection: int = 0
var choice_columns: int = 2
var choice_rows: int = 0
var tactic_menu_stage: int = 0  # BattleTacticMenuStage（默认 None=0）
var tactic_choice_points: int = 0
var tactic_choice_cost = null
var tactic_choice_effect := ""
var formation_choice_ids = null  # Array[int] | null
var formation_choices_enabled = null  # Array[bool] | null
var allied_formation: int = 0  # FormationRules.FormationId
var enemy_formation: int = 0
var formation_from: int = 0
var formation_lead_frame: int = -1
var formation_move_frame: int = 0
var formation_move_frames: int = 0
var gate_prompt_frame: int = 0
var gate_prompt_tiles: int = 0
var gate_cursor_ready: bool = false
var gate_handoff_actor: int = 0
var gate_handoff_next_actor: int = 0
var gate_handoff_frame: int = 0
var allied_formation_turns: int = 0
var enemy_formation_turns: int = 0
var allied_formation_gate: int = -1
var enemy_formation_gate: int = -1
var stats_side: int = 1
var stats_index: int = 0
var retain_command_menu: bool = false
var first_command_menu: bool = true
var hide_army: bool = false
var victory_announced := false
var post_victory_summary: bool = false
var suppress_enemy_column: bool = false
var retain_capture_menu: bool = false
var source_aftermath_window: bool = false
var source_held_confirmation: bool = false
var source_confirmation_ticks: int = 0
var capture_menu_selection: int = 0
var summary_level: int = 1
var summary_gold: int = 0
var summary_experience: int = 0
var summary_food: int = 0
var retained_portrait_id: int = -1
var retained_portrait_side: int = 1
var outcome_animation: int = 0  # BattleOutcomeRules.BattleOutcomeAnimation
var outcome_frame: int = 0
var outcome_living_order = null  # Array[int] | null
# Playback can retain pre-resolution counts while events animate.
var allied_soldiers = null  # Array[int] | null
var enemy_soldiers = null  # Array[int] | null
var allied_alive = null  # Array[bool] | null
var enemy_alive = null  # Array[bool] | null
var allied_fallen = null  # Array[bool] | null（internal）
var enemy_fallen = null  # Array[bool] | null（internal）
# All formation movements are horizontal. A slot keeps its row throughout the battle.
var fallen_anchors := FallenAnchorGrid.new()  # readonly 字段 = 只读引用（内部格整体替换）


## 受击位置与下一条动作解耦，双击、总攻和归位不会把数字带跑。
class HitNumber:
	const LIFETIME := 40
	var side: int
	var slot: int
	var anchor_x: int
	var close_range: bool
	var amount := 0
	var text: String
	var color: Color
	var age := 0.0

	func bounce() -> int:
		var t := age / 16.0
		if t <= 1.0:
			return roundi(9.0 * 4.0 * t * (1.0 - t))
		t = clampf((age - 16.0) / 10.0, 0.0, 1.0)
		return roundi(3.0 * 4.0 * t * (1.0 - t))


func advance_hit_numbers(delta: float) -> void:
	for i in range(hit_numbers.size() - 1, -1, -1):
		hit_numbers[i].age += maxf(0.0, delta) * 60.0
		if hit_numbers[i].age >= HitNumber.LIFETIME:
			hit_numbers.remove_at(i)
