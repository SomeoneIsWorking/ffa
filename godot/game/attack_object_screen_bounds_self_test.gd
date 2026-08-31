extends SceneTree

const Bounds = preload("res://godot/game/attack_object_screen_bounds.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var inside: Dictionary = Bounds.evaluate(Vector2i(0xa0, 0x88))
	_check(inside.ok and not inside.remove and inside.hud_boundary == 0x88,
		"the ordinary status-window boundary retains the final in-range source coordinate")
	var right: Dictionary = Bounds.evaluate(Vector2i(0xa1, 0x20))
	_check(right.ok and right.remove,
		"bank01 removes an object at raw runtime X $a1")
	var hud_edge: Dictionary = Bounds.evaluate(Vector2i(0x20, 0x88))
	var below_hud: Dictionary = Bounds.evaluate(Vector2i(0x20, 0x89))
	_check(hud_edge.ok and not hud_edge.remove and below_hud.ok and below_hud.remove,
		"bank01 retains Y equal to wVideoWY + 8 and removes the next lower-screen pixel")
	var wrapped: Dictionary = Bounds.evaluate(Vector2i(0x20, 0x05), 0xfc)
	_check(wrapped.ok and wrapped.hud_boundary == 0x04 and wrapped.remove,
		"the HUD threshold preserves the source's eight-bit add wrap")
	_check(not Bounds.evaluate(Vector2i(-1, 0x20)).ok and not Bounds.evaluate(Vector2i(0x20, 0x100)).ok and
		not Bounds.evaluate(Vector2i(0x20, 0x20), -1).ok,
		"the pure predicate refuses coordinates and Window Y values the source cannot hold")
	if _failures.is_empty():
		print("FFA attack-object screen bounds self-test: %d checks passed" % _checks)
		quit(0)
	else:
		push_error("FFA attack-object screen bounds self-test failed: %s" % "; ".join(_failures))
		quit(1)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
