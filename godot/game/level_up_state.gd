class_name FfaLevelUpState
extends RefCounted

const InputFrame = preload("res://godot/game/input_frame.gd")
const InputTracker = preload("res://godot/game/input_tracker.gd")
const LevelUpWindowSequence = preload("res://godot/game/level_up_window_sequence.gd")
const WindowContentTransition = preload("res://godot/game/ffa_window_content_transition.gd")
const WindowTransition = preload("res://godot/game/ffa_window_transition.gd")

## FFA's modal level-up transition from threshold detection through confirmed growth.
##
## The source game increments the level only after the first fullscreen status input, then shows
## the growth explanation and four choices. A confirmed row caps each stat at 99, recomputes HP/MP
## from Stamina/Wisdom, fills both gauges, redraws the status panes, and waits for dismissal. If one
## XP award crosses multiple thresholds, the next modal starts only after this one completes.

const CHOICE_NAMES := ["Power", "Wisdom", "Stamina", "Will"]
const STAT_NAMES := ["stamina", "power", "wisdom", "will"]
const MAX_LEVEL: int = 99
const MAX_STAT: int = 99
const MAX_HP: int = 999
const MAX_MANA: int = 99
const FANFARE_DELAY_TICKS: int = 0x96
const FANFARE_MUSIC_REQUEST: int = 0x1c
# Dialog `$21` has inclusive height delta seven: setup plus eight row draws/restores.
const FANFARE_OUTER_ROWS: int = 8
const FANFARE_CONTENT_ITEMS: int = 3
const FANFARE_OPEN_TICKS: int = FANFARE_OUTER_ROWS + 1
const FANFARE_REMAINING_CONTENT_TICKS: int = FANFARE_CONTENT_ITEMS - 1
const FANFARE_SEQUENCE_TICKS: int = FANFARE_OPEN_TICKS + FANFARE_REMAINING_CONTENT_TICKS + \
	FANFARE_DELAY_TICKS + FANFARE_OUTER_ROWS

enum Phase {
	IDLE,
	FANFARE_OPENING,
	FANFARE_CONTENT,
	FANFARE,
	FANFARE_CLOSING,
	PRE_LEVEL_STATUS_OPENING,
	PRE_LEVEL_STATUS,
	GROWTH_MESSAGE_OPENING,
	GROWTH_MESSAGE,
	GROWTH_SELECTION_OPENING,
	SELECT_GROWTH,
	GROWTH_PREVIEW_REFRESH,
	CONFIRM_OPENING,
	CONFIRM,
	CONFIRM_CLOSING,
	POST_LEVEL_STATUS_OPENING,
	POST_LEVEL_STATUS,
}

var active: bool = false
var phase: int = Phase.IDLE
var cursor: int = 0
var confirm_yes: bool = true
var fanfare_remaining_ticks: int = 0
var validation_error: String = ""

var _progression: RefCounted
var _thresholds: Array[int] = []
var _choices: Array[Array] = []
var _input_tracker: RefCounted = InputTracker.new()
var _fanfare_window: RefCounted = WindowTransition.new(FANFARE_OUTER_ROWS)
var _fanfare_content: RefCounted = WindowContentTransition.new(FANFARE_CONTENT_ITEMS)
var _window_sequence: RefCounted = LevelUpWindowSequence.new()
var _committed_stats: Dictionary = {}
var _displayed_preview_choice := -1
var _pending_preview_choice := -1

static func create(progression: RefCounted, decoded_tables: Dictionary) -> Dictionary:
	var state := FfaLevelUpState.new()
	var error := state._initialize(progression, decoded_tables)
	if not error.is_empty():
		return {"ok": false, "error": error}
	return {"ok": true, "state": state}

