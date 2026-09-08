class_name FfaNpcObjectJump
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## Native port of the action-table wrappers reached by call_03_5535 at bank03:$5535.
## Those wrappers load an underlying profile index ($00-$1f or $24-$3f) and call bank01:$7647,
## which consumes one signed X/Y delta pair per action phase. The final $80 profile
## byte completes the action.
## These are behavior constants, not extracted game content; the source anchors are kept here
## so changes can be checked against bank01_player.asm.
const OBJECT_JUMP_FIRST: int = 0x20
const OBJECT_JUMP_LAST: int = 0x3F
const CALL_ACTION_FIRST: int = 0x44
const CALL_ACTION_LAST: int = 0x5F
const CALL_01_7647_ADDRESS: int = 0x7647
const CALL_03_5535_ADDRESS: int = 0x5535

const DIRECTION_EAST: int = 0x01
const DIRECTION_WEST: int = 0x02
const DIRECTION_NORTH: int = 0x04
const DIRECTION_SOUTH: int = 0x08

const _PROFILE_797D: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_799A: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_79C5: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_79E2: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7A0D: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7A30: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7A53: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7A76: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7A99: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7ACA: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7AFB: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7B2C: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7B5D: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7B8E: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7BBF: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7BF0: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7E8E: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7EA3: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7EBA: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7ECF: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7EE4: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7EF9: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7F0E: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7F23: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7F38: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7F55: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7F72: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7F8F: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7C21: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7C66: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7CAB: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7CF0: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7D35: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7D7A: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7DBF: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7E04: Array = []  # taken out of the history: it was the ROM's
const _PROFILE_7E49: Array = []  # taken out of the history: it was the ROM's

const _PROFILES: Dictionary = {
	0x00: _PROFILE_797D, 0x01: _PROFILE_799A, 0x02: _PROFILE_79C5, 0x03: _PROFILE_79E2,
	0x04: _PROFILE_7C21, 0x05: _PROFILE_799A, 0x06: _PROFILE_7C66, 0x07: _PROFILE_7CAB,
	0x08: _PROFILE_7CF0, 0x09: _PROFILE_7D35, 0x0A: _PROFILE_79C5, 0x0B: _PROFILE_79E2,
	0x0C: _PROFILE_7D7A, 0x0D: _PROFILE_7DBF, 0x0E: _PROFILE_7E04, 0x0F: _PROFILE_7E49,
	0x10: _PROFILE_797D, 0x11: _PROFILE_799A, 0x12: _PROFILE_79C5, 0x13: _PROFILE_79E2,
	0x14: _PROFILE_7A0D, 0x15: _PROFILE_7A30, 0x16: _PROFILE_7A53, 0x17: _PROFILE_7A76,
	0x18: _PROFILE_7A99, 0x19: _PROFILE_7ACA, 0x1A: _PROFILE_7AFB, 0x1B: _PROFILE_7B2C,
	0x1C: _PROFILE_7B5D, 0x1D: _PROFILE_7B8E, 0x1E: _PROFILE_7BBF, 0x1F: _PROFILE_7BF0,
	0x24: _PROFILE_797D, 0x25: _PROFILE_799A, 0x26: _PROFILE_79C5, 0x27: _PROFILE_79E2,
	0x28: _PROFILE_7E8E, 0x29: _PROFILE_7EA3, 0x2A: _PROFILE_7EBA, 0x2B: _PROFILE_7ECF,
	0x2C: _PROFILE_7EE4, 0x2D: _PROFILE_7EF9, 0x2E: _PROFILE_7F0E, 0x2F: _PROFILE_7F23,
	0x30: _PROFILE_797D, 0x31: _PROFILE_799A, 0x32: _PROFILE_79C5, 0x33: _PROFILE_79E2,
	0x34: _PROFILE_7F38, 0x35: _PROFILE_7F55, 0x36: _PROFILE_79C5, 0x37: _PROFILE_79E2,
	0x38: _PROFILE_7F72, 0x39: _PROFILE_7F8F, 0x3A: _PROFILE_79C5, 0x3B: _PROFILE_79E2,
	0x3C: _PROFILE_797D, 0x3D: _PROFILE_799A, 0x3E: _PROFILE_79C5, 0x3F: _PROFILE_79E2,
	0x44: _PROFILE_7A0D, 0x45: _PROFILE_7A30, 0x46: _PROFILE_7A53, 0x47: _PROFILE_7A76,
	0x48: _PROFILE_7A99, 0x49: _PROFILE_7ACA, 0x4A: _PROFILE_7AFB, 0x4B: _PROFILE_7B2C,
	0x4C: _PROFILE_7B5D, 0x4D: _PROFILE_7B8E, 0x4E: _PROFILE_7BBF, 0x4F: _PROFILE_7BF0,
	0x50: _PROFILE_7C21, 0x51: _PROFILE_799A, 0x52: _PROFILE_7C66, 0x53: _PROFILE_7CAB,
	0x54: _PROFILE_7CF0, 0x55: _PROFILE_7D35, 0x56: _PROFILE_79C5, 0x57: _PROFILE_79E2,
	0x58: _PROFILE_7D7A, 0x59: _PROFILE_7DBF, 0x5A: _PROFILE_7E04, 0x5B: _PROFILE_7E49,
	0x5C: _PROFILE_797D, 0x5D: _PROFILE_799A, 0x5E: _PROFILE_79C5, 0x5F: _PROFILE_79E2,
}

