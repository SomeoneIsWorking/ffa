class_name FfaNativeMenu
extends RefCounted

const InputFrame = preload("res://godot/game/input_frame.gd")
const InputTracker = preload("res://godot/game/input_tracker.gd")
const Inventory = preload("res://godot/game/inventory.gd")

## Native menu state for the FFA-shaped item/magic/equipment boundary.
##
## The physical mapping is adapted for this standalone game: M opens the menu,
## arrows move, Z selects, and X closes. This owner only changes menu state and
## delegates equip selection to FfaInventory; effect dispatch and persistence
## remain separate owners.

enum Page {
	ITEMS,
	MAGIC,
	EQUIPMENT,
}

var open: bool = false
var page: int = Page.ITEMS
var cursor: int = 0
var message: String = ""

var _inventory: RefCounted
var _input_tracker: RefCounted = InputTracker.new()

func _init(inventory: RefCounted) -> void:
	_inventory = inventory

func handle_input(held_buttons: int) -> Dictionary:
	var frame: RefCounted = _input_tracker.sample(held_buttons)
	if not open:
		if (frame.newly_pressed_buttons & InputFrame.MENU) == 0:
			return {"blocks_gameplay": false, "changed": false}
		open = true
		page = Page.ITEMS
		cursor = 0
		message = ""
		return {"blocks_gameplay": true, "changed": true}

	if (frame.newly_pressed_buttons & InputFrame.B) != 0:
		open = false
		message = ""
		return {"blocks_gameplay": true, "changed": true}
	if (frame.newly_pressed_buttons & InputFrame.LEFT) != 0:
		_set_page(page - 1)
		return {"blocks_gameplay": true, "changed": true}
	if (frame.newly_pressed_buttons & InputFrame.RIGHT) != 0:
		_set_page(page + 1)
		return {"blocks_gameplay": true, "changed": true}
	var entries := _entries_for_page()
	if (frame.newly_pressed_buttons & InputFrame.UP) != 0:
		_move_cursor(-1, entries.size())
		return {"blocks_gameplay": true, "changed": true}
	if (frame.newly_pressed_buttons & InputFrame.DOWN) != 0:
		_move_cursor(1, entries.size())
		return {"blocks_gameplay": true, "changed": true}
	if (frame.newly_pressed_buttons & InputFrame.A) != 0:
		return _select_current(entries)
	return {"blocks_gameplay": true, "changed": false}

func current_entries() -> Array[Dictionary]:
	return _entries_for_page()

func page_title() -> String:
	return ["ITEM", "MAGIC", "EQUIP"][page]

func _set_page(next_page: int) -> void:
	page = posmod(next_page, 3)
	cursor = 0
	message = ""

func _move_cursor(delta: int, entry_count: int) -> void:
	if entry_count == 0:
		cursor = 0
		return
	cursor = posmod(cursor + delta, entry_count)
	message = ""

func _select_current(entries: Array[Dictionary]) -> Dictionary:
	if entries.is_empty():
		message = "No entries"
		return {"blocks_gameplay": true, "changed": true, "selected": false}
	var entry: Dictionary = entries[cursor]
	var selected := false
	match page:
		Page.ITEMS:
			selected = _inventory.equip_item(int(entry.id))
		Page.MAGIC:
			selected = _inventory.equip_magic(int(entry.id))
		Page.EQUIPMENT:
			selected = _inventory.equip_weapon(int(entry.id))
	message = "Selected $%02X" % int(entry.id) if selected else "Selection failed"
	return {"blocks_gameplay": true, "changed": true, "selected": selected,
		"page": page, "id": int(entry.id)}

func _entries_for_page() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if _inventory == null:
		return entries
	match page:
		Page.ITEMS:
			for slot in _inventory.item_slots.size():
				var stored_item: int = _inventory.item_slots[slot]
				if stored_item != Inventory.EMPTY_ID:
					entries.append({"id": stored_item & 0x7F, "stored_id": stored_item,
						"amount": _inventory.item_amounts[slot]})
		Page.MAGIC:
			for spell_id in _inventory.magic_slots:
				if spell_id != Inventory.EMPTY_ID:
					entries.append({"id": spell_id, "stored_id": spell_id, "amount": 0})
		Page.EQUIPMENT:
			for slot in _inventory.equipment_slots.size():
				var equipment_id: int = _inventory.equipment_slots[slot]
				if equipment_id != Inventory.EMPTY_ID:
					entries.append({"id": equipment_id, "stored_id": equipment_id,
						"amount": _inventory.equipment_powers[slot]})
	return entries
