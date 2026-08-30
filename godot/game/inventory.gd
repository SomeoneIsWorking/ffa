class_name FfaInventory
extends RefCounted

## Native owner for FFA's inventory-shaped state.
##
## The original uses sixteen item slots, eight known-spell slots, and twelve
## equipment slots.  Spell and equipment values are one-based table IDs, while
## unified item values begin at $09; multi-use item slots additionally carry bit
## 7.  This owner keeps those representations and the first-empty/no-compaction
## behavior, while item effects remain a separate gameplay concern.

const ITEM_CAPACITY: int = 16
const MAGIC_CAPACITY: int = 8
const EQUIPMENT_CAPACITY: int = 12
const EMPTY_ID: int = 0
const MULTI_USE_MASK: int = 0x80
const CATEGORY_WEAPON: int = 0x01
const CATEGORY_ARMOR: int = 0x02
const CATEGORY_HELM: int = 0x04
const CATEGORY_SHIELD: int = 0x08
const EQUIPMENT_CATEGORY_MASK: int = 0x0F

var item_slots: Array[int] = []
var item_amounts: Array[int] = []
var magic_slots: Array[int] = []
var equipment_slots: Array[int] = []
var equipment_powers: Array[int] = []

var equipped_weapon_id: int = EMPTY_ID
var equipped_magic_id: int = EMPTY_ID
var equipped_helm_id: int = EMPTY_ID
var equipped_armor_id: int = EMPTY_ID
var equipped_shield_id: int = EMPTY_ID
var equipped_item_id: int = EMPTY_ID

var _item_definitions: Dictionary = {}
var _spell_definitions: Dictionary = {}
var _equipment_definitions: Dictionary = {}
var validation_error: String = ""

static func create(item_definitions: Dictionary, spell_definitions: Dictionary,
		equipment_definitions: Dictionary) -> Dictionary:
	var inventory := FfaInventory.new()
	if not inventory._initialize(item_definitions, spell_definitions, equipment_definitions):
		return {"ok": false, "error": inventory.validation_error}
	return {"ok": true, "inventory": inventory}

func install_equipped_loadout(loadout: Dictionary) -> Dictionary:
	var slots := {
		"weapon_id": ["equipped_weapon_id", CATEGORY_WEAPON],
		"helm_id": ["equipped_helm_id", CATEGORY_HELM],
		"armor_id": ["equipped_armor_id", CATEGORY_ARMOR],
		"shield_id": ["equipped_shield_id", CATEGORY_SHIELD],
	}
	if not loadout.has_all(slots.keys()):
		return _failure("equipped loadout is missing a required slot")
	for key in slots:
		var equipment_id := int(loadout[key])
		if not _equipment_definitions.has(equipment_id):
			return _failure("equipped loadout has unknown equipment ID %d" % equipment_id)
		var requirement: Array = slots[key]
		var definition: Dictionary = _equipment_definitions[equipment_id]
		if (int(definition.get("category_flags", 0)) & int(requirement[1])) == 0:
			return _failure("equipment ID %d cannot occupy '%s'" % [equipment_id, key])
	for key in slots:
		var requirement: Array = slots[key]
		set(String(requirement[0]), int(loadout[key]))
	return {"ok": true, "equipment": snapshot()}

func give_item(item_id: int) -> Dictionary:
	if not _validate_id(_item_definitions, item_id, "item"):
		return _failure(validation_error)
	var slot := _first_empty(item_slots)
	if slot < 0:
		return {"ok": true, "added": false, "reason": "capacity"}
	var definition: Dictionary = _item_definitions[item_id]
	var stored_id := item_id | MULTI_USE_MASK if bool(definition.multi_use) else item_id
	item_slots[slot] = stored_id
	item_amounts[slot] = int(definition.default_amount)
	return {"ok": true, "added": true, "slot": slot, "stored_id": stored_id,
		"amount": item_amounts[slot]}

