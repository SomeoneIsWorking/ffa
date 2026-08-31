extends SceneTree

const NewGameState = preload("res://godot/game/new_game_state.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	var state := NewGameState.create(_equipment())
	_check(state.ok and state.vitals == {
		"current_hp": 19, "max_hp": 19, "current_mana": 6, "max_mana": 6,
	}, "new-game state preserves FFA's four initial vital fields")
	_check(state.ok and state.stats == {"stamina": 2, "power": 2, "wisdom": 2, "will": 2},
		"new-game state keeps Wisdom distinct from Will")
	_check(state.ok and state.progression == {"level": 1, "experience": 0, "money": 50} and
		state.total_ap == 6 and state.total_dp == 6,
		"new-game state derives progression, AP, and DP from canonical values")
	_check(state.ok and state.script_flags.size() == 16 and state.script_flags.count(0) == 16,
		"new-game state preserves the cleared 128-bit script-flag bank")
	_check(state.ok and state.equipment == {
		"weapon_id": 1, "helm_id": 39, "armor_id": 17, "shield_id": 28,
	} and state.equipped_raw == [1, 0x27, 0xAF, 0x11, 0xB0, 0x1C],
		"new-game state preserves semantic gear and the six-byte guest oracle projection")
	var projection := NewGameState.oracle_projection(state)
	_check(projection.inventory.items.size() == 16 and projection.inventory.items.count(0) == 16 and
		projection.inventory.magic.size() == 8 and projection.inventory.magic.count(0) == 8 and
		projection.inventory.equipment.size() == 12 and projection.inventory.equipment.count(0) == 12,
		"new-game oracle projection contains the complete empty inventory denominator")
	var wrong_category := _equipment()
	wrong_category[39].category_flags = 1
	_check(not NewGameState.create(wrong_category).ok,
		"new-game state rejects a decoded table with the wrong starting-gear category")
	var missing := _equipment()
	missing.erase(17)
	_check(not NewGameState.create(missing).ok,
		"new-game state rejects a missing canonical equipment record")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _equipment() -> Dictionary:
	return {
		1: {"power": 4, "category_flags": 1},
		17: {"power": 2, "category_flags": 2},
		28: {"power": 0, "category_flags": 8},
		39: {"power": 2, "category_flags": 4},
	}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
