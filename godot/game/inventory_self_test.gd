extends SceneTree

const Inventory = preload("res://godot/game/inventory.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	var created := Inventory.create(_items(), _spells(), _equipment())
	_check(created.ok, "inventory creates from decoded table-shaped definitions")
	if not created.ok:
		quit(1)
		return
	var inventory: RefCounted = created.inventory
	_test_item_slots(inventory)
	_test_magic_and_equipment(inventory)
	_test_capacity_and_validation(inventory)
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_item_slots(inventory: RefCounted) -> void:
	var cure: Dictionary = inventory.give_item(9)
	_check(cure.ok and cure.added and cure.slot == 0 and cure.stored_id == 0x89 and
		cure.amount == 2, "multi-use item insertion preserves FFA's high-bit marker and amount")
	_check(inventory.contains_item(9) and inventory.item_slots[0] == 0x89,
		"item membership masks the multi-use marker")
	_check(inventory.equip_item(9) and inventory.equipped_item_id == 0x89,
		"item selection preserves the stored multi-use slot value")
	var consumed: Dictionary = inventory.consume_equipped_item()
	_check(consumed.ok and consumed.remaining == 1 and not consumed.removed and
		inventory.item_slots[0] == 0x89, "multi-use consumption decrements the paired amount")
	consumed = inventory.consume_equipped_item()
	_check(consumed.ok and consumed.remaining == 0 and consumed.removed and
		inventory.item_slots[0] == 0 and inventory.equipped_item_id == 0,
		"multi-use exhaustion removes the matching slot and clears selection")
	var key: Dictionary = inventory.give_item(10)
	_check(key.ok and key.stored_id == 10 and key.amount == 0,
		"single-use item insertion does not add the multi-use marker")
	_check(inventory.equip_item(10), "single-use item can be selected")
	consumed = inventory.consume_equipped_item()
	_check(consumed.ok and consumed.removed and inventory.item_slots[0] == 0,
		"single-use consumption removes the selected slot")

func _test_magic_and_equipment(inventory: RefCounted) -> void:
	var magic: Dictionary = inventory.give_magic(1)
	_check(magic.ok and magic.added and inventory.magic_slots[0] == 1,
		"known spell uses the first empty magic slot")
	_check(inventory.contains_magic(1) and inventory.remove_magic(1) and
		inventory.magic_slots[0] == 0, "magic removal clears the first matching slot")
	var equipment: Dictionary = inventory.give_equipment(1)
	_check(equipment.ok and equipment.added and equipment.power == 4 and
		inventory.equipment_slots[0] == 1 and inventory.equipment_powers[0] == 4,
		"equipment insertion stores its decoded power beside the ID")
	_check(inventory.equip_weapon(1) and inventory.equipped_weapon_id == 1,
		"equipped weapon must be present in the equipment inventory")
	_check(not inventory.equip_weapon(17), "typed weapon selection rejects carried armor")
	_check(inventory.give_equipment(17).added and inventory.equip_equipment(17) and
		inventory.equipped_armor_id == 17 and inventory.equipped_weapon_id == 1,
		"generic equipment selection routes a carried record to its decoded category")
	_check(inventory.remove_equipment(1) and inventory.remove_equipment(17) and
		not inventory.contains_equipment(1) and not inventory.contains_equipment(17) and
		inventory.equipment_powers.count(0) == Inventory.EQUIPMENT_CAPACITY,
		"equipment removal masks no bits and clears the matching carried slots")
	var loadout: Dictionary = inventory.install_equipped_loadout({
		"weapon_id": 1, "helm_id": 39, "armor_id": 17, "shield_id": 28,
	})
	_check(loadout.ok and inventory.equipped_weapon_id == 1 and inventory.equipped_helm_id == 39 and
		inventory.equipped_armor_id == 17 and inventory.equipped_shield_id == 28 and
		inventory.equipment_slots.count(0) == Inventory.EQUIPMENT_CAPACITY,
		"canonical equipped gear remains distinct from the empty carried-equipment inventory")
	var wrong_slot: Dictionary = inventory.install_equipped_loadout({
		"weapon_id": 39, "helm_id": 39, "armor_id": 17, "shield_id": 28,
	})
	_check(not wrong_slot.ok and inventory.equipped_weapon_id == 1,
		"loadout validation rejects the wrong category without partially changing equipped slots")
	var wrong_snapshot: Dictionary = inventory.snapshot()
	wrong_snapshot.equipped_armor_id = 1
	_check(not inventory.restore(wrong_snapshot).ok and inventory.equipped_armor_id == 17,
		"snapshot validation rejects an equipment ID stored in the wrong equipped category")

func _test_capacity_and_validation(inventory: RefCounted) -> void:
	for _index in Inventory.ITEM_CAPACITY:
		var result: Dictionary = inventory.give_item(10)
		_check(result.ok and result.added, "single-use item fills each item slot")
	var full: Dictionary = inventory.give_item(10)
	_check(full.ok and not full.added and full.reason == "capacity",
		"full item inventory reports capacity without overwriting a slot")
	_check(inventory.remove_item(10) and inventory.item_slots[0] == 0 and
		inventory.item_slots[1] == 10, "removal leaves later slots in place rather than compacting")
	_check(not inventory.give_item(99).ok and "ID" in inventory.validation_error,
		"unknown item IDs are rejected")
	_check(not inventory.equip_weapon(2), "an equipment ID not owned cannot be equipped")
	var empty := Inventory.create({}, _spells(), _equipment())
	_check(not empty.ok and "empty" in empty.error, "empty decoded tables are rejected")

func _items() -> Dictionary:
	return {
		9: {"inventory_id": 9, "multi_use": true, "default_amount": 2},
		10: {"inventory_id": 10, "multi_use": false, "default_amount": 0},
	}

func _spells() -> Dictionary:
	return {1: {"inventory_id": 1}}

func _equipment() -> Dictionary:
	return {
		1: {"inventory_id": 1, "power": 4, "category_flags": 1},
		17: {"inventory_id": 17, "power": 2, "category_flags": 2},
		28: {"inventory_id": 28, "power": 0, "category_flags": 8},
		39: {"inventory_id": 39, "power": 2, "category_flags": 4},
	}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
