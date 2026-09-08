extends SceneTree

const Cadenced = preload("res://godot/game/npc_cadenced_motion.gd")
const Melee = preload("res://godot/game/npc_melee_motion.gd")
const Profiles = preload("res://godot/game/npc_object_jump.gd")
const Actor = preload("res://godot/game/native_npc_actor.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")

const _PAIR_COUNTS: Array = [34, 21, 34, 34, 34, 34, 14, 21, 34, 34, 34, 34, 14, 21, 14, 21]
const _PROFILE_SUMS: Array[Vector2i] = [
	Vector2i(64, 0), Vector2i(24, 24), Vector2i(0, 64), Vector2i(0, -64),
	Vector2i(32, 32), Vector2i(32, -32), Vector2i(16, -16), Vector2i(24, -24),
	Vector2i(48, 16), Vector2i(48, -16), Vector2i(16, 48), Vector2i(16, -48),
	Vector2i(16, 16), Vector2i(24, 24), Vector2i(16, -16), Vector2i(24, -24),
]
const _POSE_TABLE: Array = [
	0, 0, 1, 1, 3, 3, 3, 3, 0, 0x80, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0x83, 3, 3, 1, 1, 0, 0, 0,
]
const _CADENCE_PAIRS: Array[Vector2i] = [
	Vector2i(0, 4), Vector2i(0, 4), Vector2i(0, 4), Vector2i(0, 4),
	Vector2i(1, 1), Vector2i(1, 1), Vector2i(1, 1), Vector2i(1, 1),
	Vector2i(4, 0), Vector2i(4, 0), Vector2i(4, 0), Vector2i(4, 0),
	Vector2i(4, 0), Vector2i(4, 0), Vector2i(4, 0), Vector2i(4, 0),
	Vector2i(4, 0), Vector2i(4, 0), Vector2i(4, 0), Vector2i(4, 0),
	Vector2i(4, 0), Vector2i(4, 0), Vector2i(4, 0), Vector2i(4, 0),
	Vector2i(4, 0), Vector2i(4, 0), Vector2i(1, 1), Vector2i(1, 1),
	Vector2i(1, 1), Vector2i(1, 1), Vector2i(0, 4), Vector2i(0, 4),
	Vector2i(0, 4), Vector2i(0, 4),
]

var _checks := 0
var _failures := 0
var _floor_calls := 0

