extends SceneTree

const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	var floor_query := Callable(self, "_floor_query")
	_test_projectile_action(floor_query)
	_test_turns_and_faces(floor_query)
	_test_steps_and_results(floor_query)
	_test_speeds_and_walks(floor_query)
	_test_opaque_and_invalid(floor_query)
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_projectile_action(floor_query: Callable) -> void:
	var result := Dispatcher.dispatch(Dispatcher.ACTION_SPAWN_PROJECTILE,
		Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query, {"projectile_type": 0})
	_check(result.ok and result.complete and result.projectile_spawn_request and
		result.projectile_type == 0, "action $02 emits the decoded FFA projectile spawn request")
	var missing := Dispatcher.dispatch(Dispatcher.ACTION_SPAWN_PROJECTILE,
		Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
	_check(not missing.ok and "projectile type" in missing.error,
		"action $02 refuses to guess when its NPC projectile type is absent")

func _test_turns_and_faces(floor_query: Callable) -> void:
	var right := Dispatcher.dispatch(0x06, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
	_check(right.ok and right.direction == Dispatcher.DIRECTION_SOUTH and right.complete,
		"action $06 rotates the FFA direction clockwise")
	var left := Dispatcher.dispatch(0x07, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
	_check(left.ok and left.direction == Dispatcher.DIRECTION_NORTH and left.complete,
		"action $07 rotates the FFA direction counterclockwise")
	var reverse := Dispatcher.dispatch(0x08, Dispatcher.DIRECTION_NORTH, 0, Vector3.ZERO, floor_query)
	_check(reverse.ok and reverse.direction == Dispatcher.DIRECTION_SOUTH and reverse.complete,
		"action $08 reverses the FFA direction")
	var face := Dispatcher.dispatch(0x1F, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
	_check(face.ok and face.direction == Dispatcher.DIRECTION_SOUTH and face.complete,
		"direct face actions preserve the native action boundary")
	var clockwise := Dispatcher.dispatch(0x09, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
	_check(clockwise.ok and clockwise.direction == Dispatcher.DIRECTION_SOUTH and
		clockwise.action_result == 0x0B and not clockwise.complete,
		"action $09 begins the FFA twelve-phase clockwise turn")
	var clockwise_last := Dispatcher.dispatch(0x09, Dispatcher.DIRECTION_SOUTH, 1, Vector3.ZERO,
		floor_query)
	_check(clockwise_last.ok and clockwise_last.direction == Dispatcher.DIRECTION_WEST and
		clockwise_last.action_result == 0 and clockwise_last.complete,
		"action $09 completes its clockwise turn at the FFA terminal phase")
	var context := {"actor_source": Vector2i(100, 100), "player_source": Vector2i(110, 90)}
	var face_x := Dispatcher.dispatch(0x0A, Dispatcher.DIRECTION_SOUTH, 0, Vector3.ZERO,
		floor_query, context)
	var face_y := Dispatcher.dispatch(0x0B, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO,
		floor_query, context)
	var away_x := Dispatcher.dispatch(0x0C, Dispatcher.DIRECTION_SOUTH, 0, Vector3.ZERO,
		floor_query, context)
	var away_y := Dispatcher.dispatch(0x0D, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO,
		floor_query, context)
	_check(face_x.ok and face_x.direction == Dispatcher.DIRECTION_EAST and face_y.ok and
		face_y.direction == Dispatcher.DIRECTION_NORTH and away_x.ok and
		away_x.direction == Dispatcher.DIRECTION_WEST and away_y.ok and
		away_y.direction == Dispatcher.DIRECTION_SOUTH,
		"actions $0a-$0d face toward or away from the player on the requested axis")

func _test_steps_and_results(floor_query: Callable) -> void:
	var context := {"actor_source": Vector2i(80, 80), "object_speed": 2, "collision_flags": 0x91}
	var forward := Dispatcher.dispatch(0x04, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query, context)
	_check(forward.ok and forward.action_result == 1 and not forward.complete and
		is_equal_approx(forward.position.x, 2 * VoxelScale.VOXEL_SIZE),
		"action $04 advances the explicit source object stride and returns the moving result")
	var backward := Dispatcher.dispatch(0x05, Dispatcher.DIRECTION_NORTH, 0, Vector3.ZERO, floor_query, context)
	_check(backward.ok and backward.action_result == 1 and backward.position.z > 0.0,
		"action $05 uses the reversed direction on its initial phase")
	_check(backward.direction == Dispatcher.DIRECTION_SOUTH and backward.object_direction_byte == 0xB8,
		"backward phase zero retains the reversed runtime direction for subsequent steps")
	var continuing_context := context.duplicate()
	continuing_context.actor_source = backward.source_pixels
	var continuing := Dispatcher.dispatch(0x05, backward.direction, 1, backward.position, floor_query, continuing_context)
	_check(continuing.ok and continuing.position.z > backward.position.z and continuing.direction == 8,
		"backward phase one continues away instead of undoing the initial movement")
	var diagonal := Dispatcher.dispatch(0x05, 5, 0, Vector3.ZERO, floor_query, context)
	_check(diagonal.ok and diagonal.direction == 2 and diagonal.position.x < 0 and diagonal.position.z == 0,
		"backward diagonal initialization reverses the first source-priority axis")
	var diagonal_forward := Dispatcher.dispatch(0x04, 5, 0, Vector3.ZERO, floor_query, context)
	_check(diagonal_forward.ok and diagonal_forward.direction == 5 and diagonal_forward.position.x > 0 and
		diagonal_forward.position.z == 0 and diagonal_forward.object_direction_byte == 0x95,
		"forward diagonal retains the mask while moving on the source-priority axis")
	var blocked := Dispatcher.dispatch(0x04, Dispatcher.DIRECTION_EAST, 2, Vector3.ZERO, floor_query, context)
	_check(blocked.ok and blocked.action_result == 0 and blocked.complete,
		"action $04 completes after the FFA blocked result is presented again")
	var rejected := Dispatcher.dispatch(0x04, Dispatcher.DIRECTION_EAST, 0, Vector3(1.0, 0.0, 0.0),
		Callable(self, "_blocked_floor_query"), context)
	_check(rejected.ok and rejected.action_result == 2 and not rejected.complete,
		"movement collision returns the evidenced blocked action result")

func _test_speeds_and_walks(floor_query: Callable) -> void:
	var speed := Dispatcher.dispatch(0x0E, Dispatcher.DIRECTION_WEST, 0, Vector3.ZERO, floor_query)
	_check(speed.ok and speed.complete and speed.movement_speed == 4,
		"action $0e installs walk speed four")
	var default_speed := Dispatcher.dispatch(0x0F, Dispatcher.DIRECTION_WEST, 0, Vector3.ZERO,
		floor_query, {"movement_speed": 4, "default_movement_speed": 9})
	_check(default_speed.ok and default_speed.complete and default_speed.movement_speed == 9,
		"action $0f returns the decoded stat speed rather than mutable runtime speed")
	for invalid in [null, -1, 256, 9.0, "9"]:
		_check(not Dispatcher.dispatch(0x0F, Dispatcher.DIRECTION_WEST, 0, Vector3.ZERO,
			floor_query, {"default_movement_speed": invalid}).ok,
			"default-speed action refuses missing or malformed stat speed")
	var walk_context := {"movement_speed": 6}
	var walk := Dispatcher.dispatch(0x12, Dispatcher.DIRECTION_WEST, 0, Vector3.ZERO, floor_query,
		walk_context)
	var walk_next := Dispatcher.dispatch(0x12, Dispatcher.DIRECTION_WEST, walk.action_result,
		Vector3.ZERO, floor_query, walk_context)
	var walk_complete := Dispatcher.dispatch(0x12, Dispatcher.DIRECTION_WEST, 1, Vector3.ZERO,
		floor_query, walk_context)
	_check(walk.ok and walk.movement == "walk_in_place" and walk.duration_ticks == 0x5A and
		walk.action_result == 14 and walk_next.action_result == 13 and not walk_next.complete and
		walk_complete.complete,
		"walk-in-place action initializes and decrements its speed-scaled FFA countdown")
	var final_walk := Dispatcher.dispatch(0x12, Dispatcher.DIRECTION_WEST, 1, Vector3.ZERO,
		floor_query, walk_context)
	_check(final_walk.ok and final_walk.complete and final_walk.action_result == 0,
		"walk-in-place action completes at the FFA terminal countdown phase")
	var physics_idle := Dispatcher.dispatch(0x1B, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO,
		floor_query)
	_check(physics_idle.ok and physics_idle.complete and physics_idle.action_result == 0 and
		physics_idle.movement == "physics_idle" and physics_idle.behavior_delay == 1,
		"action $1b refreshes the FFA behavior delay without moving the NPC")

func _test_opaque_and_invalid(floor_query: Callable) -> void:
	var opaque := Dispatcher.dispatch(0x6C, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
	_check(not opaque.ok and "unported" in opaque.error,
		"object-jump actions remain refused instead of being guessed")
	for action in [0x90, 0xB0, 0xC4]:
		var high_action := Dispatcher.dispatch(action, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
		_check(not high_action.ok and "unported" in high_action.error,
			"live FFA high action $%02x remains an explicit port boundary" % action)
	for action in [0x80, 0x8F, 0xA0, 0xAF, 0xC0, 0xC3]:
		var tail_noop := Dispatcher.dispatch(action, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
		_check(tail_noop.ok and tail_noop.complete,
			"FFA sparse tail no-op action $%02x completes" % action)
	var bad_direction := Dispatcher.dispatch(0x06, 0x03, 0, Vector3.ZERO, floor_query)
	_check(not bad_direction.ok and "direction" in bad_direction.error,
		"invalid FFA direction masks are rejected")
	var bad_position := Dispatcher.dispatch(0x04, Dispatcher.DIRECTION_EAST, 0, null, floor_query)
	_check(not bad_position.ok and "position" in bad_position.error,
		"malformed native action positions are rejected")

func _floor_query(_from: Vector3, destination: Vector3) -> Variant:
	return destination.y

func _blocked_floor_query(_from: Vector3, _destination: Vector3) -> Variant:
	return null

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
