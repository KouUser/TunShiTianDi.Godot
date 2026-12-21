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
# FC 二代布阵从 20 数到 2，解阵从 1 数到 19。每段持续帧数等于当时的计数。
const SILENCE_ENTER_TICKS := 209
const SILENCE_EXIT_TICKS := 190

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
	for slot in range(FormationRules.SLOT_COUNT):
		if (living_mask & (1 << slot)) != 0:
			ticks = maxi(ticks, slot_transition_ticks(from, to, slot, slot == command_officer_slot))
	if living_mask != 0 and from != to:
		if to == FormationRules.FormationId.SILENCE:
			return ticks + SILENCE_ENTER_TICKS
		if from == FormationRules.FormationId.SILENCE:
			return ticks + SILENCE_EXIT_TICKS
	return ticks


## 全队共用同一个显隐位。FC 二代 $3C:BAC3 和 $28:AF23 的偶数段隐藏精灵。
static func army_hidden(state: BattleViewState, side: int) -> bool:
	if state.outcome_animation != BattleOutcomeRules.BattleOutcomeAnimation.NONE:
		return false
	var own := state.allied_formation if side == 0 else state.enemy_formation
	var hidden := own == FormationRules.FormationId.SILENCE
	var change = state.action
	if state.phase != BattlePhase.ACTION or change == null or not change.has_formation_change \
			or change.formation_side != side or state.formation_move_frames <= 0:
		return hidden
	var was_hidden := state.formation_from == FormationRules.FormationId.SILENCE
	if was_hidden == hidden:
		return hidden
	var frame := state.formation_move_frame
	if hidden:
		# 先走到阵位，再集体闪隐。解阵时先恢复可见，再走向新阵位。
		frame -= state.formation_move_frames - SILENCE_ENTER_TICKS
		if frame < 0:
			return false
	for step in 19:
		var count := 20 - step if hidden else step + 1
		if frame < count:
			return (count & 1) == 0
		frame -= count
	return hidden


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
