extends SceneTree

const WillCharge = preload("res://godot/game/will_charge.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	_check(WillCharge.CHARGE_ADDRESS == 0xD858 and WillCharge.SUBPOINT_ADDRESS == 0xD880,
		"will-charge state retains the FFA WRAM addresses")
	var gauge := WillCharge.new(2, 0x95)
	var result: Dictionary = gauge.tick(1)
	_check(result.ok and result.charge_increased and result.charge == 3 and result.subpoint == 0,
		"the $96 subpoint threshold increments charge and retains the remainder")
	result = gauge.tick(0xFF)
	_check(result.ok and result.charge_increased and result.subpoint == 0x69 and result.charge == 4,
		"an eight-bit subpoint addition crosses the threshold and retains the remainder")
	var crossing := WillCharge.new(1, 0x90)
	result = crossing.tick(0x0A)
	_check(result.ok and result.charge_increased and result.subpoint == 4 and crossing.charge == 2,
		"a threshold crossing increments once and subtracts exactly $96")
	var full := WillCharge.new(WillCharge.MAX_CHARGE, 0x95)
	result = full.tick(1)
	_check(result.ok and result.charge == WillCharge.MAX_CHARGE,
		"charge growth is capped at the ROM's $40 maximum")
	_check(full.consume() == WillCharge.MAX_CHARGE and full.charge == 0,
		"consuming the gauge returns its old value and clears it")
	var invalid := gauge.tick(-1)
	_check(not invalid.ok and gauge.charge == 4,
		"invalid Will input is rejected without mutating charge")
	var filled: Dictionary = gauge.fill()
	_check(filled.ok and filled.previous == 4 and gauge.charge == WillCharge.MAX_CHARGE and
		gauge.subpoint == 0x69, "Crystal-style fill sets charge to $40 without changing the subpoint")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
