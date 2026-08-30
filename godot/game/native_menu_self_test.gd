extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const Inventory = preload("res://godot/game/inventory.gd")
const Menu = preload("res://godot/game/native_menu.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var inventory_result := Inventory.create({
		9: {"inventory_id": 9, "multi_use": true, "default_amount": 2},
	}, {
		1: {"inventory_id": 1},
		2: {"inventory_id": 2},
	}, {
		1: {"inventory_id": 1, "power": 6, "category_flags": Inventory.CATEGORY_WEAPON},
		17: {"inventory_id": 17, "power": 2, "category_flags": Inventory.CATEGORY_ARMOR},
	})
	_check(inventory_result.ok, "menu fixture creates native inventory")
	if inventory_result.ok:
		var inventory: RefCounted = inventory_result.inventory
		_check(inventory.give_item(9).added and inventory.give_magic(1).added and
			inventory.give_magic(2).added and inventory.give_equipment(1).added and
			inventory.give_equipment(17).added,
			"menu fixture populates all three pages")
		var menu: RefCounted = Menu.new(inventory)
		_check(menu.handle_input(InputFrame.MENU).blocks_gameplay and menu.open,
			"menu opening is an edge-driven gameplay boundary")
		# The opening frame is consumed; a held M does not move or select anything.
		_check(menu.handle_input(InputFrame.MENU).blocks_gameplay and menu.page == Menu.Page.ITEMS,
			"open menu pauses gameplay while the key remains held")
		_check(menu.handle_input(InputFrame.A).selected and inventory.equipped_item_id == 0x89,
			"item page selects the existing native item")
		menu.handle_input(InputFrame.RIGHT)
		_check(menu.page == Menu.Page.MAGIC,
			"right edge changes to the magic page")
		_check(menu.handle_input(0).blocks_gameplay and menu.handle_input(InputFrame.A).selected and
			inventory.equipped_magic_id == 1, "magic page selects a known spell")
		menu.handle_input(InputFrame.RIGHT)
		_check(menu.page == Menu.Page.EQUIPMENT and menu.handle_input(0).blocks_gameplay and
			menu.handle_input(InputFrame.A).selected and
			inventory.equipped_weapon_id == 1, "equipment page selects owned equipment")
		menu.handle_input(0)
		menu.handle_input(InputFrame.DOWN)
		menu.handle_input(0)
		_check(menu.handle_input(InputFrame.A).selected and inventory.equipped_armor_id == 17,
			"equipment page routes armor through its decoded category")
		menu.handle_input(0)
		menu.handle_input(InputFrame.RIGHT)
		_check(menu.page == Menu.Page.SYSTEM and menu.current_entries().size() == 4,
			"system page exposes two save and two load commands")
		menu.handle_input(0)
		var armed: Dictionary = menu.handle_input(InputFrame.A)
		menu.handle_input(0)
		var confirmed: Dictionary = menu.handle_input(InputFrame.A)
		_check(not armed.selected and not armed.has("command") and confirmed.selected and
			confirmed.command == {"operation": "save", "slot": 1},
			"system command requires a second deliberate selection")
		menu.apply_command_result({"ok": true, "operation": "save", "slot": 1,
			"message": "Saved slot 1"})
		_check(menu.open and menu.message == "Saved slot 1",
			"successful save remains visible without closing the menu")
		menu.handle_input(0)
		menu.handle_input(InputFrame.DOWN)
		menu.handle_input(0)
		menu.handle_input(InputFrame.DOWN)
		menu.handle_input(0)
		menu.handle_input(InputFrame.A)
		menu.handle_input(0)
		var load_command: Dictionary = menu.handle_input(InputFrame.A)
		menu.apply_command_result({"ok": true, "operation": "load", "slot": 1,
			"message": "Loaded slot 1"})
		_check(load_command.command == {"operation": "load", "slot": 1} and menu.open and
			menu.message == "Loaded slot 1",
			"successful load stays visible in the paused modal menu")
		_check(menu.handle_input(InputFrame.B).changed and not menu.open,
			"B closes the native menu without advancing the world")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
