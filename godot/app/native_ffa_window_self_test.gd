extends SceneTree

const SourceWindow = preload("res://godot/app/native_ffa_window.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var dialog := Rect2i(0, 10, 19, 7)
	_check(SourceWindow.outer_tile_rect(dialog) == Rect2i(0, 10, 20, 8) and
			SourceWindow.source_rect(Vector2(400.0, 360.0), dialog) == Rect2(0.0, 200.0, 400.0, 160.0),
		"dialog windowData inclusive deltas cover the lower 20x8 source tiles")
	_check(SourceWindow.dialog_record_away_from_player(dialog, 79) == dialog and
			SourceWindow.dialog_record_away_from_player(dialog, 80) == Rect2i(0, 0, 19, 7) and
			SourceWindow.dialog_record_away_from_player(dialog, 0xFF) == Rect2i(0, 0, 19, 7),
		"drawWindow keeps the lower dialog above player tile 10 and moves it to row zero at the boundary")
	var frame := SourceWindow.source_tile_rows(Rect2i(11, 1, 7, 3))
	_check(frame.ok and frame.outer == Rect2i(11, 1, 8, 4) and
			frame.rows[0] == PackedInt32Array([0x77, 0x78, 0x78, 0x78, 0x78, 0x78, 0x78, 0x79]) and
			frame.rows[1] == PackedInt32Array([0x7A, 0x7F, 0x7F, 0x7F, 0x7F, 0x7F, 0x7F, 0x7B]) and
			frame.rows[3] == PackedInt32Array([0x7C, 0x7D, 0x7D, 0x7D, 0x7D, 0x7D, 0x7D, 0x7E]),
		"window frame uses drawWindow's exact top, middle, blank, side, and bottom tiles")
	var partial := SourceWindow.source_tile_rows(Rect2i(11, 1, 7, 3), 3)
	_check(partial.ok and partial.rows.size() == 3 and partial.rows[2][0] == 0x7A and
			partial.rows[2][7] == 0x7B,
		"partial opening keeps the final visible row as a middle row until the bottom step")
	var closing := SourceWindow.source_tile_rows(Rect2i(11, 1, 7, 3), 3, 1)
	_check(closing.ok and closing.first_visible_row == 1 and closing.rows.size() == 3 and
			closing.rows[0][0] == 0x7A and closing.rows[2][0] == 0x7C,
		"partial closing keeps the remaining middle and bottom suffix at its source rows")
	var both_text_lines := SourceWindow.visible_text_line_indices(2, 8, 1, 7)
	var lower_text_line := SourceWindow.visible_text_line_indices(2, 8, 2, 6)
	var no_text_lines := SourceWindow.visible_text_line_indices(2, 8, 4, 4)
	_check(both_text_lines.ok and both_text_lines.indices == PackedInt32Array([0, 1]) and
			lower_text_line.indices == PackedInt32Array([1]) and no_text_lines.indices.is_empty(),
		"closing restores each source text line only when its containing row is removed")
	var invalid := SourceWindow.source_tile_rows(Rect2i(19, 17, 2, 2))
	var invalid_range := SourceWindow.source_tile_rows(Rect2i(11, 1, 7, 3), 4, 1)
	var invalid_text := SourceWindow.visible_text_line_indices(2, 4, 1, 4)
	_check(not invalid.ok and not invalid_range.ok and not invalid_text.ok,
		"window records, visible ranges, and text rows outside the source tilemap are refused")
	print("native FFA window self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
