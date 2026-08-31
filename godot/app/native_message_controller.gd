class_name FfaNativeMessageController
extends RefCounted

const MessageDecoder = preload("res://godot/game/ffa_message_decoder.gd")

## Owns the presentation boundary for a decoded sMSG. The chest-script runner advances only when
## this controller reports source-equivalent held-button acknowledgement at sWAIT_INPUT.

var validation_error := ""
var _overlay: Object
var _message: Dictionary = {}
var _waiting := false

func _init(overlay: Object) -> void:
	_overlay = overlay
	if _overlay == null or not _overlay.has_method("present"):
		validation_error = "native message controller requires a dialog overlay"

func begin(bytes: Variant) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if _waiting:
		return _failure("native message controller already has an active dialog")
	var decoded := MessageDecoder.decode(bytes)
	if not decoded.ok:
		return decoded
	if not bool(decoded.opens_dialog) or not bool(decoded.closes_dialog) or int(decoded.wait_count) != 1:
		return _failure("native chest message requires one source open, wait-input, and close sequence")
	if (decoded.controls as Array).has("clear_dialog"):
		return _failure("native chest message clear-dialog control needs its own presentation sequence")
	_message = decoded
	_waiting = true
	_overlay.present(_message, true)
	return view()

## textCtrlCodeWaitInput reads the current held joypad byte, not only a newly-pressed bit.
func tick(held_buttons: int) -> Dictionary:
	if not _waiting:
		return view()
	if held_buttons < 0:
		return _failure("native message held-button mask is invalid")
	if held_buttons == 0:
		return view()
	_waiting = false
	_overlay.present({}, false)
	return {"ok": true, "acknowledged": true, "blocks_gameplay": false}

func reset() -> void:
	_waiting = false
	_message = {}
	if _overlay != null:
		_overlay.present({}, false)

func is_active() -> bool:
	return _waiting

func view() -> Dictionary:
	return {"ok": validation_error.is_empty(), "blocks_gameplay": _waiting,
		"waiting": _waiting, "message": _message.duplicate(true)}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
