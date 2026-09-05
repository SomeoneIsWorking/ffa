class_name FfaNpcActionDispatcher
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## Directly ported entries from npcActionJumptable at bank03:$4c55. The $44-$5f wrappers call
## the separately-owned call_01_7647 profile subsystem, and the $64-$7f wrappers call
## objectJumpHandler; this dispatcher owns only the direct action functions and refuses them.
const ACTION_STEP_FORWARD: int = 0x04
## bank03:$4c59 calls npcSpawnProjectile; the action itself completes after the spawn attempt.
const ACTION_SPAWN_PROJECTILE: int = 0x02
const ACTION_STEP_BACKWARD: int = 0x05
const ACTION_TURN_RIGHT: int = 0x06
const ACTION_TURN_LEFT: int = 0x07
const ACTION_REVERSE: int = 0x08
const ACTION_TURN_CLOCKWISE: int = 0x09
const ACTION_FACE_PLAYER_X: int = 0x0A
const ACTION_FACE_PLAYER_Y: int = 0x0B
const ACTION_FACE_AWAY_X: int = 0x0C
const ACTION_FACE_AWAY_Y: int = 0x0D
const ACTION_WALK_SPEED_4: int = 0x0E
const ACTION_WALK_SPEED_DEFAULT: int = 0x0F
const ACTION_WALK_IN_PLACE_FIRST: int = 0x10
const ACTION_WALK_IN_PLACE_LAST: int = 0x15
const ACTION_FACE_EAST: int = 0x1C
const ACTION_FACE_WEST: int = 0x1D
const ACTION_FACE_NORTH: int = 0x1E
const ACTION_FACE_SOUTH: int = 0x1F
## bank03:$4eb5 writes NPC runtime +1 to $01, calls processPhysicsForObject with A=$00, and returns.
const ACTION_PHYSICS_IDLE: int = 0x1B
const ACTION_NOOP_FIRST: int = 0x00
const ACTION_NOOP_MIDDLE_FIRST: int = 0x16
const ACTION_NOOP_MIDDLE_LAST: int = 0x1A
const ACTION_NOOP_WRAPPER_GAP_FIRST: int = 0x40
const ACTION_NOOP_WRAPPER_GAP_LAST: int = 0x43
const ACTION_NOOP_HIGH_FIRST: int = 0x60
const ACTION_NOOP_HIGH_LAST: int = 0x63
const ACTION_NOOP_TAIL_FIRST: int = 0x80
const ACTION_NOOP_TAIL_FIRST_LAST: int = 0x8F
const ACTION_NOOP_TAIL_MIDDLE_FIRST: int = 0xA0
const ACTION_NOOP_TAIL_MIDDLE_LAST: int = 0xAF
const ACTION_NOOP_TAIL_FINAL_FIRST: int = 0xC0
const ACTION_NOOP_TAIL_FINAL_LAST: int = 0xC3

const DIRECTION_EAST: int = 0x01
const DIRECTION_WEST: int = 0x02
const DIRECTION_NORTH: int = 0x04
const DIRECTION_SOUTH: int = 0x08
const ACTION_PHASE_BLOCKED: int = 0x02

