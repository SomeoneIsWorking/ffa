extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const StartupMenu = preload("res://godot/game/native_startup_menu.gd")

var _failures: Array[String] = []
var _checks: int = 0

func _init() -> void:
	var summaries: Array[Dictionary] = [
		{"ok": true, "available": false, "state": "empty", "slot": 1,
			"message": "Native save slot 1 is empty"},
		{"ok": true, "available": true, "state": "available", "slot": 2,
			"level": 4, "current_hp": 28, "max_hp": 31, "message": "Load slot 2"},
	]
	var menu := StartupMenu.new(summaries)
	_check(menu.validation_error.is_empty() and menu.entries().size() == 3 and
		String(menu.entries()[0].kind) == "new_game" and int(menu.entries()[2].slot) == 2,
		"startup menu owns one New Game row and exactly two ordered native slots")
	menu.handle_input(InputFrame.UP)
	_check(menu.cursor == 2, "startup navigation wraps upward across all three rows")
	menu.handle_input(0)
	var load := menu.handle_input(InputFrame.A)
	_check(load.selected and load.command == {"operation": "load", "slot": 2},
		"available slot selection emits one native load command")
	menu.handle_input(0)
	menu.handle_input(InputFrame.DOWN)
	menu.handle_input(0)
	menu.handle_input(InputFrame.DOWN)
	menu.handle_input(0)
	var empty := menu.handle_input(InputFrame.A)
	_check(not empty.selected and menu.message == "Native save slot 1 is empty",
		"empty slot selection stays in startup and reports the authoritative summary")
	menu.handle_input(0)
	menu.handle_input(InputFrame.UP)
	menu.handle_input(0)
	var new_game := menu.handle_input(InputFrame.A)
	_check(new_game.selected and new_game.command == {"operation": "new_game"},
		"New Game selection emits a distinct command without a slot")
	var malformed := StartupMenu.new([summaries[0]])
	_check(not malformed.validation_error.is_empty() and
		not malformed.handle_input(InputFrame.A).selected,
		"startup menu refuses a slot census smaller than two")
	var misordered := StartupMenu.new([summaries[1], summaries[0]])
	_check(not misordered.validation_error.is_empty(),
		"startup menu refuses summaries that are not ordered slot 1 then slot 2")
	menu.block("session initialization failed")
	menu.handle_input(0)
	_check(not menu.handle_input(InputFrame.A).selected and
		menu.message == "session initialization failed",
		"a blocked session cannot escape startup through selection input")
	for failure in _failures:
		push_error("FFA startup-menu self-test: " + failure)
	if _failures.is_empty():
		print("FFA startup-menu self-test: %d checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
