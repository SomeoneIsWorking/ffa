extends SceneTree

const Direction = preload("res://godot/game/object_collision_direction.gd")
const ScriptTouch = preload("res://godot/game/player_script_touch.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var east := ScriptTouch.resolve(Vector2i(26, 16), Vector2i(18, 18), Direction.SOUTH)
	_check(east.ok and east.target_source == Vector2i(16, 16) and
		east.player_source == Vector2i(32, 16) and east.contact_direction == Direction.EAST and
		east.player_direction == Direction.NORTH,
		"script-on-touch snaps the target then places the player one tile east")
	var north := ScriptTouch.resolve(Vector2i(16, 2), Vector2i(18, 18), Direction.SOUTH)
	_check(north.ok and north.player_source == Vector2i(16, 0) and
		north.contact_direction == Direction.NORTH and north.player_direction == Direction.SOUTH,
		"script-on-touch resolves vertical contact after target snapping")
	var same_position := ScriptTouch.resolve(Vector2i(16, 16), Vector2i(16, 16), Direction.WEST)
	_check(same_position.ok and same_position.contact_direction == Direction.WEST and
		same_position.player_source == Vector2i(0, 16),
		"coincident objects use the target's facing and preserve source-byte wraparound")
	var invalid := ScriptTouch.resolve(Vector2i(-1, 0), Vector2i(0, 0), Direction.EAST)
	_check(not invalid.ok and "unsigned" in String(invalid.error),
		"script-on-touch rejects coordinates outside the source byte contract")
	if _failures.is_empty():
		print("player script-touch self-test: %d checks" % _checks)
		quit(0)
		return
	for failure in _failures:
		push_error("player script-touch self-test: " + failure)
	quit(1)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
