extends SceneTree

const Chest = preload("res://godot/game/native_death_chest.gd")
const Conversion = preload("res://godot/game/death_chest_conversion.gd")

class RandomProbe extends RefCounted:
	var values := PackedByteArray([0x0a, 0x20, 0x0b, 0x30])
	var cursor := 0
	func next_byte() -> Dictionary:
		if cursor >= values.size():
			return {"ok": false, "error": "exhausted"}
		var value := int(values[cursor])
		cursor += 1
		return {"ok": true, "value": value}

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var random := RandomProbe.new()
	var dynamic := Chest.create(7, 0, 0x0d, Vector3(4.5, 0.0, 5.0), _definition(0x0d, 0x87),
		_stats(), random, 0x0438)
	_check(dynamic.ok and dynamic.chest.is_dynamic() and dynamic.chest.object_id == 7 and
		dynamic.chest.runtime_slot == 0 and dynamic.chest.collision_flags == 0x87 and
		dynamic.chest.open_script_index == 0x0438 and dynamic.chest.spawn_state.random_delay_byte == 0x0a and
		dynamic.chest.spawn_state.random_hp_byte == 0x20,
		"dynamic chest owns one source allocation and consumes spawnNPC's two RNG bytes")
	var empty := Chest.create(7, 0, Conversion.EMPTY_CHEST_ACTOR_ID, Vector3(4.5, 0.0, 5.0),
		_definition(Conversion.EMPTY_CHEST_ACTOR_ID, 0xa9), _stats(), random)
	_check(empty.ok and not empty.chest.is_dynamic() and empty.chest.open_script_index == -1 and
		empty.chest.collision_target().collision_flags == 0xa9 and empty.chest.spawn_state.random_delay_byte == 0x0b and
		empty.chest.spawn_state.random_hp_byte == 0x30,
		"empty chest is a second static spawn with its source pushable collision class")
	var missing_script := Chest.create(7, 0, 0x0c, Vector3.ZERO, _definition(0x0c, 0x87), _stats(),
		RandomProbe.new())
	_check(not missing_script.ok and "open-script" in String(missing_script.error),
		"dynamic chest refuses a fabricated missing open-script target")
	if _failures.is_empty():
		print("native death-chest self-test: %d checks" % _checks)
		quit(0)
		return
	for failure in _failures:
		push_error("native death-chest self-test: " + failure)
	quit(1)

func _definition(actor_id: int, collision: int) -> Dictionary:
	var record := PackedByteArray()
	record.resize(24)
	record[0] = collision
	record[1] = 0
	return {"ok": true, "actor_id": actor_id, "record_bytes": record}

func _stats() -> Dictionary:
	var record := PackedByteArray()
	record.resize(14)
	record[0] = 4
	record[1] = 8
	return {"ok": true, "record_bytes": record}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
