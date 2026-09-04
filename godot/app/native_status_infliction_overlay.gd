class_name FfaNativeStatusInflictionOverlay
extends Control

const NativeFont = preload("res://godot/app/native_ffa_font.gd")
const NativeWindow = preload("res://godot/app/native_ffa_window.gd")
const STATUS_WINDOW := Rect2i(11, 1, 7, 3)
var _infliction: RefCounted
var _font: RefCounted = NativeFont.new()

func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func set_font_data(font_data: Dictionary) -> String:
	return _font.configure(font_data)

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
	var first_visible_row := int(view.first_visible_row)
	if not NativeWindow.draw(self, _font, viewport_size, STATUS_WINDOW, visible_rows,
			first_visible_row):
		return
	var label := String(view.label)
	if not label.is_empty() and first_visible_row <= 1:
		var pixel_scale := viewport_size / Vector2(160.0, 144.0)
		_font.draw_text(self, NativeWindow.content_origin(viewport_size, STATUS_WINDOW), label,
			pixel_scale, Color.WHITE)
