class_name FfaNativeMessageOverlay
extends Control

var _message: Dictionary = {}
var _waiting := false

func present(message: Dictionary, waiting: bool) -> void:
	_message = message.duplicate(true)
	_waiting = waiting
	visible = _waiting
	queue_redraw()

func _draw() -> void:
	if not _waiting:
		return
	var viewport_size := get_viewport_rect().size
	var panel := Rect2(viewport_size.x * 0.1, viewport_size.y * 0.64,
		viewport_size.x * 0.8, viewport_size.y * 0.25)
	draw_rect(panel, Color(0.025, 0.04, 0.08, 0.97), true)
	draw_rect(panel, Color(0.82, 0.86, 0.76, 0.98), false, 2.0)
	var font := ThemeDB.fallback_font
	var text := String(_message.get("text", ""))
	draw_multiline_string(font, panel.position + Vector2(22.0, 32.0), text,
		HORIZONTAL_ALIGNMENT_LEFT, panel.size.x - 44.0, 19, 24.0, Color(0.92, 0.95, 0.88))
	if bool(_message.get("awaiting_input", false)):
		draw_string(font, panel.end - Vector2(152.0, 14.0), "Press any key", HORIZONTAL_ALIGNMENT_LEFT,
			-1.0, 13, Color(0.7, 0.78, 0.88))
