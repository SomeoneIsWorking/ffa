extends SceneTree

const Resolver = preload("res://godot/game/magic_damage_resolver.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_normal_damage()
	_test_source_element_rules()
	_test_full_will_and_special_state()
	_test_invalid_input()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _input() -> Dictionary:
	return {"attack_power": 20, "magic_defense": 8, "attack_elements": 0x02,
		"weapon_bonus_elements": 0x00, "weakness_mask": 0x00, "immunity_mask": 0x00,
		"charge": 0, "random_byte": 0, "main_game_state": 0}

func _test_normal_damage() -> void:
	var result := Resolver.resolve(_input())
	_check(result.ok and result.queued_damage == 12 and result.base_damage == 12 and
		not result.full_will_doubled, "magic hit subtracts magic defense before charge/RNG additions")

func _test_source_element_rules() -> void:
	var immune := _input()
	immune.immunity_mask = 0x02
	var immune_result := Resolver.resolve(immune)
	_check(immune_result.ok and immune_result.elementally_immune and immune_result.queued_damage == 0,
		"magic immunity uses the item/spell attack element")
	var weak := _input()
	weak.weakness_mask = 0x04
	weak.weapon_bonus_elements = 0x04
	var weak_result := Resolver.resolve(weak)
	_check(weak_result.ok and weak_result.weakness_applied and weak_result.adjusted_magic_defense == 2 and
		weak_result.queued_damage == 18,
		"magic vulnerability follows the source weapon-bonus mask and quarters magic defense")

func _test_full_will_and_special_state() -> void:
	var full := _input()
	full.charge = 0x40
	var full_result := Resolver.resolve(full)
	_check(full_result.ok and full_result.base_damage == 24 and full_result.full_will_doubled and
		full_result.charge_contribution == 24 and full_result.queued_damage == 48,
		"a full Will gauge doubles magic base damage before its ordinary charge addition")
	var special := _input()
	special.main_game_state = 0x05
	var special_result := Resolver.resolve(special)
	_check(special_result.ok and special_result.special_attack_power == 15 and special_result.queued_damage == 7,
		"source special state applies 75 percent AP before magic-defense subtraction")

func _test_invalid_input() -> void:
	var invalid := _input()
	invalid.charge = 0x41
	_check(not Resolver.resolve(invalid).ok, "magic resolver rejects charge above the source maximum")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
