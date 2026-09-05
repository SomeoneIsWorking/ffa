extends SceneTree

const AttackObjects = preload("res://godot/game/player_attack_objects.gd")

class RuntimeProjector extends RefCounted:
	func project(position: Vector3) -> Vector2i:
		return Vector2i(roundi(position.x * 16.0), roundi(position.z * 16.0))

var _failures: Array[String] = []
var _checks := 0
var _fire_targets: Array[Dictionary] = []
var _placement_order: Array[int] = []
var _record_query_valid := true

func _init() -> void:
	var projector := RuntimeProjector.new()
	var frame := {"ok": true, "object_id": 6, "speed_ticks": 2,
		"programs": [_program([{"control": 0x50, "sprite_selector": 0x11},
			{"control": 0x58, "sprite_selector": 0x12}])]}
	var child := {"ok": true, "object_id": 5, "speed_ticks": 1,
		"programs": [_program([{"control": 0x50, "sprite_selector": 0x21}])]}
	var frames := {0x0c: frame, 0x1c: child}
	var objects: RefCounted = AttackObjects.new()
	_check(objects.begin(0x0c, frames, 0, Vector3(2.0, 1.0, 4.0), 0,
		Callable(projector, "project"), 0x80, _allow_tile_collision),
		"normal source attack program starts in its header-selected slot")
	_check(objects.active_slots().size() == 1 and objects.active_slots()[0].slot_id == 6,
		"initial program leaves only the parent slot active")
	var first_probe: Dictionary = objects.attack_probes()[0]
	_check(is_equal_approx(first_probe.position.x, 2.0) and is_equal_approx(first_probe.position.z, 4.0) and
		first_probe.direction == 0x11, "slot direction comes from the sprite selector, independently of control $50")
	_check(objects.tick(frames), "parent waits through its source speed timer")
	_check(objects.active_slots().size() == 1 and objects.active_slots()[0].step == 0,
		"speed timer delays the next source record")
	_check(objects.tick(frames, Vector3(3.0, 1.0, 4.0)), "parent advances to a source follow-up control")
	var active: Array[Dictionary] = objects.active_slots()
	_check(active.size() == 2 and active.any(func(slot: Dictionary) -> bool: return slot.slot_id == 5) and
		active.any(func(slot: Dictionary) -> bool: return slot.slot_id == 6),
		"control bit 3 starts the +$10 frame in its own source-selected slot")
	var parent_probe: Dictionary = {}
	for probe in objects.attack_probes():
		if int(probe.object_id) == 6:
			parent_probe = probe
			break
	_check(is_equal_approx(parent_probe.position.x, 3.0) and is_equal_approx(parent_probe.position.z, 4.0),
		"each attack record snapshots the player origin when source code moves that object")
	_check(parent_probe.direction == 0x12,
		"each attack record replaces the selected object's source direction")
	var motion_frame := {"ok": true, "object_id": 5, "speed_ticks": 4, "collision_flags": 0x31,
		"programs": [_program([{"control": 0x65, "sprite_selector": 0x11,
			"source_y_offset": 3, "source_x_offset": 0}])]}
	var motion_objects: RefCounted = AttackObjects.new()
	_check(motion_objects.begin(1, {1: motion_frame}, 0, Vector3(2.0, 1.0, 4.0), 0x01,
			Callable(projector, "project"), 0x80, Callable(self, "_allow_tile_collision")),
		"control bit 2 starts the source state-2 gridless motion branch")
	var launch_probe: Dictionary = motion_objects.attack_probes()[0]
	_check(motion_objects.slots[5].function_state == 2 and is_equal_approx(launch_probe.position.x, 3.0625) and
		is_equal_approx(launch_probe.position.z, 4.1875) and motion_objects.slots[5].runtime_position == Vector2i(49, 67),
		"state 2 immediately moves by its sprite-byte speed before applying the record offset")
	_check(int(launch_probe.collision_flags) == 0x4a,
		"state 2 promotes ordinary collision flags to bank01's moving-object class $4A")
	_check(motion_objects.tick({1: motion_frame}), "state 2 waits for the source half-speed timer")
	_check(is_equal_approx(motion_objects.attack_probes()[0].position.x, 3.0625),
		"state 2 preserves the object position until its source timer expires")
	_check(motion_objects.tick({1: motion_frame}) and is_equal_approx(motion_objects.attack_probes()[0].position.x, 4.125) and
		is_equal_approx(motion_objects.attack_probes()[0].position.z, 4.1875),
		"state 2 advances its velocity while retaining the one-record source offset")
	var odd_speed_frame := motion_frame.duplicate(true)
	odd_speed_frame.speed_ticks = 3
	var odd_speed_objects: RefCounted = AttackObjects.new()
	_check(odd_speed_objects.begin(1, {1: odd_speed_frame}, 0, Vector3.ZERO, 0x08, Callable(projector, "project"),
			0x80, Callable(self, "_allow_tile_collision")) and
		odd_speed_objects.tick({1: odd_speed_frame}),
		"state 2 preserves bank01's shift-right timing for an odd header speed")
	var preserved_collision_frame := motion_frame.duplicate(true)
	preserved_collision_frame.collision_flags = 0x40
	var preserved_collision_objects: RefCounted = AttackObjects.new()
	_check(preserved_collision_objects.begin(1, {1: preserved_collision_frame}, 0, Vector3.ZERO, 0x01,
			Callable(projector, "project"), 0x80, Callable(self, "_allow_tile_collision")) and
		int(preserved_collision_objects.attack_probes()[0].collision_flags) == 0x40,
		"state 2 preserves source collision class $40")
	preserved_collision_frame.collision_flags = 0x53
	preserved_collision_objects = AttackObjects.new()
	_check(preserved_collision_objects.begin(1, {1: preserved_collision_frame}, 0, Vector3.ZERO, 0x01,
			Callable(projector, "project"), 0x80, Callable(self, "_allow_tile_collision")) and
		int(preserved_collision_objects.attack_probes()[0].collision_flags) == 0x53,
		"state 2 preserves source collision class $5x")
	var late_motion_frame := motion_frame.duplicate(true)
	late_motion_frame.programs = [_program([{"control": 0x50, "sprite_selector": 0x11},
		{"control": 0x65, "sprite_selector": 0x11, "source_y_offset": 0, "source_x_offset": 0}])]
	late_motion_frame.speed_ticks = 2
	var late_motion_objects: RefCounted = AttackObjects.new()
	_check(late_motion_objects.begin(1, {1: late_motion_frame}, 0, Vector3.ZERO, 0x01,
			Callable(projector, "project"), 0x80, Callable(self, "_allow_tile_collision")) and
		late_motion_objects.tick({1: late_motion_frame}, Vector3.ZERO, 0x08) and
		late_motion_objects.tick({1: late_motion_frame}, Vector3.ZERO, 0x08) and
		is_equal_approx(late_motion_objects.attack_probes()[0].position.z, 1.0625),
		"a later motion control reads the player direction at its source transition")
	var special := {"ok": true, "object_id": 6, "speed_ticks": 1,
		"programs": [_program([{"control": 0x51, "sprite_selector": 0x11},
			{"control": 0x52, "sprite_selector": 0x12}])]}
	var special_objects: RefCounted = AttackObjects.new()
	_check(special_objects.begin(0x0c, {0x0c: special}, 0, Vector3.ZERO, 0,
		Callable(projector, "project"), 0x80, _allow_tile_collision) and special_objects.slots[6].function_state == 3 and
		special_objects.tick({0x0c: special}) and special_objects.slots[6].function_state == 3,
		"state 3 continues records without redispatching a later control $02")
	_check(special_objects.tick({0x0c: special}) and special_objects.slots[6].active and
		special_objects.slots[6].step == 0 and special_objects.slots[6].function_state == 3,
		"state 3 restarts the first record immediately at the zero terminator")
	var special_steering_control := special.duplicate(true)
	special_steering_control.programs[0].records[1].control = 0x53
	var continuing_special: RefCounted = AttackObjects.new()
	_check(continuing_special.begin(0x0c, {0x0c: special_steering_control}, 0, Vector3.ZERO, 0,
		Callable(projector, "project"), 0x80, _allow_tile_collision) and
		continuing_special.tick({0x0c: special_steering_control}) and
		continuing_special.slots[6].function_state == 3,
		"state 3 does not reinterpret a later control $03 as a new steerable attack")
	var unsupported := {"ok": true, "object_id": 6, "speed_ticks": 1,
		"programs": [_program([{"control": 0x53, "sprite_selector": 0x11}])]}
	var unsupported_objects: RefCounted = AttackObjects.new()
	_check(not unsupported_objects.begin(0x0c, {0x0c: unsupported}, 0) and
		unsupported_objects.last_error.contains("source-position projector"),
		"steerable state refuses its missing source-coordinate boundary")
	var removed_objects: RefCounted = AttackObjects.new()
	_check(removed_objects.begin(1, {1: motion_frame}, 0, Vector3(9.5, 0.0, 4.0), 0x01,
			Callable(projector, "project"), 0x80, Callable(self, "_allow_tile_collision")) and removed_objects.active_slots().is_empty(),
		"state 2 removes a right-moving object from its raw runtime coordinate before it crosses an authored room")
	var tile_blocked_objects: RefCounted = AttackObjects.new()
	_check(tile_blocked_objects.begin(1, {1: motion_frame}, 0, Vector3(2.0, 1.0, 4.0), 0x01,
			Callable(projector, "project"), 0x80, Callable(self, "_reject_tile_collision")) and
		tile_blocked_objects.active_slots().is_empty(),
		"state 2 removes the object when moveGridlessObject's tile preflight collides before commit")
	var missing_tile_preflight: RefCounted = AttackObjects.new()
	_check(not missing_tile_preflight.begin(1, {1: motion_frame}, 0, Vector3.ZERO, 0x01,
			Callable(projector, "project")) and missing_tile_preflight.last_error.contains("tile-collision preflight"),
		"state 2 refuses to approximate projectile tile collision without its owned seam")
	var missing_projection: RefCounted = AttackObjects.new()
	_check(not missing_projection.begin(1, {1: motion_frame}, 0, Vector3.ZERO, 0x01) and
		missing_projection.last_error.contains("runtime source-position projector"),
		"state 2 refuses to approximate raw screen bounds without the owning projection seam")
	_fire_targets = [{"object_id": 7, "runtime_position": Vector2i(32, 0),
		"collision_flags": 0x20, "direction": 0x01}]
	var fire_frame := {"ok": true, "object_id": 5, "speed_ticks": 1, "collision_flags": 0x58,
		"programs": [_program([{"control": 0x52, "sprite_selector": 0x11}])]}
	var fire_objects: RefCounted = AttackObjects.new()
	_check(fire_objects.begin(0x1c, {0x1c: fire_frame}, 0, Vector3.ZERO, 0x01,
				Callable(projector, "project"), 0x80, Callable(self, "_allow_tile_collision"),
				_fire_patterns(), Callable(self, "_query_fire_targets")) and
		fire_objects.slots[5].function_state == 4 and
		fire_objects.tick({0x1c: fire_frame}) and fire_objects.slots[5].function_state == 5 and
		fire_objects.tick({0x1c: fire_frame}) and fire_objects.slots[5].function_state == 6 and
		fire_objects.tick({0x1c: fire_frame}) and fire_objects.slots[5].runtime_position == Vector2i(2, 0) and
			is_equal_approx(fire_objects.slots[5].position.x, 0.125),
			"control $02 selects a source target, steers, and commits the first decoded state-6 pattern step")
	_fire_targets = [{"object_id": 7, "runtime_position": Vector2i(48, 32), "position": Vector3(3.0, 0.0, 2.0),
		"collision_flags": 0x20, "direction": 0x01}]
	var fire_contact_frame := {"ok": true, "object_id": 5, "speed_ticks": 1, "collision_flags": 0x58,
		"programs": [_program([{"control": 0x50, "sprite_selector": 0x11}])]}
	var fire_terminal_frame := {"ok": true, "object_id": 6, "speed_ticks": 2, "collision_flags": 0x50,
		"programs": [_program([{"control": 0x50, "sprite_selector": 0x21,
			"source_y_offset": 3, "source_x_offset": -2}])]}
	var terminal_objects: RefCounted = AttackObjects.new()
	_check(terminal_objects.begin(0x1c, {0x1c: fire_contact_frame, 0x2c: fire_terminal_frame}, 0,
				Vector3.ZERO, 0x01, Callable(projector, "project"), 0x80,
				Callable(self, "_allow_tile_collision"), _fire_patterns(), Callable(self, "_query_fire_targets")) and
			terminal_objects.begin_fire_hit(5, _fire_targets[0], {0x1c: fire_contact_frame, 0x2c: fire_terminal_frame},
				Vector3.ZERO) and terminal_objects.active_slots().size() == 1 and
			terminal_objects.active_slots()[0].slot_id == 6 and terminal_objects.active_slots()[0].function_state == 7 and
			terminal_objects.tick({0x1c: fire_contact_frame, 0x2c: fire_terminal_frame}) and
			is_equal_approx(terminal_objects.attack_probes()[0].position.x, 2.875) and
			is_equal_approx(terminal_objects.attack_probes()[0].position.z, 2.1875),
			"Fire contact replaces the travelling slot with source state 7 and positions its first record from the target")
	_test_follow_up_placement(projector)
	if _failures.is_empty():
		print("FFA player attack object self-test: %d checks passed" % _checks)
		quit(0)
	else:
		push_error("FFA player attack object self-test failed: %s" % "; ".join(_failures))
		quit(1)

