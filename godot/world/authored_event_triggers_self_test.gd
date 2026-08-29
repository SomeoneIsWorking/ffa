extends SceneTree

const Triggers = preload("res://godot/world/authored_event_triggers.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var result := Triggers.create([
		{"event_id": "intro", "room": Vector2i(7, 5), "cell": Vector2i(7, 4), "once": true},
		{"event_id": "loop", "room": Vector2i(8, 5), "cell": Vector2i(0, 4), "once": false},
	])
	_check(result.ok, "authored trigger records validate on the shared room grid")
	if not result.ok:
		quit(1)
		return
	var triggers: RefCounted = result.triggers
	var intro: Dictionary = triggers.resolve_position(Vector3(77.0, 3.0, 44.5))
	_check(intro.ok and intro.triggered and intro.event_id == &"intro" and
		intro.room == Vector2i(7, 5) and intro.cell == Vector2i(7, 4),
		"source-space position resolves to the authored room and cell")
	var consumed: Dictionary = triggers.resolve_position(Vector3(77.0, 3.0, 44.5))
	_check(consumed.ok and not consumed.triggered, "one-shot authored triggers consume exactly once")
	var boundary: Dictionary = triggers.resolve_position(Vector3(80.0, 3.0, 44.5))
	_check(boundary.ok and boundary.triggered and boundary.event_id == &"loop" and
		boundary.room == Vector2i(8, 5) and boundary.cell == Vector2i(0, 4),
		"room boundaries resolve without duplicating a source cell")
	var repeat: Dictionary = triggers.resolve_position(Vector3(80.0, 3.0, 44.5))
	_check(repeat.ok and repeat.triggered, "repeatable authored triggers remain available")
	var off_lattice: Dictionary = triggers.resolve_position(Vector3(77.01, 3.0, 44.5))
	_check(not off_lattice.ok and "aligned" in off_lattice.error,
		"off-lattice trigger positions are rejected")
	var duplicate := Triggers.create([
		{"event_id": "same", "room": Vector2i.ZERO, "cell": Vector2i.ZERO},
		{"event_id": "same", "room": Vector2i.ZERO, "cell": Vector2i.ZERO},
	])
	_check(not duplicate.ok and "duplicate" in duplicate.error,
		"duplicate authored trigger cells fail deterministically")
	triggers.reset_consumed()
	var reset: Dictionary = triggers.resolve_position(Vector3(77.0, 3.0, 44.5))
	_check(reset.ok and reset.triggered, "trigger consumption can be reset by the owning session")
	print("authored_event_triggers_self_test: %d checks run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
