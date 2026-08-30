extends SceneTree

const Effects = preload("res://godot/game/item_effects.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	var definitions := {
		9: {"element_mask": 0x10, "bonus_mask": 0},
		11: {"element_mask": 0, "bonus_mask": 8},
		14: {"element_mask": 0x0F, "bonus_mask": 0},
		0x15: {"element_mask": 0, "bonus_mask": 0},
		0x13: {"element_mask": 0x80, "bonus_mask": 0},
		0x32: {"element_mask": 0, "bonus_mask": 0},
		0x34: {"element_mask": 0x0F, "bonus_mask": 0},
	}
	var cure: Dictionary = Effects.resolve_consumable(9, definitions)
	_check(cure.ok and cure.restore_hp == 16 and cure.restore_mana == 0,
		"Cure-family item uses the decoded HP field")
	var ether: Dictionary = Effects.resolve_consumable(11, definitions)
	_check(ether.ok and ether.restore_hp == 0 and ether.restore_mana == 8,
		"Cure-family Ether variant uses the decoded mana field")
	var heal_status: Dictionary = Effects.resolve_consumable(14, definitions)
	_check(heal_status.ok and heal_status.clear_status_mask == 0x0F,
		"status-healing item uses the decoded clear mask")
	var crystal: Dictionary = Effects.resolve_consumable(0x32, definitions)
	_check(crystal.ok and crystal.fill_will and crystal.restore_hp == 0 and
		crystal.restore_mana == 0 and crystal.clear_status_mask == 0,
		"Crystal selects only the evidenced Will-fill operation")
	var buff: Dictionary = Effects.resolve_consumable(0x34, definitions)
	_check(buff.ok and buff.stat_buff and buff.buff_element_mask == 0x0F and
		buff.buff_bonus_mask == 0, "Nectar preserves both decoded buff bytes")
	var silence: Dictionary = Effects.resolve_consumable(0x13, definitions)
	_check(silence.ok and silence.npc_status_mask == 0x40 and
		silence.npc_status_element == 0x80 and silence.npc_status_duration_base == 0x80 and
		silence.consume_will, "Silence preserves the decoded Mute element and duration base")
	var unsupported: Dictionary = Effects.resolve_consumable(0x15, definitions)
	_check(not unsupported.ok and "no ported" in unsupported.error,
		"unported item effects fail explicitly rather than consuming silently")
	var missing: Dictionary = Effects.resolve_consumable(9, {})
	_check(not missing.ok and "not decoded" in missing.error,
		"missing item definitions are rejected")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
