class_name FfaNativeMessageOverlay
extends Control

const NativeFont = preload("res://godot/app/native_ffa_font.gd")
const NativeWindow = preload("res://godot/app/native_ffa_window.gd")
const DIALOG_WINDOW := Rect2i(0, 10, 19, 7)
var _message: Dictionary = {}
var _waiting := false
var _font: RefCounted = NativeFont.new()

func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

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
	var window_record := NativeWindow.dialog_record_away_from_player(
		DIALOG_WINDOW, int(_message.player_source_y))
	if not NativeWindow.draw(self, _font, viewport_size, window_record):
		return
	var text := String(_message.get("text", ""))
	var pixel_scale := viewport_size / Vector2(160.0, 144.0)
	_font.draw_text(self, NativeWindow.content_origin(viewport_size, window_record), text,
		pixel_scale, Color.WHITE, 8)
