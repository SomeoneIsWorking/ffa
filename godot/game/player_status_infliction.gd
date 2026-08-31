class_name FfaPlayerStatusInfliction
extends RefCounted

const InputTracker = preload("res://godot/game/input_tracker.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")

# Window $20 stores inclusive width/height deltas 7x3, producing an 8x4-tile outer window.
# drawWindow takes setup + top + two middle + bottom calls; closing takes init + four restores.
const WINDOW_OPEN_TICKS := 5
const WINDOW_CLOSE_MAIN_TICKS := 4
const WINDOW_OUTER_ROWS := 4
const STATUS_SFX_ID := 0x06
const ORDINARY_STATUS_MUSIC_ID := 0x1E
const MOOGLE_STATUS_MUSIC_ID := 0x12
const STATUS_LABELS := ["Pois", "Dark", "Ston", "Moog"]

enum Phase { IDLE, OPENING, SCANNING, WAITING, CLOSING }

var phase: int = Phase.IDLE
var current_label := ""
var _pending_mask := 0
var _original_mask := 0
var _scan_bit := -1
var _ticks_remaining := 0
var _input_tracker: RefCounted = InputTracker.new()

func begin(status_mask: int, held_buttons: int = 0) -> Dictionary:
	if phase != Phase.IDLE:
		return _failure("status-infliction window is already active")
	if status_mask < 0 or status_mask > 0xFF or \
			(status_mask & (~PlayerStatus.CLEARABLE_MASK)) != 0:
		return _failure("status-infliction window requires only clearable status bits")
	if status_mask == 0:
		return {"ok": true, "started": false, "sfx_id": -1}
	_pending_mask = status_mask
	_original_mask = status_mask
	_scan_bit = 3
	_ticks_remaining = WINDOW_OPEN_TICKS
	current_label = ""
	phase = Phase.OPENING
	_input_tracker.reset(held_buttons)
	return {"ok": true, "started": true, "sfx_id": STATUS_SFX_ID}

func tick(held_buttons: int) -> Dictionary:
	if phase == Phase.IDLE:
		return {"ok": true, "blocks_gameplay": false, "completed": false}
	var input: RefCounted = _input_tracker.sample(held_buttons)
	match phase:
		Phase.OPENING:
			_ticks_remaining -= 1
			if _ticks_remaining == 0:
				phase = Phase.SCANNING
		Phase.SCANNING:
			_scan_next_status()
		Phase.WAITING:
			if int(input.newly_pressed_buttons) != 0:
				current_label = ""
				phase = Phase.SCANNING
		Phase.CLOSING:
			_ticks_remaining -= 1
			if _ticks_remaining == 0:
				return _complete()
	return {"ok": true, "blocks_gameplay": true, "completed": false,
		"phase": phase, "label": current_label}

func reset() -> void:
	phase = Phase.IDLE
	current_label = ""
	_pending_mask = 0
	_original_mask = 0
	_scan_bit = -1
	_ticks_remaining = 0
	_input_tracker.reset()

func is_active() -> bool:
	return phase != Phase.IDLE

func view() -> Dictionary:
	return {"active": is_active(), "phase": phase, "label": current_label,
		"waiting": phase == Phase.WAITING, "visible_rows": _visible_rows()}

func _scan_next_status() -> void:
	if _scan_bit < 0:
		phase = Phase.CLOSING
		_ticks_remaining = WINDOW_CLOSE_MAIN_TICKS
		return
	var status_bit := 1 << _scan_bit
	var label_index := _scan_bit
	_scan_bit -= 1
	if (_pending_mask & status_bit) != 0:
		current_label = STATUS_LABELS[label_index]
		phase = Phase.WAITING

func _visible_rows() -> int:
	match phase:
		Phase.IDLE:
			return 0
		Phase.OPENING:
			return maxi(0, WINDOW_OPEN_TICKS - _ticks_remaining - 1)
		Phase.CLOSING:
			return _ticks_remaining
		_:
			return WINDOW_OUTER_ROWS

func _complete() -> Dictionary:
	var completed_mask := _original_mask
	var music_id := MOOGLE_STATUS_MUSIC_ID if \
			(completed_mask & PlayerStatus.MOOGLE) != 0 else ORDINARY_STATUS_MUSIC_ID
	reset()
	return {"ok": true, "blocks_gameplay": true, "completed": true,
		"status_mask": completed_mask, "music_id": music_id}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