func handle_input(held_buttons: int, main_game_state: int, stats: Dictionary,
		vitals: RefCounted, mana: RefCounted, stat_buff: RefCounted = null,
		refresh_totals: Callable = Callable()) -> Dictionary:
	if main_game_state < 0 or main_game_state > 0xFF:
		return _failure("level-up main game state must be an unsigned byte")
	if not _valid_stats(stats) or vitals == null or mana == null:
		return _failure("level-up transition requires valid stats, vitals, and mana owners")
	if not active:
		if main_game_state != 0 or _progression.level >= MAX_LEVEL or \
				_progression.experience < _thresholds[_progression.level]:
			return {"ok": true, "blocks_gameplay": false, "changed": false}
		var buff_clear := {"ok": true, "cleared": false}
		if stat_buff != null:
			buff_clear = stat_buff.clear(stats)
			if not buff_clear.ok:
				return _failure(String(buff_clear.error))
			if bool(buff_clear.cleared):
				if not refresh_totals.is_valid():
					return _failure("clearing a level-up stat buff requires combat-total refresh")
				var refreshed: Variant = refresh_totals.call()
				if not refreshed is Dictionary or not bool(refreshed.get("ok", false)):
					return _failure("level-up stat-buff combat-total refresh failed")
		active = true
		phase = Phase.FANFARE_OPENING
		fanfare_remaining_ticks = 0
		cursor = 0
		confirm_yes = true
		_fanfare_window.reset()
		_fanfare_content.reset()
		var opening: Dictionary = _fanfare_window.begin_open()
		if not opening.ok:
			return _failure(String(opening.error))
		_input_tracker.reset(held_buttons)
		_window_sequence.reset()
		_committed_stats = {}
		_displayed_preview_choice = -1
		_pending_preview_choice = -1
		return {"ok": true, "blocks_gameplay": true, "changed": true, "started": true,
			"level": _progression.level, "stats_changed": bool(buff_clear.cleared),
			"temporary_music_request": FANFARE_MUSIC_REQUEST}

	if phase == Phase.FANFARE_OPENING:
		var opening_tick: Dictionary = _fanfare_window.tick()
		if not opening_tick.ok:
			return _failure(String(opening_tick.error))
		if bool(opening_tick.opened):
			var content_begin: Dictionary = _fanfare_content.begin()
			if not content_begin.ok:
				return _failure(String(content_begin.error))
			var first_content: Dictionary = _fanfare_content.tick()
			if not first_content.ok:
				return _failure(String(first_content.error))
			phase = Phase.FANFARE_CONTENT
		return _blocked(bool(opening_tick.changed))

	if phase == Phase.FANFARE_CONTENT:
		var content_tick: Dictionary = _fanfare_content.tick()
		if not content_tick.ok:
			return _failure(String(content_tick.error))
		if bool(content_tick.completed):
			phase = Phase.FANFARE
			fanfare_remaining_ticks = FANFARE_DELAY_TICKS
		return _blocked(bool(content_tick.changed))

	if phase == Phase.FANFARE:
		fanfare_remaining_ticks -= 1
		if fanfare_remaining_ticks > 0:
			return _blocked(false)
		phase = Phase.FANFARE_CLOSING
		var begun: Dictionary = _fanfare_window.begin_close()
		if not begun.ok:
			return _failure(String(begun.error))
		# openLevelUpStatusScreen calls windowCloseAndRestoreHidden on the same source tick.
		var setup_tick: Dictionary = _fanfare_window.tick()
		if not setup_tick.ok:
			return _failure(String(setup_tick.error))
		return _blocked(true)

	if phase == Phase.FANFARE_CLOSING:
		var closing_tick: Dictionary = _fanfare_window.tick()
		if not closing_tick.ok:
			return _failure(String(closing_tick.error))
		if bool(closing_tick.closed):
			var status_opening: Dictionary = _window_sequence.begin_status_chain()
			if not status_opening.ok:
				return _failure(String(status_opening.error))
			phase = Phase.PRE_LEVEL_STATUS_OPENING
			_input_tracker.reset(held_buttons)
			var result := _blocked(bool(closing_tick.changed))
			result["restore_music"] = true
			return result
		return _blocked(bool(closing_tick.changed))

	if phase == Phase.PRE_LEVEL_STATUS_OPENING or phase == Phase.GROWTH_MESSAGE_OPENING or \
			phase == Phase.GROWTH_SELECTION_OPENING or phase == Phase.GROWTH_PREVIEW_REFRESH or \
			phase == Phase.CONFIRM_OPENING or \
			phase == Phase.CONFIRM_CLOSING or phase == Phase.POST_LEVEL_STATUS_OPENING:
		return _tick_fullscreen_transition(held_buttons)

	var frame: RefCounted = _input_tracker.sample(held_buttons)
	if phase == Phase.PRE_LEVEL_STATUS:
		if (frame.newly_pressed_buttons & InputFrame.A) == 0:
			return _blocked(false)
		if not _progression.set_level(_progression.level + 1):
			return _failure(_progression.validation_error)
		var message_opening: Dictionary = _window_sequence.begin_growth_message()
		if not message_opening.ok:
			return _failure(String(message_opening.error))
		phase = Phase.GROWTH_MESSAGE_OPENING
		return _blocked(true)

	if phase == Phase.GROWTH_MESSAGE:
		if frame.newly_pressed_buttons == 0:
			return _blocked(false)
		var selection_opening: Dictionary = _window_sequence.begin_growth_selection()
		if not selection_opening.ok:
			return _failure(String(selection_opening.error))
		phase = Phase.GROWTH_SELECTION_OPENING
		return _blocked(true)

	if phase == Phase.SELECT_GROWTH:
		if (frame.newly_pressed_buttons & InputFrame.UP) != 0:
			cursor = posmod(cursor - 1, CHOICE_NAMES.size())
			return _blocked(true)
		if (frame.newly_pressed_buttons & InputFrame.DOWN) != 0:
			cursor = posmod(cursor + 1, CHOICE_NAMES.size())
			return _blocked(true)
		if (frame.newly_pressed_buttons & InputFrame.A) != 0:
			_pending_preview_choice = cursor
			var refresh: Dictionary = _window_sequence.begin_growth_preview_refresh()
			if not refresh.ok:
				return _failure(String(refresh.error))
			phase = Phase.GROWTH_PREVIEW_REFRESH
			confirm_yes = true
			return _blocked(true)
		return _blocked(false)

	if phase == Phase.CONFIRM:
		if (frame.newly_pressed_buttons & (InputFrame.UP | InputFrame.DOWN)) != 0:
			confirm_yes = not confirm_yes
			return _blocked(true)
		if (frame.newly_pressed_buttons & InputFrame.B) != 0:
			return _begin_confirmation_close()
		if (frame.newly_pressed_buttons & InputFrame.A) != 0:
			if not confirm_yes:
				return _begin_confirmation_close()
			var applied: Dictionary = _apply_growth(stats, vitals, mana)
			if not applied.ok:
				return applied
			var status_redraw: Dictionary = _window_sequence.begin_status_chain(true)
			if not status_redraw.ok:
				return _failure(String(status_redraw.error))
			phase = Phase.POST_LEVEL_STATUS_OPENING
			return applied
		return _blocked(false)

	if phase == Phase.POST_LEVEL_STATUS:
		if (frame.newly_pressed_buttons & InputFrame.A) != 0:
			return _complete()
		return _blocked(false)
	return _failure("level-up state entered an unknown phase")

