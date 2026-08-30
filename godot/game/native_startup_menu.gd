class_name FfaNativeStartupMenu
extends RefCounted

const InputFrame = preload("res://godot/game/input_frame.gd")
const InputTracker = preload("res://godot/game/input_tracker.gd")

## Pure pre-game navigation state. Slot discovery and persistence stay outside this owner;
## it accepts exactly two summaries and emits either a new-game or load command.

var cursor: int = 0
var message: String = ""
var validation_error: String = ""
var _entries: Array[Dictionary] = []
var _input_tracker: RefCounted = InputTracker.new()

func _init(slot_summaries: Array[Dictionary]) -> void:
	_entries = [{"kind": "new_game", "available": true}]
	if slot_summaries.size() != 2:
		validation_error = "startup menu requires exactly two native save-slot summaries"
		return
	for index in slot_summaries.size():
		var summary: Dictionary = slot_summaries[index]
		if int(summary.get("slot", 0)) != index + 1:
			validation_error = "startup save-slot summaries must be ordered 1..2"
			return
		var entry := summary.duplicate(true)
		entry["kind"] = "load"
		_entries.append(entry)

func entries() -> Array[Dictionary]:
	return _entries.duplicate(true)

func block(reason: String) -> void:
	validation_error = reason
	message = reason

func apply_result(result: Dictionary) -> void:
	message = String(result.get("message", result.get("error", "Startup selection failed")))

func handle_input(held_buttons: int) -> Dictionary:
	var frame: RefCounted = _input_tracker.sample(held_buttons)
	if not validation_error.is_empty():
		return {"changed": false, "selected": false}
	if (frame.newly_pressed_buttons & InputFrame.UP) != 0:
		cursor = posmod(cursor - 1, _entries.size())
		message = ""
		return {"changed": true, "selected": false}
	if (frame.newly_pressed_buttons & InputFrame.DOWN) != 0:
		cursor = posmod(cursor + 1, _entries.size())
		message = ""
		return {"changed": true, "selected": false}
	if (frame.newly_pressed_buttons & InputFrame.A) == 0:
		return {"changed": false, "selected": false}
	var entry: Dictionary = _entries[cursor]
	if not bool(entry.get("available", false)):
		message = String(entry.get("message", "Native save slot is unavailable"))
		return {"changed": true, "selected": false}
	if String(entry.kind) == "new_game":
		return {"changed": true, "selected": true, "command": {"operation": "new_game"}}
	return {"changed": true, "selected": true,
		"command": {"operation": "load", "slot": int(entry.slot)}}
