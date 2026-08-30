class_name FfaNativeMenuOverlay
extends Control

const Inventory = preload("res://godot/game/inventory.gd")

var _menu: RefCounted
var _inventory: RefCounted
var _item_definitions: Dictionary = {}
var _spell_definitions: Dictionary = {}
var _equipment_definitions: Dictionary = {}

func present(menu: RefCounted, inventory: RefCounted, item_definitions: Dictionary,
		spell_definitions: Dictionary, equipment_definitions: Dictionary) -> void:
	_menu = menu
	_inventory = inventory
	_item_definitions = item_definitions
	_spell_definitions = spell_definitions
	_equipment_definitions = equipment_definitions
	visible = _menu != null and _menu.open
	queue_redraw()

func _draw() -> void:
	if _menu == null or not _menu.open:
		return
	var panel := Rect2(28.0, 24.0, 340.0, 310.0)
	draw_rect(panel, Color(0.025, 0.04, 0.08, 0.96), true)
	draw_rect(panel, Color(0.48, 0.68, 0.92, 0.95), false, 2.0)
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(48.0, 58.0), "FFA NATIVE  ·  " + _menu.page_title(),
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 20, Color(0.88, 0.94, 1.0))
	var entries: Array[Dictionary] = _menu.current_entries()
	for index in range(entries.size()):
		var entry: Dictionary = entries[index]
		var y := 92.0 + float(index) * 27.0
		var selected: bool = index == int(_menu.cursor)
		if selected:
			draw_rect(Rect2(42.0, y - 20.0, 310.0, 25.0), Color(0.18, 0.30, 0.48, 0.9), true)
		var label := _entry_label(entry)
		draw_string(font, Vector2(56.0, y), ("> " if selected else "  ") + label,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, 17, Color(0.9, 0.94, 1.0))
	var footer := "Arrows move/page · Z select · X close"
	if not _menu.message.is_empty():
		footer = _menu.message + "  ·  " + footer
	draw_string(font, Vector2(48.0, 310.0), footer, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13,
			Color(0.68, 0.78, 0.9))

func _entry_label(entry: Dictionary) -> String:
	var id: int = int(entry.id)
	match _menu.page:
		0:
			var item: Dictionary = _item_definitions.get(id, {})
			var amount := int(entry.amount)
			return "Item $%02X   x%d   elem $%02X" % [id, amount, int(item.get("element_mask", 0))]
		1:
			return "Spell $%02X" % id
		2:
			var equipment: Dictionary = _equipment_definitions.get(id, {})
			return "Equip $%02X   power %d" % [id, int(equipment.get("power", 0))]
		3:
			return "%s slot %d" % [String(entry.operation).capitalize(), int(entry.slot)]
	return "Entry $%02X" % id
