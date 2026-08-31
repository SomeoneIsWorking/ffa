extends SceneTree

const Counts = preload("res://godot/game/native_room_spawn_counts.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var fixed := Counts.resolve({"min_count": 3, "max_count": 3})
	_check(fixed.ok and fixed.count == 3 and not fixed.consumes_random,
		"fixed source counts consume no random byte")
	var low := Counts.resolve({"min_count": 2, "max_count": 5}, 0)
	var high := Counts.resolve({"min_count": 2, "max_count": 5}, 255)
	_check(low.ok and low.count == 2 and high.ok and high.count == 5,
		"the high-byte multiply selects both inclusive count boundaries")
	_check(not Counts.resolve({"min_count": 2, "max_count": 5}).ok and
		not Counts.resolve({"min_count": 5, "max_count": 2}, 1).ok,
		"variable and malformed source count ranges are refused")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
