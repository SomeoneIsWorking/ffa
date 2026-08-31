extends SceneTree

const WillBar = preload("res://godot/app/native_will_bar.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_check(WillBar.source_fill_state(0) == {"ok": true, "full_tiles": 0, "partial_steps": 0},
		"empty Will leaves every source fill tile empty")
	_check(WillBar.source_fill_state(3) == {"ok": true, "full_tiles": 0, "partial_steps": 3},
		"a sub-tile Will charge selects the source partial-tile remainder")
	_check(WillBar.source_fill_state(4) == {"ok": true, "full_tiles": 1, "partial_steps": 0},
		"four Will units fill exactly one source bar tile")
	_check(WillBar.source_fill_state(0x3F) == {"ok": true, "full_tiles": 15, "partial_steps": 3},
		"the penultimate charge leaves one partial source tile")
	_check(WillBar.source_fill_state(0x40) == {"ok": true, "full_tiles": 16, "partial_steps": 0},
		"full Will fills all sixteen source bar tiles without an overflow partial")
	_check(not WillBar.source_fill_state(-1).ok and not WillBar.source_fill_state(0x41).ok,
		"out-of-range values refuse instead of drawing a fabricated source bar")
	print("native Will bar self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
