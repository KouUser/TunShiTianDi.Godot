extends RefCounted
class_name BattleTacticEffects

const APPROACH_TICKS: int = 8
const TARGET_SHAKE_TICKS: int = 7
const GROUP_INTERVAL := 12  # 60 Hz 下每隔 0.2 秒开始下一人的特效。


## 施计者只进退一次。每个目标按自己的起点播原动画，兵力在同一帧变化。
class GroupCast:
	var targets: Array[BattleTypes.BattleEvent] = []
	var reflections: Array[BattleTypes.BattleEvent] = []
	var offsets := PackedInt32Array()
	var frame := 0
	var impact_frame := APPROACH_TICKS
	var end_frame: int

	func _init(events: Array, database) -> void:
		var count: int = events[0].group_event_count
		var visible_count := 0
		for i in count:
			var event: BattleTypes.BattleEvent = events.pop_front()
			if event.kind == BattleTypes.BattleActionKind.NOTICE:
				reflections.append(event)
			else:
				# 未命中的目标只在结算时显示「无效」，不在连播中留空拍。
				if not event.failed:
					visible_count += 1
				offsets.append(maxi(0, visible_count - 1) * GROUP_INTERVAL)
				targets.append(event)
		if visible_count > 0:
			var tactic = database.tactic(targets[0].data_id)
			var length := BattleTacticEffects.visual_ticks(tactic)
			var last_start := APPROACH_TICKS + offsets[-1]
			# 最后一人的特效已出现再统一跳字，让第一次弹跳与动画收尾重叠。
			impact_frame = last_start + maxi(4, length - 16)
			end_frame = last_start + length
		end_frame = maxi(end_frame, impact_frame + 14)

	func target_frame(index: int) -> int:
		return frame - offsets[index]

	func hit_at(side: int, slot: int) -> bool:
		for event in targets:
			if event.target_side == side and event.target_index == slot and event.amount > 0:
				return true
		return false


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
	return shake_at_age(frame - APPROACH_TICKS - visual_ticks(tactic))


static func shake_at_age(age: int) -> int:
	return 0 if age < 0 or age >= TARGET_SHAKE_TICKS else (-2 if (age & 1) == 0 else 2)

static func draw(screen, tactic: RomData.RomTactic, action, progress: float,
	target: Vector2i, has_target: bool) -> void:
	if action.failed or not has_target:
		return
	draw_frame(screen, tactic, action.target_side, frame_at(progress, duration(tactic, false)), target)


static func draw_frame(screen, tactic: RomData.RomTactic, side: int, frame: int, target: Vector2i) -> void:
	# Damage references face the right column. Recovery references face the left.
	var mirror: bool = side == 0 if has_damage_visual(tactic) else side != 0
	BattleTacticAnimation.draw(screen, source_id(tactic), target, frame - APPROACH_TICKS, mirror)
