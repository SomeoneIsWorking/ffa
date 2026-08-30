class_name FfaNativePlayerEffects
extends RefCounted

const Inventory = preload("res://godot/game/inventory.gd")
const ItemEffects = preload("res://godot/game/item_effects.gd")
const SpellEffects = preload("res://godot/game/spell_effects.gd")

## Applies the native player's equipped item and spell effects through their state owners.
## Resolution formulas remain in ItemEffects/SpellEffects; this controller owns the ordered
## consume/spend/restore/clear orchestration that was previously embedded in the session host.

var _inventory: RefCounted
var _item_definitions: Dictionary
var _spell_definitions: Dictionary
var _vitals: RefCounted
var _mana: RefCounted
var _status: RefCounted
var _random: RefCounted
var _will: RefCounted

func _init(inventory: RefCounted, item_definitions: Dictionary, spell_definitions: Dictionary,
		vitals: RefCounted, mana: RefCounted, status: RefCounted, random: RefCounted,
		will: RefCounted) -> void:
	_inventory = inventory
	_item_definitions = item_definitions
	_spell_definitions = spell_definitions
	_vitals = vitals
	_mana = mana
	_status = status
	_random = random
	_will = will

func use_equipped_item() -> Dictionary:
	if _inventory == null or _inventory.equipped_item_id == Inventory.EMPTY_ID:
		return _failure("no item equipped")
	var item_id: int = _inventory.equipped_item_id & 0x7F
	var effect: Dictionary = ItemEffects.resolve_consumable(item_id, _item_definitions)
	if not effect.ok:
		return effect
	var consumed: Dictionary = _inventory.consume_equipped_item()
	if not consumed.ok:
		return consumed
	var restored: Dictionary = _vitals.restore_health(int(effect.restore_hp))
	if not restored.ok:
		return restored
	var mana_restored: Dictionary = _mana.restore(int(effect.restore_mana))
	if not mana_restored.ok:
		return mana_restored
	var status_cleared: Dictionary = _status.clear(int(effect.clear_status_mask))
	if not status_cleared.ok:
		return status_cleared
	var will_filled := false
	if bool(effect.fill_will):
		var fill_result: Dictionary = _will.fill()
		if not fill_result.ok:
			return fill_result
		will_filled = true
	return {
		"ok": true,
		"item_id": item_id,
		"restored": restored.restored,
		"mana_restored": mana_restored.restored,
		"remaining": consumed.remaining,
		"removed": consumed.removed,
		"status_cleared": status_cleared.removed,
		"will_filled": will_filled,
	}

func cast_equipped_spell(stats: Dictionary) -> Dictionary:
	if _inventory == null or _inventory.equipped_magic_id == Inventory.EMPTY_ID:
		return _failure("no spell equipped")
	var spell_id: int = _inventory.equipped_magic_id & 0x7F
	var definition: Dictionary = _spell_definitions.get(spell_id, {})
	if definition.is_empty():
		return _failure("spell ID %d is not decoded" % spell_id)
	if spell_id != SpellEffects.CURE_SPELL_ID and spell_id != SpellEffects.HEAL_SPELL_ID:
		return _failure("spell ID %d has no ported native effect" % spell_id)
	var cost: int = int(definition.get("mana_cost", 0))
	if not _mana.can_spend(cost):
		return _failure("not enough mana")
	var random_byte := 0
	if spell_id == SpellEffects.CURE_SPELL_ID:
		var random_result: Dictionary = _random.next_byte()
		if not random_result.ok:
			return random_result
		random_byte = int(random_result.value)
	var effect: Dictionary = SpellEffects.resolve(spell_id, _spell_definitions,
		int(stats.wisdom), _will.charge, random_byte)
	if not effect.ok:
		return effect
	if not _mana.spend(cost):
		return _failure("mana changed before spell cast")
	var charge_used: int = _will.consume() if bool(effect.consume_will) else 0
	var restored: Dictionary = _vitals.restore_health(int(effect.restore_hp))
	if not restored.ok:
		return restored
	var status_cleared: Dictionary = _status.clear(int(effect.clear_status_mask))
	if not status_cleared.ok:
		return status_cleared
	return {
		"ok": true,
		"spell_id": spell_id,
		"mana_cost": cost,
		"mana_remaining": _mana.current_mana,
		"will_used": charge_used,
		"restored": restored.restored,
		"random_byte": random_byte if spell_id == SpellEffects.CURE_SPELL_ID else -1,
		"status_cleared": status_cleared.removed,
	}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
