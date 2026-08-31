class_name FfaNativeStatusInflictionOverlay
extends Control

var _infliction: RefCounted

func present(infliction: RefCounted) -> void:
	_infliction = infliction
	visible = _infliction != null and _infliction.is_active()
	queue_redraw()

func _draw() -> void:
	if _infliction == null or not _infliction.is_active():
		return
	var viewport_size := get_viewport_rect().size
	var view: Dictionary = _infliction.view()
	var visible_rows := int(view.visible_rows)
	if visible_rows == 0:
		return
	var panel := Rect2(viewport_size.x * 11.0 / 20.0, viewport_size.y / 18.0,
		viewport_size.x * 8.0 / 20.0,
		viewport_size.y * float(visible_rows) / 18.0)
	draw_rect(panel, Color(0.025, 0.04, 0.08, 0.97), true)
	draw_rect(panel, Color(0.82, 0.86, 0.76, 0.98), false, 2.0)
	var label := String(view.label)
	if not label.is_empty():
		var font := ThemeDB.fallback_font
		draw_string(font, panel.position + Vector2(viewport_size.x * 2.0 / 20.0,
			viewport_size.y * 2.8 / 18.0), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 20, Color(0.92, 0.95, 0.88))
