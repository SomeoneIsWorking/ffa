class_name FfaNativeMessageOverlay
extends Control

const NativeFont = preload("res://godot/app/native_ffa_font.gd")
var _message: Dictionary = {}
var _waiting := false
var _font: RefCounted = NativeFont.new()

func set_font_data(font_data: Dictionary) -> String:
	return _font.configure(font_data)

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
	var text := String(_message.get("text", ""))
	var pixel_scale := viewport_size / Vector2(160.0, 144.0)
	_font.draw_text(self, panel.position + pixel_scale * Vector2(1.0, 1.0), text,
		pixel_scale, Color(0.92, 0.95, 0.88))
	if bool(_message.get("awaiting_input", false)):
		_font.draw_text(self, panel.end - pixel_scale * Vector2(58.0, 9.0), "PRESS ANY KEY",
			pixel_scale, Color(0.7, 0.78, 0.88))
