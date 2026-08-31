class_name FfaNativeStatusOverlay
extends Control

const NativeFont = preload("res://godot/app/native_ffa_font.gd")
const FontDecoder = preload("res://godot/assets/ffa_font_decoder.gd")

var _font: RefCounted = NativeFont.new()
var _status_bar_texture: Texture2D
var _text := ""

func set_font_data(font_data: Dictionary) -> String:
	var error: String = _font.configure(font_data)
	if error.is_empty():
		error = _configure_status_bar(font_data.get("status_bar", {}))
	if error.is_empty():
		queue_redraw()
	return error

func set_status_text(text: String) -> void:
	_text = text
	queue_redraw()

func is_font_ready() -> bool:
	return _font.is_ready()

func is_status_bar_ready() -> bool:
	return _status_bar_texture != null

func status_text() -> String:
	return _text

func _draw() -> void:
	if _status_bar_texture != null:
		var bar_width := size.x
		var bar_height := bar_width * 24.0 / 160.0
		draw_texture_rect(_status_bar_texture, Rect2(Vector2.ZERO, Vector2(bar_width, bar_height)), false)
	if _text.is_empty():
		return
	if _font.is_ready():
		_font.draw_text(self, Vector2(4.0, 68.0), _text, Vector2.ONE, Color(0.86, 0.92, 1.0))
		return
	draw_string(ThemeDB.fallback_font, Vector2(4.0, 68.0), _text, HORIZONTAL_ALIGNMENT_LEFT,
		size.x, 18, Color(0.86, 0.92, 1.0))

func _configure_status_bar(status_bar: Variant) -> String:
	var validation_error := FontDecoder.validate_status_bar(status_bar)
	if not validation_error.is_empty():
		return validation_error
	var tiles: Array = status_bar.tiles
	var image := Image.create(16 * FontDecoder.TILE_WIDTH, 3 * FontDecoder.TILE_HEIGHT,
		false, Image.FORMAT_RGBA8)
	for tile_index in FontDecoder.STATUS_BAR_TILE_COUNT:
		var pixels: PackedByteArray = tiles[tile_index]
		for row in FontDecoder.TILE_HEIGHT:
			for column in FontDecoder.TILE_WIDTH:
				var value := int(pixels[row * FontDecoder.TILE_WIDTH + column])
				image.set_pixel(tile_index % 16 * FontDecoder.TILE_WIDTH + column,
					tile_index / 16 * FontDecoder.TILE_HEIGHT + row,
					Color(1.0, 1.0, 1.0, NativeFont.PIXEL_COLORS[value]))
	_status_bar_texture = ImageTexture.create_from_image(image)
	return ""
