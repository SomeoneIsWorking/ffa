extends SceneTree

const Selector = preload("res://godot/game/fire_homing_target_selector.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var preferred := Selector.select(Vector2i(100, 100), 0x01, [
		_target(7, Vector2i(200, 100)), _target(8, Vector2i(99, 100))])
	_check(preferred.ok and preferred.found and int(preferred.target_id) == 7,
		"bit $01 keeps the >= X half-plane ahead of a closer < X target")
	var opposite := Selector.select(Vector2i(100, 100), 0x02, [
		_target(7, Vector2i(200, 100)), _target(8, Vector2i(99, 100))])
	_check(opposite.ok and opposite.found and int(opposite.target_id) == 8,
		"bit $02 reverses Fire's X half-plane priority")
	var north := Selector.select(Vector2i(100, 100), 0x04, [
		_target(7, Vector2i(100, 200)), _target(8, Vector2i(100, 99))])
	_check(north.ok and int(north.target_id) == 8,
		"bit $04 searches < Y before >= Y")
	var south := Selector.select(Vector2i(100, 100), 0x08, [
		_target(7, Vector2i(100, 200)), _target(8, Vector2i(100, 99))])
	_check(south.ok and int(south.target_id) == 7,
		"the default source branch searches >= Y before < Y")
	var qualified := Selector.select(Vector2i.ZERO, 0x01, [
		_target(7, Vector2i(1, 0), 0x10), _target(8, Vector2i(2, 0), 0x20),
		_target(9, Vector2i(3, 0), 0x90, 0xff), _target(10, Vector2i(4, 0), 0xa0)])
	_check(qualified.ok and int(qualified.target_id) == 8,
		"only $20/$90/$a0 collision classes with a non-$ff direction are Fire candidates")
	var tie := Selector.select(Vector2i.ZERO, 0x01, [
		_target(7, Vector2i(8, 8)), _target(8, Vector2i(8, 8))])
	_check(tie.ok and int(tie.target_id) == 8 and int(tie.score) == 80,
		"equal source scores replace the earlier target while scanning object IDs upward")
	var wrapped := Selector.select(Vector2i.ZERO, 0x01, [
		_target(7, Vector2i(127, 255)), _target(8, Vector2i(0, 100))])
	_check(wrapped.ok and int(wrapped.target_id) == 7 and int(wrapped.score) == 3458,
		"source score addition wraps to 16 bits before comparing candidates")
	var invalid := Selector.select(Vector2i.ZERO, 0x01, [_target(7, Vector2i.ZERO), _target(7, Vector2i.ONE)])
	_check(not invalid.ok and "duplicates" in String(invalid.error),
		"selector refuses an ambiguous source-object snapshot")
	if _failures.is_empty():
		print("FFA Fire homing target selector self-test: %d checks passed" % _checks)
		quit(0)
	else:
		push_error("FFA Fire homing target selector self-test failed: %s" % "; ".join(_failures))
		quit(1)

func _target(object_id: int, runtime_position: Vector2i, collision_flags: int = 0x20,
		direction: int = 0x01) -> Dictionary:
	return {"object_id": object_id, "runtime_position": runtime_position,
		"collision_flags": collision_flags, "direction": direction}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