func _init() -> void:
	_test_profile_aliases_and_phases()
	_test_cadenced_lifecycle()
	_test_melee_lifecycle()
	_test_actor_state_and_coordinate_domain()
	print("npc_high_motion_self_test: %d checks run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_profile_aliases_and_phases() -> void:
	for index in 16:
		var argument_70 := 0x70 + index
		var argument_90 := 0x90 + index
		var profile_70: Array = Profiles.profile_for_action(argument_70)
		var profile_90: Array = Profiles.profile_for_action(argument_90)
		var sum := Vector2i.ZERO
		for phase in _PAIR_COUNTS[index]:
			var raw_step: Array = profile_70[phase]
			sum += Vector2i(int(raw_step[0]), int(raw_step[1]))
			var direct := Profiles.dispatch_unobstructed_profile(argument_70, 0x90 + index,
				phase, Profiles.DIRECTION_EAST, Vector3.ZERO)
			_check(direct.ok and not direct.complete and direct.action_result == phase + 1 and
				direct.source_delta == Vector2i(int(raw_step[0]), int(raw_step[1])),
				"$70 profile alias %02x advances exact phase %d" % [argument_70, phase])
		_check(profile_70 == profile_90 and profile_70.size() == _PAIR_COUNTS[index] + 1 and
			profile_70[-1] == [0x80] and sum == _PROFILE_SUMS[index],
			"profile arguments $%02x/$%02x alias one exact ROM stream" % [argument_70, argument_90])
		var terminal := Profiles.dispatch_unobstructed_profile(argument_90, 0xB0 + index,
			_PAIR_COUNTS[index], Profiles.DIRECTION_EAST, Vector3.ZERO)
		_check(terminal.ok and terminal.complete and terminal.action_result == 0,
			"$90 profile alias %02x consumes its terminal" % argument_90)
	var direction_step := Profiles.step_profile(0x70, 0, Profiles.DIRECTION_NORTH)
	_check(direction_step.ok and direction_step.source_delta == Vector2i(2, 0) and
		direction_step.delta == Vector2(0, -2), "shared profile orientation preserves north rotation")

func _test_cadenced_lifecycle() -> void:
	for input_phase in 35:
		var result := Cadenced.dispatch(0x90, input_phase, 0, 6, 0,
			Profiles.DIRECTION_EAST, Vector3(4.0, 0.0, 4.0), Vector2i(64, 64),
			Callable(self, "_floor_query"))
		var returned_phase := 0 if input_phase == 34 else input_phase + 1
		var pair: Vector2i = _CADENCE_PAIRS[33 if returned_phase == 0 else returned_phase - 1]
		var expected_delay := pair.y if pair.x == 0 else pair.x
		var expected_toggles := 2 if pair.x == 0 else 1
		_check(result.ok and result.action_result == returned_phase and
			result.behavior_delay == expected_delay and
			result.coordinate_toggle_count == expected_toggles and
			result.complete == (returned_phase == 0),
			"cadenced phase %d applies its exact delay pair and internal repeat" % returned_phase)
	var held := Cadenced.dispatch(0x90, 1, 2, 6, 0, Profiles.DIRECTION_EAST,
		Vector3.ZERO, Vector2i.ZERO, Callable(self, "_floor_query"))
	_check(held.ok and held.action_result == 1 and held.action_counter == 0 and
		held.position == Vector3.ZERO, "cadence counter delays profile advancement and resets at speed")
	var moved := Cadenced.dispatch(0x91, 0, 0, 9, 0, Profiles.DIRECTION_EAST,
		Vector3(5.0, 0.0, 5.0), Vector2i(80, 80), Callable(self, "_floor_query"))
	_check(moved.ok and moved.action_result == 1 and moved.position == Vector3(5.125, 0.0, 5.0),
		"cadence dispatch publishes the shared profile's updated position")
	var recurred := Cadenced.dispatch(0x90, 9, 1, 4, 0, Profiles.DIRECTION_EAST,
		Vector3(5.0, 0.0, 5.0), Vector2i(80, 80), Callable(self, "_floor_query"))
	_check(recurred.ok and recurred.action_result == 10 and recurred.action_counter == 1 and
		recurred.behavior_delay == 4 and recurred.coordinate_toggle_count == 2 and
		recurred.position == Vector3(5.125, 0.0, 5.0),
		"zero delay after counter reset recursively advances the complete cadence routine")
	var blocked := Cadenced.dispatch(0x90, 0, 9, 6, 1, Profiles.DIRECTION_EAST,
		Vector3(4.0, 0.0, 4.0), Vector2i(64, 64), Callable(self, "_rejecting_floor_query"))
	_check(blocked.ok and blocked.complete and blocked.action_counter == 9 and
		blocked.coordinate_toggle_count == 0, "blocked cadence preflight mutates no private state")

func _test_melee_lifecycle() -> void:
	_floor_calls = 0
	for input_phase in 35:
		var result := Melee.dispatch(0xB0, input_phase, 1, Profiles.DIRECTION_EAST,
			Vector3(4.0, 0.0, 4.0), Vector2i(64, 64), Callable(self, "_counting_floor_query"))
		var returned_phase := 0 if input_phase == 34 else input_phase + 1
		var effect := int(_POSE_TABLE[returned_phase])
		_check(result.ok and result.action_result == returned_phase and
			result.pending_pose_selector == (effect & 0x7F) and
			result.coordinate_toggle_count == (1 if (effect & 0x80) != 0 else 0) and
			result.complete == (returned_phase == 0),
			"melee returned phase %d applies the exact $53b7 byte" % returned_phase)
	_check(_floor_calls == 2, "melee profile uses two phase-zero preflight probes and no destination-floor queries")
	var blocked := Melee.dispatch(0xB0, 0, 1, Profiles.DIRECTION_EAST,
		Vector3(4.0, 0.0, 4.0), Vector2i(64, 64), Callable(self, "_rejecting_floor_query"))
	_check(blocked.ok and blocked.complete and not blocked.has("pending_pose_selector") and
		blocked.position == Vector3(4.0, 0.0, 4.0),
		"blocked melee preflight leaves pose and position untouched")
	var moved := Melee.dispatch(0xB1, 0, 1, Profiles.DIRECTION_EAST,
		Vector3(5.0, 0.0, 5.0), Vector2i(80, 80), Callable(self, "_floor_query"))
	_check(moved.ok and moved.action_result == 1 and moved.position == Vector3(5.125, 0.0, 5.0),
		"melee dispatch publishes the shared profile's updated position")
	for index in 16:
		var cadenced := Cadenced.dispatch(0x90 + index, 0, 0, 6, 0,
			Profiles.DIRECTION_EAST, Vector3(4.0, 0.0, 4.0), Vector2i(64, 64),
			Callable(self, "_floor_query"))
		var melee := Melee.dispatch(0xB0 + index, 0, 0, Profiles.DIRECTION_EAST,
			Vector3(4.0, 0.0, 4.0), Vector2i(64, 64), Callable(self, "_floor_query"))
		_check(cadenced.ok and cadenced.profile_argument == 0x70 + index and
			melee.ok and melee.profile_argument == 0x90 + index,
			"public high wrappers %02x/%02x preserve their exact profile arguments" %
				[0x90 + index, 0xB0 + index])

func _test_actor_state_and_coordinate_domain() -> void:
	var target := _target(1, 6)
	var random := RandomState.new(PackedByteArray([0]), 0, 0)
	var created := Actor.create(target, Vector3(4.0, 0.0, 4.0), Profiles.DIRECTION_EAST,
		Callable(self, "_floor_query"), random, -1, PackedByteArray(), {}, 0x91,
		PackedByteArray([0, 1, 1, 2, 2, 2]))
	_check(created.ok, "high-motion actor accepts decoded pose-selector bytes")
	if not created.ok:
		return
	var actor: RefCounted = created.actor
	actor.selected_behavior_index = 1
	actor.current_action = 0xB0
	actor.action_phase = 8
	var toggled: Dictionary = actor.tick(Vector2i(64, 64), Vector2i.ZERO, 1)
	_check(toggled.ok and actor.coordinate_high_bits_toggled and actor.action_phase == 9 and
		actor.target_state.pending_pose_selector == 0,
		"returned melee phase 9 stores its next-tick pose and toggles local coordinate high bits")
	var presentation: Dictionary = actor.sync_presentation_source(Vector2i(66, 64))
	_check(presentation.ok and presentation.source_pixels == Vector2i(194, 192) and
		actor.presentation_position - actor.position == Vector3(8.0, 0.0, 8.0),
		"$8080 stays in modulo-256 room-local coordinates instead of moving authored gameplay state")
	_check(actor.target_state.set_pending_pose_selector(3) and actor.target_state.set_behavior_delay(1),
		"pose timing fixture installs the pending selector")
	var consumed: Dictionary = actor.tick(Vector2i(66, 64), Vector2i.ZERO, 1)
	_check(consumed.ok and actor.presentation_pose_row == 2 and
		actor.target_state.pending_pose_selector == 0 and actor._npc_source == Vector2i(194, 192),
		"the next tick rebuilds toggled runtime bytes from authoritative room-local source coordinates")

	var collision_actor_result := Actor.create(_target(1, 1), Vector3(4.0, 0.0, 4.0),
		Profiles.DIRECTION_EAST, Callable(self, "_floor_query"), random, -1,
		PackedByteArray(), {}, 0x91, PackedByteArray([0, 1, 1, 2, 2, 2]))
	var collision_actor: RefCounted = collision_actor_result.actor
	collision_actor.selected_behavior_index = 1
	collision_actor.current_action = 0xB0
	var started: Dictionary = collision_actor.tick(Vector2i(64, 64), Vector2i.ZERO, 1)
	_check(started.ok and collision_actor.runtime_collision_flags == 0x90,
		"allowed phase zero clears the source collision low nibble for profile motion")
	var guard := 0
	while collision_actor.current_action != -1 and guard < 40:
		collision_actor.target_state.set_behavior_delay(1)
		collision_actor.tick(Vector2i(64, 64), Vector2i.ZERO, 1)
		guard += 1
	_check(guard == 34 and collision_actor.runtime_collision_flags == 0x91 and
		collision_actor.target_state.behavior_delay == 1,
		"terminal profile restores collision and the outer behavior-loop delay after 34 pairs")

func _target(delay: int, speed: int) -> RefCounted:
	var stats := PackedByteArray()
	stats.resize(14)
	return TargetState.from_native_values(0, 7, 50, delay, speed, 0,
		0x5B24, 0x60F2, stats).state

func _floor_query(_from: Vector3, destination: Vector3) -> Variant:
	return destination.y

func _counting_floor_query(_from: Vector3, destination: Vector3) -> Variant:
	_floor_calls += 1
	return destination.y

func _rejecting_floor_query(_from: Vector3, _destination: Vector3) -> Variant:
	return null

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