func _test_follow_up_placement(projector: RefCounted) -> void:
	var parent := {"ok": true, "object_id": 6, "speed_ticks": 2, "collision_flags": 0x40,
		"programs": [_program([{"control": 0x58, "sprite_selector": 0x11}])]}
	var child := {"ok": true, "object_id": 5, "speed_ticks": 2, "collision_flags": 0x5a,
		"programs": [_program([{"control": 0x50, "sprite_selector": 0x12}])]}
	var objects := AttackObjects.new()
	_check(objects.begin(0x0c, {0x0c: parent, 0x1c: child}, 0, Vector3(4, 0, 4), 1,
		Callable(projector, "project"), 0x80, _record_collision) and
		_placement_order == [0x5a, 0x40] and not objects.slots[6].active and objects.slots[5].active,
		"source follow-up placement precedes parent collision and survives the parent's retirement")
	objects = AttackObjects.new()
	_check(not objects.begin(0x1c, {0x1c: child}, 0, Vector3(4, 0, 4), 1,
		Callable(projector, "project"), 0x80, _invalid_tile_collision) and
		objects.last_error.contains("tile-collision preflight failed") and objects.active_slots().is_empty(),
		"normal placement refuses a malformed collision verdict without activating a partial record")
	child.programs[0].records.append(child.programs[0].records[0].duplicate())
	_check(objects.begin(0x1c, {0x1c: child}, 0, Vector3(4, 0, 4), 1,
		Callable(projector, "project"), 0x80, _record_collision), "valid placement initializes rollback fixture")
	var before: Array = objects.slots.duplicate(true)
	_check(not objects.begin(0x1c, {0x1c: child}, 0, Vector3(4, 0, 4), 1,
		Callable(projector, "project"), 0x80, _invalid_tile_collision) and objects.slots == before,
		"failed replacement preserves the existing attack records")
	objects.slots[5].speed_timer = 1
	before = objects.slots.duplicate(true)
	_record_query_valid = false
	_check(not objects.tick({0x1c: child}, Vector3(5, 0, 4), 1) and objects.slots == before,
		"failed later-record query preserves timer, position, and program step")
	_record_query_valid = true
	_check(objects.tick({0x1c: child}, Vector3(5, 0, 4), 1) and objects.slots[5].step == 1,
		"the prior configured collision boundary remains usable after a failed replacement")

