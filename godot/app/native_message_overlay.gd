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
	var first_visible_row := int(_message.get("first_visible_row", 0))
	var visible_rows := int(_message.get("visible_rows", 0))
	if visible_rows == 0 or not NativeWindow.draw(self, _font, viewport_size, window_record,
			visible_rows, first_visible_row):
		return
	var text := String(_message.get("text", ""))
	var pixel_scale := viewport_size / Vector2(160.0, 144.0)
	var origin := NativeWindow.content_origin(viewport_size, window_record)
	var visible_end_row := first_visible_row + visible_rows
	var line_index := 0
	for line in text.split("\n"):
		var source_row := 1 + line_index * 2
		if source_row >= first_visible_row and source_row < visible_end_row:
			_font.draw_text(self, origin + Vector2(0.0, pixel_scale.y * 16.0 * line_index),
				line, pixel_scale, Color.WHITE)
		line_index += 1
