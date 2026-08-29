class_name FfaNativeAuthoredEventRunner
extends RefCounted

## Executes authored semantic event steps against the native FFA effect boundary.
##
## An event is an Array of dictionaries. Effect steps have the form
## {"kind": "effect", "command": {"op": "set_flag", ...}}, and wait steps have the
## form {"kind": "wait", "ticks": 1}. The runner owns sequencing and waiting only;
## FfaNativeScriptEvents remains the sole owner of effect validation and mutation.

const STATE_IDLE := "idle"
const STATE_RUNNING := "running"
const STATE_COMPLETED := "completed"
const STATE_FAILED := "failed"

# This is an authored-event safety bound, not an FFA opcode timing value. It prevents a
# malformed event from holding the native session indefinitely while leaving normal events
# enough room for a short presentation pause.
const MAX_WAIT_TICKS: int = 600

var _effects: RefCounted
var _event_id := ""
var _steps: Array = []
var _step_index := 0
var _wait_remaining := 0
var _state := STATE_IDLE
var _last_effect: Dictionary = {}
var _failure := ""
var validation_error := ""

func _init(effects: RefCounted) -> void:
	_effects = effects

## Begin an authored event. The input is copied so an editor or caller cannot mutate the
## running program underneath the fixed-step state machine.
func start(raw_event_id: Variant, raw_steps: Variant) -> Dictionary:
	if _state == STATE_RUNNING:
		return _result_with_error("cannot start an event while another event is running")
	var event_id_result := _event_id_value(raw_event_id)
	if not event_id_result.ok:
		return _begin_failure("", event_id_result.error)
	var structure_error := _validate_steps(raw_steps)
	if not structure_error.is_empty():
		return _begin_failure(String(event_id_result.value), structure_error)
	if _effects == null:
		return _begin_failure(String(event_id_result.value),
			"authored event runner requires the native script effect owner")
	_event_id = String(event_id_result.value)
	_steps = (raw_steps as Array).duplicate(true)
	_step_index = 0
	_wait_remaining = 0
	_state = STATE_RUNNING
	_last_effect = {}
	_failure = ""
	validation_error = ""
	return _snapshot(true)

## Advance one fixed native event tick. At most one authored step is started per call; a wait
## consumes subsequent calls until its bounded counter reaches zero.
func tick() -> Dictionary:
	if _state == STATE_IDLE:
		return _result_with_error("cannot tick an event before start")
	if _state == STATE_COMPLETED or _state == STATE_FAILED:
		return _snapshot(_state == STATE_COMPLETED)
	if _wait_remaining > 0:
		_wait_remaining -= 1
		if _wait_remaining == 0:
			_complete_if_finished()
		return _snapshot(true)
	if _step_index < 0 or _step_index >= _steps.size():
		return _fail_active("event cursor left the authored step range")
	var step: Dictionary = _steps[_step_index]
	var kind := String(step["kind"])
	if kind == "wait":
		_wait_remaining = int(step["ticks"])
		_step_index += 1
		return _snapshot(true)
	var effect_result: Variant = _effects.execute((step["command"] as Dictionary).duplicate(true))
	if typeof(effect_result) != TYPE_DICTIONARY:
		return _fail_active("effect boundary returned a non-dictionary result")
	var effect: Dictionary = effect_result
	if not bool(effect.get("ok", false)):
		return _fail_active("effect step %d failed: %s" % [_step_index, String(effect.get("error", "unknown effect failure"))])
	_last_effect = effect.duplicate(true)
	_step_index += 1
	_complete_if_finished()
	return _snapshot(true)

func is_running() -> bool:
	return _state == STATE_RUNNING

func is_complete() -> bool:
	return _state == STATE_COMPLETED

func has_failed() -> bool:
	return _state == STATE_FAILED

func completion() -> Dictionary:
	return _snapshot(_state == STATE_COMPLETED)

func _validate_steps(raw_steps: Variant) -> String:
	if typeof(raw_steps) != TYPE_ARRAY:
		return "authored event steps must be an array"
	var steps: Array = raw_steps
	if steps.is_empty():
		return "authored event must contain at least one step"
	for index in steps.size():
		var raw_step: Variant = steps[index]
		if typeof(raw_step) != TYPE_DICTIONARY:
			return "event step %d must be a dictionary" % index
		var step: Dictionary = raw_step
		var raw_kind: Variant = step.get("kind", null)
		if typeof(raw_kind) != TYPE_STRING and typeof(raw_kind) != TYPE_STRING_NAME:
			return "event step %d kind must be a string" % index
		match String(raw_kind):
			"wait":
				if not step.has("ticks") or typeof(step["ticks"]) != TYPE_INT:
					return "wait step %d ticks must be an integer" % index
				var ticks := int(step["ticks"])
				if ticks < 1 or ticks > MAX_WAIT_TICKS:
					return "wait step %d ticks must be in the range 1..%d" % [index, MAX_WAIT_TICKS]
			"effect":
				if not step.has("command") or typeof(step["command"]) != TYPE_DICTIONARY:
					return "effect step %d command must be a dictionary" % index
				var command: Dictionary = step["command"]
				var raw_operation: Variant = command.get("op", null)
				if (typeof(raw_operation) != TYPE_STRING and typeof(raw_operation) != TYPE_STRING_NAME) or String(raw_operation).is_empty():
					return "effect step %d command op must be a non-empty string" % index
			_:
				return "event step %d kind '%s' is not supported" % [index, String(raw_kind)]
	return ""

func _event_id_value(raw_event_id: Variant) -> Dictionary:
	if typeof(raw_event_id) != TYPE_STRING and typeof(raw_event_id) != TYPE_STRING_NAME:
		return {"ok": false, "error": "event ID must be a string"}
	var event_id := String(raw_event_id)
	if event_id.is_empty():
		return {"ok": false, "error": "event ID must not be empty"}
	return {"ok": true, "value": event_id}

func _complete_if_finished() -> void:
	if _step_index >= _steps.size() and _wait_remaining == 0:
		_state = STATE_COMPLETED

func _begin_failure(event_id: String, message: String) -> Dictionary:
	_event_id = event_id
	_steps = []
	_step_index = 0
	_wait_remaining = 0
	_state = STATE_FAILED
	_last_effect = {}
	_failure = message
	validation_error = message
	return _snapshot(false)

func _fail_active(message: String) -> Dictionary:
	_state = STATE_FAILED
	_failure = message
	validation_error = message
	return _snapshot(false)

func _result_with_error(message: String) -> Dictionary:
	validation_error = message
	var result := _snapshot(false)
	result["error"] = message
	return result

func _snapshot(ok_value: bool) -> Dictionary:
	var result := {
		"ok": ok_value,
		"state": _state,
		"event_id": _event_id,
		"step_index": _step_index,
		"step_count": _steps.size(),
		"wait_remaining": _wait_remaining,
	}
	if not _last_effect.is_empty():
		result["last_effect"] = _last_effect.duplicate(true)
	if not _failure.is_empty():
		result["error"] = _failure
	return result
