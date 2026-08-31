class_name FfaNativeLevelUpOverlay
extends Control

const SCREEN_TILES := Vector2i(20, 18)
# bank02 windowData: `$18`, `$19`, `$12`, `$14`, and `$21` respectively.
const GROWTH_CHOICES_WINDOW := Rect2i(0, 0, 19, 5)
const GROWTH_CONFIRM_WINDOW := Rect2i(0, 6, 9, 5)
const STATUS_STATS_WINDOW := Rect2i(9, 4, 10, 11)
const STATUS_HP_MP_WINDOW := Rect2i(0, 4, 9, 13)
const FANFARE_MESSAGE_WINDOW := Rect2i(0, 10, 19, 7)

var _level_up: RefCounted
var _stats: Dictionary = {}

static func source_window_rect(viewport_size: Vector2, tile_window: Rect2i) -> Rect2:
	var tile_size := viewport_size / Vector2(SCREEN_TILES)
	return Rect2(Vector2(tile_window.position) * tile_size, Vector2(tile_window.size) * tile_size)

func present(level_up: RefCounted, stats: Dictionary) -> void:
	_level_up = level_up
	_stats = stats.duplicate(true)
	visible = _level_up != null and _level_up.active
	queue_redraw()

func _draw() -> void:
	if _level_up == null or not _level_up.active:
		return
	var viewport_size := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, viewport_size), Color(0.025, 0.04, 0.08, 0.97), true)
	var font := ThemeDB.fallback_font
	var fanfare: bool = _level_up.phase == _level_up.Phase.FANFARE
	if fanfare:
		_draw_window(source_window_rect(viewport_size, FANFARE_MESSAGE_WINDOW))
		_draw_window_text(font, source_window_rect(viewport_size, FANFARE_MESSAGE_WINDOW),
			"   LEVEL UP!\nHP/MP RECOVERED!", 15)
		return
	var choice_window := source_window_rect(viewport_size, GROWTH_CHOICES_WINDOW)
	var stats_window := source_window_rect(viewport_size, STATUS_STATS_WINDOW)
	var hp_mp_window := source_window_rect(viewport_size, STATUS_HP_MP_WINDOW)
	_draw_window(choice_window)
	_draw_window(stats_window)
	_draw_window(hp_mp_window)
	_draw_window_text(font, choice_window, " LEVEL UP! SELECT\n YOUR GROWTH TYPE.", 13)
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
		draw_string(font, option_origin, ("> " if selected else "  ") + _level_up.CHOICE_NAMES[index],
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, Color(0.94, 0.96, 0.82))
	var preview: Dictionary = _level_up.preview(_stats)
	if not preview.is_empty():
		var values: Dictionary = preview.stats
		_draw_window_text(font, stats_window, "STMN %d\nPOWR %d\nWISD %d\nWILL %d" % [
			int(values.stamina), int(values.power), int(values.wisdom), int(values.will)], 13)
		_draw_window_text(font, hp_mp_window, "HP %d/%d\nMP %d/%d" % [
			preview.max_hp, preview.max_hp, preview.max_mana, preview.max_mana], 13)
	if _level_up.phase == _level_up.Phase.CONFIRM:
		var confirm_window := source_window_rect(viewport_size, GROWTH_CONFIRM_WINDOW)
		_draw_window(confirm_window)
		_draw_window_text(font, confirm_window, "APPLY %s?\n%s   %s" % [
			_level_up.CHOICE_NAMES[_level_up.cursor], "> YES" if _level_up.confirm_yes else "  YES",
			"  NO" if _level_up.confirm_yes else "> NO"], 13)

func _draw_window(window: Rect2) -> void:
	draw_rect(window, Color(0.025, 0.04, 0.08, 0.97), true)
	draw_rect(window, Color(0.76, 0.72, 0.36, 0.98), false, 2.0)

func _draw_window_text(font: Font, window: Rect2, text: String, font_size: int) -> void:
	draw_multiline_string(font, window.position + window.size * Vector2(0.08, 0.31), text,
		HORIZONTAL_ALIGNMENT_LEFT, window.size.x * 0.84, font_size, float(font_size) * 1.2,
		Color(1.0, 0.95, 0.72))
