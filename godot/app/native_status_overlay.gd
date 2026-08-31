class_name FfaNativeStatusOverlay
extends Control

const NativeFont = preload("res://godot/app/native_ffa_font.gd")
const FontDecoder = preload("res://godot/assets/ffa_font_decoder.gd")
const HudTiles = preload("res://godot/app/native_ffa_hud_tiles.gd")

const STATUS_BAR_COLUMNS := 20
const STATUS_BAR_SOURCE_COLUMNS := 16
const STATUS_BAR_SOURCE_ROWS := 3
const HP_END_COLUMN := 6
const MANA_END_COLUMN := 12
const MONEY_END_COLUMN := 19

var _font: RefCounted = NativeFont.new()
var _hud_tiles: RefCounted = HudTiles.new()
var _status_values := {"hp": 0, "mana": 0, "money": 0}
var _text := ""

func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func set_font_data(font_data: Dictionary) -> String:
	var error: String = _font.configure(font_data)
	if error.is_empty():
		error = _hud_tiles.configure(font_data.get("status_bar", {}))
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
	return _hud_tiles.is_ready()

func status_text() -> String:
	return _text

func status_values() -> Dictionary:
	return _status_values.duplicate()

func _draw() -> void:
	if _hud_tiles.is_ready():
		var bar_scale := size.x / float(STATUS_BAR_COLUMNS * FontDecoder.TILE_WIDTH)
		var source_size := Vector2(STATUS_BAR_SOURCE_COLUMNS * FontDecoder.TILE_WIDTH,
			STATUS_BAR_SOURCE_ROWS * FontDecoder.TILE_HEIGHT) * bar_scale
		_hud_tiles.draw_block(self, Rect2(Vector2.ZERO, source_size))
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

func _draw_status_number(value: int, end_column: int, pixel_scale: float) -> void:
	var text := str(value)
	var origin := Vector2((end_column - text.length() + 1) * FontDecoder.TILE_WIDTH * pixel_scale, 0.0)
	_font.draw_text(self, origin, text, Vector2.ONE * pixel_scale, Color.WHITE)

static func _is_u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF
