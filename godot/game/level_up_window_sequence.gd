class_name FfaLevelUpWindowSequence
extends RefCounted

const WindowTransition = preload("res://godot/game/ffa_window_transition.gd")
const ContentTransition = preload("res://godot/game/ffa_window_content_transition.gd")

## Owns the ordered window stack used by FFA's level-up menu after dialog `$21`.
##
## bank02:`$49af-$49c6` opens the five status records in this order. Dialog `$1a`
## deliberately has no border: drawWindowStart finishes it without drawing rows.
const STATUS_DIALOGS := [
	{"dialog": 0x12, "outer_rows": 12, "content_items": 4},
	{"dialog": 0x13, "outer_rows": 3, "content_items": 1},
	{"dialog": 0x14, "outer_rows": 14, "content_items": 5},
	{"dialog": 0x1A, "outer_rows": 0, "content_items": 2},
	{"dialog": 0x15, "outer_rows": 6, "content_items": 1},
]
const DIALOG_CONFIG := {
	0x17: {"outer_rows": 6, "content_items": 2, "content_on_final_row": true},
	0x18: {"outer_rows": 6, "content_items": 4, "content_on_final_row": true},
	0x19: {"outer_rows": 6, "content_items": 2, "content_on_final_row": true},
}

enum Phase { IDLE, OPENING, PRINTING, OPEN, CLOSING }

var phase: int = Phase.IDLE
var validation_error := ""

var _layers: Array[Dictionary] = []
var _chain: Array[Dictionary] = []
var _chain_index := 0
var _active_dialog := -1
var _transition: RefCounted
var _content_transition: RefCounted
var _preserve_layers := false
var _preview_refresh := false
var _preview_setup_pending := false
var _preview_visible_content_items := 0
var _preview_totals_ready := false

func begin_status_chain(preserve_layers: bool = false) -> Dictionary:
	if phase != Phase.IDLE and phase != Phase.OPEN:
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

func begin_growth_preview_refresh() -> Dictionary:
	if phase != Phase.OPEN or not _contains_dialog(0x18):
		return _failure("growth preview can refresh only while dialog $18 is open")
	_chain.clear()
	_chain_index = 0
	_preserve_layers = true
	_preview_refresh = true
	_preview_setup_pending = false
	_preview_visible_content_items = 0
	_preview_totals_ready = false
	_active_dialog = 0x12
	_content_transition = ContentTransition.new(4)
	var begun: Dictionary = _content_transition.begin()
	if not begun.ok:
		return _failure(String(begun.error))
	phase = Phase.PRINTING
	return _result(false, false)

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
	if phase != Phase.OPENING and phase != Phase.PRINTING and phase != Phase.CLOSING:
		return _failure("level-up window sequence has no active transition")
	if phase == Phase.PRINTING:
		return _tick_content()
	if _preview_setup_pending:
		_preview_setup_pending = false
		_preview_totals_ready = true
		_active_dialog = 0x1A
		return _result(false, false)
	if _active_dialog == 0x1A and _preview_refresh:
		phase = Phase.OPEN
		_active_dialog = -1
		_preview_refresh = false
		return _result(false, true)
	if _active_dialog == 0x1A:
		return _finish_open_dialog(false)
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
		return _finish_open_dialog(bool(advanced.changed))
	return _result(bool(advanced.changed), phase == Phase.OPEN)

func view() -> Dictionary:
	var visible_layers := _layers.duplicate(true)
	if phase == Phase.OPENING and _active_dialog != 0x1A and not _preview_refresh:
		var active_view: Dictionary = _transition.view()
		visible_layers.append({"dialog": _active_dialog,
			"first_visible_row": int(active_view.first_visible_row),
			"visible_row_count": int(active_view.visible_row_count),
			"outer_rows": int(active_view.outer_rows), "visible_content_item_count": 0,
			"content_item_count": _content_item_count(_active_dialog)})
	elif phase == Phase.CLOSING:
		_remove_dialog_from(visible_layers, _active_dialog)
		var closing_view: Dictionary = _transition.view()
		visible_layers.append({"dialog": _active_dialog,
			"first_visible_row": int(closing_view.first_visible_row),
			"visible_row_count": int(closing_view.visible_row_count),
			"outer_rows": int(closing_view.outer_rows),
			"visible_content_item_count": _content_item_count(_active_dialog),
			"content_item_count": _content_item_count(_active_dialog)})
	return {"phase": phase, "active_dialog": _active_dialog, "layers": visible_layers,
		"preview_refresh": _preview_refresh,
		"preview_content_item_count": _preview_visible_content_items,
		"preview_totals_ready": _preview_totals_ready}

