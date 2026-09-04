extends SceneTree

const WindowTransition = preload("res://godot/game/ffa_window_transition.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_exact_open_and_close_calls()
	_test_invalid_transitions()
	print("FFA window transition self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_exact_open_and_close_calls() -> void:
	var transition: RefCounted = WindowTransition.new(4)
	var begun: Dictionary = transition.begin_open()
	var setup: Dictionary = transition.tick()
	var opening_ranges: Array[Vector2i] = []
	var opened: Dictionary = {}
	for _row in 4:
		opened = transition.tick()
		opening_ranges.append(Vector2i(transition.first_visible_row,
			transition.visible_row_count))
	_check(begun.ok and setup.ok and not setup.changed and
			opening_ranges == [Vector2i(0, 1), Vector2i(0, 2), Vector2i(0, 3), Vector2i(0, 4)] and
			opened.opened and transition.is_open(),
		"opening performs one no-draw setup call then reveals four rows from the top")
	var closing_begun: Dictionary = transition.begin_close()
	var close_setup: Dictionary = transition.tick()
	var closing_ranges: Array[Vector2i] = []
	var closed: Dictionary = {}
	for _row in 4:
		closed = transition.tick()
		closing_ranges.append(Vector2i(transition.first_visible_row,
			transition.visible_row_count))
	_check(closing_begun.ok and close_setup.ok and not close_setup.changed and
			closing_ranges == [Vector2i(1, 3), Vector2i(2, 2), Vector2i(3, 1), Vector2i(4, 0)] and
			closed.closed and transition.phase == transition.Phase.HIDDEN,
		"closing performs one setup call then removes four rows from the top")

func _test_invalid_transitions() -> void:
	var invalid: RefCounted = WindowTransition.new(0)
	var transition: RefCounted = WindowTransition.new(2)
	var early_close: Dictionary = transition.begin_close()
	transition.begin_open()
	var duplicate_open: Dictionary = transition.begin_open()
	_check(not invalid.begin_open().ok and not early_close.ok and not duplicate_open.ok,
		"invalid dimensions and out-of-order transition requests are refused")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