func give_magic(spell_id: int) -> Dictionary:
	if not _validate_id(_spell_definitions, spell_id, "spell"):
		return _failure(validation_error)
	var slot := _first_empty(magic_slots)
	if slot < 0:
		return {"ok": true, "added": false, "reason": "capacity"}
	magic_slots[slot] = spell_id
	return {"ok": true, "added": true, "slot": slot}

func give_equipment(equipment_id: int) -> Dictionary:
	if not _validate_id(_equipment_definitions, equipment_id, "equipment"):
		return _failure(validation_error)
	var slot := _first_empty(equipment_slots)
	if slot < 0:
		return {"ok": true, "added": false, "reason": "capacity"}
	var definition: Dictionary = _equipment_definitions[equipment_id]
	equipment_slots[slot] = equipment_id
	equipment_powers[slot] = int(definition.power)
	return {"ok": true, "added": true, "slot": slot, "power": equipment_powers[slot]}

func remove_item(item_id: int) -> bool:
	return _remove_id(item_slots, item_id, "item")

func remove_magic(spell_id: int) -> bool:
	return _remove_id(magic_slots, spell_id, "spell")

func remove_equipment(equipment_id: int) -> bool:
	if equipment_id < 1:
		validation_error = "equipment ID %d is invalid" % equipment_id
		return false
	var index := _find_masked(equipment_slots, equipment_id)
	if index < 0:
		return false
	equipment_slots[index] = EMPTY_ID
	equipment_powers[index] = 0
	return true

func contains_item(item_id: int) -> bool:
	return _contains_id(item_slots, item_id)

func contains_magic(spell_id: int) -> bool:
	return _contains_id(magic_slots, spell_id)

func contains_equipment(equipment_id: int) -> bool:
	return _contains_id(equipment_slots, equipment_id)

func equip_weapon(equipment_id: int) -> bool:
	return _equip_category(equipment_id, CATEGORY_WEAPON, "equipped_weapon_id")

func equip_equipment(equipment_id: int) -> bool:
	if not contains_equipment(equipment_id) or not _equipment_definitions.has(equipment_id):
		return false
	match int(_equipment_definitions[equipment_id].get("category_flags", 0)) & EQUIPMENT_CATEGORY_MASK:
		CATEGORY_WEAPON:
			return _equip_category(equipment_id, CATEGORY_WEAPON, "equipped_weapon_id")
		CATEGORY_ARMOR:
			return _equip_category(equipment_id, CATEGORY_ARMOR, "equipped_armor_id")
		CATEGORY_HELM:
			return _equip_category(equipment_id, CATEGORY_HELM, "equipped_helm_id")
		CATEGORY_SHIELD:
			return _equip_category(equipment_id, CATEGORY_SHIELD, "equipped_shield_id")
	return false

func equip_magic(spell_id: int) -> bool:
	if not contains_magic(spell_id):
		return false
	equipped_magic_id = spell_id
	return true

func equip_item(item_id: int) -> bool:
	if item_id < 1:
		return false
	for stored_id in item_slots:
		if (stored_id & 0x7F) == item_id:
			equipped_item_id = stored_id
			return true
	return false

func selected_item_definition() -> Dictionary:
	var item_id := equipped_item_id & 0x7F
	return _item_definitions.get(item_id, {})

func snapshot() -> Dictionary:
	return {
		"item_slots": item_slots.duplicate(),
		"item_amounts": item_amounts.duplicate(),
		"magic_slots": magic_slots.duplicate(),
		"equipment_slots": equipment_slots.duplicate(),
		"equipment_powers": equipment_powers.duplicate(),
		"equipped_weapon_id": equipped_weapon_id,
		"equipped_magic_id": equipped_magic_id,
		"equipped_helm_id": equipped_helm_id,
		"equipped_armor_id": equipped_armor_id,
		"equipped_shield_id": equipped_shield_id,
		"equipped_item_id": equipped_item_id,
	}

