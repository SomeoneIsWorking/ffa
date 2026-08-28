extends SceneTree

const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	var floor_query := Callable(self, "_floor_query")
	_test_turns_and_faces(floor_query)
	_test_steps_and_results(floor_query)
	_test_speeds_and_walks(floor_query)
	_test_opaque_and_invalid(floor_query)
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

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
	var forward := Dispatcher.dispatch(0x04, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
	_check(forward.ok and forward.action_result == 1 and not forward.complete and
		is_equal_approx(forward.position.x, VoxelScale.VOXEL_SIZE),
		"action $04 advances one shared voxel and returns the FFA moving result")
	var backward := Dispatcher.dispatch(0x05, Dispatcher.DIRECTION_NORTH, 0, Vector3.ZERO, floor_query)
	_check(backward.ok and backward.action_result == 1 and backward.position.z > 0.0,
		"action $05 uses the reversed direction on its initial phase")
	var blocked := Dispatcher.dispatch(0x04, Dispatcher.DIRECTION_EAST, 2, Vector3.ZERO, floor_query)
	_check(blocked.ok and blocked.action_result == 0 and blocked.complete,
		"action $04 completes after the FFA blocked result is presented again")
	var rejected := Dispatcher.dispatch(0x04, Dispatcher.DIRECTION_EAST, 0, Vector3(1.0, 0.0, 0.0),
		Callable(self, "_blocked_floor_query"))
	_check(rejected.ok and rejected.action_result == 2 and not rejected.complete,
		"movement collision returns the evidenced blocked action result")

func _test_speeds_and_walks(floor_query: Callable) -> void:
	var speed := Dispatcher.dispatch(0x0E, Dispatcher.DIRECTION_WEST, 0, Vector3.ZERO, floor_query)
	_check(speed.ok and speed.complete and speed.movement_speed == 4,
		"action $0e installs walk speed four")
	var default_speed := Dispatcher.dispatch(0x0F, Dispatcher.DIRECTION_WEST, 0, Vector3.ZERO, floor_query)
	_check(default_speed.ok and default_speed.speed_source == "npc_stat_record",
		"action $0f leaves default speed to the decoded NPC stat owner")
	var walk := Dispatcher.dispatch(0x12, Dispatcher.DIRECTION_WEST, 0, Vector3.ZERO, floor_query)
	_check(walk.ok and walk.movement == "walk_in_place" and walk.duration_ticks == 0x5A,
		"walk-in-place action uses its evidenced duration family")

func _test_opaque_and_invalid(floor_query: Callable) -> void:
	var opaque := Dispatcher.dispatch(0x6C, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO, floor_query)
	_check(not opaque.ok and "unported" in opaque.error,
		"object-jump actions remain refused instead of being guessed")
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
