class_name FfaNativeLevelUpOverlay
extends Control

const NativeFont = preload("res://godot/app/native_ffa_font.gd")
const NativeWindow = preload("res://godot/app/native_ffa_window.gd")
# bank02 windowData records used by the level-up path.
const GROWTH_CHOICES_WINDOW := Rect2i(0, 0, 19, 5)
const GROWTH_CONFIRM_WINDOW := Rect2i(0, 6, 9, 5)
const STATUS_STATS_WINDOW := Rect2i(9, 4, 10, 11)
const STATUS_GOLD_WINDOW := Rect2i(10, 15, 9, 2)
const STATUS_HP_MP_WINDOW := Rect2i(0, 4, 9, 13)
const STATUS_TOP_WINDOW := Rect2i(0, 0, 19, 5)
const STATUS_AP_DP_WINDOW := Rect2i(0, 11, 6, 9)
const FANFARE_MESSAGE_WINDOW := Rect2i(0, 10, 19, 7)
const WINDOW_RECORDS := {
	0x12: STATUS_STATS_WINDOW,
	0x13: STATUS_GOLD_WINDOW,
	0x14: STATUS_HP_MP_WINDOW,
	0x15: STATUS_TOP_WINDOW,
	0x17: GROWTH_CHOICES_WINDOW,
	0x18: GROWTH_CHOICES_WINDOW,
	0x19: GROWTH_CONFIRM_WINDOW,
}

var _level_up: RefCounted
var _stats: Dictionary = {}
var _font: RefCounted = NativeFont.new()
var _player_source_y := 0
var _combat_totals: Dictionary = {}

func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func set_font_data(font_data: Dictionary) -> String:
	return _font.configure(font_data)

static func source_window_rect(viewport_size: Vector2, tile_window: Rect2i) -> Rect2:
	return NativeWindow.source_rect(viewport_size, tile_window)

func present(level_up: RefCounted, stats: Dictionary, player_source_y: int,
		combat_totals: Dictionary = {}) -> void:
	_level_up = level_up
	_stats = stats.duplicate(true)
	_player_source_y = player_source_y
	_combat_totals = combat_totals.duplicate(true)
	visible = _level_up != null and _level_up.active
	queue_redraw()

func _draw() -> void:
	if _level_up == null or not _level_up.active:
		return
	var viewport_size := get_viewport_rect().size
	var pixel_scale := viewport_size / Vector2(160.0, 144.0)
	if _level_up.is_fanfare_presenting():
		var fanfare_window := NativeWindow.dialog_record_away_from_player(
			FANFARE_MESSAGE_WINDOW, _player_source_y)
		var window_view: Dictionary = _level_up.fanfare_window_view()
		var visible_rows := int(window_view.visible_row_count)
		_draw_window_rows(viewport_size, fanfare_window, visible_rows,
			int(window_view.first_visible_row))
		if _level_up.phase != _level_up.Phase.FANFARE_OPENING:
			_draw_fanfare_text(viewport_size, fanfare_window, pixel_scale,
				int(window_view.first_visible_row), visible_rows,
				int(window_view.visible_content_item_count))
		return
	draw_rect(Rect2(Vector2.ZERO, viewport_size), Color(0.025, 0.04, 0.08, 0.97), true)
	var sequence: Dictionary = _level_up.fullscreen_window_view()
	for layer in sequence.layers:
		_draw_sequence_layer(viewport_size, pixel_scale, layer)

func _draw_sequence_layer(viewport_size: Vector2, pixel_scale: Vector2,
		layer: Dictionary) -> void:
	var dialog := int(layer.dialog)
	var visible_content_items := int(layer.get("visible_content_item_count", 0))
	if dialog == 0x1A:
		_draw_content_lines(viewport_size, STATUS_AP_DP_WINDOW, PackedStringArray([
			"AP %d" % int(_combat_totals.get("attack_power", 0)),
			"DP %d" % int(_combat_totals.get("total_dp", 0))]), visible_content_items,
			pixel_scale, 0, 0)
		return
	if not WINDOW_RECORDS.has(dialog):
		return
	var record: Rect2i = WINDOW_RECORDS[dialog]
	var visible_rows := int(layer.visible_row_count)
	var first_visible_row := int(layer.first_visible_row)
	_draw_window_rows(viewport_size, record, visible_rows, first_visible_row)
	var outer_rows := int(layer.outer_rows)
	match dialog:
		0x12:
			_draw_status_stats(viewport_size, pixel_scale, visible_content_items,
				first_visible_row, visible_rows)
		0x13:
			var progression: Dictionary = _level_up.progression_view()
			_draw_content_lines(viewport_size, record,
				PackedStringArray(["GP %d" % int(progression.money)]), visible_content_items,
				pixel_scale, first_visible_row, visible_rows)
		0x14:
			_draw_status_vitals(viewport_size, pixel_scale, visible_content_items,
				first_visible_row, visible_rows)
		0x15:
			if visible_content_items > 0 and first_visible_row == 0 and visible_rows == outer_rows:
				var progression: Dictionary = _level_up.progression_view()
				_draw_window_text(viewport_size, record, "LEVEL %d\nEXP %d/%d" % [
					int(progression.level), int(progression.experience),
					int(progression.next_experience)], pixel_scale)
		0x17:
			_draw_content_lines(viewport_size, record,
				PackedStringArray([" LEVEL UP! SELECT", " YOUR GROWTH TYPE."]),
				visible_content_items, pixel_scale, first_visible_row, visible_rows)
		0x18:
			_draw_growth_choices(viewport_size, pixel_scale, visible_content_items)
		0x19:
			_draw_content_lines(viewport_size, record, PackedStringArray([
				"> YES" if _level_up.confirm_yes else "  YES",
				"  NO" if _level_up.confirm_yes else "> NO"]), visible_content_items,
				pixel_scale, first_visible_row, visible_rows)

