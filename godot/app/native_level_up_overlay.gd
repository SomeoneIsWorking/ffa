class_name FfaNativeLevelUpOverlay
extends Control

const NativeFont = preload("res://godot/app/native_ffa_font.gd")
const NativeWindow = preload("res://godot/app/native_ffa_window.gd")
# bank02 windowData: `$18`, `$19`, `$12`, `$14`, and `$21` respectively.
const GROWTH_CHOICES_WINDOW := Rect2i(0, 0, 19, 5)
const GROWTH_CONFIRM_WINDOW := Rect2i(0, 6, 9, 5)
const STATUS_STATS_WINDOW := Rect2i(9, 4, 10, 11)
const STATUS_HP_MP_WINDOW := Rect2i(0, 4, 9, 13)
const FANFARE_MESSAGE_WINDOW := Rect2i(0, 10, 19, 7)

var _level_up: RefCounted
var _stats: Dictionary = {}
var _font: RefCounted = NativeFont.new()
var _player_source_y := 0

func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func set_font_data(font_data: Dictionary) -> String:
	return _font.configure(font_data)

static func source_window_rect(viewport_size: Vector2, tile_window: Rect2i) -> Rect2:
	return NativeWindow.source_rect(viewport_size, tile_window)

func present(level_up: RefCounted, stats: Dictionary, player_source_y: int) -> void:
	_level_up = level_up
	_stats = stats.duplicate(true)
	_player_source_y = player_source_y
	visible = _level_up != null and _level_up.active
	queue_redraw()

func _draw() -> void:
	if _level_up == null or not _level_up.active:
		return
	var viewport_size := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, viewport_size), Color(0.025, 0.04, 0.08, 0.97), true)
	var pixel_scale := viewport_size / Vector2(160.0, 144.0)
	var fanfare: bool = _level_up.phase == _level_up.Phase.FANFARE
	if fanfare:
		var fanfare_window := NativeWindow.dialog_record_away_from_player(
			FANFARE_MESSAGE_WINDOW, _player_source_y)
		_draw_window(viewport_size, fanfare_window)
		_draw_window_text(viewport_size, fanfare_window,
			"   LEVEL UP!\nHP/MP RECOVERED!", pixel_scale)
		return
	var choice_window := source_window_rect(viewport_size, GROWTH_CHOICES_WINDOW)
	_draw_window(viewport_size, GROWTH_CHOICES_WINDOW)
	_draw_window(viewport_size, STATUS_STATS_WINDOW)
	_draw_window(viewport_size, STATUS_HP_MP_WINDOW)
	_draw_window_text(viewport_size, GROWTH_CHOICES_WINDOW,
		" LEVEL UP! SELECT\n YOUR GROWTH TYPE.", pixel_scale)
	for index in _level_up.CHOICE_NAMES.size():
		var column: int = index % 2
		var row: int = index / 2
		var option_origin := choice_window.position + Vector2(
			choice_window.size.x * (0.08 + 0.48 * float(column)),
			choice_window.size.y * (0.64 + 0.20 * float(row)))
		var selected: bool = index == _level_up.cursor
		if selected:
			draw_rect(Rect2(option_origin - Vector2(4.0, 18.0), Vector2(choice_window.size.x * 0.42, 23.0)),
				Color(0.28, 0.31, 0.18, 0.95), true)
		_font.draw_text(self, option_origin, ("> " if selected else "  ") + _level_up.CHOICE_NAMES[index],
			pixel_scale, Color(0.94, 0.96, 0.82))
	var preview: Dictionary = _level_up.preview(_stats)
	if not preview.is_empty():
		var values: Dictionary = preview.stats
		_draw_window_text(viewport_size, STATUS_STATS_WINDOW,
			"STMN %d\nPOWR %d\nWISD %d\nWILL %d" % [
			int(values.stamina), int(values.power), int(values.wisdom), int(values.will)], pixel_scale)
		_draw_window_text(viewport_size, STATUS_HP_MP_WINDOW, "HP %d/%d\nMP %d/%d" % [
			preview.max_hp, preview.max_hp, preview.max_mana, preview.max_mana], pixel_scale)
	if _level_up.phase == _level_up.Phase.CONFIRM:
		_draw_window(viewport_size, GROWTH_CONFIRM_WINDOW)
		_draw_window_text(viewport_size, GROWTH_CONFIRM_WINDOW, "APPLY %s?\n%s   %s" % [
			_level_up.CHOICE_NAMES[_level_up.cursor], "> YES" if _level_up.confirm_yes else "  YES",
			"  NO" if _level_up.confirm_yes else "> NO"], pixel_scale)

func _draw_window(viewport_size: Vector2, record: Rect2i) -> void:
	NativeWindow.draw(self, _font, viewport_size, record)

func _draw_window_text(viewport_size: Vector2, record: Rect2i, text: String,
		pixel_scale: Vector2) -> void:
	_font.draw_text(self, NativeWindow.content_origin(viewport_size, record), text,
		pixel_scale, Color.WHITE, 8)
