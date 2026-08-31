extends SceneTree

const FlyingSword = preload("res://godot/game/flying_sword_special.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var special: RefCounted = FlyingSword.new()
	_check(not special.begin(Vector3.ZERO, 0), "flying sword refuses an ambiguous launch direction")
	_check(special.begin(Vector3(3.0, 2.0, 4.0), 0x01), "flying sword saves the outbound player origin")
	var return_start: Dictionary = special.begin_return()
	_check(return_start.ok and int(return_start.direction) == 0x02 and special.phase == special.Phase.RETURNING,
		"outbound completion restarts the special sword in the reverse source direction")
	_check(_follow_target(special, Vector3(8.0, 2.0, 5.0), 0x01, Vector3(7.0, 2.0, 5.0)),
		"eastbound return sword keeps the player sixteen pixels west of the selected object")
	_check(_follow_target(special, Vector3(8.0, 2.0, 5.0), 0x02, Vector3(9.0, 2.0, 5.0)),
		"westbound return sword keeps the player sixteen pixels east of the selected object")
	_check(_follow_target(special, Vector3(8.0, 2.0, 5.0), 0x04, Vector3(8.0, 2.0, 6.0)),
		"northbound return sword keeps the player sixteen pixels south of the selected object")
	_check(_follow_target(special, Vector3(8.0, 2.0, 5.0), 0x08, Vector3(8.0, 2.0, 4.0)),
		"southbound return sword keeps the player sixteen pixels north of the selected object")
	_check(_follow_target(special, Vector3(8.0, 2.0, 5.0), 0x65, Vector3(7.0, 2.0, 5.0)),
		"control $65 preserves its diagonal direction mask while source priority follows its east bit")
	var finish: Dictionary = special.finish_return()
	_check(finish.ok and finish.position == Vector3(3.0, 2.0, 4.0) and special.phase == special.Phase.COMPLETE,
		"return completion exposes the one final move toward the saved origin")
	_check(not special.begin_return().ok and not special.finish_return().ok,
		"terminal flying sword lifecycle refuses duplicate transitions")
	if _failures.is_empty():
		print("FFA flying sword special self-test: %d checks passed" % _checks)
		quit(0)
	else:
		push_error("FFA flying sword special self-test failed: %s" % "; ".join(_failures))
		quit(1)

func _follow_target(special: RefCounted, position: Vector3, direction: int, expected: Vector3) -> bool:
	var follow: Dictionary = special.follow_target({"position": position, "direction": direction})
	return follow.ok and follow.position == expected and int(follow.direction) == direction

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
