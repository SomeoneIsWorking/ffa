class_name FfaWindowContentTransition
extends RefCounted

## Pure fixed-step state for FFA's windowPrintMenuText row dispatcher.
## windowInitContents prepares the counters after the frame finishes; each later menu tick writes
## one logical content item until the record's configured count is exhausted.

enum Phase { EMPTY, PRINTING, COMPLETE }

var phase: int = Phase.EMPTY
var visible_item_count := 0
var validation_error := ""
var _item_count := 0

func _init(item_count: int) -> void:
	if item_count <= 0:
		validation_error = "FFA window content transition requires a positive item count"
		return
	_item_count = item_count

func begin() -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if phase != Phase.EMPTY:
		return _failure("FFA window content can begin only from its empty phase")
	visible_item_count = 0
	phase = Phase.PRINTING
	return _result(false, false)

func tick() -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if phase != Phase.PRINTING:
		return _failure("FFA window content transition has no active item operation")
	visible_item_count += 1
	var completed := visible_item_count == _item_count
	if completed:
		phase = Phase.COMPLETE
	return _result(true, completed)

func reset() -> void:
	phase = Phase.EMPTY
	visible_item_count = 0

func view() -> Dictionary:
	return {"phase": phase, "visible_item_count": visible_item_count,
		"item_count": _item_count}

func _result(changed: bool, completed: bool) -> Dictionary:
	return {"ok": true, "changed": changed, "completed": completed,
		"phase": phase, "visible_item_count": visible_item_count}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
