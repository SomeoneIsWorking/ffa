extends SceneTree

const Runner = preload("res://godot/game/native_npc_chest_script_runner.gd")

class EffectProbe extends RefCounted:
	var flags: Dictionary = {}
	var calls: Array[Dictionary] = []
	func execute(command: Dictionary) -> Dictionary:
		calls.append(command.duplicate(true))
		match String(command.op):
			"if_flags":
				return {"ok": true, "matched": not flags.get(5, false)}
			"set_rng_bits":
				flags[126] = (int(command.value) & 1) != 0
				flags[127] = (int(command.value) & 2) != 0
				return {"ok": true}
			"give_item", "give_equipment", "set_flag":
				if String(command.op) == "set_flag":
					flags[int(command.index)] = true
				return {"ok": true, "added": true}
		return {"ok": false, "error": "unexpected operation"}

class RandomProbe extends RefCounted:
	func next_byte() -> Dictionary:
		return {"ok": true, "value": 0x03}

var _checks := 0
var _failures := 0

func _init() -> void:
	var programs := {
		"script_indices": [0x0438, 0x0440],
		"programs": {
			0x0438: {"source": {"bank": 0x0e, "cpu_address": 0x54ff, "rom_offset": 0x394ff}, "instructions": [
				{"op": "random"}, {"op": "if_flags", "conditions": PackedByteArray([0x85]), "target": 3},
				{"op": "call", "target_script_index": 0x0440}, {"op": "end"}]},
			0x0440: {"source": {"bank": 0x0e, "cpu_address": 0x553a, "rom_offset": 0x3953a}, "instructions": [
				{"op": "give_item", "operand": 0}, {"op": "change_into_empty_chest"},
				{"op": "message", "bytes": PackedByteArray([0x10, 0x11]),
					"text_source": {"bank": 0x0e, "cpu_address": 0x5544, "rom_offset": 0x39544}},
				{"op": "set_flag", "operand": 0x49}, {"op": "end"}]},
		}}
	var effects := EffectProbe.new()
	var runner := Runner.new(programs, effects, RandomProbe.new())
	_check(runner.validation_error.is_empty(), "a complete decoded chest family creates a runner")
	_check(runner.start(0x0438).ok, "a source chest script can start")
	_check(runner.tick().last_event.op == "random" and effects.flags[126] and effects.flags[127],
		"sRNG updates the source random flag bits through the shared effect boundary")
	runner.tick()
	runner.tick()
	runner.tick()
	_check(runner.tick().state == Runner.STATE_WAITING_CONVERSION,
		"a successful source reward pauses at the actor-owned empty-chest conversion")
	_check(runner.confirm_chest_conversion().ok and runner.tick().state == Runner.STATE_WAITING_MESSAGE,
		"the runner reaches its source message only after conversion confirmation")
	_check(runner.acknowledge_message().ok and runner.tick().state == Runner.STATE_RUNNING and
		runner.tick().state == Runner.STATE_RUNNING and runner.tick().state == Runner.STATE_COMPLETED and
		effects.flags[0x49],
		"call return, flag mutation, and end preserve the source instruction order")
	print("native NPC chest-script runner self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