func restore(snapshot_data: Dictionary) -> Dictionary:
	var required := ["item_slots", "item_amounts", "magic_slots", "equipment_slots",
		"equipment_powers", "equipped_weapon_id", "equipped_magic_id", "equipped_helm_id",
		"equipped_armor_id", "equipped_shield_id", "equipped_item_id"]
	if not snapshot_data.has_all(required):
		return _failure("inventory snapshot is missing a required field")
	var incoming_items: Array = snapshot_data.item_slots
	var incoming_amounts: Array = snapshot_data.item_amounts
	var incoming_magic: Array = snapshot_data.magic_slots
	var incoming_equipment: Array = snapshot_data.equipment_slots
	var incoming_powers: Array = snapshot_data.equipment_powers
	if incoming_items.size() != ITEM_CAPACITY or incoming_amounts.size() != ITEM_CAPACITY or \
			incoming_magic.size() != MAGIC_CAPACITY or incoming_equipment.size() != EQUIPMENT_CAPACITY or \
			incoming_powers.size() != EQUIPMENT_CAPACITY:
		return _failure("inventory snapshot has an invalid slot capacity")
	for index in ITEM_CAPACITY:
		var stored_id := int(incoming_items[index])
		if stored_id != EMPTY_ID and ((stored_id & 0x7F) <= 0 or not _item_definitions.has(stored_id & 0x7F)):
			return _failure("inventory snapshot contains an unknown item ID")
		if stored_id != EMPTY_ID and (stored_id & MULTI_USE_MASK) != 0 and \
				not bool(_item_definitions[stored_id & 0x7F].multi_use):
			return _failure("inventory snapshot has a multi-use marker on a single-use item")
		if int(incoming_amounts[index]) < 0 or int(incoming_amounts[index]) > 0xFF:
			return _failure("inventory item amounts must be unsigned bytes")
	for value in incoming_magic:
		if int(value) != EMPTY_ID and not _spell_definitions.has(int(value)):
			return _failure("inventory snapshot contains an unknown spell ID")
	for index in EQUIPMENT_CAPACITY:
		if int(incoming_equipment[index]) != EMPTY_ID and not _equipment_definitions.has(int(incoming_equipment[index])):
			return _failure("inventory snapshot contains an unknown equipment ID")
		if int(incoming_powers[index]) < 0 or int(incoming_powers[index]) > 0xFFFF:
			return _failure("equipment powers must be unsigned 16-bit values")
	for key in ["equipped_weapon_id", "equipped_magic_id", "equipped_helm_id", "equipped_armor_id",
			"equipped_shield_id", "equipped_item_id"]:
		var value := int(snapshot_data[key])
		if value != EMPTY_ID:
			var valid := _item_definitions.has(value & 0x7F) if key == "equipped_item_id" else \
				(_spell_definitions.has(value) if key == "equipped_magic_id" else _equipment_definitions.has(value))
			if not valid:
				return _failure("inventory snapshot contains an unknown equipped ID")
	var equipped_categories := {"equipped_weapon_id": CATEGORY_WEAPON,
		"equipped_armor_id": CATEGORY_ARMOR, "equipped_helm_id": CATEGORY_HELM,
		"equipped_shield_id": CATEGORY_SHIELD}
	for key in equipped_categories:
		var equipment_id := int(snapshot_data[key])
		if equipment_id != EMPTY_ID and (int(_equipment_definitions[equipment_id].get(
				"category_flags", 0)) & EQUIPMENT_CATEGORY_MASK) != int(equipped_categories[key]):
			return _failure("inventory snapshot has the wrong equipment category for '%s'" % key)
	item_slots.assign(incoming_items.map(func(value): return int(value)))
	item_amounts.assign(incoming_amounts.map(func(value): return int(value)))
	magic_slots.assign(incoming_magic.map(func(value): return int(value)))
	equipment_slots.assign(incoming_equipment.map(func(value): return int(value)))
	equipment_powers.assign(incoming_powers.map(func(value): return int(value)))
	equipped_weapon_id = int(snapshot_data.equipped_weapon_id)
	equipped_magic_id = int(snapshot_data.equipped_magic_id)
	equipped_helm_id = int(snapshot_data.equipped_helm_id)
	equipped_armor_id = int(snapshot_data.equipped_armor_id)
	equipped_shield_id = int(snapshot_data.equipped_shield_id)
	equipped_item_id = int(snapshot_data.equipped_item_id)
	return {"ok": true, "inventory": snapshot()}

