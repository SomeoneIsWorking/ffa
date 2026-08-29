extends SceneTree

const Status = preload("res://godot/game/player_status.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var status: RefCounted = Status.new(Status.CLEARABLE_MASK | Status.FUJI_ASK)
	_check(status.has(Status.POISON | Status.MOOGLE), "status owner reports active flags")
	var cleared: Dictionary = status.clear(Status.POISON | Status.STONE)
	_check(cleared.ok and cleared.removed == (Status.POISON | Status.STONE) and
		status.flags == (Status.DARK | Status.MOOGLE | Status.FUJI_ASK),
		"status owner clears only the requested flags")
	_check(status.apply(Status.POISON) and status.has(Status.POISON),
		"status owner can apply a bounded status bit")
	var invalid: RefCounted = Status.new(0x100)
	_check(invalid.validation_error != "", "status owner rejects values outside one byte")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
