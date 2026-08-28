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
	if not contains_equipment(equipment_id):
		return false
	equipped_weapon_id = equipment_id
	return true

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
