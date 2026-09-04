class_name FfaLevelUpState
extends RefCounted

const InputFrame = preload("res://godot/game/input_frame.gd")
const InputTracker = preload("res://godot/game/input_tracker.gd")
const WindowTransition = preload("res://godot/game/ffa_window_transition.gd")

## FFA's modal level-up transition from threshold detection through confirmed growth.
##
## The source game increments the level before showing the four growth rows. A confirmed row
## caps each stat at 99, recomputes HP/MP from Stamina/Wisdom, and fills both gauges. If one XP
## award crosses multiple thresholds, the next modal starts only after this one completes.

const CHOICE_NAMES := ["Power", "Wisdom", "Stamina", "Will"]
const STAT_NAMES := ["stamina", "power", "wisdom", "will"]
const MAX_LEVEL: int = 99
const MAX_STAT: int = 99
const MAX_HP: int = 999
const MAX_MANA: int = 99
const FANFARE_DELAY_TICKS: int = 0x96
# Dialog `$21` has inclusive height delta seven: setup plus eight row draws/restores.
const FANFARE_OUTER_ROWS: int = 8
const FANFARE_OPEN_TICKS: int = FANFARE_OUTER_ROWS + 1
const FANFARE_SEQUENCE_TICKS: int = FANFARE_OPEN_TICKS + FANFARE_DELAY_TICKS + FANFARE_OUTER_ROWS

enum Phase {
	IDLE,
	FANFARE_OPENING,
	FANFARE,
	FANFARE_CLOSING,
	SELECT_GROWTH,
	CONFIRM,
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
		if not _progression.set_level(_progression.level + 1):
			return _failure(_progression.validation_error)
		active = true
		phase = Phase.FANFARE_OPENING
		fanfare_remaining_ticks = 0
		cursor = 0
		confirm_yes = true
		_fanfare_window.reset()
		var opening: Dictionary = _fanfare_window.begin_open()
		if not opening.ok:
			return _failure(String(opening.error))
		_input_tracker.reset(held_buttons)
		return {"ok": true, "blocks_gameplay": true, "changed": true, "started": true,
			"level": _progression.level, "stats_changed": bool(buff_clear.cleared)}

	if phase == Phase.FANFARE_OPENING:
		var opening_tick: Dictionary = _fanfare_window.tick()
		if not opening_tick.ok:
			return _failure(String(opening_tick.error))
		if bool(opening_tick.opened):
			phase = Phase.FANFARE
			fanfare_remaining_ticks = FANFARE_DELAY_TICKS
		return _blocked(bool(opening_tick.changed))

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
			phase = Phase.SELECT_GROWTH
			_input_tracker.reset(held_buttons)
		return _blocked(bool(closing_tick.changed))

	var frame: RefCounted = _input_tracker.sample(held_buttons)
	if phase == Phase.SELECT_GROWTH:
		if (frame.newly_pressed_buttons & InputFrame.UP) != 0:
			cursor = posmod(cursor - 1, CHOICE_NAMES.size())
			return _blocked(true)
		if (frame.newly_pressed_buttons & InputFrame.DOWN) != 0:
			cursor = posmod(cursor + 1, CHOICE_NAMES.size())
			return _blocked(true)
		if (frame.newly_pressed_buttons & InputFrame.A) != 0:
			phase = Phase.CONFIRM
			confirm_yes = true
			return _blocked(true)
		return _blocked(false)

	if phase == Phase.CONFIRM:
		if (frame.newly_pressed_buttons & (InputFrame.UP | InputFrame.DOWN)) != 0:
			confirm_yes = not confirm_yes
			return _blocked(true)
		if (frame.newly_pressed_buttons & InputFrame.B) != 0:
			phase = Phase.SELECT_GROWTH
			return _blocked(true)
		if (frame.newly_pressed_buttons & InputFrame.A) != 0:
			if not confirm_yes:
				phase = Phase.SELECT_GROWTH
				return _blocked(true)
			return _commit(stats, vitals, mana)
		return _blocked(false)
	return _failure("level-up state entered an unknown phase")

func preview(stats: Dictionary) -> Dictionary:
	if not active or not _valid_stats(stats):
		return {}
	var preview_stats := _grown_stats(stats, cursor)
	return {
		"name": CHOICE_NAMES[cursor],
		"stats": preview_stats,
		"max_hp": _max_hp(int(preview_stats.stamina)),
		"max_mana": _max_mana(int(preview_stats.wisdom)),
	}

func next_experience() -> int:
	return _thresholds[_progression.level]

func current_level() -> int:
	return int(_progression.level)

func is_fanfare_presenting() -> bool:
	return phase == Phase.FANFARE_OPENING or phase == Phase.FANFARE or \
		phase == Phase.FANFARE_CLOSING

func fanfare_window_view() -> Dictionary:
	return _fanfare_window.view()

func reset() -> void:
	active = false
	phase = Phase.IDLE
	cursor = 0
	confirm_yes = true
	fanfare_remaining_ticks = 0
	_fanfare_window.reset()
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

func _commit(stats: Dictionary, vitals: RefCounted, mana: RefCounted) -> Dictionary:
	if not _valid_stats(stats) or vitals == null or mana == null:
		return _failure("level-up commit requires valid stats, vitals, and mana owners")
	var grown := _grown_stats(stats, cursor)
	var new_max_hp := _max_hp(int(grown.stamina))
	var new_max_mana := _max_mana(int(grown.wisdom))
	if not vitals.fill_to_max(new_max_hp):
		return _failure("level-up HP recomputation was rejected")
	if not mana.fill_to_max(new_max_mana):
		return _failure("level-up MP recomputation was rejected")
	var selected_name: String = String(CHOICE_NAMES[cursor])
	active = false
	phase = Phase.IDLE
	return {"ok": true, "blocks_gameplay": true, "changed": true, "completed": true,
		"choice": cursor, "choice_name": selected_name, "level": _progression.level,
		"stats": grown, "max_hp": new_max_hp, "max_mana": new_max_mana,
		"next_experience": next_experience()}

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