func consume_equipped_item() -> Dictionary:
	if equipped_item_id == EMPTY_ID:
		return _failure("no item is equipped")
	var item_id := equipped_item_id & 0x7F
	if not _item_definitions.has(item_id):
		return _failure("equipped item ID %d is not defined" % item_id)
	var slot := _find_masked(item_slots, item_id)
	if slot < 0:
		return _failure("equipped item ID %d is not in the item inventory" % item_id)
	var definition: Dictionary = _item_definitions[item_id]
	if not bool(definition.multi_use):
		item_slots[slot] = EMPTY_ID
		equipped_item_id = EMPTY_ID
		return {"ok": true, "item_id": item_id, "consumed": true, "remaining": 0, "removed": true}
	if item_amounts[slot] > 0:
		item_amounts[slot] -= 1
	if item_amounts[slot] > 0:
		return {"ok": true, "item_id": item_id, "consumed": true,
			"remaining": item_amounts[slot], "removed": false}
	item_slots[slot] = EMPTY_ID
	item_amounts[slot] = 0
	equipped_item_id = EMPTY_ID
	return {"ok": true, "item_id": item_id, "consumed": true, "remaining": 0, "removed": true}

func _equip_category(equipment_id: int, category: int, property_name: String) -> bool:
	if not contains_equipment(equipment_id) or not _equipment_definitions.has(equipment_id) or \
			(int(_equipment_definitions[equipment_id].get("category_flags", 0)) &
			EQUIPMENT_CATEGORY_MASK) != category:
		return false
	set(property_name, equipment_id)
	return true

func _initialize(item_definitions: Dictionary, spell_definitions: Dictionary,
		equipment_definitions: Dictionary) -> bool:
	if item_definitions.is_empty() or spell_definitions.is_empty() or equipment_definitions.is_empty():
		validation_error = "inventory tables must not be empty"
		return false
	_item_definitions = item_definitions.duplicate(true)
	_spell_definitions = spell_definitions.duplicate(true)
	_equipment_definitions = equipment_definitions.duplicate(true)
	item_slots.resize(ITEM_CAPACITY)
	item_amounts.resize(ITEM_CAPACITY)
	magic_slots.resize(MAGIC_CAPACITY)
	equipment_slots.resize(EQUIPMENT_CAPACITY)
	equipment_powers.resize(EQUIPMENT_CAPACITY)
	item_slots.fill(EMPTY_ID)
	item_amounts.fill(0)
	magic_slots.fill(EMPTY_ID)
	equipment_slots.fill(EMPTY_ID)
	equipment_powers.fill(0)
	return true

func _validate_id(table: Dictionary, value: int, label: String) -> bool:
	if value < 1 or not table.has(value):
		validation_error = "%s ID %d is not in its decoded table" % [label, value]
		return false
	return true

func _first_empty(slots: Array[int]) -> int:
	for index in slots.size():
		if slots[index] == EMPTY_ID:
			return index
	return -1

func _find_masked(slots: Array[int], value: int) -> int:
	for index in slots.size():
		if (slots[index] & 0x7F) == value:
			return index
	return -1

func _contains_id(slots: Array[int], value: int) -> bool:
	return value > 0 and _find_masked(slots, value) >= 0

func _remove_id(slots: Array[int], value: int, label: String) -> bool:
	if value < 1:
		validation_error = "%s ID %d is invalid" % [label, value]
		return false
	var index := _find_masked(slots, value)
	if index < 0:
		return false
	slots[index] = EMPTY_ID
	return true

func _failure(message: String) -> Dictionary:
	validation_error = message
	return {"ok": false, "error": message}
