class_name FfaNativePlayerEffects
extends RefCounted

const Inventory = preload("res://godot/game/inventory.gd")
const ItemEffects = preload("res://godot/game/item_effects.gd")
const StatBuff = preload("res://godot/game/player_stat_buff.gd")
const SpellEffects = preload("res://godot/game/spell_effects.gd")
const NpcStatusEffects = preload("res://godot/game/npc_status_effects.gd")
const PlayerCombatInputs = preload("res://godot/game/ffa_player_combat_inputs.gd")
const OFFENSIVE_SPELL_IDS: Array[int] = [5, 6, 7, 8]
const OFFENSIVE_ITEM_IDS: Array[int] = [0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1C]
const WILL_DAMAGE_IDS: Array[int] = [5, 7, 8, 0x17, 0x18]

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
var stat_buff: RefCounted = StatBuff.new()
var npc_status_effects: RefCounted = NpcStatusEffects.new()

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

func use_equipped_item(stats: Dictionary = {}, refresh_totals: Callable = Callable(),
		npc_targets: Array = []) -> Dictionary:
	if _inventory == null or _inventory.equipped_item_id == Inventory.EMPTY_ID:
		return _failure("no item equipped")
	var item_id: int = _inventory.equipped_item_id & 0x7F
	if item_id in OFFENSIVE_ITEM_IDS:
		return begin_equipped_damage_item(stats)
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
	var buff_result := {"ok": true, "applied": false, "remaining_ticks": 0}
	if bool(effect.stat_buff):
		buff_result = stat_buff.apply(stats, int(effect.buff_element_mask),
			int(effect.buff_bonus_mask), int(_will.charge))
		if not buff_result.ok:
			return buff_result
		if bool(buff_result.applied):
			var refreshed := _refresh_totals(refresh_totals)
			if not refreshed.ok:
				return refreshed
	var npc_status_result := {"ok": true, "affected": 0, "remaining_ticks": 0}
	var status_will_used := 0
	if int(effect.npc_status_mask) != 0:
		npc_status_result = npc_status_effects.apply(int(effect.npc_status_mask),
			int(effect.npc_status_element), int(effect.npc_status_duration_base),
			int(_will.charge), npc_targets)
		if not npc_status_result.ok:
			return npc_status_result
		status_will_used = _will.consume() if bool(effect.consume_will) else 0
	return {
		"ok": true,
		"item_id": item_id,
		"restored": restored.restored,
		"mana_restored": mana_restored.restored,
		"remaining": consumed.remaining,
		"removed": consumed.removed,
		"status_cleared": status_cleared.removed,
		"will_filled": will_filled,
		"stats_changed": bool(buff_result.applied),
		"buff_applied": bool(buff_result.applied),
		"buff_remaining_ticks": int(buff_result.remaining_ticks),
		"npc_status_affected": int(npc_status_result.affected),
		"npc_status_remaining_ticks": int(npc_status_result.remaining_ticks),
		"will_used": status_will_used,
	}

func advance_stat_buff() -> Dictionary:
	return stat_buff.advance()

func expire_stat_buff(stats: Dictionary, refresh_totals: Callable) -> Dictionary:
	var result: Dictionary = stat_buff.expire(stats)
	if result.ok and bool(result.get("expired", false)):
		var refreshed := _refresh_totals(refresh_totals)
		if not refreshed.ok:
			return refreshed
	return result

func advance_normal_timers(stat_will: int) -> Dictionary:
	var will_tick: Dictionary = _will.tick(stat_will)
	if not will_tick.ok:
		return will_tick
	var npc_tick: Dictionary = npc_status_effects.advance()
	return {"ok": true, "will": will_tick, "npc_status": npc_tick}

func reset_transient_effects() -> void:
	stat_buff.reset()
	npc_status_effects.reset()

