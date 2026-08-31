extends SceneTree

const Collision = preload("res://godot/game/room_object_collision.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var ordered := Collision.first_overlap(4, Vector3.ZERO, [
		{"object_id": 9, "position": Vector3(0.5, 0.0, 0.5)},
		{"object_id": 7, "position": Vector3(0.25, 0.0, 0.25)},
	])
	_check(ordered.ok and ordered.overlaps and ordered.object_id == 7,
		"object collision returns the lowest overlapping source object ID, not input order")
	var edge := Collision.first_overlap(4, Vector3.ZERO, [
		{"object_id": 7, "position": Vector3(Collision.OVERLAP_REACH, 0.0, 0.0)},
	])
	var inside := Collision.first_overlap(4, Vector3.ZERO, [
		{"object_id": 7, "position": Vector3(Collision.OVERLAP_REACH - 0.0001, 0.0, 0.0)},
	])
	_check(edge.ok and not edge.overlaps and inside.ok and inside.overlaps,
		"object collision preserves FFA's strict sixteen-pixel boundary")
	var inactive := Collision.first_overlap(4, Vector3.ZERO, [
		{"object_id": 7, "position": Vector3.ZERO, "active": false},
	])
	_check(inactive.ok and not inactive.overlaps,
		"inactive source records are skipped before collision evaluation")
	var duplicate := Collision.first_overlap(4, Vector3.ZERO, [
		{"object_id": 7, "position": Vector3.ZERO},
		{"object_id": 7, "position": Vector3.ZERO},
	])
	_check(not duplicate.ok and "more than once" in String(duplicate.error),
		"collision candidates reject duplicate source object identities")
	var snapped := Collision.snap_position_to_nearest_tile_8px(Vector2i(4, 252))
	_check(snapped.ok and snapped.position == Vector2i(8, 0),
		"source tile snapping rounds four-pixel halves upward and wraps byte overflow")
	if _failures.is_empty():
		print("room object collision self-test: %d checks" % _checks)
		quit(0)
		return
	for failure in _failures:
		push_error("room object collision self-test: " + failure)
	quit(1)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
