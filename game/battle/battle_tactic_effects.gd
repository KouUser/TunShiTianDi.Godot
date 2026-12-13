extends RefCounted
class_name BattleTacticEffects

const APPROACH_TICKS: int = 8
const TARGET_SHAKE_TICKS: int = 7

static func source_id(tactic: RomData.RomTactic) -> int:
	return tactic.sanguowai_id if tactic != null else 0

static func has_damage_visual(tactic: RomData.RomTactic) -> bool:
	var id: int = source_id(tactic)
	return (id >= 0x01 and id <= 0x0F) or id == 0x2F

static func visual_ticks(tactic: RomData.RomTactic) -> int:
	return BattleTacticAnimation.frames(source_id(tactic))

static func bottom(tactic: RomData.RomTactic) -> int:
	return BattleTacticAnimation.bottom(source_id(tactic))

# A successful trap has recoil but no effect sprites in the source.
static func has_visual(tactic: RomData.RomTactic) -> bool:
	return has_damage_visual(tactic) or visual_ticks(tactic) > 0

static func duration(tactic: RomData.RomTactic, failed: bool) -> int:
	if failed or not has_visual(tactic):
		return 24
	return APPROACH_TICKS * 2 + visual_ticks(tactic) + (TARGET_SHAKE_TICKS if has_damage_visual(tactic) else 0)

static func frame_at(progress: float, duration: int) -> int:
	return floori(clampf(progress, 0.0, 1.0) * float(duration) + 0.001)

static func reached_impact(tactic: RomData.RomTactic, progress: float) -> bool:
	if not has_visual(tactic):
		return progress >= 0.66
	var impact: int = APPROACH_TICKS + (visual_ticks(tactic) if has_damage_visual(tactic) else 0)
	return frame_at(progress, duration(tactic, false)) >= impact

static func target_shake(tactic: RomData.RomTactic, frame: int) -> int:
	if not has_damage_visual(tactic):
		return 0
	var age: int = frame - APPROACH_TICKS - visual_ticks(tactic)
	return 0 if age < 0 or age >= TARGET_SHAKE_TICKS else (-2 if (age & 1) == 0 else 2)

static func draw(screen, tactic: RomData.RomTactic, action, progress: float,
	target: Vector2i, has_target: bool) -> void:
	if action.failed or not has_target:
		return
	var age: int = frame_at(progress, duration(tactic, false)) - APPROACH_TICKS
	# Damage references face the right column. Recovery references face the left.
	var mirror: bool = action.target_side == 0 if has_damage_visual(tactic) else action.target_side != 0
	BattleTacticAnimation.draw(screen, source_id(tactic), target, age, mirror)
