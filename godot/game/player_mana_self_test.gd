extends SceneTree

const Mana = preload("res://godot/game/player_mana.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	var mana: RefCounted = Mana.new(2, 6)
	var restored: Dictionary = mana.restore(8)
	_check(restored.ok and restored.restored == 4 and mana.current_mana == 6,
		"mana restoration clamps to the native max field")
	_check(mana.can_spend(3) and mana.spend(3) and mana.current_mana == 3 and
		not mana.can_spend(4) and not mana.spend(4),
		"mana spending refuses an unaffordable amount")
	var invalid: RefCounted = Mana.new(7, 6)
	_check(invalid.validation_error != "", "invalid mana ordering is rejected")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
