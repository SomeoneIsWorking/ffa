extends SceneTree

const Adapter = preload("res://godot/game/npc_collision_adapter.gd")

var _checks := 0
var _failures := 0
var _floor_query_calls := 0

# Independent transcription of data_01_7fac..data_01_7ffd. This deliberately does not derive from
# Adapter._PREFLIGHT_DELTAS: it falsifies the ROM-proven eight-times relationship across all 28
# public actions instead of allowing the two production uses of that table to agree with each other.
const _EXPECTED_PROFILE_XY: Array[Vector2i] = [
	Vector2i(16, 0), Vector2i(-16, 0), Vector2i(0, 16), Vector2i(0, -16),
	Vector2i(32, 0), Vector2i(-32, 0), Vector2i(0, 32), Vector2i(0, -32),
	Vector2i(16, 16), Vector2i(16, -16), Vector2i(-16, 16), Vector2i(-16, -16),
	Vector2i(64, 0), Vector2i(-64, 0), Vector2i(0, 64), Vector2i(0, -64),
	Vector2i(32, 32), Vector2i(32, -32), Vector2i(-32, 32), Vector2i(-32, -32),
	Vector2i(48, 16), Vector2i(48, -16), Vector2i(16, 48), Vector2i(16, -48),
	Vector2i(-48, 16), Vector2i(-48, -16), Vector2i(-16, 48), Vector2i(-16, -48),
]

