extends SceneTree

const Effects = preload("res://godot/game/native_player_effects.gd")
const Inventory = preload("res://godot/game/inventory.gd")
const Mana = preload("res://godot/game/player_mana.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const Status = preload("res://godot/game/player_status.gd")
const Vitals = preload("res://godot/game/player_vitals.gd")
const Will = preload("res://godot/game/will_charge.gd")
const TargetState = preload("res://godot/game/target_state.gd")

var _checks := 0
var _failures := 0
var _refresh_calls := 0

func _init() -> void:
	var items := {
		9: {"multi_use": false, "default_amount": 0, "element_mask": 16, "bonus_mask": 0},
		0x17: {"multi_use": false, "default_amount": 0, "element_mask": 0x08, "bonus_mask": 0},
		0x32: {"multi_use": false, "default_amount": 0, "element_mask": 0, "bonus_mask": 0},
		0x34: {"multi_use": false, "default_amount": 0, "element_mask": 0x0F, "bonus_mask": 0},
		0x35: {"multi_use": false, "default_amount": 0, "element_mask": 0xF0, "bonus_mask": 0},
		0x13: {"multi_use": false, "default_amount": 0, "element_mask": 0x80, "bonus_mask": 0},
	}
	var spells := {2: {"mana_cost": 1}, 4: {"mana_cost": 1, "element_mask": 0x80},
		5: {"mana_cost": 3, "element_mask": 0x02, "power": 8},
		6: {"mana_cost": 2, "element_mask": 0x12, "power": 2},
		7: {"mana_cost": 2, "element_mask": 0x20, "power": 44},
		8: {"mana_cost": 3, "element_mask": 0x40, "power": 57}}
	var equipment := {1: {"power": 4}}
	var inventory_result := Inventory.create(items, spells, equipment)
	_check(inventory_result.ok, "player-effect fixture creates native inventory")
	if not inventory_result.ok:
		_finish()
		return
	var inventory: RefCounted = inventory_result.inventory
	var vitals: RefCounted = Vitals.new(1, 19)
	var mana: RefCounted = Mana.new(6, 6)
	var status: RefCounted = Status.new(Status.POISON)
	var random_table := PackedByteArray()
	random_table.resize(RandomState.TABLE_SIZE)
	var random: RefCounted = RandomState.new(random_table, 0, 0)
	var will: RefCounted = Will.new(7, 0)
	var effects: RefCounted = Effects.new(inventory, items, spells, vitals, mana, status,
		random, will)
	_check(inventory.give_item(9).added and inventory.equip_item(9),
		"fixture equips a decoded Cure-family item")
	var item: Dictionary = effects.use_equipped_item()
	_check(item.ok and item.restored == 16 and item.removed and vitals.current_hp == 17 and
		inventory.equipped_item_id == Inventory.EMPTY_ID,
		"controller consumes the selected item and applies its shipping HP effect")
	will.charge = 7
	will.subpoint = 23
	_check(inventory.give_item(0x32).added and inventory.equip_item(0x32),
		"fixture equips the decoded Crystal item")
	item = effects.use_equipped_item()
	_check(item.ok and item.will_filled and will.charge == Will.MAX_CHARGE and will.subpoint == 23 and
		inventory.equipped_item_id == Inventory.EMPTY_ID,
		"controller consumes Crystal, fills Will, and preserves its accumulation subpoint")
	var stats := {"stamina": 2, "power": 2, "wisdom": 2, "will": 2}
	_check(inventory.give_item(0x34).added and inventory.equip_item(0x34),
		"fixture equips the decoded Nectar stat item")
	item = effects.use_equipped_item(stats, Callable(self, "_refresh_fixture"))
	_check(item.ok and item.buff_applied and item.stats_changed and stats.power == 17 and
		item.buff_remaining_ticks == 0x4D8 and _refresh_calls == 1,
		"controller consumes Nectar, applies its Power nibble, and refreshes derived combat state")
	_check(inventory.give_item(0x35).added and inventory.equip_item(0x35),
		"fixture equips a second stat item during the active timer")
	item = effects.use_equipped_item(stats, Callable(self, "_refresh_fixture"))
	_check(item.ok and not item.buff_applied and item.removed and stats.stamina == 2 and
		stats.power == 17 and _refresh_calls == 1,
		"source-ordered second buff use consumes the item without replacing the active transaction")
	var target: RefCounted = _target()
	_check(inventory.give_item(0x13).added and inventory.equip_item(0x13),
		"fixture equips the decoded Silence item")
	item = effects.use_equipped_item(stats, Callable(self, "_refresh_fixture"), [target])
	_check(item.ok and item.npc_status_affected == 1 and item.npc_status_remaining_ticks == 0x480 and
		item.will_used == Will.MAX_CHARGE and target.is_muted and will.charge == 0,
		"controller consumes Silence, applies Mute, and drains the pre-effect Will charge")
	_check(inventory.give_magic(2).added and inventory.equip_magic(2),
		"fixture equips the decoded Heal spell")
	var spell: Dictionary = effects.cast_equipped_spell(
		{"stamina": 2, "power": 2, "wisdom": 2, "will": 2})
	_check(spell.ok and spell.mana_remaining == 5 and spell.status_cleared == Status.POISON and
		mana.current_mana == 5 and status.flags == 0 and will.charge == 0 and
		random.state0 == 0 and random.state1 == 0,
		"controller spends Heal mana, clears status, and preserves Will/RNG")
	will.charge = 5
	_check(inventory.give_magic(4).added and inventory.equip_magic(4),
		"fixture equips the decoded Sleep spell")
	spell = effects.cast_equipped_spell(stats, [target])
	_check(spell.ok and spell.mana_remaining == 4 and spell.will_used == 5 and
		spell.npc_status_affected == 1 and spell.npc_status_remaining_ticks == 0xD0 and
		target.is_sleeping and will.charge == 0,
		"controller spends Sleep mana, applies the Will-scaled NPC status, and drains Will")
	_check(inventory.give_magic(5).added and inventory.equip_magic(5),
		"fixture equips the decoded Fire spell")
	will.fill()
	spell = effects.begin_equipped_damage_spell(stats)
	_check(spell.ok and spell.attack_spell and spell.mana_cost == 3 and spell.mana_remaining == 1 and
		spell.will_used == Will.MAX_CHARGE and spell.attack_elements == 0x02 and spell.magic_power == 12 and
		mana.current_mana == 1 and will.charge == 0,
		"Fire dispatch retains source magic inputs while spending mana and atomically clearing Will")
	_check(mana.set_current_mana(6), "fixture restores mana before testing Lit")
	_check(inventory.give_magic(7).added and inventory.equip_magic(7),
		"fixture equips the decoded Lit spell")
	spell = effects.cast_equipped_spell(stats)
	_check(spell.ok and spell.attack_spell and spell.spell_id == 7 and spell.mana_cost == 2 and
		spell.mana_remaining == 4 and spell.will_used == 0 and spell.attack_elements == 0x20 and
		spell.magic_power == 48 and will.charge == 0,
		"offensive Lit dispatch spends mana and retains its decoded magic inputs without Fire homing")
	_check(inventory.give_item(0x17).added and inventory.equip_item(0x17),
		"fixture equips the decoded Flame offensive item")
	will.fill()
	item = effects.use_equipped_item(stats)
	_check(item.ok and item.attack_spell and item.item_id == 0x17 and item.spell_id == 0x17 and
		item.will_used == Will.MAX_CHARGE and item.removed and item.magic_power == 0x1b and
		will.charge == 0,
		"offensive Flame item consumes its slot, drains Will, and derives spell-book power")
	var empty_inventory: RefCounted = Inventory.create(items, spells, equipment).inventory
	var empty_effects: RefCounted = Effects.new(empty_inventory, items, spells, vitals, mana,
		status, random, will)
	_check(not empty_effects.use_equipped_item().ok and
		not empty_effects.cast_equipped_spell({"wisdom": 2}).ok,
		"controller refuses missing selections without mutating state")
	_finish()

func _finish() -> void:
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _refresh_fixture() -> Dictionary:
	_refresh_calls += 1
	return {"ok": true}

func _target() -> RefCounted:
	var stats := PackedByteArray()
	stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
	return TargetState.from_native_values(0, 7, 10, 1, 1, 0, 0x59FE, 0x6000, stats).state

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
