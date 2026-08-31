class_name FfaNativeNpcChestScriptRunner
extends RefCounted

const ChestScriptDecoder = preload("res://godot/assets/ffa_npc_chest_script_decoder.gd")

## Fixed-step runner for decoded NPC death-chest scripts.
##
## The decoder owns ROM layout and NativeScriptEvents owns mutation. This class owns only
## source control flow, call frames, and the two presentation/scene boundaries that cannot be
## silently skipped: a message must be acknowledged and a chest conversion must be applied by
## the room-actor owner before the script may continue.

const STATE_IDLE := "idle"
const STATE_RUNNING := "running"
const STATE_WAITING_MESSAGE := "waiting_message"
const STATE_WAITING_CONVERSION := "waiting_conversion"
const STATE_COMPLETED := "completed"
const STATE_FAILED := "failed"

var _programs: Dictionary = {}
var _effects: RefCounted
var _random: RefCounted
var _frames: Array[Dictionary] = []
var _state := STATE_IDLE
var _pending: Dictionary = {}
var _last_event: Dictionary = {}
var _failure := ""
var validation_error := ""

func _init(decoded_programs: Dictionary, effects: RefCounted, random: RefCounted) -> void:
	var validation := ChestScriptDecoder.validate(decoded_programs)
	if not validation.is_empty():
		validation_error = "native chest-script runner requires valid decoded programs: %s" % validation
		return
	_programs = (decoded_programs.get("programs", {}) as Dictionary).duplicate(true)
	_effects = effects
	_random = random
	if _effects == null or not _effects.has_method("execute"):
		validation_error = "native chest-script runner requires the native script effect owner"
	elif _random == null or not _random.has_method("next_byte"):
		validation_error = "native chest-script runner requires the shared FFA random owner"

func start(script_index: int) -> Dictionary:
	if not validation_error.is_empty():
		return _failure_result(validation_error)
	if _state == STATE_RUNNING or _state == STATE_WAITING_MESSAGE or _state == STATE_WAITING_CONVERSION:
		return _failure_result("cannot start a death-chest script while another is active")
	if not _programs.has(script_index):
		return _failure_result("death-chest script %04x is not in the decoded source family" % script_index)
	_frames = [{"script_index": script_index, "instruction": 0}]
	_state = STATE_RUNNING
	_pending = {}
	_last_event = {}
	_failure = ""
	validation_error = ""
	return _snapshot(true)

