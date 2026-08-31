extends SceneTree

const WillBar = preload("res://godot/app/native_will_bar.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var empty := WillBar.source_tile_ids(0)
	_check(WillBar.source_fill_state(0) == {"ok": true, "full_tiles": 0, "partial_steps": 0},
		"empty Will leaves every source fill tile empty")
	_check(empty.ok and empty.tiles.size() == 20 and empty.tiles[0] == 0x7F and
		empty.tiles[1] == 0xF8 and empty.tiles[2] == 0xFA and empty.tiles[17] == 0xFA and
		empty.tiles[18] == 0xFE and empty.tiles[19] == 0x7F,
		"empty Will reproduces bank02's exact 20-tile template")
	_check(WillBar.source_fill_state(3) == {"ok": true, "full_tiles": 0, "partial_steps": 3},
		"a sub-tile Will charge selects the source partial-tile remainder")
	_check(WillBar.source_tile_ids(3).tiles[2] == 0xFD,
		"three Will units replace the first empty tile with source partial tile $fd")
	_check(WillBar.source_fill_state(4) == {"ok": true, "full_tiles": 1, "partial_steps": 0},
		"four Will units fill exactly one source bar tile")
	_check(WillBar.source_tile_ids(4).tiles.slice(2, 4) == [0xF9, 0xFA],
		"four Will units draw one source full tile followed by an empty tile")
	_check(WillBar.source_fill_state(0x3F) == {"ok": true, "full_tiles": 15, "partial_steps": 3},
		"the penultimate charge leaves one partial source tile")
	_check(WillBar.source_tile_ids(0x3F).tiles.slice(16, 18) == [0xF9, 0xFD],
		"charge $3f ends with the source full and three-quarter tiles")
	_check(WillBar.source_fill_state(0x40) == {"ok": true, "full_tiles": 16, "partial_steps": 0},
		"full Will fills all sixteen source bar tiles without an overflow partial")
	_check(WillBar.source_tile_ids(0x40).tiles.slice(2, 18).all(func(tile: int) -> bool: return tile == 0xF9),
		"full Will uses source full tile $f9 in every fill cell")
	_check(not WillBar.source_fill_state(-1).ok and not WillBar.source_fill_state(0x41).ok,
		"out-of-range values refuse instead of drawing a fabricated source bar")
	print("native Will bar self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