func reset() -> void:
	phase = Phase.IDLE
	_layers.clear()
	_chain.clear()
	_chain_index = 0
	_active_dialog = -1
	_transition = null
	_content_transition = null
	_preserve_layers = false
	_preview_refresh = false
	_preview_setup_pending = false
	_preview_visible_content_items = 0
	_preview_totals_ready = false

func _begin_single(dialog: int) -> Dictionary:
	if phase != Phase.OPEN:
		return _failure("level-up window can open only after the previous transition completes")
	if not DIALOG_CONFIG.has(dialog):
		return _failure("level-up window dialog is not part of the source sequence")
	_chain.clear()
	_chain_index = 0
	_preserve_layers = true
	var config: Dictionary = DIALOG_CONFIG[dialog]
	return _start_dialog(dialog, int(config.outer_rows), int(config.content_items))

func _start_chain_record() -> Dictionary:
	if _chain_index >= _chain.size():
		if _preserve_layers:
			_prune_to_status_layers()
		phase = Phase.OPEN
		_active_dialog = -1
		return _result(false, true)
	var record: Dictionary = _chain[_chain_index]
	_chain_index += 1
	return _start_dialog(int(record.dialog), int(record.outer_rows), int(record.content_items))

func _start_dialog(dialog: int, outer_rows: int, content_items: int) -> Dictionary:
	_active_dialog = dialog
	phase = Phase.OPENING
	_content_transition = ContentTransition.new(content_items)
	if not _content_transition.validation_error.is_empty():
		return _failure(_content_transition.validation_error)
	if outer_rows == 0:
		_transition = null
		return _result(false, false)
	_transition = WindowTransition.new(outer_rows)
	var opening: Dictionary = _transition.begin_open()
	if not opening.ok:
		return _failure(String(opening.error))
	return _result(false, false)

func _finish_open_dialog(frame_changed: bool) -> Dictionary:
	_remove_dialog(_active_dialog)
	var outer_rows := _outer_rows(_active_dialog)
	_layers.append({"dialog": _active_dialog, "first_visible_row": 0,
		"visible_row_count": outer_rows, "outer_rows": outer_rows,
		"visible_content_item_count": 0,
		"content_item_count": _content_item_count(_active_dialog)})
	var begun: Dictionary = _content_transition.begin()
	if not begun.ok:
		return _failure(String(begun.error))
	phase = Phase.PRINTING
	if _content_starts_on_final_row(_active_dialog):
		var first_item: Dictionary = _content_transition.tick()
		if not first_item.ok:
			return _failure(String(first_item.error))
		_set_visible_content_items(_active_dialog, int(first_item.visible_item_count))
	return _result(frame_changed, false)

func _tick_content() -> Dictionary:
	var advanced: Dictionary = _content_transition.tick()
	if not advanced.ok:
		return _failure(String(advanced.error))
	if _preview_refresh:
		_preview_visible_content_items = int(advanced.visible_item_count)
		if bool(advanced.completed):
			phase = Phase.OPENING
			_preview_setup_pending = true
		return _result(true, false)
	_set_visible_content_items(_active_dialog, int(advanced.visible_item_count))
	if not bool(advanced.completed):
		return _result(true, false)
	if not _chain.is_empty():
		var next_record: Dictionary = _start_chain_record()
		if not next_record.ok:
			return next_record
		return _result(true, bool(next_record.completed))
	phase = Phase.OPEN
	_active_dialog = -1
	return _result(true, true)

func _status_outer_rows(dialog: int) -> int:
	for record in STATUS_DIALOGS:
		if int(record.dialog) == dialog:
			return int(record.outer_rows)
	return -1

func _outer_rows(dialog: int) -> int:
	if DIALOG_CONFIG.has(dialog):
		return int(DIALOG_CONFIG[dialog].outer_rows)
	return _status_outer_rows(dialog)

func _content_item_count(dialog: int) -> int:
	if DIALOG_CONFIG.has(dialog):
		return int(DIALOG_CONFIG[dialog].content_items)
	for record in STATUS_DIALOGS:
		if int(record.dialog) == dialog:
			return int(record.content_items)
	return -1

func _content_starts_on_final_row(dialog: int) -> bool:
	return DIALOG_CONFIG.has(dialog) and bool(DIALOG_CONFIG[dialog].content_on_final_row)

func _contains_dialog(dialog: int) -> bool:
	for layer in _layers:
		if int(layer.dialog) == dialog:
			return true
	return false

func _remove_dialog(dialog: int) -> void:
	_remove_dialog_from(_layers, dialog)

func _set_visible_content_items(dialog: int, visible_count: int) -> void:
	for index in range(_layers.size() - 1, -1, -1):
		if int(_layers[index].dialog) == dialog:
			_layers[index].visible_content_item_count = visible_count
			return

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
