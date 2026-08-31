extends SceneTree

const Steering = preload("res://godot/game/fire_homing_steering.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	_check_state(Vector2i(100, 100), Vector2i(120, 110), 0x01, 0x11, 1, Vector2i(5, 10),
		"bit $01 swaps the halved target delta before selecting control bit $10")
	_check_state(Vector2i(100, 100), Vector2i(140, 140), 0x02, 0x82, 2, Vector2i(236, 20),
		"bit $02 negates the X delta and preserves its distinct $80 steering control")
	_check_state(Vector2i(100, 100), Vector2i(140, 60), 0x04, 0x14, 5, Vector2i(20, 236),
		"bit $04 rotates and negates both target deltas before state 6")
	_check_state(Vector2i(100, 100), Vector2i(120, 140), 0x08, 0x18, 2, Vector2i(10, 20),
		"the default direction leaves D/E ordered and sets the $10 high nibble")
	_check_state(Vector2i(100, 100), Vector2i(100, 80), 0x02, 0x22, 0, Vector2i(0, 246),
		"a zero pattern duplicates the target direction into both control nibbles")
	var wrapped := Steering.begin(Vector2i(250, 250), Vector2i(2, 2), 0x08)
	_check(wrapped.ok and wrapped.delta == Vector2i(132, 132) and int(wrapped.pattern_index) == 15,
		"state 5 subtracts halved source coordinates as unsigned bytes")
	var lost := Steering.begin(Vector2i.ZERO, Vector2i.ZERO, 0xff)
	_check(lost.ok and lost.target_lost,
		"an inactive target direction requests the source attack-object reinitialization path")
	var invalid := Steering.begin(Vector2i(-1, 0), Vector2i.ZERO, 0x01)
	_check(not invalid.ok and "unsigned source bytes" in String(invalid.error),
		"steering refuses a non-source coordinate instead of wrapping an authored value")
	if _failures.is_empty():
		print("FFA Fire homing steering self-test: %d checks passed" % _checks)
		quit(0)
	else:
		push_error("FFA Fire homing steering self-test failed: %s" % "; ".join(_failures))
		quit(1)

func _check_state(attack: Vector2i, target: Vector2i, direction: int, control: int,
		pattern_index: int, delta: Vector2i, description: String) -> void:
	var state := Steering.begin(attack, target, direction)
	_check(state.ok and not state.target_lost and int(state.control) == control and
		int(state.pattern_index) == pattern_index and state.delta == delta, description)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
