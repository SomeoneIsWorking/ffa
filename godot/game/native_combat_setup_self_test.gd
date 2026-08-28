extends SceneTree

const Setup = preload("res://godot/game/native_combat_setup.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_valid_setup()
	_test_missing_and_invalid_values()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_valid_setup() -> void:
	var parsed := Setup.parse("""
		player_hp 19 19
		player_stats 2 2 2
		equipment_id 1
		main_game_state 0
		will_charge 1
		will_subpoint 0
		player_defense 0
		 random_state 12 125
		""")
	_check(parsed.ok, "complete native setup parses")
	if parsed.ok:
		_check(parsed.player_current_hp == 19 and parsed.player_max_hp == 19,
			"setup preserves player HP values")
		_check(parsed.stat_power == 2 and parsed.stat_will == 2 and parsed.equipment_id == 1,
			"setup preserves explicit FFA player combat inputs")
		_check(parsed.player_defense == 0, "setup preserves explicit player total DP")
		_check(parsed.random_state0 == 12 and parsed.random_state1 == 125,
			"setup preserves both deterministic RNG state bytes")

func _test_missing_and_invalid_values() -> void:
	var missing := Setup.parse("player_hp 19 19")
	_check(not missing.ok and "missing" in missing.error, "incomplete setup fails explicitly")
	var bad_range := Setup.parse("""
		player_hp 19 19
		player_stats 2 2 2
		equipment_id 47
		main_game_state 0
		will_charge 1
		will_subpoint 0
		player_defense 0
		 random_state 12 125
		""")
	_check(not bad_range.ok and "equipment_id" in bad_range.error,
		"unsupported equipment fails instead of being clamped")
	var bad_defense := Setup.parse("""
		player_hp 19 19
		player_stats 2 2 2
		equipment_id 1
		main_game_state 0
		will_charge 1
		will_subpoint 0
		player_defense 256
		 random_state 12 125
		""")
	_check(not bad_defense.ok and "player_defense" in bad_defense.error,
		"player total DP outside one byte fails explicitly")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
