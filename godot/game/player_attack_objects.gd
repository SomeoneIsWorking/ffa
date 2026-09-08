class_name FfaPlayerAttackObjects
extends RefCounted

## Bounded native model of bank01's seven reserved player attack objects (IDs $00..$06).
## This owner executes the normal program subset: a record with low control bits clear updates its
## slot, and control bit 3 starts the source's `animation_type + $10` follow-up frame in that frame's
## declared object slot. Fire's source-hit handoff enters state 7, whose records are positioned from
## its selected target rather than the player. Ice state 8 delegates source-input steering and
## timer/movement/retirement policy to SteerableMotion.

const AttackFrameDecoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const FireSelector = preload("res://godot/game/fire_homing_target_selector.gd")
const FireSteering = preload("res://godot/game/fire_homing_steering.gd")
const FireMotion = preload("res://godot/game/fire_homing_pattern_motion.gd")
const SteerableMotion = preload("res://godot/game/steerable_attack_motion.gd")
const RecordPlacement = preload("res://godot/game/attack_record_placement.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const ScreenBounds = preload("res://godot/game/attack_object_screen_bounds.gd")

const SLOT_COUNT := 7
const CONTROL_FUNCTION_MASK := 0x07
const CONTROL_ENTER_SPECIAL_STATE := 0x01
const CONTROL_ENTER_FIRE_AUTO_TARGET := 0x02
const CONTROL_ENTER_STEERABLE_STATE := 0x03
const CONTROL_ENTER_MOTION_STATE := 0x04
const CONTROL_SPAWNS_FOLLOW_UP_FRAME := AttackFrameDecoder.CONTROL_SPAWNS_FOLLOW_UP_FRAME
const FOLLOW_UP_FRAME_DELTA := AttackFrameDecoder.FOLLOW_UP_FRAME_DELTA

var slots: Array[Dictionary] = []
var _collision_probes: Array[Dictionary] = []
var last_error := ""
var _source_position_projector: Callable
var _tile_collision_preflight: Callable
var _fire_homing_targets: Callable
var _fire_homing_patterns: Dictionary = {}
var _window_y := ScreenBounds.GAMEPLAY_WINDOW_Y

func _init() -> void:
	for slot_id in SLOT_COUNT:
		slots.append(_inactive_slot(slot_id))

func begin(frame_type: int, frames: Dictionary, stream_index: int, source_position: Vector3 = Vector3.ZERO,
		player_direction: int = 0, source_position_projector: Callable = Callable(),
		window_y: int = ScreenBounds.GAMEPLAY_WINDOW_Y, tile_collision_preflight: Callable = Callable(),
		fire_homing_patterns: Dictionary = {}, fire_homing_targets: Callable = Callable()) -> bool:
	last_error = ""
	if window_y < 0 or window_y > 0xff:
		return _fail("attack-object Window Y must be an unsigned byte")
	var previous_configuration := {"projector": _source_position_projector,
		"collision": _tile_collision_preflight, "patterns": _fire_homing_patterns,
		"targets": _fire_homing_targets, "window_y": _window_y}
	_source_position_projector = source_position_projector
	_tile_collision_preflight = tile_collision_preflight
	_fire_homing_patterns = fire_homing_patterns
	_fire_homing_targets = fire_homing_targets
	_window_y = window_y
	var previous := _snapshot_slots()
	var previous_probes := _collision_probes
	_collision_probes = []
	if _activate_frame(frame_type, frames, stream_index, source_position, player_direction):
		return true
	slots = previous
	_collision_probes = previous_probes
	_source_position_projector = previous_configuration.projector
	_tile_collision_preflight = previous_configuration.collision
	_fire_homing_patterns = previous_configuration.patterns
	_fire_homing_targets = previous_configuration.targets
	_window_y = int(previous_configuration.window_y)
	return false

func tick(frames: Dictionary, player_source_position: Vector3 = Vector3.ZERO,
		player_direction: int = 0, held_directions: int = 0) -> bool:
	last_error = ""
	var previous := _snapshot_slots()
	var previous_probes := _collision_probes
	_collision_probes = []
	if _tick_slots(frames, player_source_position, player_direction, held_directions):
		return true
	slots = previous
	_collision_probes = previous_probes
	return false

func active_slots() -> Array[Dictionary]:
	var active: Array[Dictionary] = []
	for slot in slots:
		if bool(slot.active):
			active.append(slot)
	return active

func attack_probes() -> Array[Dictionary]:
	var probes: Array[Dictionary] = []
	for slot in active_slots():
		probes.append(_probe(slot))
	return probes

## Latest successful dispatch's moveObject/checkNpcs events, not retained render geometry.
## bank00:$041c skips the actual NPC scan unless the moving object's collision bit 3 is set.
func collision_probes() -> Array[Dictionary]:
	return _collision_probes.duplicate(true)

## `playerOrFriendlyAttackCollisionHandling` destroys the travelling Fire object and starts
## `call_01_5c9f`: its current animation frame plus `$10` runs as state 7 around the selected NPC.
func begin_fire_hit(slot_id: int, target: Dictionary, frames: Dictionary, player_source_position: Vector3) -> bool:
	var previous := _snapshot_slots()
	var previous_probes := _collision_probes
	_collision_probes = []
	if _begin_fire_hit(slot_id, target, frames, player_source_position):
		return true
	slots = previous
	_collision_probes = previous_probes
	return false

func _begin_fire_hit(slot_id: int, target: Dictionary, frames: Dictionary, player_source_position: Vector3) -> bool:
	if slot_id < 0 or slot_id >= SLOT_COUNT or not bool(slots[slot_id].active):
		return _fail("Fire hit names an inactive attack slot %d" % slot_id)
	if not target.has("object_id") or typeof(target.object_id) != TYPE_INT or \
			not (target.get("position", null) is Vector3):
		return _fail("Fire hit needs the selected NPC ID and authored position")
	var source_slot: Dictionary = slots[slot_id]
	var follow_up_type := int(source_slot.frame_type) + FOLLOW_UP_FRAME_DELTA
	var stream_index := int(source_slot.stream_index)
	var motion_direction := int(source_slot.motion_direction)
	for index in SLOT_COUNT:
		slots[index] = _inactive_slot(index)
	if not _activate_frame(follow_up_type, frames, stream_index, player_source_position, motion_direction, 7):
		return false
	var terminal_slot_id := int((frames[follow_up_type] as Dictionary).object_id)
	var terminal: Dictionary = slots[terminal_slot_id]
	terminal.function_state = 7
	terminal.fire_target_id = int(target.object_id)
	terminal.fire_terminal_position = target.position
	slots[terminal_slot_id] = terminal
	return _tick_fire_terminal(terminal_slot_id, frames)

func _tick_slots(frames: Dictionary, player_source_position: Vector3, player_direction: int,
		held_directions: int) -> bool:
	for slot_id in SLOT_COUNT:
		var slot := slots[slot_id]
		if not bool(slot.active):
			continue
		if int(slot.function_state) == 8:
			var steered := SteerableMotion.tick(slot, held_directions, _tile_collision_preflight, _window_y)
			if not steered.ok:
				return _fail(String(steered.error))
			if steered.has("collision_placement"):
				_record_collision_probe(steered.collision_placement)
			slots[slot_id] = _inactive_slot(slot_id) if steered.get("remove", false) else steered.slot
			continue
		if int(slot.function_state) == 2:
			if not _tick_motion_slot(slot_id):
				return false
			continue
		if int(slot.function_state) == 4:
			if not _tick_fire_target_selection(slot_id):
				return false
			continue
		if int(slot.function_state) == 5:
			if not _tick_fire_steering(slot_id):
				return false
			continue
		if int(slot.function_state) == 6:
			if not _tick_fire_pattern_motion(slot_id):
				return false
			continue
		if int(slot.function_state) == 7:
			if not _tick_fire_terminal(slot_id, frames):
				return false
			continue
		slot.speed_timer = (int(slot.speed_timer) - 1) & 0xff
		slots[slot_id] = slot
		if int(slot.speed_timer) != 0:
			continue
		if not _advance_slot(slot_id, frames, player_source_position, player_direction):
			return false
	return true

func _activate_frame(frame_type: int, frames: Dictionary, stream_index: int, source_position: Vector3,
		motion_direction: int = 0, function_state: int = 1) -> bool:
	if not frames.has(frame_type):
		return _fail("attack frame type $%02x is not retained in the asset bundle" % frame_type)
	var frame: Variant = frames[frame_type]
	if not frame is Dictionary or not frame.get("ok", false):
		return _fail("attack frame type $%02x is invalid" % frame_type)
	if function_state == 7 and (int(frame.get("collision_flags", 0)) & 0x08) != 0:
		return _fail("Fire state 7 NPC-enabled placement requires its unported tile-collision path")
	var object_id := int(frame.get("object_id", -1))
	if object_id < 0 or object_id >= SLOT_COUNT:
		return _fail("attack frame type $%02x selects invalid object slot $%02x" % [frame_type, object_id])
	var programs: Variant = frame.get("programs", [])
	if not programs is Array or stream_index < 0 or stream_index >= programs.size():
		return _fail("attack frame type $%02x has no program index %d" % [frame_type, stream_index])
	var program: Variant = programs[stream_index]
	var program_error := AttackFrameDecoder.validate_program(program)
	if not program_error.is_empty():
		return _fail("attack frame type $%02x %s" % [frame_type, program_error])
	var records: Array = program.records
	if records.is_empty():
		slots[object_id] = _inactive_slot(object_id)
		return true
	var speed_ticks := int(frame.get("speed_ticks", 0))
	if speed_ticks <= 0:
		return _fail("attack frame type $%02x has invalid speed %d" % [frame_type, speed_ticks])
	var slot := {
		"slot_id": object_id,
		"active": true,
		"frame_type": frame_type,
		"frame": frame,
		"stream_index": stream_index,
		"position": RecordPlacement.position(source_position, records[0]),
		"direction": RecordPlacement.direction(records[0]),
		"records": records,
		"step": 0,
		"speed_ticks": speed_ticks,
		"speed_timer": speed_ticks,
		"function_state": function_state,
		"collision_flags": int(frame.get("collision_flags", 0)),
		"motion_direction": motion_direction,
		"record": records[0],
	}
	slots[object_id] = slot
	# State 7 is positioned by its target-relative owner, never by normal player placement.
	if function_state == 7:
		return true
	return _apply_record(object_id, frames, source_position, motion_direction)

func _advance_slot(slot_id: int, frames: Dictionary, player_source_position: Vector3,
		player_direction: int) -> bool:
	var slot := slots[slot_id]
	var next_step := int(slot.step) + 1
	var records: Array = slot.records
	if next_step >= records.size():
		if int(slot.function_state) == 3:
			next_step = 0
		else:
			slots[slot_id] = _inactive_slot(slot_id)
			return true
	slot.step = next_step
	slot.record = records[next_step]
	slot.position = RecordPlacement.position(player_source_position, slot.record)
	slot.direction = RecordPlacement.direction(slot.record)
	slot.speed_timer = int(slot.speed_ticks)
	slots[slot_id] = slot
	return _apply_record(slot_id, frames, player_source_position, player_direction)

func _apply_record(slot_id: int, frames: Dictionary, player_source_position: Vector3,
		player_direction: int) -> bool:
	var record: Dictionary = slots[slot_id].record
	var control := int(record.control)
	var function_control := control & CONTROL_FUNCTION_MASK
	# FFA starts the child before moving (and possibly retiring) this parent record.
	if (control & CONTROL_SPAWNS_FOLLOW_UP_FRAME) != 0:
		var follow_up_type := int(slots[slot_id].frame_type) + FOLLOW_UP_FRAME_DELTA
		if not _activate_frame(follow_up_type, frames, int(slots[slot_id].stream_index),
					player_source_position, player_direction):
			return false
	if int(slots[slot_id].function_state) == 3:
		return _place_record(slot_id, player_source_position)
	if (control & CONTROL_ENTER_MOTION_STATE) != 0:
		var slot := slots[slot_id]
		slot.motion_direction = player_direction
		slots[slot_id] = slot
		return _start_motion(slot_id)
	elif function_control == CONTROL_ENTER_SPECIAL_STATE:
		var slot := slots[slot_id]
		slot.function_state = 3
		slots[slot_id] = slot
	elif function_control == CONTROL_ENTER_FIRE_AUTO_TARGET:
		var slot := slots[slot_id]
		slot.function_state = 4
		slots[slot_id] = slot
	elif function_control == CONTROL_ENTER_STEERABLE_STATE:
		slots[slot_id].function_state = 8
	return _place_record(slot_id, player_source_position)

func _place_record(slot_id: int, player_source_position: Vector3) -> bool:
	var placement := RecordPlacement.place(slots[slot_id], player_source_position,
		_source_position_projector, _tile_collision_preflight)
	if not placement.ok:
		return _fail(String(placement.error))
	slots[slot_id] = _inactive_slot(slot_id) if placement.get("remove", false) else placement.slot
	if not placement.get("remove", false):
		_record_collision_probe(placement.slot)
	return true

func _tick_fire_target_selection(slot_id: int) -> bool:
	var slot := slots[slot_id]
	if int(slot.speed_timer) > 0:
		slot.speed_timer = int(slot.speed_timer) - 1
		slots[slot_id] = slot
		if int(slot.speed_timer) > 0:
			return true
	if not _source_position_projector.is_valid():
		return _fail("Fire attack slot %d needs a runtime source-position projector" % slot_id)
	if not _fire_homing_targets.is_valid():
		return _fail("Fire attack slot %d needs a live source-target query" % slot_id)
	var attack_position: Variant = _source_position_projector.call(slot.position)
	if not attack_position is Vector2i:
		return _fail("Fire attack slot %d has no source position" % slot_id)
	var targets: Variant = _fire_homing_targets.call()
	var selection := FireSelector.select(attack_position, int(slot.direction), targets)
	if not selection.ok:
		return _fail("Fire attack slot %d target selection failed: %s" % [slot_id, String(selection.error)])
	if not selection.found:
		slots[slot_id] = _inactive_slot(slot_id)
		return true
	var target_direction := int(selection.target_direction) & 0x0f
	slot.fire_target_id = int(selection.target_id)
	slot.fire_control = target_direction | (target_direction << 4)
	slot.function_state = 5
	slots[slot_id] = slot
	return true

func _tick_fire_steering(slot_id: int) -> bool:
	var slot := slots[slot_id]
	var target := _fire_target(slot)
	if target.is_empty():
		slots[slot_id] = _inactive_slot(slot_id)
		return true
	if not _source_position_projector.is_valid():
		return _fail("Fire attack slot %d needs a runtime source-position projector" % slot_id)
	var attack_position: Variant = _source_position_projector.call(slot.position)
	var steering := FireSteering.begin(attack_position, target.runtime_position, int(target.direction))
	if not steering.ok:
		return _fail("Fire attack slot %d steering failed: %s" % [slot_id, String(steering.error)])
	if steering.target_lost:
		slots[slot_id] = _inactive_slot(slot_id)
		return true
	slot.fire_control = int(steering.control)
	slot.fire_pattern_index = int(steering.pattern_index)
	slot.fire_pattern_step = 0
	slot.function_state = 6
	slot.speed_timer = 1
	slots[slot_id] = slot
	return true

func _tick_fire_pattern_motion(slot_id: int) -> bool:
	var slot := slots[slot_id]
	if int(slot.speed_timer) > 0:
		slot.speed_timer = int(slot.speed_timer) - 1
		slots[slot_id] = slot
		if int(slot.speed_timer) > 0:
			return true
	var motion := FireMotion.advance(_fire_homing_patterns, int(slot.fire_pattern_index),
		int(slot.fire_pattern_step), int(slot.fire_control))
	if not motion.ok:
		return _fail("Fire attack slot %d pattern motion failed: %s" % [slot_id, String(motion.error)])
	if motion.reselect_target:
		slot.function_state = 5
		slot.speed_timer = 0
		slots[slot_id] = slot
		return true
	var displacement: Vector2i = motion.displacement
	var runtime_position: Variant = _source_position_projector.call(slot.position)
	if not runtime_position is Vector2i:
		return _fail("Fire attack slot %d has no source position" % slot_id)
	var next_runtime := Vector2i((runtime_position.x + displacement.x) & 0xff,
		(runtime_position.y + displacement.y) & 0xff)
	var next_position: Vector3 = slot.position + Vector3(float(displacement.x) * VoxelScale.VOXEL_SIZE,
		0.0, float(displacement.y) * VoxelScale.VOXEL_SIZE)
	if not _tile_collision_preflight.is_valid():
		return _fail("Fire attack slot %d needs a projectile tile-collision preflight" % slot_id)
	var collision: Variant = _tile_collision_preflight.call(int(slot.collision_flags), next_runtime, next_position)
	if not collision is Dictionary or not collision.get("ok", false) or \
			typeof(collision.get("allowed")) != TYPE_BOOL:
		return _fail("Fire attack slot %d projectile tile-collision preflight failed" % slot_id)
	# $5998 moves/scans before screen retirement. A blocked tile preserves position;
	# this state ignores the gridless return flag and still consumes the pattern step.
	slot.direction = int(motion.movement_direction)
	if collision.allowed:
		slot.position = next_position
		slot.runtime_position = next_runtime
		_record_collision_probe(slot)
	else:
		slot.runtime_position = runtime_position
	# Fire's $599c-$59b4 uses unsigned Y-8 against WY+1, not state2/8's Y upper bound.
	if int(slot.runtime_position.x) >= 0xa1 or \
			((int(slot.runtime_position.y) - 8) & 0xff) >= ((_window_y + 1) & 0xff):
		slots[slot_id] = _inactive_slot(slot_id)
		return true
	slot.fire_pattern_step = int(motion.next_step)
	slot.speed_timer = 2
	slots[slot_id] = slot
	return true

## `attackObjectFunction07` advances at the selected frame's speed and moves every decoded record
## onto the live Fire target plus its signed source offset. The source calls it once when the hit
## promotes `$1c` to `$2c`, so this entry consumes that initial timer tick immediately.
func _tick_fire_terminal(slot_id: int, frames: Dictionary) -> bool:
	var slot := slots[slot_id]
	if int(slot.speed_timer) > 0:
		slot.speed_timer = int(slot.speed_timer) - 1
		slots[slot_id] = slot
		if int(slot.speed_timer) > 0:
			return true
	return _advance_fire_terminal(slot_id, frames)

func _advance_fire_terminal(slot_id: int, frames: Dictionary) -> bool:
	var slot := slots[slot_id]
	var records: Array = slot.records
	var current_step := int(slot.step)
	if current_step >= records.size():
		for index in SLOT_COUNT:
			slots[index] = _inactive_slot(index)
		return true
	slot.record = records[current_step]
	var anchor: Variant = _fire_terminal_anchor(slot)
	if not anchor is Vector3:
		return _fail("Fire terminal state has no selected target position")
	slot.position = RecordPlacement.position(anchor, slot.record)
	slot.direction = RecordPlacement.direction(slot.record)
	slot.step = current_step + 1
	slot.speed_timer = int(slot.speed_ticks)
	slots[slot_id] = slot
	if (int((slot.record as Dictionary).control) & CONTROL_SPAWNS_FOLLOW_UP_FRAME) != 0:
		return _start_fire_terminal_follow_up(slot_id, frames, anchor)
	return true

func _start_fire_terminal_follow_up(slot_id: int, frames: Dictionary, anchor: Vector3) -> bool:
	var slot := slots[slot_id]
	var follow_up_type := int(slot.frame_type) + FOLLOW_UP_FRAME_DELTA
	if not _activate_frame(follow_up_type, frames, int(slot.stream_index), anchor, int(slot.motion_direction), 7):
		return false
	var child_slot_id := int((frames[follow_up_type] as Dictionary).object_id)
	var child: Dictionary = slots[child_slot_id]
	child.function_state = 7
	child.fire_target_id = int(slot.fire_target_id)
	child.fire_terminal_position = anchor
	slots[child_slot_id] = child
	return true

func _fire_terminal_anchor(slot: Dictionary):
	var target := _fire_target(slot)
	if target.get("position", null) is Vector3:
		return target.position
	var retained: Variant = slot.get("fire_terminal_position", null)
	return retained if retained is Vector3 else null

func _fire_target(slot: Dictionary) -> Dictionary:
	if not _fire_homing_targets.is_valid() or not slot.has("fire_target_id"):
		return {}
	var targets: Variant = _fire_homing_targets.call()
	if not targets is Array:
		return {}
	for target in targets:
		if target is Dictionary and int(target.get("object_id", -1)) == int(slot.fire_target_id):
			return target
	return {}

func _start_motion(slot_id: int) -> bool:
	var slot := slots[slot_id]
	var direction := int(slot.motion_direction)
	if direction not in [0x01, 0x02, 0x04, 0x08]:
		return _fail("attack slot %d motion state needs one player direction" % slot_id)
	var speed := int((slot.record as Dictionary).sprite_selector)
	if speed <= 0:
		return _fail("attack slot %d motion state has invalid speed %d" % [slot_id, speed])
	var collision_flags := int(slot.collision_flags)
	if collision_flags != 0x40 and (collision_flags & 0xf0) != 0x50:
		collision_flags = 0x4a
	slot.function_state = 2
	slot.collision_flags = collision_flags
	slot.motion_speed = speed
	slot.motion_anchor = slot.position - Vector3(
		int((slot.record as Dictionary).source_x_offset) * VoxelScale.VOXEL_SIZE, 0.0,
		int((slot.record as Dictionary).source_y_offset) * VoxelScale.VOXEL_SIZE)
	if not _source_position_projector.is_valid():
		return _fail("attack slot %d motion state needs a runtime source-position projector" % slot_id)
	if not _tile_collision_preflight.is_valid():
		return _fail("attack slot %d motion state needs a projectile tile-collision preflight" % slot_id)
	var runtime_anchor: Variant = _source_position_projector.call(slot.motion_anchor)
	if not runtime_anchor is Vector2i or runtime_anchor.x < 0 or runtime_anchor.x > 0xff or \
			runtime_anchor.y < 0 or runtime_anchor.y > 0xff:
		return _fail("attack slot %d motion state has no unsigned runtime source position" % slot_id)
	slot.motion_runtime_anchor = runtime_anchor
	slot.speed_timer = 1
	slots[slot_id] = slot
	return _tick_motion_slot(slot_id)

func _tick_motion_slot(slot_id: int) -> bool:
	var slot := slots[slot_id]
	if int(slot.speed_timer) > 0:
		slot.speed_timer = int(slot.speed_timer) - 1
		if int(slot.speed_timer) > 0:
			slots[slot_id] = slot
			return true
	var half_frame_speed := int((slot.frame as Dictionary).speed_ticks) >> 1
	if half_frame_speed <= 0:
		return _fail("attack slot %d motion state needs a header speed of at least two" % slot_id)
	var anchor: Vector3 = slot.motion_anchor
	var runtime_anchor: Vector2i = slot.motion_runtime_anchor
	var speed: int = int(slot.motion_speed)
	var speed_scale := float(speed) * VoxelScale.VOXEL_SIZE
	match int(slot.motion_direction):
		0x01:
			anchor.x += speed_scale
			runtime_anchor.x = (runtime_anchor.x + speed) & 0xff
		0x02:
			anchor.x -= speed_scale
			runtime_anchor.x = (runtime_anchor.x - speed) & 0xff
		0x04:
			anchor.z -= speed_scale
			runtime_anchor.y = (runtime_anchor.y - speed) & 0xff
		0x08:
			anchor.z += speed_scale
			runtime_anchor.y = (runtime_anchor.y + speed) & 0xff
		_:
			return _fail("attack slot %d motion state has invalid direction" % slot_id)
	var record: Dictionary = slot.record
	var runtime_position := Vector2i((runtime_anchor.x + int(record.source_x_offset)) & 0xff,
		(runtime_anchor.y + int(record.source_y_offset)) & 0xff)
	var bounds: Dictionary = ScreenBounds.evaluate(runtime_position, _window_y)
	if not bounds.ok:
		return _fail("attack slot %d screen bounds failed: %s" % [slot_id, bounds.error])
	if bool(bounds.remove):
		slots[slot_id] = _inactive_slot(slot_id)
		return true
	var collision: Variant = _tile_collision_preflight.call(int(slot.collision_flags), runtime_position, anchor)
	if not collision is Dictionary or not collision.get("ok", false):
		return _fail("attack slot %d projectile tile-collision preflight failed: %s" % [slot_id,
			String(collision.get("error", "invalid result")) if collision is Dictionary else "invalid result"])
	if not bool(collision.allowed):
		slots[slot_id] = _inactive_slot(slot_id)
		return true
	slot.motion_anchor = anchor
	slot.motion_runtime_anchor = runtime_anchor
	slot.runtime_position = runtime_position
	slot.position = RecordPlacement.position(anchor, slot.record)
	slot.speed_timer = half_frame_speed
	slots[slot_id] = slot
	_record_collision_probe(slot)
	return true

func _inactive_slot(slot_id: int) -> Dictionary:
	return {"slot_id": slot_id, "active": false}

func _record_collision_probe(slot: Dictionary) -> void:
	if (int(slot.collision_flags) & 0x08) != 0:
		_collision_probes.append(_probe(slot))

func _probe(slot: Dictionary) -> Dictionary:
	return {"object_id": int(slot.slot_id), "collision_flags": int(slot.collision_flags),
		"range_pixels": int((slot.frame as Dictionary).get("range_pixels", 0)),
		"direction": int(slot.direction), "position": slot.position}

## Slot records mutate during dispatch, but decoded frames/programs are immutable shared assets.
## Copy only the seven runtime dictionaries so a failed query cannot publish a partial step.
func _snapshot_slots() -> Array[Dictionary]:
	var previous: Array[Dictionary] = []
	for slot in slots:
		previous.append(slot.duplicate())
	return previous

func _fail(message: String) -> bool:
	last_error = message
	return false