func _init() -> void:
	var floor_query := Callable(self, "_floor_query")
	var east := Adapter.preflight(0xC4, 0x01, Vector3(4.0, 3.0, 4.0), 1, floor_query)
	_check(east.ok and east.allowed and east.nearest_8px == Vector2i(7, 6) and
		east.probe_8px == Vector2i(9, 6) and east.metatile_positions.size() == 2,
		"$5499 derives the east-facing nearest 8-pixel probe and its two metatiles")
	var south := Adapter.preflight(0xC4, 0x01, Vector3(4.0, 3.0, 4.0), 8, floor_query)
	_check(south.ok and south.allowed and south.probe_8px == Vector2i(7, 8),
		"$5499 preserves the south-facing signed offset transform")
	var no_collision := Adapter.preflight(0xC4, 0x00, Vector3(4.0, 3.0, 4.0), 1,
		Callable(self, "_rejecting_floor_query"))
	_check(no_collision.ok and no_collision.allowed and no_collision.reason == "no_collision_mode",
		"collision mode zero bypasses tile occupancy exactly as checkObjectTileCollisions does")
	var blocked_mode := Adapter.preflight(0xC4, 0x06, Vector3(4.0, 3.0, 4.0), 1, floor_query)
	_check(blocked_mode.ok and not blocked_mode.allowed and blocked_mode.reason == "blocked_collision_mode",
		"collision modes six and seven retain the evidenced unconditional block")
	var blocked_floor := Adapter.preflight(0xC4, 0x01, Vector3(4.0, 3.0, 4.0), 1,
		Callable(self, "_rejecting_floor_query"))
	_check(blocked_floor.ok and not blocked_floor.allowed and
		blocked_floor.reason == "authored_floor_occupancy",
		"nonzero collision modes consult authored occupancy instead of accepting a missing floor")
	var boundary := Adapter.preflight(0xD1, 0x01, Vector3(0.0, 3.0, 0.0), 2, floor_query)
	_check(boundary.ok and not boundary.allowed and boundary.reason == "playfield_boundary",
		"the 20x16 collision field rejects probes outside its bounded edge")
	var high_family := Adapter.preflight(0x90, 0x00, Vector3(4.0, 3.0, 4.0), 1, floor_query)
	_check(high_family.ok and high_family.allowed,
		"the shared $5499 owner accepts the live $90-$9f family")
	var malformed := Adapter.preflight(0x20, 0x01, Vector3.ZERO, 1, floor_query)
	_check(not malformed.ok and "requires" in malformed.error,
		"the adapter refuses action families that do not call $5499")
	var movement := Adapter.dispatch_alternate(0xC4, 0, 0x01, Vector3(4.0, 3.0, 4.0), 1,
		floor_query)
	_check(movement.ok and not movement.complete and movement.action_result == 1 and
		movement.profile_argument == 0xA4 and movement.profile_address == 0x7FAC and
		movement.source_delta == Vector2i(16, 0) and movement.position == Vector3(5.0, 3.0, 4.0),
		"$c4 selects the $a4 one-step profile and applies its exact east-facing source delta")
	var diagonal := Adapter.dispatch_alternate(0xDF, 0, 0x01, Vector3(4.0, 3.0, 4.0), 8,
		floor_query)
	_check(diagonal.ok and diagonal.profile_argument == 0xBF and diagonal.profile_address == 0x7FFD and
		diagonal.source_delta == Vector2i(-16, -48) and diagonal.position == Vector3(7.0, 3.0, 3.0),
		"$df selects the last $bf profile and preserves its signed south-facing displacement")
	var terminal := Adapter.dispatch_alternate(0xC4, 1, 0x01, Vector3.ZERO, 1,
		Callable(self, "_counting_floor_query"))
	_check(terminal.ok and terminal.complete and terminal.action_result == 0 and
		terminal.movement == "profile_complete" and not terminal.has("collision_preflight") and
		_floor_query_calls == 0,
		"the second phase consumes $80 without repeating $5499 preflight")
	var blocked_action := Adapter.dispatch_alternate(0xC4, 0, 0x01, Vector3(4.0, 3.0, 4.0), 1,
		Callable(self, "_rejecting_floor_query"))
	_check(blocked_action.ok and blocked_action.complete and blocked_action.action_result == 0 and
		blocked_action.position == Vector3(4.0, 3.0, 4.0) and
		blocked_action.movement == "preflight_blocked",
		"a blocked phase-zero preflight completes without inventing profile movement")
	var invalid_phase := Adapter.dispatch_alternate(0xC4, 2, 0x01, Vector3.ZERO, 1, floor_query)
	_check(not invalid_phase.ok and "phase" in invalid_phase.error,
		"the adapter refuses phases beyond the profile's movement pair and terminal byte")
	var negative_phase := Adapter.dispatch_alternate(0xC4, -1, 0x01, Vector3.ZERO, 1, floor_query)
	_check(not negative_phase.ok and "phase" in negative_phase.error,
		"the adapter refuses a negative action phase")
	_test_all_profiles(floor_query)
	_test_profile_directions(floor_query)
	print("npc_collision_adapter_self_test: %d checks run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_all_profiles(floor_query: Callable) -> void:
	for index in _EXPECTED_PROFILE_XY.size():
		var expected: Vector2i = _EXPECTED_PROFILE_XY[index]
		var preflight_delta := Vector2i(expected.x / Adapter.PROFILE_PIXEL_SCALE,
			expected.y / Adapter.PROFILE_PIXEL_SCALE)
		var position := Vector3(float(10 - preflight_delta.x) / 2.0, 3.0,
			float(9 - preflight_delta.y) / 2.0)
		var action := Adapter.ALTERNATE_ACTION_FIRST + index
		var result := Adapter.dispatch_alternate(action, 0, 0, position, 1, floor_query)
		var expected_position := position + Vector3(expected.x, 0.0, expected.y) / 16.0
		_check(result.ok and result.source_delta == expected and
			result.profile_argument == Adapter.ALTERNATE_PROFILE_ARGUMENT_FIRST + index and
			result.profile_address == Adapter.ALTERNATE_PROFILE_FIRST_ADDRESS +
				index * Adapter.ALTERNATE_PROFILE_STRIDE and result.position == expected_position,
			"alternate action $%02x matches its independent ROM profile record" % action)

func _test_profile_directions(floor_query: Callable) -> void:
	var expected_positions := {
		1: Vector3(6.0, 3.0, 4.0),
		2: Vector3(4.0, 3.0, 4.0),
		4: Vector3(5.0, 3.0, 3.0),
		8: Vector3(5.0, 3.0, 5.0),
	}
	for direction in expected_positions:
		var result := Adapter.dispatch_alternate(0xC4, 0, 0, Vector3(5.0, 3.0, 4.0),
			direction, floor_query)
		_check(result.ok and result.position == expected_positions[direction],
			"$c4 applies the ROM gridless transform for direction $%02x" % direction)

func _floor_query(_from: Vector3, destination: Vector3) -> Variant:
	return destination.y

func _rejecting_floor_query(_from: Vector3, _destination: Vector3) -> Variant:
	return null

func _counting_floor_query(_from: Vector3, destination: Vector3) -> Variant:
	_floor_query_calls += 1
	return destination.y

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