static func dispatch(action_code: Variant, direction: Variant, action_phase: Variant,
		position: Variant, floor_query: Callable, context: Dictionary = {}) -> Dictionary:
	var invalid := _validate_inputs(action_code, direction, action_phase, position, floor_query, context)
	if not invalid.is_empty():
		return _failure(invalid)
	var action := int(action_code)
	var facing := int(direction)
	var phase := int(action_phase)
	if _is_noop_action(action):
		return _complete(facing, position)
	if action == ACTION_SPAWN_PROJECTILE:
		var projectile_type: Variant = context.get("projectile_type", null)
		if typeof(projectile_type) != TYPE_INT or int(projectile_type) < 0 or int(projectile_type) > 0xFF:
			return _failure("projectile action requires the decoded NPC projectile type")
		return {"ok": true, "action": action, "action_result": 0, "complete": true,
			"direction": facing, "position": position, "projectile_spawn_request": true,
			"projectile_type": int(projectile_type)}
	if action == ACTION_STEP_FORWARD:
		return _step(facing, phase, position, floor_query, false)
	if action == ACTION_STEP_BACKWARD:
		return _step(facing, phase, position, floor_query, true)
	if action == ACTION_TURN_RIGHT:
		return _complete(_rotate_right(facing), position)
	if action == ACTION_TURN_LEFT:
		return _complete(_rotate_left(facing), position)
	if action == ACTION_REVERSE:
		return _complete(_reverse(facing), position)
	if action == ACTION_TURN_CLOCKWISE:
		return _turn_clockwise(facing, phase, position)
	if action == ACTION_FACE_PLAYER_X:
		return _face_player_axis(position, facing, context, true, false)
	if action == ACTION_FACE_PLAYER_Y:
		return _face_player_axis(position, facing, context, false, false)
	if action == ACTION_FACE_AWAY_X:
		return _face_player_axis(position, facing, context, true, true)
	if action == ACTION_FACE_AWAY_Y:
		return _face_player_axis(position, facing, context, false, true)
	if action == ACTION_WALK_SPEED_4:
		return _speed(4, facing, position)
	if action == ACTION_WALK_SPEED_DEFAULT:
		var default_speed: Variant = context.get("default_movement_speed", null)
		if typeof(default_speed) != TYPE_INT or int(default_speed) < 0 or int(default_speed) > 0xFF:
			return _failure("default-speed action requires the decoded unsigned-byte NPC stat speed")
		return _speed(int(default_speed), facing, position)
	if action == ACTION_PHYSICS_IDLE:
		return {"ok": true, "action": action, "action_result": 0, "complete": true,
			"direction": facing, "position": position, "movement": "physics_idle",
			"behavior_delay": 1}
	if action >= ACTION_WALK_IN_PLACE_FIRST and action <= ACTION_WALK_IN_PLACE_LAST:
		return _walk_in_place(action, facing, phase, position, context)
	if action == ACTION_FACE_EAST:
		return _complete(DIRECTION_EAST, position)
	if action == ACTION_FACE_WEST:
		return _complete(DIRECTION_WEST, position)
	if action == ACTION_FACE_NORTH:
		return _complete(DIRECTION_NORTH, position)
	if action == ACTION_FACE_SOUTH:
		return _complete(DIRECTION_SOUTH, position)
	return _failure("action $%02x requires an unported FFA action subsystem" % action)

static func _step(direction: int, phase: int, position: Vector3, floor_query: Callable,
		backward: bool) -> Dictionary:
	if phase == ACTION_PHASE_BLOCKED:
		return {"ok": true, "action_result": 0, "complete": true, "direction": direction,
			"position": position, "movement": "blocked"}
	var movement_direction := _reverse(direction) if backward and phase == 0 else direction
	var delta := _direction_vector(movement_direction) * VoxelScale.VOXEL_SIZE
	var destination := position + delta
	var floor_value: Variant = floor_query.call(position, destination)
	if floor_value == null:
		return {"ok": true, "action_result": ACTION_PHASE_BLOCKED, "complete": false,
			"direction": direction, "position": position, "movement": "blocked"}
	return {"ok": true, "action_result": 1, "complete": false, "direction": direction,
		"position": Vector3(destination.x, float(floor_value), destination.z),
		"movement": "backward" if backward else "forward"}

static func _speed(speed: int, direction: int, position: Vector3) -> Dictionary:
	return {"ok": true, "action_result": 0, "complete": true, "direction": direction,
		"position": position, "movement_speed": speed}

static func _walk_in_place(action: int, direction: int, phase: int, position: Vector3,
		context: Dictionary) -> Dictionary:
	var duration_ticks: int = (action - 0x0F) * 0x1E
	var movement_speed: int = int(context.get("movement_speed", 1))
	if movement_speed <= 0:
		return _failure("walk-in-place action requires a positive NPC movement speed")
	var countdown: int = phase
	if countdown == 0:
		countdown = (duration_ticks + movement_speed - 1) / movement_speed
	var next_phase: int = countdown - 1
	return {"ok": true, "action_result": next_phase, "complete": next_phase == 0,
		"direction": direction, "position": position, "movement": "walk_in_place",
		"duration_ticks": duration_ticks, "countdown": next_phase,
		"pending_pose_selector": next_phase & 1}

