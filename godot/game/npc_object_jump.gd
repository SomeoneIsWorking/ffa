class_name FfaNpcObjectJump
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## Native port of the common NPC jump profiles reached by call_03_5535 at bank03:$5535.
## That wrapper calls call_01_7647, which consumes one signed Y/X delta pair per action
## phase and returns the next phase.  The final $80 profile byte completes the action.
## These are behavior constants, not extracted game content; the source anchors are kept here
## so changes can be checked against bank01_player.asm.
const OBJECT_JUMP_FIRST: int = 0x6C
const OBJECT_JUMP_LAST: int = 0x7B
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
	0x6C: _PROFILE_797D, 0x6D: _PROFILE_799A, 0x6E: _PROFILE_79C5, 0x6F: _PROFILE_79E2,
	0x70: _PROFILE_7C21, 0x71: _PROFILE_799A, 0x72: _PROFILE_7C66, 0x73: _PROFILE_7CAB,
	0x74: _PROFILE_7CF0, 0x75: _PROFILE_7D35, 0x76: _PROFILE_79C5, 0x77: _PROFILE_79E2,
	0x78: _PROFILE_7D7A, 0x79: _PROFILE_7DBF, 0x7A: _PROFILE_7E04, 0x7B: _PROFILE_7E49,
}

static func is_object_jump_action(action_code: int) -> bool:
	return action_code >= OBJECT_JUMP_FIRST and action_code <= OBJECT_JUMP_LAST

static func dispatch(action_code: Variant, action_phase: Variant, direction: Variant,
		position: Variant, floor_query: Callable) -> Dictionary:
	var invalid := _validate_inputs(action_code, action_phase, direction, position, floor_query)
	if not invalid.is_empty():
		return {"ok": false, "error": invalid}
	var action := int(action_code)
	var phase := int(action_phase)
	var profile: Array = _PROFILES[action]
	if phase >= profile.size():
		return {"ok": false, "error": "object-jump phase %d exceeds profile $%02x" % [phase, action]}
	var step: Array = profile[phase]
	if step.size() == 1:
		return {"ok": true, "action": action, "action_result": 0, "complete": true,
			"direction": int(direction), "position": position, "movement": "profile_complete"}
	var delta := _oriented_delta(int(step[0]), int(step[1]), int(direction))
	var destination: Vector3 = position + Vector3(delta.x, 0.0, delta.y) * VoxelScale.VOXEL_SIZE
	var floor_value: Variant = floor_query.call(position, destination)
	if floor_value == null:
		return {"ok": true, "action": action, "action_result": phase + 1, "complete": false,
			"direction": int(direction), "position": position, "movement": "blocked"}
	return {"ok": true, "action": action, "action_result": phase + 1, "complete": false,
		"direction": int(direction), "position": Vector3(destination.x, float(floor_value), destination.z),
		"movement": "object_jump", "source_delta": Vector2i(int(step[1]), int(step[0]))}

static func _oriented_delta(profile_y: int, profile_x: int, direction: int) -> Vector2:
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

static func _validate_inputs(action_code: Variant, action_phase: Variant, direction: Variant,
		position: Variant, floor_query: Callable) -> String:
	if typeof(action_code) != TYPE_INT or not is_object_jump_action(int(action_code)):
		return "NPC action is not one of the ported $6c-$7b object-jump wrappers"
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
