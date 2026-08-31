class_name FfaItemEffects
extends RefCounted

## Native item-effect boundary for the FFA consumable family.
##
## bank02:$6fb4 (`doSpellOrItemEffect`) uses the unified item ID to select
## effect lists.  The Cure-family path adds the record's offset-$b value to
## HP and, for non-Cure-spell entries, its offset-$c value to mana.  This
## owner ports that data-driven result plus status-item masks, Crystal's Will-fill,
## the timed stat-buff fields, and enemy Mute/Sleep dispatch; offensive item attacks are owned by native_player_effects.

const CURE_FAMILY_IDS: Array[int] = [9, 10, 11, 12, 13, 29]
const HEAL_STATUS_ITEM_IDS: Array[int] = [14, 15, 16, 17, 18]
const CRYSTAL_ITEM_ID: int = 0x32
const STAT_BUFF_ITEM_IDS: Array[int] = [0x34, 0x35, 0x36, 0x37]
const MUTE_ITEM_ID: int = 0x13
const SLEEP_ITEM_ID: int = 0x14
const NpcStatusEffects = preload("res://godot/game/npc_status_effects.gd")

static func resolve_consumable(item_id: int, item_definitions: Dictionary) -> Dictionary:
	if not item_definitions.has(item_id):
		return _failure("item ID %d is not decoded" % item_id)
	if item_id not in CURE_FAMILY_IDS and item_id not in HEAL_STATUS_ITEM_IDS and \
			item_id != CRYSTAL_ITEM_ID and item_id not in STAT_BUFF_ITEM_IDS and \
			item_id not in [MUTE_ITEM_ID, SLEEP_ITEM_ID]:
		return _failure("item ID %d has no ported native effect" % item_id)
	var definition: Dictionary = item_definitions[item_id]
	return {
		"ok": true,
		"item_id": item_id,
		"restore_hp": int(definition.get("element_mask", 0)) if item_id in CURE_FAMILY_IDS else 0,
		"restore_mana": int(definition.get("bonus_mask", 0)) if item_id in CURE_FAMILY_IDS else 0,
		"clear_status_mask": int(definition.get("element_mask", 0)) if item_id in HEAL_STATUS_ITEM_IDS else 0,
		"fill_will": item_id == CRYSTAL_ITEM_ID,
		"stat_buff": item_id in STAT_BUFF_ITEM_IDS,
		"buff_element_mask": int(definition.get("element_mask", 0)),
		"buff_bonus_mask": int(definition.get("bonus_mask", 0)),
		"npc_status_mask": _npc_status_mask(item_id),
		"npc_status_element": int(definition.get("element_mask", 0)),
		"npc_status_duration_base": int(definition.get("element_mask", 0)),
		"consume_will": item_id in [MUTE_ITEM_ID, SLEEP_ITEM_ID],
	}

static func _npc_status_mask(item_id: int) -> int:
	if item_id == MUTE_ITEM_ID:
		return NpcStatusEffects.STATUS_MUTE
	if item_id == SLEEP_ITEM_ID:
		return NpcStatusEffects.STATUS_SLEEP
	return 0

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
