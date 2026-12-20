# 成员全量；internal static class → class_name，GDScript 无 internal）。
#
# 2. int[,] AlliedX → 嵌套 const Array（行=FormationId 0..9，列=slot 0..4），
#    行尾注释（Scatter…Bagua）逐行保留；[row, col] → [row][col]。
#    @warning_ignore("integer_division")（distance 取绝对值后非负，截断一致）。
# 5. FormationId 参数 → int 形参，FormationId.Scatter 走
# 6. 默认参数（commandOfficerSlot=-1、commandOfficerAdvanced=false）直译。

extends RefCounted
class_name FormationPresentationRules

const INITIAL_Y: int = 17
const ROW_SPACING: int = 24
const PIXELS_PER_TICK: int = 2
const COMMAND_ADVANCE_PIXELS: int = 16
const SILENCE_TICKS := 28
const HIDDEN_ALPHA := 0.24

# Bank $28:$97A2. Each normal row is followed by the command actor's forward row.
# Enemy positions mirror these 16-pixel sprites on the 256-pixel screen.
const ALLIED_X: Array = [
	[80, 80, 80, 80, 80],  # Scatter
	[80, 80, 96, 80, 80],  # Crane
	[96, 80, 80, 64, 64],  # White Horse
	[96, 64, 96, 64, 96],  # Square
	[80, 96, 96, 96, 80],  # Fish
	[64, 80, 96, 80, 64],  # Arrow
	[96, 96, 96, 96, 96],  # Line
	[64, 64, 64, 64, 64],  # Backwater
	[80, 80, 80, 80, 80],  # Silence
	[80, 96, 64, 96, 80],  # Bagua
]


static func anchor(side: int, formation, slot: int, total_attack: bool) -> Vector2i:
	var x: int = total_attack_anchor_x(side) if total_attack else horizontal_anchor(side, formation, slot)
	return Vector2i(x, INITIAL_Y + ROW_SPACING * slot)


static func command_anchor(side: int, formation, slot: int) -> Vector2i:
	var anchor: Vector2i = FormationPresentationRules.anchor(side, formation, slot, false)
	anchor.x += command_advance_x(side)
	return anchor


static func position_x(side: int, from, to, slot: int, total_attack: bool, tick: int,
		command_officer_slot: int = -1) -> int:
	if total_attack:
		return total_attack_anchor_x(side)
	var start_x: int = horizontal_anchor(side, from, slot)
	if slot == command_officer_slot:
		start_x += command_advance_x(side)
	return move_x(start_x, horizontal_anchor(side, to, slot), tick)


static func slot_transition_ticks(from, to, slot: int, command_officer_advanced: bool = false) -> int:
	var start_x: int = horizontal_anchor(0, from, slot)
	if command_officer_advanced:
		start_x += COMMAND_ADVANCE_PIXELS
	@warning_ignore("integer_division")
	return absi(start_x - horizontal_anchor(0, to, slot)) / PIXELS_PER_TICK


static func transition_ticks(from, to, living_mask: int, command_officer_slot: int = -1) -> int:
	var ticks: int = 0
	# 静寂与散开站位相同，隐现不能依赖横向位移的时长。
	if living_mask and from != to and FormationRules.FormationId.SILENCE in [from, to]:
		ticks = SILENCE_TICKS
	for slot in range(FormationRules.SLOT_COUNT):
		if (living_mask & (1 << slot)) != 0:
			ticks = maxi(ticks, slot_transition_ticks(from, to, slot, slot == command_officer_slot))
	return ticks


## 逐排闪隐，出手、受击及结算时显形。双方同布静寂时抵消。
static func silence_alpha(state: BattleViewState, side: int, slot: int, active: bool) -> float:
	if active or state.outcome_animation != BattleOutcomeRules.BattleOutcomeAnimation.NONE:
		return 1.0
	var own := state.allied_formation if side == 0 else state.enemy_formation
	var other := state.enemy_formation if side == 0 else state.allied_formation
	var silent := FormationRules.FormationId.SILENCE
	var hidden := own == silent and other != silent
	var change = state.action
	if state.phase == BattlePhase.ACTION and change != null and change.has_formation_change \
			and state.formation_move_frames > 0:
		var before := state.formation_from == silent and other != silent if change.formation_side == side \
			else own == silent and state.formation_from != silent
		if before != hidden:
			const STEPS := [1.0, 0.5, 0.9, 0.32, 0.64, HIDDEN_ALPHA]
			var tick := clampi(state.formation_move_frame - 2 * slot, 0, 15)
			var alpha: float = STEPS[tick / 3]
			return alpha if hidden else 1.0 + HIDDEN_ALPHA - alpha
	return HIDDEN_ALPHA if hidden else 1.0


static func total_attack_x(side: int, formation, slot: int, advancing: bool, tick: int) -> int:
	var normal_x: int = horizontal_anchor(side, formation, slot)
	var attack_x: int = total_attack_anchor_x(side)
	return move_x(normal_x, attack_x, tick) if advancing else move_x(attack_x, normal_x, tick)


static func total_attack_slot_ticks(formation, slot: int) -> int:
	@warning_ignore("integer_division")
	return absi(total_attack_anchor_x(0) - horizontal_anchor(0, formation, slot)) / PIXELS_PER_TICK


static func total_attack_ticks(formation, living_mask: int) -> int:
	var ticks: int = 0
	for slot in range(FormationRules.SLOT_COUNT):
		if (living_mask & (1 << slot)) != 0:
			ticks = maxi(ticks, total_attack_slot_ticks(formation, slot))
	return ticks


static func move_x(start_x: int, end_x: int, tick: int) -> int:
	var distance: int = end_x - start_x
	@warning_ignore("integer_division")
	var elapsed: int = maxi(0, mini(tick, absi(distance) / PIXELS_PER_TICK))
	return start_x + signi(distance) * elapsed * PIXELS_PER_TICK


static func total_attack_anchor_x(side: int) -> int:
	return 104 if side == 0 else 136


static func command_advance_x(side: int) -> int:
	return COMMAND_ADVANCE_PIXELS if side == 0 else -COMMAND_ADVANCE_PIXELS


static func horizontal_anchor(side: int, formation, slot: int) -> int:
	var formation_index: int = formation if FormationRules.is_known(formation) else FormationRules.FormationId.SCATTER
	var x: int = ALLIED_X[formation_index][slot]
	return x if side == 0 else 240 - x