func _record_collision(flags: int, _source: Vector2i, _anchor: Vector3) -> Dictionary:
	_placement_order.append(flags)
	if not _record_query_valid:
		return {"ok": false, "error": "injected boundary failure"}
	return {"ok": true, "allowed": flags != 0x40}

func _invalid_tile_collision(_flags: int, _source: Vector2i, _anchor: Vector3) -> Dictionary:
	return {"ok": true, "allowed": "not a boolean"}

func _program(records: Array) -> Dictionary:
	for record in records:
		record.source_y_offset = int(record.get("source_y_offset", 0))
		record.source_x_offset = int(record.get("source_x_offset", 0))
	return {"ok": true, "sprite_offset": 1, "terminator_offset": 1, "records": records}

func _allow_tile_collision(_flags: int, _runtime_position: Vector2i, _motion_anchor: Vector3) -> Dictionary:
	return {"ok": true, "allowed": true}

func _reject_tile_collision(_flags: int, _runtime_position: Vector2i, _motion_anchor: Vector3) -> Dictionary:
	return {"ok": true, "allowed": false}

func _query_fire_targets() -> Array[Dictionary]:
	return _fire_targets

func _fire_patterns() -> Dictionary:
	var patterns: Array[Dictionary] = []
	for _pattern_index in 16:
		patterns.append({"ok": true, "steps": [Vector2i(2, 0)]})
	return {"ok": true, "patterns": patterns}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