func preview(stats: Dictionary) -> Dictionary:
	if not active or not _valid_stats(stats):
		return {}
	var choice := _pending_preview_choice if _pending_preview_choice >= 0 else cursor
	var preview_stats := _grown_stats(stats, choice)
	return {
		"name": CHOICE_NAMES[choice],
		"stats": preview_stats,
		"max_hp": _max_hp(int(preview_stats.stamina)),
		"max_mana": _max_mana(int(preview_stats.wisdom)),
	}

func display_stats(stats: Dictionary) -> Dictionary:
	return _committed_stats.duplicate(true) if not _committed_stats.is_empty() else stats.duplicate(true)

func display_preview_stats(stats: Dictionary) -> Dictionary:
	if not _committed_stats.is_empty():
		return _committed_stats.duplicate(true)
	if _displayed_preview_choice >= 0:
		return _grown_stats(stats, _displayed_preview_choice)
	return stats.duplicate(true)

func progression_view() -> Dictionary:
	return {"level": int(_progression.level), "experience": int(_progression.experience),
		"next_experience": next_experience(), "money": int(_progression.money)}

func next_experience() -> int:
	return _thresholds[_progression.level]

func current_level() -> int:
	return int(_progression.level)

func is_fanfare_presenting() -> bool:
	return phase == Phase.FANFARE_OPENING or phase == Phase.FANFARE_CONTENT or phase == Phase.FANFARE or \
		phase == Phase.FANFARE_CLOSING

