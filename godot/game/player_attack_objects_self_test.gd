extends SceneTree

const AttackObjects = preload("res://godot/game/player_attack_objects.gd")

var _failures: Array[String] = []
var _checks := 0

func _init() -> void:
	var frame := {"ok": true, "object_id": 6, "speed_ticks": 2,
		"programs": [_program([{"control": 0x50, "sprite_selector": 0x11},
			{"control": 0x58, "sprite_selector": 0x12}])]}
	var child := {"ok": true, "object_id": 5, "speed_ticks": 1,
		"programs": [_program([{"control": 0x50, "sprite_selector": 0x21}])]}
	var frames := {0x0c: frame, 0x1c: child}
	var objects: RefCounted = AttackObjects.new()
	_check(objects.begin(0x0c, frames, 0, Vector3(2.0, 1.0, 4.0)),
		"normal source attack program starts in its header-selected slot")
	_check(objects.active_slots().size() == 1 and objects.active_slots()[0].slot_id == 6,
		"initial program leaves only the parent slot active")
	var first_probe: Dictionary = objects.attack_probes()[0]
	_check(is_equal_approx(first_probe.position.x, 2.0) and is_equal_approx(first_probe.position.z, 4.0) and
		first_probe.direction == 0x50, "slot probe retains the source record direction through the shared voxel scale")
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
	_check(parent_probe.direction == 0x58,
		"each attack record replaces the selected object's source direction")
	var special := {"ok": true, "object_id": 6, "speed_ticks": 1,
		"programs": [_program([{"control": 0x51, "sprite_selector": 0x11},
			{"control": 0x52, "sprite_selector": 0x12}])]}
	var special_objects: RefCounted = AttackObjects.new()
	_check(special_objects.begin(0x0c, {0x0c: special}, 0) and special_objects.slots[6].function_state == 3 and
		special_objects.tick({0x0c: special}),
		"control $01 enters source state 3, which continues four-byte program stepping")
	var unsupported := {"ok": true, "object_id": 6, "speed_ticks": 1,
		"programs": [_program([{"control": 0x53, "sprite_selector": 0x11}])]}
	var unsupported_objects: RefCounted = AttackObjects.new()
	_check(not unsupported_objects.begin(0x0c, {0x0c: unsupported}, 0) and
		unsupported_objects.last_error.contains("unported control state"),
		"unported source control states refuse instead of being approximated")
	if _failures.is_empty():
		print("FFA player attack object self-test: %d checks passed" % _checks)
		quit(0)
	else:
		push_error("FFA player attack object self-test failed: %s" % "; ".join(_failures))
		quit(1)

func _program(records: Array) -> Dictionary:
	for record in records:
		record.source_y_offset = int(record.get("source_y_offset", 0))
		record.source_x_offset = int(record.get("source_x_offset", 0))
	return {"ok": true, "sprite_offset": 1, "terminator_offset": 1, "records": records}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
