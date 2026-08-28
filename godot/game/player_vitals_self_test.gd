extends SceneTree

const Vitals = preload("res://godot/game/player_vitals.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	_check(Vitals.CURRENT_HP_ADDRESS == 0xD7B2 and Vitals.MAX_HP_ADDRESS == 0xD7B4,
		"player vitals retain the FFA WRAM HP addresses")
	var vitals := Vitals.new(0x1234, 0x2345)
	_check(vitals.current_hp == 0x1234 and vitals.max_hp == 0x2345,
		"player vitals preserve separate current and maximum HP")
	var damage := vitals.subtract_damage(0x0034)
	_check(damage.ok and damage.remaining_hp == 0x1200 and not damage.defeated,
		"player HP subtracts an already-decoded damage value")
	damage = vitals.subtract_damage(0xFFFF)
	_check(damage.ok and damage.remaining_hp == 0 and damage.defeated and vitals.is_defeated(),
		"player HP subtraction saturates at zero")
	_check(vitals.set_current_hp(7) and vitals.current_hp == 7 and
		vitals.set_max_hp(9) and vitals.max_hp == 9,
		"player vitals accept valid runtime updates")
	_check(not vitals.set_current_hp(-1) and vitals.current_hp == 7,
		"invalid current HP is rejected without mutation")
	_check(not vitals.set_max_hp(0x10000) and vitals.max_hp == 9,
		"invalid maximum HP is rejected without mutation")
	var invalid_damage := vitals.subtract_damage(-1)
	_check(not invalid_damage.ok and vitals.current_hp == 7,
		"invalid damage is rejected without mutation")
	var invalid := Vitals.new(-1, 0)
	_check(invalid.validation_error() != "" and invalid.current_hp == 0,
		"invalid initial vitals are not accepted as decoded state")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