func _draw_growth_choices(viewport_size: Vector2, pixel_scale: Vector2,
		visible_content_items: int) -> void:
	var choice_window := source_window_rect(viewport_size, GROWTH_CHOICES_WINDOW)
	for index in mini(visible_content_items, _level_up.CHOICE_NAMES.size()):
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

func _draw_status_stats(viewport_size: Vector2, pixel_scale: Vector2,
		visible_content_items: int, first_visible_row: int, visible_rows: int) -> void:
	var values: Dictionary = _status_values()
	_draw_content_lines(viewport_size, STATUS_STATS_WINDOW, PackedStringArray([
		"STMN %d" % int(values.stamina), "POWR %d" % int(values.power),
		"WISD %d" % int(values.wisdom), "WILL %d" % int(values.will)]),
		visible_content_items, pixel_scale, first_visible_row, visible_rows)

func _draw_status_vitals(viewport_size: Vector2, pixel_scale: Vector2,
		visible_content_items: int, first_visible_row: int, visible_rows: int) -> void:
	var values: Dictionary = _status_values()
	var max_hp: int = mini(floori(float(int(values.stamina) * int(values.stamina)) / 10.0) + 19, 999)
	var max_mana: int = mini(floori(float(int(values.wisdom) * 94) / 100.0) + 5, 99)
	_draw_content_lines(viewport_size, STATUS_HP_MP_WINDOW, PackedStringArray([
		"HP %d" % max_hp, "  /%d" % max_hp, "", "MP %d" % max_mana,
		"  /%d" % max_mana]), visible_content_items, pixel_scale,
		first_visible_row, visible_rows)

func _status_values() -> Dictionary:
	if _level_up.phase >= _level_up.Phase.SELECT_GROWTH and \
			_level_up.phase <= _level_up.Phase.CONFIRM_CLOSING:
		var preview: Dictionary = _level_up.preview(_stats)
		if not preview.is_empty():
			return preview.stats
	return _level_up.display_stats(_stats)

func _draw_window(viewport_size: Vector2, record: Rect2i) -> void:
	NativeWindow.draw(self, _font, viewport_size, record)

func _draw_window_rows(viewport_size: Vector2, record: Rect2i, visible_rows: int,
		first_visible_row: int) -> void:
	NativeWindow.draw(self, _font, viewport_size, record, visible_rows, first_visible_row)

func _draw_fanfare_text(viewport_size: Vector2, record: Rect2i, pixel_scale: Vector2,
		first_visible_row: int, visible_rows: int, visible_content_items: int) -> void:
	var lines := PackedStringArray(["   LEVEL UP!", "HP/MP RECOVERED!"])
	_draw_content_lines(viewport_size, record, lines, mini(visible_content_items, lines.size()),
		pixel_scale, first_visible_row, visible_rows)

func _draw_content_lines(viewport_size: Vector2, record: Rect2i, lines: PackedStringArray,
		visible_content_items: int, pixel_scale: Vector2, first_visible_row: int,
		visible_rows: int) -> void:
	var available_lines := mini(visible_content_items, lines.size())
	if available_lines <= 0:
		return
	var outer_rows := NativeWindow.outer_tile_rect(record).size.y
	var visible_lines: Dictionary = NativeWindow.visible_text_line_indices(
		available_lines, outer_rows, first_visible_row,
		outer_rows if visible_rows == 0 else visible_rows)
	if not visible_lines.ok:
		return
	var origin := NativeWindow.content_origin(viewport_size, record)
	for line_index in visible_lines.indices:
		_font.draw_text(self, origin + Vector2(0.0, pixel_scale.y * 16.0 * line_index),
			lines[line_index], pixel_scale, Color.WHITE)

func _draw_window_text(viewport_size: Vector2, record: Rect2i, text: String,
		pixel_scale: Vector2) -> void:
	_font.draw_text(self, NativeWindow.content_origin(viewport_size, record), text,
		pixel_scale, Color.WHITE, 8)
