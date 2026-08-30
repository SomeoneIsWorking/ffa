class_name FfaNativeStartupOverlay
extends Control

var _menu: RefCounted

func present(menu: RefCounted) -> void:
	_menu = menu
	visible = _menu != null
	queue_redraw()

func _draw() -> void:
	if _menu == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.015, 0.025, 0.05, 0.94), true)
	var panel_size := Vector2(500.0, 360.0)
	var panel := Rect2((size - panel_size) * 0.5, panel_size)
	draw_rect(panel, Color(0.025, 0.04, 0.08, 0.98), true)
	draw_rect(panel, Color(0.48, 0.68, 0.92, 0.95), false, 3.0)
	var font := ThemeDB.fallback_font
	draw_string(font, panel.position + Vector2(38.0, 58.0), "FINAL FANTASY ADVENTURE",
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, 24, Color(0.9, 0.95, 1.0))
	draw_string(font, panel.position + Vector2(40.0, 88.0), "NATIVE REMAKE",
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, Color(0.58, 0.72, 0.9))
	var entries: Array[Dictionary] = _menu.entries()
	for index in entries.size():
		var y := panel.position.y + 145.0 + float(index) * 56.0
		var selected: bool = index == int(_menu.cursor)
		if selected:
			draw_rect(Rect2(panel.position.x + 30.0, y - 30.0, panel.size.x - 60.0, 42.0),
				Color(0.18, 0.30, 0.48, 0.92), true)
		var color := Color(0.9, 0.94, 1.0) if bool(entries[index].get("available", false)) \
			else Color(0.48, 0.54, 0.64)
		draw_string(font, Vector2(panel.position.x + 48.0, y),
			("> " if selected else "  ") + _entry_label(entries[index]),
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 19, color)
	var footer := "Arrows select  ·  Z confirm"
	if not _menu.message.is_empty():
		footer = _menu.message
	draw_string(font, panel.position + Vector2(40.0, panel.size.y - 28.0), footer,
		HORIZONTAL_ALIGNMENT_LEFT, panel.size.x - 80.0, 14, Color(0.68, 0.78, 0.9))

func _entry_label(entry: Dictionary) -> String:
	if String(entry.kind) == "new_game":
		return "New Game"
	var slot := int(entry.slot)
	match String(entry.get("state", "invalid")):
		"available":
			return "Slot %d  ·  Level %d  ·  HP %d/%d" % [slot, int(entry.level),
				int(entry.current_hp), int(entry.max_hp)]
		"empty":
			return "Slot %d  ·  Empty" % slot
	return "Slot %d  ·  Invalid save" % slot