static func is_object_jump_action(action_code: int) -> bool:
	return (action_code >= OBJECT_JUMP_FIRST and action_code <= OBJECT_JUMP_LAST) or \
		(action_code >= CALL_ACTION_FIRST and action_code <= CALL_ACTION_LAST)

static func profile_for_action(action_code: int) -> Array:
	if _PROFILES.has(action_code):
		return _PROFILES[action_code]
	# The pointer table aliases arguments $70-$7f and $90-$9f to the same
	# records selected by $50-$5f. Keep one copy of each ROM profile.
	if action_code >= 0x70 and action_code <= 0x7F:
		return _PROFILES.get(action_code - 0x20, [])
	if action_code >= 0x90 and action_code <= 0x9F:
		return _PROFILES.get(action_code - 0x40, [])
	return []

static func oriented_delta(profile_x: int, profile_y: int, direction: int) -> Vector2:
	match direction:
		DIRECTION_EAST:
			return Vector2(profile_x, profile_y)
		DIRECTION_WEST:
			return Vector2(-profile_x, -profile_y)
		DIRECTION_NORTH:
			return Vector2(profile_y, -profile_x)
		DIRECTION_SOUTH:
			return Vector2(-profile_y, profile_x)
	return Vector2.ZERO

static func dispatch(action_code: Variant, action_phase: Variant, direction: Variant,
		position: Variant, floor_query: Callable) -> Dictionary:
	var invalid := _validate_inputs(action_code, action_phase, direction, position, floor_query)
	if not invalid.is_empty():
		return {"ok": false, "error": invalid}
	var action := int(action_code)
	var result := dispatch_profile(action - 0x20, action, action_phase, direction, position, floor_query)
	if result.ok and result.complete:
		result["restore_collision_flags"] = true
	return result

## Advance the shared call_01_7647 implementation by its actual profile argument. High action
## families call the same routine with arguments outside the direct wrapper ranges, so their
## owners use this seam rather than copying the ROM profile tables or movement rules.
static func dispatch_profile(profile_argument: Variant, reported_action: Variant,
		action_phase: Variant, direction: Variant, position: Variant,
		floor_query: Callable) -> Dictionary:
	var invalid := _validate_profile_inputs(profile_argument, reported_action, action_phase,
		direction, position, floor_query)
	if not invalid.is_empty():
		return {"ok": false, "error": invalid}
	var argument := int(profile_argument)
	var action := int(reported_action)
	var phase := int(action_phase)
	var profile_step := step_profile(argument, phase, direction)
	if not profile_step.ok:
		return profile_step
	if profile_step.complete:
		return {"ok": true, "action": action, "action_result": 0, "complete": true,
			"direction": int(direction), "position": position, "movement": "profile_complete",
			"profile_argument": argument}
	var delta: Vector2 = profile_step.delta
	var destination: Vector3 = position + Vector3(delta.x, 0.0, delta.y) * VoxelScale.VOXEL_SIZE
	var floor_value: Variant = floor_query.call(position, destination)
	if floor_value == null:
		return {"ok": true, "action": action, "action_result": phase + 1, "complete": false,
			"direction": int(direction), "position": position, "movement": "blocked",
			"profile_argument": argument}
	return {"ok": true, "action": action, "action_result": phase + 1, "complete": false,
		"direction": int(direction), "position": Vector3(destination.x, float(floor_value), destination.z),
		"movement": "object_jump", "source_delta": profile_step.source_delta,
		"profile_argument": argument}

