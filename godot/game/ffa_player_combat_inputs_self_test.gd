extends SceneTree

const CombatInputs = preload("res://godot/game/ffa_player_combat_inputs.gd")

class FixtureInventory extends RefCounted:
	var equipped_weapon_id: int = 1
	var equipped_helm_id: int = 39
	var equipped_armor_id: int = 17
	var equipped_shield_id: int = 28

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	var result: Dictionary = CombatInputs.resolve_attack(4, 10, 5)
	_check(result.ok and result.total_ap == 14 and result.attack_power == 10,
		"special main-game state applies floor(total AP * 3 / 4)")
	result = CombatInputs.resolve_attack(0xFF, 2)
	_check(result.ok and result.total_ap == 1 and result.attack_power == 1,
		"cached AP addition wraps as the FFA eight-bit add")
	_check(not CombatInputs.resolve_attack(1, -1).ok and
		not CombatInputs.resolve_attack(1, 10, 0x100).ok,
		"invalid stat and game-state bytes are rejected")
	var defense: Dictionary = CombatInputs.resolve_defense(2, 2, 2)
	_check(defense.ok and defense.total_dp == 6 and
		not CombatInputs.resolve_defense(-1, 2, 2).ok,
		"runtime defense totals share one validated FFA byte-arithmetic owner")
	var magic := CombatInputs.resolve_magic_power(1, {1: {"power": 7}}, 4, 4)
	_check(magic.ok and magic.base_power == 7 and magic.current_magic_power == 11 and
		magic.total_magic_power == 15,
		"spell magic power uses source record power, wrapping temporary Wisdom, then saturated current Wisdom")
	magic = CombatInputs.resolve_magic_power(0x17, {1: {"power": 7}}, 4, 4)
	_check(magic.ok and magic.base_power == 0x17 and magic.total_magic_power == 0x1F,
		"damage spell books use their public source IDs rather than a second item-power rule")
	magic = CombatInputs.resolve_magic_power(1, {1: {"power": 0xFE}}, 8, 8)
	_check(magic.ok and magic.current_magic_power == 6 and magic.total_magic_power == 14,
		"temporary Wisdom addition preserves the source byte wrap before total-power saturation")
	_check(not CombatInputs.resolve_magic_power(9, {}, 4, 4).ok and
		not CombatInputs.resolve_magic_power(1, {1: {"power": 7}}, 0x100, 4).ok,
		"magic power rejects non-magical selections and invalid source-width inputs")
	var refreshed: Dictionary = CombatInputs.refresh_state(
		{"stamina": 17, "power": 12}, {1: {"power": 4, "element_mask": 1, "bonus_mask": 4},
			39: {"power": 2, "bonus_mask": 0x80}, 17: {"power": 2, "bonus_mask": 0x70},
			28: {"power": 0, "element_mask": 0x81}},
		FixtureInventory.new(), 0)
	_check(refreshed.ok and refreshed.attack_power == 16 and refreshed.total_dp == 21 and
		refreshed.weapon_ap == 4 and refreshed.attack_elements == 1 and
		refreshed.weapon_bonus_elements == 4 and refreshed.elemental_resistances == 0x70 and
		refreshed.shield_elements == 0x81,
		"combat refresh derives AP, DP, attack, resistance, and shield masks from equipped definitions")
	var preview := CombatInputs.project_level_up_preview(
		{"attack_power": 6, "base_dp": 6, "total_dp": 6},
		{"power": 2, "stamina": 2}, {"power": 4, "stamina": 3})
	_check(preview.ok and preview.attack_power == 8 and preview.base_dp == 7 and preview.total_dp == 7,
		"level-up preview projects temporary Power and Stamina without mutating combat state")
	preview = CombatInputs.project_level_up_preview(
		{"attack_power": 6, "base_dp": 6, "total_dp": 0},
		{"power": 2, "stamina": 2}, {"power": 4, "stamina": 3})
	_check(preview.ok and preview.total_dp == 0 and
		not CombatInputs.project_level_up_preview({}, {}, {}).ok,
		"level-up preview preserves active defense overrides and rejects incomplete inputs")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
