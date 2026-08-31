extends SceneTree

const Motion = preload("res://godot/game/fire_homing_pattern_motion.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	_check_step(0x11, Vector2i(6, 2), Vector2i(6, 2),
		"low bit $01 keeps an ordinary E/D source step unchanged")
	_check_step(0x42, Vector2i(6, 2), Vector2i(-6, -2),
		"low bit $02 with high bit $04 negates both source axes")
	_check_step(0x82, Vector2i(6, 2), Vector2i(-6, 2),
		"low bit $02 with high bit $08 negates E only")
	_check_step(0x14, Vector2i(6, 2), Vector2i(2, -6),
		"low bit $04 with high bit $01 rotates and negates E")
	_check_step(0x24, Vector2i(6, 2), Vector2i(-2, -6),
		"low bit $04 with high bit $02 rotates and negates both source axes")
	_check_step(0x18, Vector2i(6, 2), Vector2i(2, 6),
		"default low-direction branch swaps axes when high bit $01 is set")
	_check_step(0x28, Vector2i(6, 2), Vector2i(-2, 6),
		"default low-direction branch swaps axes and negates D without high bit $01")
	var finished := Motion.advance(_patterns(), 0, 1, 0x11)
	_check(finished.ok and finished.reselect_target,
		"a pattern terminator returns control to the next source target-selection state")
	var invalid := Motion.advance(_patterns(), 0, 2, 0x11)
	_check(not invalid.ok and "past" in String(invalid.error),
		"state-6 model refuses a step beyond the decoded source terminator")
	if _failures.is_empty():
		print("FFA Fire homing pattern motion self-test: %d checks passed" % _checks)
		quit(0)
	else:
		push_error("FFA Fire homing pattern motion self-test failed: %s" % "; ".join(_failures))
		quit(1)

func _check_step(control: int, source_step: Vector2i, expected: Vector2i, description: String) -> void:
	var patterns := _patterns(source_step)
	var result := Motion.advance(patterns, 0, 0, control)
	_check(result.ok and not result.reselect_target and result.displacement == expected and
		int(result.movement_direction) == ((control & 0x0f) | 0x10), description)

func _patterns(first_step: Vector2i = Vector2i(6, 2)) -> Dictionary:
	var patterns: Array[Dictionary] = []
	for pattern_index in 16:
		patterns.append({"ok": true, "steps": [first_step]})
	return {"ok": true, "patterns": patterns}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