func cast_equipped_spell(stats: Dictionary, npc_targets: Array = []) -> Dictionary:
	if _inventory == null or _inventory.equipped_magic_id == Inventory.EMPTY_ID:
		return _failure("no spell equipped")
	var spell_id: int = _inventory.equipped_magic_id & 0x7F
	var definition: Dictionary = _spell_definitions.get(spell_id, {})
	if definition.is_empty():
		return _failure("spell ID %d is not decoded" % spell_id)
	if spell_id in OFFENSIVE_SPELL_IDS:
		return begin_equipped_damage_spell(stats)
	if spell_id not in [SpellEffects.CURE_SPELL_ID, SpellEffects.HEAL_SPELL_ID,
			SpellEffects.MUTE_SPELL_ID, SpellEffects.SLEEP_SPELL_ID]:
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
	var npc_status_result := {"ok": true, "affected": 0, "remaining_ticks": 0}
	if int(effect.npc_status_mask) != 0:
		npc_status_result = npc_status_effects.apply(int(effect.npc_status_mask),
			int(effect.npc_status_element), int(effect.npc_status_duration_base),
			int(_will.charge), npc_targets)
		if not npc_status_result.ok:
			return npc_status_result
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
		"npc_status_affected": int(npc_status_result.affected),
		"npc_status_remaining_ticks": int(npc_status_result.remaining_ticks),
	}

func begin_equipped_damage_spell(stats: Dictionary = {}) -> Dictionary:
	if _inventory == null or _inventory.equipped_magic_id == Inventory.EMPTY_ID:
		return _failure("no spell equipped")
	var spell_id: int = _inventory.equipped_magic_id & 0x7F
	if spell_id not in OFFENSIVE_SPELL_IDS:
		return _failure("equipped spell ID %d is not offensive" % spell_id)
	var definition: Dictionary = _spell_definitions.get(spell_id, {})
	if definition.is_empty():
		return _failure("spell ID %d is not decoded" % spell_id)
	var cost: int = int(definition.get("mana_cost", 0))
	if not _mana.can_spend(cost):
		return _failure("not enough mana")
	if not stats.has("wisdom") or typeof(stats.wisdom) != TYPE_INT:
		return _failure("offensive spell needs the current Wisdom byte")
	var magic_power := PlayerCombatInputs.resolve_magic_power(spell_id, _spell_definitions,
		int(stats.wisdom), int(stats.wisdom))
	if not magic_power.ok:
		return _failure("offensive magic-power setup failed: %s" % magic_power.error)
	if not _mana.spend(cost):
		return _failure("mana changed before offensive cast")
	var will_used: int = _will.consume() if spell_id in WILL_DAMAGE_IDS else 0
	return {"ok": true, "spell_id": spell_id, "mana_cost": cost,
		"mana_remaining": _mana.current_mana, "will_used": will_used, "attack_spell": true,
		"attack_elements": int(definition.element_mask), "magic_power": int(magic_power.total_magic_power)}

func begin_equipped_damage_item(stats: Dictionary = {}) -> Dictionary:
	if _inventory == null or _inventory.equipped_item_id == Inventory.EMPTY_ID:
		return _failure("no item equipped")
	var item_id: int = _inventory.equipped_item_id & 0x7F
	if item_id not in OFFENSIVE_ITEM_IDS:
		return _failure("equipped item ID %d is not an offensive spell book" % item_id)
	var definition: Dictionary = _item_definitions.get(item_id, {})
	if definition.is_empty():
		return _failure("item ID %d is not decoded" % item_id)
	if not stats.has("wisdom") or typeof(stats.wisdom) != TYPE_INT:
		return _failure("offensive item needs the current Wisdom byte")
	var magic_power := PlayerCombatInputs.resolve_magic_power(item_id, _spell_definitions,
		int(stats.wisdom), int(stats.wisdom))
	if not magic_power.ok:
		return _failure("offensive magic-power setup failed: %s" % magic_power.error)
	var consumed: Dictionary = _inventory.consume_equipped_item()
	if not consumed.ok:
		return consumed
	var will_used: int = _will.consume() if item_id in WILL_DAMAGE_IDS else 0
	return {"ok": true, "item_id": item_id, "spell_id": item_id,
		"remaining": consumed.remaining, "removed": consumed.removed, "will_used": will_used,
		"attack_spell": true, "attack_elements": int(definition.element_mask),
		"magic_power": int(magic_power.total_magic_power)}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _refresh_totals(refresh_totals: Callable) -> Dictionary:
	if not refresh_totals.is_valid():
		return _failure("stat mutation requires a combat-total refresh callback")
	var result: Variant = refresh_totals.call()
	if not result is Dictionary or not bool(result.get("ok", false)):
		return _failure("combat-total refresh rejected a stat mutation")
	return result
