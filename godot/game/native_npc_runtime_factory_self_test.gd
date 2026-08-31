extends SceneTree

const Factory = preload("res://godot/game/native_npc_runtime_factory.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var first := Factory.source_object_id(0)
	var last := Factory.source_object_id(7)
	_check(first.ok and first.object_id == 0x07 and last.ok and last.object_id == 0x0E,
		"source NPC runtime slots pair with object IDs $07 through $0e after initObjects")
	_check(not Factory.source_object_id(8).ok, "source NPC allocation rejects a ninth runtime slot")
	var random_table := PackedByteArray()
	for value in 256:
		random_table.append(value)
	var random := RandomState.new(random_table, 0, 200)
	var definition := {
		"ok": true,
		"record_bytes": _record(24, {0: 0x91, 1: 0x00}),
		"behavior_bytes": PackedByteArray([0, 0, 0, 0]),
		"unknown_bytes": PackedByteArray([0, 0, 0, 0, 0, 0]),
		"source": {"cpu_address": 0x5F5A},
	}
	var stats := {
		"ok": true,
		"record_bytes": _record(14, {0: 6, 1: 1}),
		"projectile_type": 0,
		"physical_defense": 0,
		"weakness_mask": 0,
		"immunity_mask": 0,
		"touch_damage_elements": 0,
		"touch_damage": 0,
		"touch_status_effect": 0,
		"source": {"cpu_address": 0x59FE},
	}
	var created := Factory.create_source_runtime(0, 0x10, Vector3(3.0, 0.0, 4.0), definition,
		stats, random, Callable(self, "_zero_floor"), {0: {"ok": true}})
	_check(created.ok and created.target.object_id == 0x07 and created.actor.direction == 0x08 and
		created.target.runtime_slot == 0,
		"source runtime construction preserves first free object ID, slot, and south orientation")
	_check(created.ok and random.state0 == 2 and random.state1 == 200,
		"source runtime construction delegates exactly two spawn rolls to the shared spawn owner")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _record(size: int, values: Dictionary) -> PackedByteArray:
	var record := PackedByteArray()
	record.resize(size)
	for offset in values:
		record[int(offset)] = int(values[offset])
	return record

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)

func _zero_floor(_from: Vector3, _destination: Vector3) -> float:
	return 0.0
