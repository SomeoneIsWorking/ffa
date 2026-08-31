class_name FfaNativeStatusOverlay
extends Control

const NativeFont = preload("res://godot/app/native_ffa_font.gd")

var _font: RefCounted = NativeFont.new()
var _text := ""

func set_font_data(font_data: Dictionary) -> String:
	var error: String = _font.configure(font_data)
	if error.is_empty():
		queue_redraw()
	return error

func set_status_text(text: String) -> void:
	_text = text
	queue_redraw()

func is_font_ready() -> bool:
	return _font.is_ready()

func status_text() -> String:
	return _text

func _draw() -> void:
	if _text.is_empty():
		return
	if _font.is_ready():
		_font.draw_text(self, Vector2.ZERO, _text, Vector2.ONE, Color(0.86, 0.92, 1.0))
		return
	draw_string(ThemeDB.fallback_font, Vector2.ZERO, _text, HORIZONTAL_ALIGNMENT_LEFT,
		size.x, 18, Color(0.86, 0.92, 1.0))
