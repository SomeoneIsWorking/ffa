class_name FfaNativeStatusOverlay
extends Control

const NativeFont = preload("res://godot/app/native_ffa_font.gd")
const FontDecoder = preload("res://godot/assets/ffa_font_decoder.gd")

const STATUS_BAR_COLUMNS := 20
const STATUS_BAR_SOURCE_COLUMNS := 16
const STATUS_BAR_SOURCE_ROWS := 3
const HP_END_COLUMN := 6
const MANA_END_COLUMN := 12
const MONEY_END_COLUMN := 19

var _font: RefCounted = NativeFont.new()
var _status_bar_texture: Texture2D
var _status_values := {"hp": 0, "mana": 0, "money": 0}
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

func set_status_values(hp: int, mana: int, money: int) -> bool:
	if not _is_u16(hp) or not _is_u16(mana) or not _is_u16(money):
		return false
	_status_values = {"hp": hp, "mana": mana, "money": money}
	queue_redraw()
	return true

func is_font_ready() -> bool:
	return _font.is_ready()

func is_status_bar_ready() -> bool:
	return _status_bar_texture != null

func status_text() -> String:
	return _text

func status_values() -> Dictionary:
	return _status_values.duplicate()

func _draw() -> void:
	if _status_bar_texture != null:
		var bar_scale := size.x / float(STATUS_BAR_COLUMNS * FontDecoder.TILE_WIDTH)
		var source_size := Vector2(STATUS_BAR_SOURCE_COLUMNS * FontDecoder.TILE_WIDTH,
			STATUS_BAR_SOURCE_ROWS * FontDecoder.TILE_HEIGHT) * bar_scale
		draw_texture_rect(_status_bar_texture, Rect2(Vector2.ZERO, source_size), false)
		if _font.is_ready():
			_draw_status_number(int(_status_values.hp), HP_END_COLUMN, bar_scale)
			_draw_status_number(int(_status_values.mana), MANA_END_COLUMN, bar_scale)
			_draw_status_number(int(_status_values.money), MONEY_END_COLUMN, bar_scale)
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

func _draw_status_number(value: int, end_column: int, pixel_scale: float) -> void:
	var text := str(value)
	var origin := Vector2((end_column - text.length() + 1) * FontDecoder.TILE_WIDTH * pixel_scale, 0.0)
	_font.draw_text(self, origin, text, Vector2.ONE * pixel_scale, Color.WHITE)

static func _is_u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF
