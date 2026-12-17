extends RefCounted
class_name NpcMotionRules

const WorldTransitionRulesScript := preload("res://game/world/world_transition_rules.gd")
const ViewportRulesScript := preload("res://game/world/viewport_rules.gd")


class NpcMotionState extends RefCounted:
	var place: int = 0
	var slot: int = 0
	var x: int = 0
	var y: int = 0
	var previous_x: int = 0
	var previous_y: int = 0
	var direction: int = 0
	var flags: int = 0
	var wait_frames: int = 0
	var progress_frames: int = 0
	var animation_counter: int = 0
	var visible: bool = true
	var exit_opacity := 1.0
	var visibility_override: int = -1
	var screen_position_override: bool = false
	var screen_x: int = 0
	var screen_y: int = 0
	var screen_tracks_camera: bool = false
	var screen_camera_x: float = 0.0
	var screen_camera_y: float = 0.0
	var transpose_image: bool = false
	var scripted_pixel_offset_x: int = 0  # Render-only9DC6 offset; logical tile commits at its end.
	var appearance_id_override: int = -1
	var scripted: bool = false
	var scripted_frames: int = 0

	var moving: bool:
		get: return (flags & 0x20) != 0

	var animation: int:
		get: return (animation_counter >> 7) & 1

	var pixel_x: float:
		get:
			if moving:
				return float(previous_x * 16 + (x - previous_x) * mini(16, progress_frames)) + float(scripted_pixel_offset_x)
			return float(x * 16) + float(scripted_pixel_offset_x)

	var pixel_y: float:
		get:
			if moving:
				return ViewportRulesScript.interpolate_pixel_y(previous_y, y, float(progress_frames) / 16.0)
			return float(ViewportRulesScript.tile_y_to_pixel_y(y))

	func script_snapshot():
		var v := NpcMotionState.new()
		v.place = place
		v.slot = slot
		v.x = x
		v.y = y
		v.previous_x = previous_x
		v.previous_y = previous_y
		v.direction = direction
		v.flags = flags
		v.wait_frames = wait_frames
		v.progress_frames = progress_frames
		v.animation_counter = animation_counter
		v.visible = visible
		v.exit_opacity = exit_opacity
		v.visibility_override = visibility_override
		v.screen_position_override = screen_position_override
		v.screen_x = screen_x
		v.screen_y = screen_y
		v.screen_tracks_camera = screen_tracks_camera
		v.screen_camera_x = screen_camera_x
		v.screen_camera_y = screen_camera_y
		v.transpose_image = transpose_image
		v.scripted_pixel_offset_x = scripted_pixel_offset_x
		v.appearance_id_override = appearance_id_override
		v.scripted = scripted
		v.scripted_frames = scripted_frames
		return v


class NpcRandom extends RefCounted:
	var ac: int = 0
	var ad: int = 0
	var ae: int = 0

	func next_direction_byte() -> int:
		# fixed $F947-$F951. One shared original stream, visited in slot order.
		ad = (ad + ae) & 255
		ac = (ac + ad) & 255
		return ac


static func create(npc):
	var packed: int = npc.x_packed >> 4
	# $E84F skips this branch when a deployment reuses its preceding
	# graphics (raw3 bit40). Otherwise bit80 takes $E85F-$E868:
	# force NES direction1, then C6D2 ORs $0C to make a fixed pose.
	var fixed_pose: bool = (npc.sprite_flags & 0xC0) == 0x80
	var actor := NpcMotionState.new()
	actor.place = npc.place
	actor.slot = npc.slot
	actor.x = npc.x
	actor.y = npc.y
	actor.previous_x = npc.x
	actor.previous_y = npc.y
	actor.transpose_image = fixed_pose  # C6D2 transposes the original actor CHR.
	actor.direction = 2 if fixed_pose else WorldTransitionRulesScript.from_nes_direction(packed & 3)
	actor.flags = 0x81 | (packed & 0x0C) | (0x40 if (packed & 3) == 2 else 0) | (0x0C if fixed_pose else 0)
	return actor


static func can_wander(actor) -> bool:
	return actor.visible and (actor.flags & 0x80) != 0 and (actor.flags & 8) == 0