## Run at most one source instruction. Presentation and room mutation are explicit pauses.
func tick() -> Dictionary:
	if _state == STATE_IDLE:
		return _failure_result("cannot tick a death-chest script before start")
	if _state == STATE_WAITING_MESSAGE or _state == STATE_WAITING_CONVERSION:
		return _snapshot(true)
	if _state == STATE_COMPLETED or _state == STATE_FAILED:
		return _snapshot(_state == STATE_COMPLETED)
	if _frames.is_empty():
		return _fail_active("death-chest script has no active call frame")
	var frame_index := _frames.size() - 1
	var frame: Dictionary = _frames[frame_index]
	var script_index := int(frame.script_index)
	var program: Dictionary = _programs[script_index]
	var instructions: Array = program.instructions
	var instruction_index := int(frame.instruction)
	if instruction_index < 0 or instruction_index >= instructions.size():
		return _fail_active("death-chest script %04x left its instruction range" % script_index)
	var instruction: Dictionary = instructions[instruction_index]
	var operation := String(instruction.op)
	_last_event = {"script_index": script_index, "instruction": instruction_index, "op": operation}
	match operation:
		"end":
			_frames.pop_back()
			if _frames.is_empty():
				_state = STATE_COMPLETED
			return _snapshot(true)
		"else":
			_set_instruction(frame_index, int(instruction.target))
		"if_flags":
			var condition_result := _execute({"op": "if_flags", "conditions": instruction.conditions})
			if not condition_result.ok:
				return _fail_active("death-chest condition failed: %s" % condition_result.error)
			_set_instruction(frame_index, instruction_index + 1 if bool(condition_result.matched) else int(instruction.target))
			_last_event["matched"] = bool(condition_result.matched)
		"call":
			var target_script_index := int(instruction.target_script_index)
			if _frames.size() >= _programs.size():
				return _fail_active("death-chest script call depth exceeds its decoded program family")
			_set_instruction(frame_index, instruction_index + 1)
			_frames.append({"script_index": target_script_index, "instruction": 0})
			_last_event["target_script_index"] = target_script_index
		"random":
			var random_result: Dictionary = _random.next_byte()
			if not random_result.ok:
				return _fail_active("death-chest RNG failed: %s" % random_result.error)
			var random_bits := int(random_result.value) & 0x03
			var flags_result := _execute({"op": "set_rng_bits", "value": random_bits})
			if not flags_result.ok:
				return _fail_active("death-chest RNG flag update failed: %s" % flags_result.error)
			_set_instruction(frame_index, instruction_index + 1)
			_last_event["value"] = int(random_result.value)
			_last_event["bits"] = random_bits
		"give_item", "give_equipment", "set_flag":
			var command := {"op": operation}
			if operation == "set_flag":
				command["index"] = int(instruction.operand)
			else:
				command["table_index"] = int(instruction.operand)
			var effect_result := _execute(command)
			if not effect_result.ok:
				return _fail_active("death-chest %s failed: %s" % [operation, effect_result.error])
			_set_instruction(frame_index, instruction_index + 1)
			_last_event["effect"] = effect_result
		"sound_effect":
			_set_instruction(frame_index, instruction_index + 1)
			_last_event["sound_effect"] = int(instruction.operand)
		"message":
			_set_instruction(frame_index, instruction_index + 1)
			_pending = {"kind": "message", "bytes": (instruction.bytes as PackedByteArray).duplicate(),
				"source": (instruction.text_source as Dictionary).duplicate(true)}
			_state = STATE_WAITING_MESSAGE
		"change_into_empty_chest":
			_set_instruction(frame_index, instruction_index + 1)
			_pending = {"kind": "change_into_empty_chest"}
			_state = STATE_WAITING_CONVERSION
		_:
			return _fail_active("death-chest script has unsupported decoded operation '%s'" % operation)
	return _snapshot(true)

func acknowledge_message() -> Dictionary:
	if _state != STATE_WAITING_MESSAGE:
		return _failure_result("no death-chest message is awaiting acknowledgement")
	_pending = {}
	_state = STATE_RUNNING
	return _snapshot(true)

## The room actor owner calls this only after it has atomically replaced the dynamic chest actor
## with the source empty-chest actor at the same tile.
func confirm_chest_conversion() -> Dictionary:
	if _state != STATE_WAITING_CONVERSION:
		return _failure_result("no death-chest conversion is awaiting confirmation")
	_pending = {}
	_state = STATE_RUNNING
	return _snapshot(true)

func is_active() -> bool:
	return _state == STATE_RUNNING or _state == STATE_WAITING_MESSAGE or _state == STATE_WAITING_CONVERSION

func _execute(command: Dictionary) -> Dictionary:
	var result: Variant = _effects.execute(command)
	if not result is Dictionary:
		return {"ok": false, "error": "native script effect owner returned a non-dictionary result"}
	return result

func _set_instruction(frame_index: int, instruction: int) -> void:
	var frame: Dictionary = _frames[frame_index]
	frame["instruction"] = instruction
	_frames[frame_index] = frame

func _fail_active(message: String) -> Dictionary:
	_state = STATE_FAILED
	_failure = message
	validation_error = message
	return _snapshot(false)

func _failure_result(message: String) -> Dictionary:
	validation_error = message
	var result := _snapshot(false)
	result["error"] = message
	return result

func _snapshot(ok_value: bool) -> Dictionary:
	var result := {"ok": ok_value, "state": _state, "active": is_active(),
		"call_depth": _frames.size()}
	if not _frames.is_empty():
		result["script_index"] = int(_frames.back().script_index)
	if not _pending.is_empty():
		result["pending"] = _pending.duplicate(true)
	if not _last_event.is_empty():
		result["last_event"] = _last_event.duplicate(true)
	if not _failure.is_empty():
		result["error"] = _failure
	return result
