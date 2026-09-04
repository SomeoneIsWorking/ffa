extends SceneTree

const Sequence = preload("res://godot/game/level_up_window_sequence.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var sequence: RefCounted = Sequence.new()
	_check(sequence.begin_status_chain().ok and _active_dialog(sequence) == 0x12,
		"source status chain starts with dialog $12")
	_open_rows(sequence, 0x12, 12)
	_open_rows(sequence, 0x13, 3)
	_open_rows(sequence, 0x14, 14)
	_check(_active_dialog(sequence) == 0x1A and sequence.tick().ok and
		_active_dialog(sequence) == 0x15,
		"borderless AP/DP dialog $1a completes without fabricated frame rows")
	_open_rows(sequence, 0x15, 6)
	_check(sequence.phase == Sequence.Phase.OPEN and _layer_dialogs(sequence) ==
		PackedInt32Array([0x12, 0x13, 0x14, 0x1A, 0x15]),
		"status chain retains all five source dialogs in table order")
	_check(sequence.begin_growth_message().ok, "growth message starts after status input")
	_open_rows(sequence, 0x17, 6)
	_check(sequence.begin_growth_selection().ok, "growth selection starts after message input")
	_open_rows(sequence, 0x18, 6)
	_check(sequence.begin_confirmation().ok, "confirmation starts over growth selection")
	_open_rows(sequence, 0x19, 6)
	_check(sequence.begin_confirmation_close().ok, "No begins confirmation restoration")
	var setup: Dictionary = sequence.tick()
	_check(setup.ok and not setup.changed and _visible_rows(sequence, 0x19) == 6,
		"confirmation close setup preserves every row")
	for expected_rows in range(5, -1, -1):
		var restored: Dictionary = sequence.tick()
		_check(restored.ok and restored.changed and _visible_rows(sequence, 0x19) == expected_rows,
			"confirmation restores one top row before the remaining %d" % expected_rows)
	_check(sequence.phase == Sequence.Phase.OPEN and not _layer_dialogs(sequence).has(0x19),
		"confirmation is absent only after all six rows restore")
	_check(sequence.begin_confirmation().ok, "confirmation can reopen after No")
	_open_rows(sequence, 0x19, 6)
	_check(sequence.begin_status_chain(true).ok and _layer_dialogs(sequence).has(0x19),
		"confirmed growth retains the old window stack beneath the status redraw")
	_open_rows(sequence, 0x12, 12)
	_open_rows(sequence, 0x13, 3)
	_open_rows(sequence, 0x14, 14)
	sequence.tick()
	_open_rows(sequence, 0x15, 6)
	_check(_layer_dialogs(sequence) == PackedInt32Array([0x12, 0x13, 0x14, 0x1A, 0x15]),
		"completed post-growth redraw retires the covered growth and confirmation windows")
	print("level-up window sequence self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _open_rows(sequence: RefCounted, dialog: int, outer_rows: int) -> void:
	_check(_active_dialog(sequence) == dialog and _visible_rows(sequence, dialog) == 0,
		"dialog $%02x starts with no visible frame rows" % dialog)
	var setup: Dictionary = sequence.tick()
	_check(setup.ok and not setup.changed and _visible_rows(sequence, dialog) == 0,
		"dialog $%02x setup consumes one tick" % dialog)
	for expected_rows in range(1, outer_rows + 1):
		var row: Dictionary = sequence.tick()
		var visible := outer_rows if expected_rows == outer_rows else _visible_rows(sequence, dialog)
		_check(row.ok and row.changed and visible == expected_rows,
			"dialog $%02x opens source row %d of %d" % [dialog, expected_rows, outer_rows])

func _active_dialog(sequence: RefCounted) -> int:
	return int(sequence.view().active_dialog)

func _visible_rows(sequence: RefCounted, dialog: int) -> int:
	var layers: Array = sequence.view().layers
	for index in range(layers.size() - 1, -1, -1):
		if int(layers[index].dialog) == dialog:
			return int(layers[index].visible_row_count)
	return 0

func _layer_dialogs(sequence: RefCounted) -> PackedInt32Array:
	var dialogs := PackedInt32Array()
	for layer in sequence.view().layers:
		dialogs.append(int(layer.dialog))
	return dialogs

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
