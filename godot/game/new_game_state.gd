class_name FfaNewGameState
extends RefCounted

const PlayerCombatInputs = preload("res://godot/game/ffa_player_combat_inputs.gd")

## Canonical deterministic fields established by FFA's initStartingStatsAndTimers at bank02:$6e25.
## Spatial placement belongs to the authored world, and RNG seeding remains an explicit host policy:
## the original title path derives its two bytes from save-integrity register results and advances
## them every VBlank, so there is no single byte-exact "new game RNG seed" to copy.

const STARTING_EQUIPPED_RAW := [0x01, 0x27, 0xAF, 0x11, 0xB0, 0x1C]
const WEAPON_ID: int = 1
const HELM_ID: int = 39
const ARMOR_ID: int = 17
const SHIELD_ID: int = 28

const CATEGORY_WEAPON: int = 0x01
const CATEGORY_ARMOR: int = 0x02
const CATEGORY_HELM: int = 0x04
const CATEGORY_SHIELD: int = 0x08
const SCRIPT_FLAG_BYTES: int = 16

static func create(equipment_definitions: Dictionary) -> Dictionary:
	var category_expectations := {
		WEAPON_ID: CATEGORY_WEAPON,
		HELM_ID: CATEGORY_HELM,
		ARMOR_ID: CATEGORY_ARMOR,
		SHIELD_ID: CATEGORY_SHIELD,
	}
	for equipment_id in category_expectations:
		if not equipment_definitions.has(equipment_id):
			return _failure("new-game equipment ID %d is missing from the decoded FFA table" % equipment_id)
		var definition: Dictionary = equipment_definitions[equipment_id]
		if (int(definition.get("category_flags", 0)) & int(category_expectations[equipment_id])) == 0:
			return _failure("new-game equipment ID %d has the wrong FFA category" % equipment_id)

	var weapon_power := _power(equipment_definitions, WEAPON_ID)
	var helm_defense := _power(equipment_definitions, HELM_ID)
	var armor_defense := _power(equipment_definitions, ARMOR_ID)
	var shield_power := _power(equipment_definitions, SHIELD_ID)
	var attack := PlayerCombatInputs.resolve_attack(weapon_power, 2)
	var defense := PlayerCombatInputs.resolve_defense(2, helm_defense, armor_defense)
	if not attack.ok or not defense.ok:
		return _failure("new-game combat totals rejected decoded equipment powers")
	var total_ap: int = int(attack.total_ap)
	var total_dp: int = int(defense.total_dp)
	return {
		"ok": true,
		"vitals": {"current_hp": 19, "max_hp": 19, "current_mana": 6, "max_mana": 6},
		"stats": {"stamina": 2, "power": 2, "wisdom": 2, "will": 2},
		"progression": {"level": 1, "experience": 0, "money": 50},
		"script_flags": _zero_script_flags(),
		"status": 0,
		"will_charge": 1,
		"will_subpoint": 0,
		"main_game_state": 0,
		"equipment": {
			"weapon_id": WEAPON_ID,
			"helm_id": HELM_ID,
			"armor_id": ARMOR_ID,
			"shield_id": SHIELD_ID,
		},
		"equipped_raw": STARTING_EQUIPPED_RAW.duplicate(),
		# calulateAPDP overwrites the two padding bytes in this six-byte WRAM region with duplicates.
		"equipped_powers_raw": [weapon_power, helm_defense, total_ap, armor_defense, total_dp, shield_power],
		"total_ap": total_ap,
		"total_dp": total_dp,
	}

static func oracle_projection(state: Dictionary) -> Dictionary:
	if not bool(state.get("ok", false)):
		return state
	var zeros_16: Array[int] = []
	zeros_16.resize(16)
	zeros_16.fill(0)
	var zeros_12: Array[int] = []
	zeros_12.resize(12)
	zeros_12.fill(0)
	var zeros_8: Array[int] = []
	zeros_8.resize(8)
	zeros_8.fill(0)
	return {
		"schema": "ffa.new-game-state/v2",
		"producer": "godot-native-new-game-state",
		"inventory": {
			"item_amounts": zeros_16.duplicate(),
			"known_magic": zeros_8.duplicate(),
			"equipment_powers": zeros_12.duplicate(),
			"items": zeros_16.duplicate(),
			"magic": zeros_8.duplicate(),
			"equipment": zeros_12.duplicate(),
		},
		"equipped_raw": state.equipped_raw.duplicate(),
		"equipped_powers_raw": state.equipped_powers_raw.duplicate(),
		"vitals": state.vitals.duplicate(true),
		"stats": state.stats.duplicate(true),
		"progression": {
			"level": int(state.progression.level),
			"experience": int(state.progression.experience),
			"next_experience": 16,
			"money": int(state.progression.money),
		},
		"script_flags": state.script_flags.duplicate(),
		"status": int(state.status),
		"will_charge": int(state.will_charge),
		"total_ap": int(state.total_ap),
		"total_dp": int(state.total_dp),
	}

static func _power(equipment_definitions: Dictionary, equipment_id: int) -> int:
	return int(equipment_definitions[equipment_id].get("power", 0))

static func _zero_script_flags() -> Array[int]:
	var result: Array[int] = []
	result.resize(SCRIPT_FLAG_BYTES)
	result.fill(0)
	return result

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
