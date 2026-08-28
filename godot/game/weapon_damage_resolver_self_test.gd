extends SceneTree

const Resolver = preload("res://godot/game/weapon_damage_resolver.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	_test_formula_with_weakness()
	_test_formula_without_weakness()
	_test_random_boundaries()
	_test_immunity_and_zero_base()
	_test_invalid_inputs()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_formula_with_weakness() -> void:
	var result: Dictionary = Resolver.resolve({
		"attack_power": 80,
		"physical_defense": 20,
		"attack_elements": 0x04,
		"weapon_bonus_elements": 0x08,
		"weakness_mask": 0x08,
		"immunity_mask": 0,
		"charge": 0x20,
		"random_byte": 128,
	})
	_check(result["ok"], "complete physical weapon inputs resolve")
	_check(result["weakness_applied"], "weapon bonus overlap applies elemental vulnerability")
	_check(result["adjusted_physical_defense"] == 5, "weakness quarters physical defense")
	_check(result["base_damage"] == 75, "base is effective AP minus adjusted physical defense")
	_check(result["charge_contribution"] == 37, "charge contribution is floor(base*charge/64)")
	_check(result["random_contribution"] == 9, "injected random byte contributes floor(base*random/1024)")
	_check(result["queued_damage"] == 121, "resolver returns the complete queued damage scalar")

func _test_formula_without_weakness() -> void:
	var result: Dictionary = Resolver.resolve({
		"attack_power": 80,
		"physical_defense": 20,
		"attack_elements": 0x04,
		"weapon_bonus_elements": 0x08,
		"weakness_mask": 0x04,
		"immunity_mask": 0,
		"charge": 0x20,
		"random_byte": 128,
	})
	_check(result["ok"], "non-vulnerable physical weapon inputs resolve")
	_check(not result["weakness_applied"] and result["adjusted_physical_defense"] == 20,
		"non-overlapping weapon bonus leaves physical defense unchanged")
	_check(result["base_damage"] == 60, "non-vulnerable AP-defense base is preserved")
	_check(result["charge_contribution"] == 30 and result["queued_damage"] == 97,
		"non-vulnerable charge and random terms use the base")

func _test_random_boundaries() -> void:
	var no_random: Dictionary = Resolver.resolve(_input(100, 0, 0, 0, 0, 0, 0))
	var maximum_random: Dictionary = Resolver.resolve(_input(100, 0, 0, 0, 0, 0, 0xFF))
	_check(no_random["random_contribution"] == 0 and no_random["queued_damage"] == 100,
		"random byte zero adds no damage")
	_check(maximum_random["random_contribution"] == 24 and maximum_random["queued_damage"] == 124,
		"random byte $ff remains within the evidenced 0..25 percent term")

	var full_charge: Dictionary = Resolver.resolve(_input(10, 0, 0, 0, 0, 0, 0, 0x40))
	_check(full_charge["charge_contribution"] == 10 and full_charge["queued_damage"] == 20,
		"charge $40 produces the exact fixed-point charge contribution")

func _test_immunity_and_zero_base() -> void:
	var immune: Dictionary = Resolver.resolve({
		"attack_power": 200,
		"physical_defense": 1,
		"attack_elements": 0x10,
		"weapon_bonus_elements": 0x10,
		"weakness_mask": 0x10,
		"immunity_mask": 0x10,
		"charge": 0x40,
		"random_byte": 0xFF,
	})
	_check(immune["ok"] and immune["elementally_immune"] and immune["queued_damage"] == 0,
		"immunity returns an explicit zero queued value before damage arithmetic")
	_check(not immune["weakness_applied"], "immunity does not guess a vulnerability result")

	var equal_defense: Dictionary = Resolver.resolve(_input(20, 20, 0, 0, 0, 0, 0xFF))
	var greater_defense: Dictionary = Resolver.resolve(_input(19, 20, 0, 0, 0, 0, 0xFF))
	_check(equal_defense["ok"] and equal_defense["queued_damage"] == 0,
		"AP equal to physical defense produces zero damage")
	_check(greater_defense["ok"] and greater_defense["base_damage"] == 0 and
		greater_defense["queued_damage"] == 0,
		"AP below physical defense clamps the base to zero")

func _test_invalid_inputs() -> void:
	var missing := _input(20, 4, 0, 0, 0, 0, 0)
	missing.erase("random_byte")
	var missing_result: Dictionary = Resolver.resolve(missing)
	_check(not missing_result["ok"] and "random_byte" in missing_result["error"],
		"missing random input is rejected instead of using a host RNG")

	var invalid_charge: Dictionary = Resolver.resolve(_input(20, 4, 0, 0, 0, 0, 0, 0x41))
	_check(not invalid_charge["ok"] and "0..$40" in invalid_charge["error"],
		"charge outside the WRAM-documented range is rejected")

	var invalid_mask: Dictionary = Resolver.resolve(_input(20, 4, 0x100, 0, 0, 0, 0))
	_check(not invalid_mask["ok"] and "attack_elements" in invalid_mask["error"],
		"element masks outside one byte are rejected")

	var non_integer: Dictionary = Resolver.resolve(_input(20, 4, 0, 0, 0, 0, 0, 0, 1.5))
	_check(not non_integer["ok"] and "random_byte" in non_integer["error"],
		"non-integer random input is rejected")

func _input(attack_power: int, physical_defense: int, attack_elements: int,
		weapon_bonus_elements: int, weakness_mask: int, immunity_mask: int, random_byte: int,
		charge: int = 0, random_override: Variant = null) -> Dictionary:
	var selected_random: Variant = random_byte if random_override == null else random_override
	return {
		"attack_power": attack_power,
		"physical_defense": physical_defense,
		"attack_elements": attack_elements,
		"weapon_bonus_elements": weapon_bonus_elements,
		"weakness_mask": weakness_mask,
		"immunity_mask": immunity_mask,
		"charge": charge,
		"random_byte": selected_random,
	}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
