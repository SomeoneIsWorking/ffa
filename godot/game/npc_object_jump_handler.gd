class_name FfaNpcObjectJumpHandler
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const ObjectJump = preload("res://godot/game/npc_object_jump.gd")

## Native port of bank01:$76ab objectJumpHandler, reached by bank03:$51d1-$523d for
## action codes $64-$7f. The handler selects the base profile from the underlying
## index ($44-$5f), then subtracts the selected secondary profile byte from the
## oriented Y delta on each phase.
const HANDLER_FIRST: int = 0x64
const HANDLER_LAST: int = 0x7F
const OBJECT_JUMP_HANDLER_ADDRESS: int = 0x76AB
const SECONDARY_PROFILE_792F_ADDRESS: int = 0x792F
const SECONDARY_PROFILE_7941_ADDRESS: int = 0x7941
const SECONDARY_PROFILE_795A_ADDRESS: int = 0x795A

const _SECONDARY_PROFILE_792F: Array = []  # taken out of the history: it was the ROM's
const _SECONDARY_PROFILE_7941: Array = []  # taken out of the history: it was the ROM's
const _SECONDARY_PROFILE_795A: Array = []  # taken out of the history: it was the ROM's

static func is_handler_action(action_code: int) -> bool:
	return action_code >= HANDLER_FIRST and action_code <= HANDLER_LAST

static func dispatch(action_code: Variant, action_phase: Variant, direction: Variant,
		position: Variant, floor_query: Callable) -> Dictionary:
	var invalid := _validate_inputs(action_code, action_phase, direction, position, floor_query)
	if not invalid.is_empty():
		return {"ok": false, "error": invalid}
	var action := int(action_code)
	var phase := int(action_phase)
	var profile_index := action - 0x20
	var base_profile: Array = ObjectJump.profile_for_action(profile_index)
	if base_profile.is_empty():
		return {"ok": false, "error": "objectJumpHandler has no base profile for action $%02x" % action}
	var secondary_profile: Array = _secondary_profile(profile_index)
	if phase >= base_profile.size() or phase >= secondary_profile.size():
		return {"ok": false, "error": "objectJumpHandler phase %d exceeds action $%02x" % [phase, action]}
	var step: Array = base_profile[phase]
	if step.size() == 1:
		return {"ok": true, "action": action, "action_result": 0, "complete": true,
			"direction": int(direction), "position": position, "movement": "profile_complete",
			"restore_collision_flags": true}
	var delta := ObjectJump.oriented_delta(int(step[0]), int(step[1]), int(direction))
	delta.y -= int(secondary_profile[phase])
	var destination: Vector3 = position + Vector3(delta.x, 0.0, delta.y) * VoxelScale.VOXEL_SIZE
	var floor_value: Variant = floor_query.call(position, destination)
	if floor_value == null:
		return {"ok": true, "action": action, "action_result": phase + 1, "complete": false,
			"direction": int(direction), "position": position, "movement": "blocked"}
	return {"ok": true, "action": action, "action_result": phase + 1, "complete": false,
		"direction": int(direction), "position": Vector3(destination.x, float(floor_value), destination.z),
		"movement": "object_jump_handler", "source_delta": Vector2i(delta.x, delta.y)}

static func _validate_inputs(action_code: Variant, action_phase: Variant, direction: Variant,
		position: Variant, floor_query: Callable) -> String:
	if typeof(action_code) != TYPE_INT or not is_handler_action(int(action_code)):
		return "NPC action is not one of the ported $64-$7f objectJumpHandler actions"
	if typeof(action_phase) != TYPE_INT or int(action_phase) < 0:
		return "NPC objectJumpHandler phase must be a non-negative integer"
	if typeof(direction) != TYPE_INT or int(direction) not in [ObjectJump.DIRECTION_EAST,
		ObjectJump.DIRECTION_WEST, ObjectJump.DIRECTION_NORTH, ObjectJump.DIRECTION_SOUTH]:
		return "NPC direction must be one of the FFA direction masks"
	if not position is Vector3 or not position.is_finite():
		return "NPC objectJumpHandler position must be a finite Vector3"
	if not floor_query.is_valid():
		return "NPC objectJumpHandler requires the authored floor query"
	return ""

static func _secondary_profile(profile_index: int) -> Array:
	match profile_index & 0x1F:
		0x04, 0x05, 0x06, 0x07:
			return _SECONDARY_PROFILE_792F
		0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F:
			return _SECONDARY_PROFILE_7941
		_:
			return _SECONDARY_PROFILE_795A