func fanfare_window_view() -> Dictionary:
	var window_view: Dictionary = _fanfare_window.view()
	window_view.visible_content_item_count = int(_fanfare_content.visible_item_count)
	window_view.content_item_count = FANFARE_CONTENT_ITEMS
	return window_view

func fullscreen_window_view() -> Dictionary:
	return _window_sequence.view()

func reset() -> void:
	active = false
	phase = Phase.IDLE
	cursor = 0
	confirm_yes = true
	fanfare_remaining_ticks = 0
	_fanfare_window.reset()
	_fanfare_content.reset()
	_window_sequence.reset()
	_committed_stats = {}
	_displayed_preview_choice = -1
	_pending_preview_choice = -1
	_input_tracker.reset()

func _initialize(progression: RefCounted, decoded_tables: Dictionary) -> String:
	if progression == null:
		return "level-up state requires a progression owner"
	if not bool(decoded_tables.get("ok", false)) or not decoded_tables.has_all(["thresholds", "choices"]):
		return "level-up state requires decoded FFA progression tables"
	var raw_thresholds: Array = decoded_tables.thresholds
	var raw_choices: Array = decoded_tables.choices
	if raw_thresholds.size() != 101 or raw_choices.size() != CHOICE_NAMES.size():
		return "decoded FFA progression table dimensions are invalid"
	for value in raw_thresholds:
		_thresholds.append(int(value))
	if _thresholds[0] != 0:
		return "decoded FFA progression thresholds must begin at zero"
	for index in range(1, _thresholds.size()):
		if _thresholds[index] <= _thresholds[index - 1]:
			return "decoded FFA progression thresholds must be strictly increasing"
	for raw_row in raw_choices:
		if not raw_row is Array or raw_row.size() != STAT_NAMES.size():
			return "decoded FFA growth row dimensions are invalid"
		var row: Array[int] = []
		for value in raw_row:
			var delta := int(value)
			if delta < 0 or delta > 2:
				return "decoded FFA growth deltas must be in the range 0..2"
			row.append(delta)
		if row.reduce(func(sum: int, delta: int) -> int: return sum + delta, 0) != 4:
			return "decoded FFA growth rows must add four stat points"
		_choices.append(row)
	_progression = progression
	return ""

func _apply_growth(stats: Dictionary, vitals: RefCounted, mana: RefCounted) -> Dictionary:
	if not _valid_stats(stats) or vitals == null or mana == null:
		return _failure("level-up commit requires valid stats, vitals, and mana owners")
	if _pending_preview_choice < 0:
		return _failure("level-up commit requires a confirmed growth preview")
	var grown := _grown_stats(stats, _pending_preview_choice)
	var new_max_hp := _max_hp(int(grown.stamina))
	var new_max_mana := _max_mana(int(grown.wisdom))
	if not vitals.fill_to_max(new_max_hp):
		return _failure("level-up HP recomputation was rejected")
	if not mana.fill_to_max(new_max_mana):
		return _failure("level-up MP recomputation was rejected")
	_committed_stats = grown
	return {"ok": true, "blocks_gameplay": true, "changed": true, "stats_applied": true,
		"stats": grown, "max_hp": new_max_hp, "max_mana": new_max_mana}

