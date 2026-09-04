class_name FfaLevelUpWindowSequence
extends RefCounted

const WindowTransition = preload("res://godot/game/ffa_window_transition.gd")

## Owns the ordered window stack used by FFA's level-up menu after dialog `$21`.
##
## bank02:`$49af-$49c6` opens the five status records in this order. Dialog `$1a`
## deliberately has no border: drawWindowStart finishes it without drawing rows.
const STATUS_DIALOGS := [
	{"dialog": 0x12, "outer_rows": 12},
	{"dialog": 0x13, "outer_rows": 3},
	{"dialog": 0x14, "outer_rows": 14},
	{"dialog": 0x1A, "outer_rows": 0},
	{"dialog": 0x15, "outer_rows": 6},
]
const DIALOG_OUTER_ROWS := {0x17: 6, 0x18: 6, 0x19: 6}

enum Phase { IDLE, OPENING, OPEN, CLOSING }

var phase: int = Phase.IDLE
var validation_error := ""

var _layers: Array[Dictionary] = []
var _chain: Array[Dictionary] = []
var _chain_index := 0
var _active_dialog := -1
var _transition: RefCounted
var _preserve_layers := false

func begin_status_chain(preserve_layers: bool = false) -> Dictionary:
	if phase == Phase.OPENING or phase == Phase.CLOSING:
		return _failure("level-up status chain cannot start during another window transition")
	if not preserve_layers:
		_layers.clear()
	_chain.assign(STATUS_DIALOGS)
	_chain_index = 0
	_preserve_layers = preserve_layers
	return _start_chain_record()

func begin_growth_message() -> Dictionary:
	return _begin_single(0x17)

func begin_growth_selection() -> Dictionary:
	return _begin_single(0x18)

func begin_confirmation() -> Dictionary:
	return _begin_single(0x19)

func begin_confirmation_close() -> Dictionary:
	if phase != Phase.OPEN or not _contains_dialog(0x19):
		return _failure("level-up confirmation can close only while dialog $19 is open")
	_active_dialog = 0x19
	if _transition == null or not _transition.is_open():
		return _failure("level-up confirmation transition lost its open source state")
	var closing: Dictionary = _transition.begin_close()
	if not closing.ok:
		return _failure(String(closing.error))
	phase = Phase.CLOSING
	return _result(false, false)

func tick() -> Dictionary:
	if phase != Phase.OPENING and phase != Phase.CLOSING:
		return _failure("level-up window sequence has no active transition")
	if _active_dialog == 0x1A:
		_finish_open_dialog()
		return _result(true, _chain.is_empty())
	var advanced: Dictionary = _transition.tick()
	if not advanced.ok:
		return _failure(String(advanced.error))
	if phase == Phase.CLOSING:
		if bool(advanced.closed):
			_remove_dialog(_active_dialog)
			phase = Phase.OPEN
			_active_dialog = -1
		return _result(bool(advanced.changed), bool(advanced.closed))
	if bool(advanced.opened):
		_finish_open_dialog()
	return _result(bool(advanced.changed), phase == Phase.OPEN)

func view() -> Dictionary:
	var visible_layers := _layers.duplicate(true)
	if phase == Phase.OPENING and _active_dialog != 0x1A:
		var active_view: Dictionary = _transition.view()
		visible_layers.append({"dialog": _active_dialog,
			"first_visible_row": int(active_view.first_visible_row),
			"visible_row_count": int(active_view.visible_row_count),
			"outer_rows": int(active_view.outer_rows)})
	elif phase == Phase.CLOSING:
		_remove_dialog_from(visible_layers, _active_dialog)
		var closing_view: Dictionary = _transition.view()
		visible_layers.append({"dialog": _active_dialog,
			"first_visible_row": int(closing_view.first_visible_row),
			"visible_row_count": int(closing_view.visible_row_count),
			"outer_rows": int(closing_view.outer_rows)})
	return {"phase": phase, "active_dialog": _active_dialog, "layers": visible_layers}

func reset() -> void:
	phase = Phase.IDLE
	_layers.clear()
	_chain.clear()
	_chain_index = 0
	_active_dialog = -1
	_transition = null
	_preserve_layers = false

func _begin_single(dialog: int) -> Dictionary:
	if phase != Phase.OPEN:
		return _failure("level-up window can open only after the previous transition completes")
	if not DIALOG_OUTER_ROWS.has(dialog):
		return _failure("level-up window dialog is not part of the source sequence")
	_chain.clear()
	_chain_index = 0
	_preserve_layers = true
	return _start_dialog(dialog, int(DIALOG_OUTER_ROWS[dialog]))

func _start_chain_record() -> Dictionary:
	if _chain_index >= _chain.size():
		if _preserve_layers:
			_prune_to_status_layers()
		phase = Phase.OPEN
		_active_dialog = -1
		return _result(false, true)
	var record: Dictionary = _chain[_chain_index]
	_chain_index += 1
	return _start_dialog(int(record.dialog), int(record.outer_rows))

func _start_dialog(dialog: int, outer_rows: int) -> Dictionary:
	_active_dialog = dialog
	phase = Phase.OPENING
	if outer_rows == 0:
		_transition = null
		return _result(false, false)
	_transition = WindowTransition.new(outer_rows)
	var opening: Dictionary = _transition.begin_open()
	if not opening.ok:
		return _failure(String(opening.error))
	return _result(false, false)

func _finish_open_dialog() -> void:
	_remove_dialog(_active_dialog)
	var outer_rows := 0 if _active_dialog == 0x1A else int(DIALOG_OUTER_ROWS.get(
		_active_dialog, _status_outer_rows(_active_dialog)))
	_layers.append({"dialog": _active_dialog, "first_visible_row": 0,
		"visible_row_count": outer_rows, "outer_rows": outer_rows})
	if not _chain.is_empty():
		_start_chain_record()
	else:
		phase = Phase.OPEN
		_active_dialog = -1

func _status_outer_rows(dialog: int) -> int:
	for record in STATUS_DIALOGS:
		if int(record.dialog) == dialog:
			return int(record.outer_rows)
	return -1

func _contains_dialog(dialog: int) -> bool:
	for layer in _layers:
		if int(layer.dialog) == dialog:
			return true
	return false

func _remove_dialog(dialog: int) -> void:
	_remove_dialog_from(_layers, dialog)

func _remove_dialog_from(layers: Array[Dictionary], dialog: int) -> void:
	for index in range(layers.size() - 1, -1, -1):
		if int(layers[index].dialog) == dialog:
			layers.remove_at(index)

func _prune_to_status_layers() -> void:
	for index in range(_layers.size() - 1, -1, -1):
		if _status_outer_rows(int(_layers[index].dialog)) < 0:
			_layers.remove_at(index)

func _result(changed: bool, completed: bool) -> Dictionary:
	return {"ok": true, "changed": changed, "completed": completed,
		"phase": phase, "active_dialog": _active_dialog}

func _failure(message: String) -> Dictionary:
	validation_error = message
	return {"ok": false, "error": message}
