class_name FfaNativeStatusInflictionController
extends RefCounted

const StatusInfliction = preload("res://godot/game/player_status_infliction.gd")
const StatusInflictionOverlay = preload("res://godot/app/native_status_infliction_overlay.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const PlayerStatusRuntime = preload("res://godot/game/player_status_runtime.gd")

var validation_error := ""
var last_sfx_request := -1
var last_music_request := -1
var last_application: Dictionary = {}
var _status: RefCounted
var _refresh_totals: Callable
var _overlay: StatusInflictionOverlay
var _audio: FfaNativeAudio
var _infliction: RefCounted = StatusInfliction.new()

func _init(status: RefCounted, refresh_totals: Callable, overlay: StatusInflictionOverlay,
		audio: FfaNativeAudio) -> void:
	_status = status
	_refresh_totals = refresh_totals
	_overlay = overlay
	_audio = audio
	if _status == null or not _refresh_totals.is_valid() or _overlay == null or _audio == null:
		validation_error = "status-infliction controller requires status, refresh, overlay, and audio owners"

func queue(status_mask: int, held_buttons: int = 0) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	var result: Dictionary = _infliction.begin(status_mask, held_buttons)
	if result.ok and bool(result.started):
		var playback: Dictionary = _audio.request_sfx(int(result.sfx_id))
		if not playback.ok:
			_infliction.reset()
			_overlay.present(_infliction)
			return playback
		last_sfx_request = int(result.sfx_id)
		_overlay.present(_infliction)
	return result

func queue_after_hit(random_state: RefCounted, status_mask: int, damage: int,
		held_buttons: int) -> Dictionary:
	var result := PlayerStatusRuntime.roll_after_hit(random_state, status_mask, damage)
	if result.ok and int(result.inflicted) != 0:
		var queued: Dictionary = queue(int(result.inflicted), held_buttons)
		if not queued.ok:
			return queued
		result["deferred"] = bool(queued.started)
		result["sfx_id"] = int(queued.sfx_id)
	return result

func tick(held_buttons: int) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	var was_active: bool = _infliction.is_active()
	var result: Dictionary = _infliction.tick(held_buttons)
	if not result.ok:
		return result
	if bool(result.completed):
		var application: Dictionary = _status.inflict(int(result.status_mask))
		if not application.ok:
			return application
		var refreshed: Variant = _refresh_totals.call()
		if not refreshed is Dictionary or not refreshed.get("ok", false):
			return refreshed if refreshed is Dictionary else \
				_failure("status-infliction combat refresh returned no result")
		last_application = application
		last_music_request = int(result.music_id)
		var playback: Dictionary = _audio.request_temporary_music(last_music_request)
		if not playback.ok:
			return playback
	if was_active:
		_overlay.present(_infliction)
	return result

func refresh_after_clear(effect_result: Dictionary) -> Dictionary:
	var refreshed: Dictionary = PlayerStatusRuntime.refresh_after_clear(effect_result, _refresh_totals)
	if not refreshed.ok:
		return refreshed
	var cleared_lower_status := (int(effect_result.get("status_cleared", 0)) & PlayerStatus.CLEARABLE_MASK) != 0
	if cleared_lower_status and (int(_status.flags) & PlayerStatus.CLEARABLE_MASK) == 0:
		var restored: Dictionary = _audio.restore_music()
		if not restored.ok:
			return restored
	return refreshed

func reset() -> void:
	_infliction.reset()
	last_sfx_request = -1
	last_music_request = -1
	last_application = {}
	if _overlay != null:
		_overlay.present(_infliction)

func is_active() -> bool:
	return _infliction.is_active()

func view() -> Dictionary:
	return _infliction.view()

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