func _complete() -> Dictionary:
	var completed_stats := _committed_stats.duplicate(true)
	var selected_choice := _pending_preview_choice
	var selected_name: String = String(CHOICE_NAMES[selected_choice])
	var new_max_hp := _max_hp(int(completed_stats.stamina))
	var new_max_mana := _max_mana(int(completed_stats.wisdom))
	active = false
	phase = Phase.IDLE
	_window_sequence.reset()
	_committed_stats = {}
	return {"ok": true, "blocks_gameplay": true, "changed": true, "completed": true,
		"choice": selected_choice, "choice_name": selected_name, "level": _progression.level,
		"stats": completed_stats, "max_hp": new_max_hp, "max_mana": new_max_mana,
		"next_experience": next_experience()}

func _begin_confirmation_close() -> Dictionary:
	var closing: Dictionary = _window_sequence.begin_confirmation_close()
	if not closing.ok:
		return _failure(String(closing.error))
	phase = Phase.CONFIRM_CLOSING
	return _blocked(true)

func _tick_fullscreen_transition(held_buttons: int) -> Dictionary:
	var transition: Dictionary = _window_sequence.tick()
	if not transition.ok:
		return _failure(String(transition.error))
	if not bool(transition.completed):
		return _blocked(bool(transition.changed))
	match phase:
		Phase.PRE_LEVEL_STATUS_OPENING:
			phase = Phase.PRE_LEVEL_STATUS
		Phase.GROWTH_MESSAGE_OPENING:
			phase = Phase.GROWTH_MESSAGE
		Phase.GROWTH_SELECTION_OPENING, Phase.CONFIRM_CLOSING:
			phase = Phase.SELECT_GROWTH
		Phase.GROWTH_PREVIEW_REFRESH:
			_displayed_preview_choice = _pending_preview_choice
			var confirmation: Dictionary = _window_sequence.begin_confirmation()
			if not confirmation.ok:
				return _failure(String(confirmation.error))
			phase = Phase.CONFIRM_OPENING
		Phase.CONFIRM_OPENING:
			phase = Phase.CONFIRM
		Phase.POST_LEVEL_STATUS_OPENING:
			phase = Phase.POST_LEVEL_STATUS
		_:
			return _failure("level-up transition completed from an invalid phase")
	_input_tracker.reset(held_buttons)
	return _blocked(bool(transition.changed))

func _grown_stats(stats: Dictionary, choice_index: int) -> Dictionary:
	var grown := stats.duplicate(true)
	for stat_index in STAT_NAMES.size():
		var key: String = STAT_NAMES[stat_index]
		grown[key] = mini(int(stats[key]) + int(_choices[choice_index][stat_index]), MAX_STAT)
	return grown

func _valid_stats(stats: Dictionary) -> bool:
	if not stats.has_all(STAT_NAMES):
		return false
	for key in STAT_NAMES:
		var value := int(stats[key])
		if value < 0 or value > MAX_STAT:
			return false
	return true

func _blocked(changed: bool) -> Dictionary:
	return {"ok": true, "blocks_gameplay": true, "changed": changed}

func _failure(message: String) -> Dictionary:
	validation_error = message
	return {"ok": false, "blocks_gameplay": active, "changed": false, "error": message}

static func _max_hp(stamina: int) -> int:
	return mini(floori(float(stamina * stamina) / 10.0) + 19, MAX_HP)

static func _max_mana(wisdom: int) -> int:
	return mini(floori(float(wisdom * 94) / 100.0) + 5, MAX_MANA)