## The high action families clear the source collision low nibble before calling $7647 and
## ignore moveGridlessObject's collision return. They still share the exact profile lookup,
## terminal, orientation, and phase rules, but apply the delta without object-jump floor policy.
static func dispatch_unobstructed_profile(profile_argument: Variant, reported_action: Variant,
		action_phase: Variant, direction: Variant, position: Variant) -> Dictionary:
	if typeof(reported_action) != TYPE_INT or int(reported_action) < 0 or int(reported_action) > 0xFF:
		return {"ok": false, "error": "reported NPC action must be an unsigned byte"}
	if not position is Vector3 or not position.is_finite():
		return {"ok": false, "error": "call_01_7647 position must be a finite Vector3"}
	var profile_step := step_profile(profile_argument, action_phase, direction)
	if not profile_step.ok:
		return profile_step
	if profile_step.complete:
		return {"ok": true, "action": int(reported_action), "action_result": 0,
			"complete": true, "direction": int(direction), "position": position,
			"movement": "profile_complete", "profile_argument": int(profile_argument)}
	var delta: Vector2 = profile_step.delta
	return {"ok": true, "action": int(reported_action),
		"action_result": int(action_phase) + 1, "complete": false,
		"direction": int(direction),
		"position": position + Vector3(delta.x, 0.0, delta.y) * VoxelScale.VOXEL_SIZE,
		"movement": "gridless_profile", "source_delta": profile_step.source_delta,
		"profile_argument": int(profile_argument)}

static func step_profile(profile_argument: Variant, action_phase: Variant,
		direction: Variant) -> Dictionary:
	if typeof(profile_argument) != TYPE_INT or profile_for_action(int(profile_argument)).is_empty():
		return {"ok": false, "error": "call_01_7647 profile argument is not backed by a ported ROM profile"}
	if typeof(action_phase) != TYPE_INT or int(action_phase) < 0:
		return {"ok": false, "error": "call_01_7647 phase must be a non-negative integer"}
	if typeof(direction) != TYPE_INT or int(direction) not in [DIRECTION_EAST, DIRECTION_WEST,
		DIRECTION_NORTH, DIRECTION_SOUTH]:
		return {"ok": false, "error": "NPC direction must be one of the FFA direction masks"}
	var argument := int(profile_argument)
	var phase := int(action_phase)
	var profile: Array = profile_for_action(argument)
	if phase >= profile.size():
		return {"ok": false, "error": "call_01_7647 phase %d exceeds profile argument $%02x" %
			[phase, argument]}
	var raw_step: Array = profile[phase]
	if raw_step.size() == 1:
		return {"ok": true, "complete": true, "profile_argument": argument}
	var source_delta := Vector2i(int(raw_step[0]), int(raw_step[1]))
	return {"ok": true, "complete": false, "profile_argument": argument,
		"source_delta": source_delta,
		"delta": oriented_delta(source_delta.x, source_delta.y, int(direction))}

static func _validate_inputs(action_code: Variant, action_phase: Variant, direction: Variant,
		position: Variant, floor_query: Callable) -> String:
	if typeof(action_code) != TYPE_INT or not is_object_jump_action(int(action_code)):
		return "NPC action is not one of the ported $20-$3f or $44-$5f call_03_5535 wrappers"
	if typeof(action_phase) != TYPE_INT or int(action_phase) < 0:
		return "NPC object-jump phase must be a non-negative integer"
	if typeof(direction) != TYPE_INT or int(direction) not in [DIRECTION_EAST, DIRECTION_WEST,
		DIRECTION_NORTH, DIRECTION_SOUTH]:
		return "NPC direction must be one of the FFA direction masks"
	if not position is Vector3 or not position.is_finite():
		return "NPC object-jump position must be a finite Vector3"
	if not floor_query.is_valid():
		return "NPC object-jump requires the authored floor query"
	return ""

static func _validate_profile_inputs(profile_argument: Variant, reported_action: Variant,
		action_phase: Variant, direction: Variant, position: Variant,
		floor_query: Callable) -> String:
	if typeof(profile_argument) != TYPE_INT or profile_for_action(int(profile_argument)).is_empty():
		return "call_01_7647 profile argument is not backed by a ported ROM profile"
	if typeof(reported_action) != TYPE_INT or int(reported_action) < 0 or int(reported_action) > 0xFF:
		return "reported NPC action must be an unsigned byte"
	if typeof(action_phase) != TYPE_INT or int(action_phase) < 0:
		return "call_01_7647 phase must be a non-negative integer"
	if typeof(direction) != TYPE_INT or int(direction) not in [DIRECTION_EAST, DIRECTION_WEST,
		DIRECTION_NORTH, DIRECTION_SOUTH]:
		return "NPC direction must be one of the FFA direction masks"
	if not position is Vector3 or not position.is_finite():
		return "call_01_7647 position must be a finite Vector3"
	if not floor_query.is_valid():
		return "call_01_7647 requires the authored floor query"
	return ""
