extends SceneTree

const CombatInputs = preload("res://godot/game/ffa_player_combat_inputs.gd")

class FixtureInventory extends RefCounted:
	var equipped_helm_id: int = 39
	var equipped_armor_id: int = 17

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	_check(CombatInputs.EQUIPMENT_TABLE_OFFSET == 0xA1EA and
		CombatInputs.EQUIPMENT_RECORD_SIZE == 0x10,
		"weapon input decoder retains the FFA equipment table layout")
	var rom := PackedByteArray()
	rom.resize(CombatInputs.EQUIPMENT_TABLE_OFFSET + CombatInputs.EQUIPMENT_RECORD_COUNT *
		CombatInputs.EQUIPMENT_RECORD_SIZE)
	var record := CombatInputs.EQUIPMENT_TABLE_OFFSET
	rom[record + CombatInputs.WEAPON_ELEMENTS_OFFSET] = 0x01
	rom[record + CombatInputs.WEAPON_BONUS_ELEMENTS_OFFSET] = 0x04
	rom[record + CombatInputs.WEAPON_AP_OFFSET] = 0x04
	var result: Dictionary = CombatInputs.decode_weapon(rom, 1, 10)
	_check(result.ok and result.weapon_ap == 4 and result.total_ap == 14 and
		result.attack_power == 14 and result.attack_elements == 1 and
		result.weapon_bonus_elements == 4,
		"weapon inputs decode AP and both element masks from one equipment record")
	result = CombatInputs.decode_weapon(rom, 1, 10, 5)
	_check(result.ok and result.total_ap == 14 and result.attack_power == 10,
		"special main-game state applies floor(total AP * 3 / 4)")
	rom[record + CombatInputs.WEAPON_AP_OFFSET] = 0xFF
	result = CombatInputs.decode_weapon(rom, 1, 2)
	_check(result.ok and result.total_ap == 1 and result.attack_power == 1,
		"cached AP addition wraps as the FFA eight-bit add")
	_check(not CombatInputs.decode_weapon(rom, 0, 10).ok,
		"zero equipment ID is rejected instead of indexing before the table")
	_check(not CombatInputs.decode_weapon(rom, CombatInputs.EQUIPMENT_RECORD_COUNT + 1, 10).ok,
		"equipment IDs beyond the table are rejected")
	_check(not CombatInputs.decode_weapon(PackedByteArray(), 1, 10).ok,
		"a missing ROM record is rejected")
	_check(not CombatInputs.decode_weapon(rom, 1, -1).ok and
		not CombatInputs.decode_weapon(rom, 1, 10, 0x100).ok,
		"invalid stat and game-state bytes are rejected")
	var defense: Dictionary = CombatInputs.resolve_defense(2, 2, 2)
	_check(defense.ok and defense.total_dp == 6 and
		not CombatInputs.resolve_defense(-1, 2, 2).ok,
		"runtime defense totals share one validated FFA byte-arithmetic owner")
	var weapon_inputs := {"weapon_ap": 4, "total_ap": 6, "attack_power": 6}
	var refreshed: Dictionary = CombatInputs.refresh_state(weapon_inputs,
		{"stamina": 17, "power": 12}, {39: {"power": 2}, 17: {"power": 2}},
		FixtureInventory.new(), 0)
	_check(refreshed.ok and refreshed.attack_power == 16 and refreshed.total_dp == 21 and
		weapon_inputs.attack_power == 16,
		"session combat refresh reuses the authoritative AP/DP formulas after stat mutation")
	var real_rom_path := OS.get_environment("GODOT_FFA_ROM").strip_edges()
	if not real_rom_path.is_empty():
		var real_rom := FileAccess.get_file_as_bytes(real_rom_path)
		var real_result: Dictionary = CombatInputs.decode_weapon(real_rom, 1, 0)
		_check(real_result.ok and real_result.weapon_ap == 4 and real_result.attack_elements == 1 and
			real_result.weapon_bonus_elements == 0,
			"the supplied FFA ROM exposes the expected Broad Sword weapon inputs")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