## Call once per original 60-Hz frame. Supply actors in deployment slot order.
static func tick(actors, world_phase: int, behavior_at: Callable, occupied: Callable, random, animation_enabled: bool = true) -> void:
	if actors == null or not behavior_at.is_valid() or not occupied.is_valid() or random == null:
		push_error("ArgumentNullException: NPC tick dependencies")
		return
	# $F6EE only schedules choices at phase $0C; other frames still
	# advance waiting and an already selected sixteen-pixel movement.
	if (world_phase & 15) == 12:
		for actor in actors:
			if not can_wander(actor) or actor.wait_frames != 0:
				continue
			actor.progress_frames = 0
			var roll: int = random.next_direction_byte()
			actor.wait_frames = (roll & 15) | 0x70
			actor.direction = WorldTransitionRulesScript.from_nes_direction(roll & 3)
			var delta: Array = NpcMotionRules.delta(actor.direction)
			var destination_x: int = actor.x + delta[0]
			var destination_y: int = ViewportRulesScript.offset_tile_y(actor.y, delta[1])
			if behavior_at.call(actor, destination_x, destination_y) >= 6:
				continue
			if occupied.call(actor, destination_x, destination_y):
				actor.flags |= 2
				continue
			actor.flags &= ~2
			actor.previous_x = actor.x
			actor.previous_y = actor.y
			actor.x = destination_x
			actor.y = destination_y
			actor.flags |= 0x20
	for actor in actors:
		if not actor.visible or (actor.flags & 0x80) == 0:
			continue
		var scripted_at_entry: bool = actor.scripted
		if scripted_at_entry:
			advance_scripted(actor)
		elif (actor.flags & 0x0C) == 0:
			if actor.moving:
				# Original code tests the OLD $05C0 against $10.
				# Sixteen one-pixel frames, then a completion frame.
				var old_progress: int = actor.progress_frames
				actor.progress_frames += 1
				if old_progress == 16:
					actor.flags &= ~0x20
					actor.scripted = false
			elif actor.wait_frames != 0:
				actor.wait_frames -= 1
		# The original also animates fixed-position NPCs unless raw
		# xPacked bit40 suppresses gait, or the world animation freezes.
		if not scripted_at_entry and animation_enabled and (actor.flags & 4) == 0:
			actor.animation_counter += 1
			if (actor.animation_counter & 0x7F) >= 32:
				actor.animation_counter = (actor.animation_counter ^ 0x80) & 0x80


## $9DC6's one-square horizontal scene movement, bypassing autonomous-motion restrictions.
static func begin_scripted_horizontal(actor, delta: int) -> bool:
	if actor == null or delta == 0 or actor.moving:
		return false
	actor.previous_x = actor.x
	actor.previous_y = actor.y
	actor.direction = 3 if delta < 0 else 1
	actor.progress_frames = 0
	actor.scripted_frames = 0
	actor.scripted_pixel_offset_x = 0
	actor.scripted = true
	actor.flags |= 0x20
	return true


## During a scene's blocking wait, only its scripted actor moves; autonomous choices stay frozen.
static func tick_scripted(actors) -> void:
	for actor in actors:
		if actor.scripted:
			advance_scripted(actor)


static func advance_scripted(actor) -> void:
	# $9DDD writes one pixel, then $9DE3 calls C0C3 with X=2.
	# Sixteen pixels therefore occupy thirty-two actual frames.
	actor.scripted_frames += 1
	actor.progress_frames = (actor.scripted_frames + 1) / 2
	var delta: int = -1 if actor.direction == 3 else 1
	actor.scripted_pixel_offset_x = delta * actor.progress_frames
	if actor.scripted_frames >= 32:
		# 9DF1 updates0580 only after all sixteen pixel waits. During
		# 9DC6 the normal world/gait routine is not scheduled.
		actor.x = actor.previous_x + delta
		actor.previous_x = actor.x
		actor.scripted_pixel_offset_x = 0
		actor.flags &= ~0x20
		actor.scripted = false
		actor.direction = 2  # $9DF7-$9DF9 faces down after stepping aside.


static func face(actor, direction: int) -> void:
	if (actor.flags & 4) != 0:
		return  # bank0E $8033-$8038 protects fixed-pose sprites.
	actor.direction = direction & 3


static func delta(direction: int) -> Array:
	var dx: int = 1 if direction == 1 else (-1 if direction == 3 else 0)
	var dy: int = 1 if direction == 2 else (-1 if direction == 0 else 0)
	return [dx, dy]
