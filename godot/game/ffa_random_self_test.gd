extends SceneTree

const RandomState = preload("res://godot/game/ffa_random.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	_check(RandomState.STATE0_ADDRESS == 0xC0B0 and RandomState.STATE1_ADDRESS == 0xC0B1 and
		RandomState.TABLE_OFFSET == 0x2A1E, "random state retains the FFA addresses")
	var table := PackedByteArray()
	for value in RandomState.TABLE_SIZE:
		table.append(value)
	var rng := RandomState.new(table, 0x10, 0x20)
	var result: Dictionary = rng.next_byte()
	_check(result.ok and result.value == 0x31 and result.state0 == 0x11 and result.state1 == 0x20,
		"random state increments state0 then sums the two table entries")
	var collision := RandomState.new(table, 0x10, 0x11)
	result = collision.next_byte()
	_check(result.ok and result.value == 0x21 and result.state0 == 0x11 and result.state1 == 0x10,
		"equal states decrement state1 before the table lookup")
	var wrap := RandomState.new(table, 0xFF, 0x00)
	result = wrap.next_byte()
	_check(result.ok and result.value == 0xFF and result.state0 == 0 and result.state1 == 0xFF,
		"state0 wraps as an unsigned byte")
	var invalid_table := RandomState.new(PackedByteArray([1, 2]), 0, 0)
	_check(not invalid_table.next_byte().ok, "a truncated random table is rejected")
	var invalid_state := RandomState.new(table, -1, 0)
	_check(not invalid_state.next_byte().ok, "an invalid random seed is rejected")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
