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
	var infliction: Dictionary = Status.resolve_infliction(Status.POISON | Status.DARK, 0x11)
	_check(infliction.ok and infliction.inflicted == Status.POISON,
		"status owner ports the playerHit swapped-byte infliction roll")
	var invalid_roll: Dictionary = Status.resolve_infliction(Status.POISON, 0x100)
	_check(not invalid_roll.ok, "status owner rejects invalid infliction roll bytes")
	var poison: RefCounted = Status.new()
	_check(poison.inflict(Status.POISON).ok, "status owner starts a poison timer")
	var first_poison_tick: Dictionary = poison.tick(100, 100)
	_check(first_poison_tick.damage == 6 and first_poison_tick.ticked == Status.POISON,
		"poison ticks for floor(max HP / 20) plus one")
	var quiet_poison_tick: Dictionary
	for _tick in 59:
		quiet_poison_tick = poison.tick(100, 94)
	_check(quiet_poison_tick.damage == 0, "poison waits its documented 60-frame interval")
	var second_poison_tick: Dictionary = poison.tick(100, 94)
	_check(second_poison_tick.damage == 6, "poison repeats after its 60-frame interval")
	var expiry: Dictionary
	for _tick in (Status.STATUS_DURATION_FRAMES - 61):
		expiry = poison.tick(100, 94)
	_check(expiry.expired & Status.POISON != 0 and not poison.has(Status.POISON),
		"poison expires after the FFA status duration")
	var fuji: RefCounted = Status.new(Status.FUJI_ASK)
	var fuji_tick: Dictionary = fuji.tick(100, 50)
	_check(fuji_tick.healing == 6 and fuji_tick.ticked == Status.FUJI_ASK,
		"Fuji status heals for the documented bounded amount")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
