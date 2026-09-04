class_name FfaWindowTransition
extends RefCounted

## Pure fixed-step state for FFA's drawWindow/windowCloseAndRestoreHidden call sequence.
## Each transition has one setup call with no visible change, followed by one top-to-bottom
## row operation per outer window row.

enum Phase { HIDDEN, OPENING, OPEN, CLOSING }

var phase: int = Phase.HIDDEN
var first_visible_row := 0
var visible_row_count := 0
var validation_error := ""
var _outer_rows := 0
var _setup_pending := false

func _init(outer_rows: int) -> void:
	if outer_rows <= 0:
		validation_error = "FFA window transition requires a positive outer row count"
		return
	_outer_rows = outer_rows

func begin_open() -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if phase != Phase.HIDDEN:
		return _failure("FFA window can open only from its hidden phase")
	first_visible_row = 0
	visible_row_count = 0
	_setup_pending = true
	phase = Phase.OPENING
	return _result(false, false, false)

func begin_close() -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if phase != Phase.OPEN:
		return _failure("FFA window can close only from its open phase")
	_setup_pending = true
	phase = Phase.CLOSING
	return _result(false, false, false)

func tick() -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if phase != Phase.OPENING and phase != Phase.CLOSING:
		return _failure("FFA window transition has no active row operation")
	if _setup_pending:
		_setup_pending = false
		return _result(false, false, false)
	if phase == Phase.OPENING:
		visible_row_count += 1
		var opened := visible_row_count == _outer_rows
		if opened:
			phase = Phase.OPEN
		return _result(true, opened, false)
	first_visible_row += 1
	visible_row_count -= 1
	var closed := visible_row_count == 0
	if closed:
		phase = Phase.HIDDEN
	return _result(true, false, closed)

func reset() -> void:
	phase = Phase.HIDDEN
	first_visible_row = 0
	visible_row_count = 0
	_setup_pending = false

func view() -> Dictionary:
	return {"phase": phase, "first_visible_row": first_visible_row,
		"visible_row_count": visible_row_count, "outer_rows": _outer_rows}

func is_opening() -> bool:
	return phase == Phase.OPENING

func is_open() -> bool:
	return phase == Phase.OPEN

func is_closing() -> bool:
	return phase == Phase.CLOSING

func _result(changed: bool, opened: bool, closed: bool) -> Dictionary:
	return {"ok": true, "changed": changed, "opened": opened, "closed": closed,
		"phase": phase, "first_visible_row": first_visible_row,
		"visible_row_count": visible_row_count}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
