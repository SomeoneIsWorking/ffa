extends SceneTree

const Effects = preload("res://godot/game/spell_effects.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var definitions := {
		1: {"element_mask": 0x10, "mana_cost": 2},
		2: {"element_mask": 0x80, "mana_cost": 1},
		3: {"element_mask": 0x80, "mana_cost": 1},
		4: {"element_mask": 0x80, "mana_cost": 1},
	}
	var cure: Dictionary = Effects.resolve(1, definitions, 2, 0, 0x2F)
	_check(cure.ok and cure.restore_hp == 19 and cure.mana_cost == 2 and cure.will_factor == 1,
		"Cure ports the FFA quotient/remainder, Wisdom, and Will factor")
	var charged: Dictionary = Effects.resolve(1, definitions, 2, 0x40, 0x2F)
	_check(charged.ok and charged.will_factor == 2 and charged.restore_hp == 23,
		"Cure uses the full-charge native factor")
	var heal: Dictionary = Effects.resolve(2, definitions, 2, 0, 0)
	_check(heal.ok and heal.mana_cost == 1 and heal.clear_status_mask == PlayerStatus.CLEARABLE_MASK and
		not heal.consume_will, "Heal ports the FFA all-status clear without consuming Will")
	var mute: Dictionary = Effects.resolve(3, definitions, 2, 0, 0)
	var sleep: Dictionary = Effects.resolve(4, definitions, 2, 0, 0)
	_check(mute.ok and mute.npc_status_mask == 0x40 and mute.npc_status_element == 0x80 and
		mute.npc_status_duration_base == 0x80 and mute.consume_will and
		sleep.ok and sleep.npc_status_mask == 0x80,
		"Mute and Sleep preserve their decoded enemy-status element and duration base")
	var missing: Dictionary = Effects.resolve(1, {}, 2, 0, 0)
	_check(not missing.ok and "not decoded" in missing.error,
		"missing spell definitions fail explicitly")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
