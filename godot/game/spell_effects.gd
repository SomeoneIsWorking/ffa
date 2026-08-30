class_name FfaSpellEffects
extends RefCounted

## Native spell-effect boundary for the first FFA spell path.
##
## bank02:$6fb4 applies Cure (unified ID $01) as a random quotient/remainder
## multiplied by Wisdom and a Will-derived factor. The caller owns mana and
## Will mutation; this owner resolves the bounded result without ROM access.

const CURE_SPELL_ID: int = 1
const HEAL_SPELL_ID: int = 2
const MUTE_SPELL_ID: int = 3
const SLEEP_SPELL_ID: int = 4
const PlayerStatus = preload("res://godot/game/player_status.gd")
const NpcStatusEffects = preload("res://godot/game/npc_status_effects.gd")

static func resolve(spell_id: int, spell_definitions: Dictionary, wisdom: int,
		will_charge: int, random_byte: int) -> Dictionary:
	if not spell_definitions.has(spell_id):
		return _failure("spell ID %d is not decoded" % spell_id)
	var definition: Dictionary = spell_definitions[spell_id]
	if spell_id == HEAL_SPELL_ID:
		return {
			"ok": true,
			"spell_id": spell_id,
			"mana_cost": int(definition.get("mana_cost", 0)),
			"restore_hp": 0,
			"clear_status_mask": PlayerStatus.CLEARABLE_MASK,
			"consume_will": false,
			"npc_status_mask": 0,
			"npc_status_element": 0,
			"npc_status_duration_base": 0,
		}
	if spell_id in [MUTE_SPELL_ID, SLEEP_SPELL_ID]:
		var element_mask := int(definition.get("element_mask", 0))
		return {
			"ok": true,
			"spell_id": spell_id,
			"mana_cost": int(definition.get("mana_cost", 0)),
			"restore_hp": 0,
			"clear_status_mask": 0,
			"consume_will": true,
			"npc_status_mask": NpcStatusEffects.STATUS_MUTE if spell_id == MUTE_SPELL_ID \
				else NpcStatusEffects.STATUS_SLEEP,
			"npc_status_element": element_mask,
			"npc_status_duration_base": element_mask,
		}
	if spell_id != CURE_SPELL_ID:
		return _failure("spell ID %d has no ported native effect" % spell_id)
	if not _is_u8(wisdom) or not _is_u8(will_charge) or will_charge > 0x40 or not _is_u8(random_byte):
		return _failure("Cure spell inputs are outside their native byte ranges")
	var divisor := int(definition.get("element_mask", 0))
	if divisor <= 0:
		return _failure("Cure spell has no positive decoded divisor")
	var quotient := random_byte / divisor
	var remainder := random_byte % divisor
	var factor_input := (will_charge + 0x40) & 0xFF
	factor_input = ((factor_input >> 4) | ((factor_input & 0x0F) << 4)) & 0xFF
	factor_input = ((factor_input >> 1) | ((factor_input & 1) << 7)) & 0xFF
	factor_input = ((factor_input >> 1) | ((factor_input & 1) << 7)) & 0xFF
	var will_factor := factor_input & 0x03
	return {
		"ok": true,
		"spell_id": spell_id,
		"mana_cost": int(definition.get("mana_cost", 0)),
		"restore_hp": quotient * wisdom * will_factor + remainder,
		"will_factor": will_factor,
		"clear_status_mask": 0,
		"consume_will": true,
		"npc_status_mask": 0,
		"npc_status_element": 0,
		"npc_status_duration_base": 0,
	}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