static func _turn_clockwise(direction: int, phase: int, position: Vector3) -> Dictionary:
	var next_phase := 0x0B if phase == 0 else phase - 1
	return {"ok": true, "action_result": next_phase, "complete": next_phase == 0,
		"direction": _rotate_right(direction), "position": position, "movement": "turn_clockwise"}

static func _face_player_axis(position: Vector3, direction: int, context: Dictionary,
		horizontal: bool, away: bool) -> Dictionary:
	var actor_source: Variant = context.get("actor_source", null)
	var player_source: Variant = context.get("player_source", null)
	if not actor_source is Vector2i or not player_source is Vector2i:
		return _failure("player-facing action requires authored actor/player source coordinates")
	var positive: bool = player_source.x > actor_source.x if horizontal else player_source.y > actor_source.y
	if away:
		positive = not positive
	var chosen := DIRECTION_EAST if positive else DIRECTION_WEST
	if not horizontal:
		chosen = DIRECTION_SOUTH if positive else DIRECTION_NORTH
	return _complete(chosen, position)

static func _complete(direction: int, position: Vector3) -> Dictionary:
	return {"ok": true, "action_result": 0, "complete": true, "direction": direction,
		"position": position}

static func _is_noop_action(action: int) -> bool:
	return action == ACTION_NOOP_FIRST or \
		(action >= ACTION_NOOP_MIDDLE_FIRST and action <= ACTION_NOOP_MIDDLE_LAST) or \
		(action >= ACTION_NOOP_WRAPPER_GAP_FIRST and action <= ACTION_NOOP_WRAPPER_GAP_LAST) or \
		(action >= ACTION_NOOP_HIGH_FIRST and action <= ACTION_NOOP_HIGH_LAST) or \
		(action >= ACTION_NOOP_TAIL_FIRST and action <= ACTION_NOOP_TAIL_FIRST_LAST) or \
		(action >= ACTION_NOOP_TAIL_MIDDLE_FIRST and action <= ACTION_NOOP_TAIL_MIDDLE_LAST) or \
		(action >= ACTION_NOOP_TAIL_FINAL_FIRST and action <= ACTION_NOOP_TAIL_FINAL_LAST)

static func _direction_vector(direction: int) -> Vector3:
	match direction:
		DIRECTION_EAST:
			return Vector3.RIGHT
		DIRECTION_WEST:
			return Vector3.LEFT
		DIRECTION_NORTH:
			return Vector3.FORWARD
		DIRECTION_SOUTH:
			return Vector3.BACK
	return Vector3.ZERO

static func _rotate_right(direction: int) -> int:
	match direction:
		DIRECTION_EAST:
			return DIRECTION_SOUTH
		DIRECTION_WEST:
			return DIRECTION_NORTH
		DIRECTION_NORTH:
			return DIRECTION_EAST
	return DIRECTION_WEST

static func _rotate_left(direction: int) -> int:
	match direction:
		DIRECTION_EAST:
			return DIRECTION_NORTH
		DIRECTION_WEST:
			return DIRECTION_SOUTH
		DIRECTION_NORTH:
			return DIRECTION_WEST
	return DIRECTION_EAST

static func _reverse(direction: int) -> int:
	match direction:
		DIRECTION_EAST:
			return DIRECTION_WEST
		DIRECTION_WEST:
			return DIRECTION_EAST
		DIRECTION_NORTH:
			return DIRECTION_SOUTH
	return DIRECTION_NORTH

static func _validate_inputs(action_code: Variant, direction: Variant, action_phase: Variant,
		position: Variant, floor_query: Callable, context: Dictionary) -> String:
	for value in [action_code, direction, action_phase]:
		if not value is int:
			return "NPC action code, direction, and phase must be integers"
	if int(action_code) < 0 or int(action_code) > 0xFF:
		return "NPC action code must be an unsigned byte"
	if int(direction) not in [DIRECTION_EAST, DIRECTION_WEST, DIRECTION_NORTH, DIRECTION_SOUTH]:
		return "NPC direction must be one of the FFA direction masks"
	if int(action_phase) < 0 or int(action_phase) > 0xFF:
		return "NPC action phase must be an unsigned byte"
	if not position is Vector3:
		return "NPC action position must be a Vector3"
	if not floor_query.is_valid():
		return "NPC movement action requires a valid floor query"
	return ""

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
