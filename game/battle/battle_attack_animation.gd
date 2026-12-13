extends RefCounted
class_name BattleAttackAnimation

const TOTAL_ATTACK_SPEED := 2
const STEP_FRAMES: int = 8
const STEP_PIXELS: int = 16
const TOTAL_ATTACK_ADVANCE_FRAMES: int = 20
const HIT_FRAMES: int = 14
const RECOIL_FRAMES: int = 7

static func duration(total_attack: bool, weapon_frames: int = 0) -> int:
	return impact_frame(total_attack, weapon_frames) + HIT_FRAMES + RECOIL_FRAMES + 1

static func frame_at(total_attack: bool, progress: float, weapon_frames: int = 0) -> int:
	return floori(float(duration(total_attack, weapon_frames)) * clampf(progress, 0.0, 1.0) + 0.001)

static func impact_frame(total_attack: bool, weapon_frames: int) -> int:
	if total_attack:
		return mini(12, weapon_frames) if weapon_frames > 0 else 4
	return STEP_FRAMES + weapon_frames if weapon_frames > 0 else 10

static func hit_age(total_attack: bool, frame: int, weapon_frames: int = 0) -> int:
	return frame - impact_frame(total_attack, weapon_frames)

static func weapon_age(total_attack: bool, frame: int, weapon_frames: int) -> int:
	if not total_attack:
		return frame - STEP_FRAMES
	var impact: int = impact_frame(true, weapon_frames)
	return frame * weapon_frames / impact if frame < impact else weapon_frames

static func step_distance(frame: int) -> int:
	return clampi(frame, 0, STEP_FRAMES) * 2

static func is_flashing(age: int) -> bool:
	return age >= 0 and age < HIT_FRAMES

static func recoil(age: int, total_attack := false) -> int:
	if age < HIT_FRAMES or age >= HIT_FRAMES + RECOIL_FRAMES:
		return 0
	# 总攻每帧推进两步，按显示节拍交替，避免只采到同一侧的震动。
	@warning_ignore("integer_division")
	var beat := (age - HIT_FRAMES) / TOTAL_ATTACK_SPEED if total_attack else age
	return -2 if (beat & 1) == 0 else 2
