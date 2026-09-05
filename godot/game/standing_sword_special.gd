class_name FfaStandingSwordSpecial
extends RefCounted

const InputFrame = preload("res://godot/game/input_frame.gd")

## initSpecialAttackTimer ($2ec9) allocates $1e0 ticks. gameStateSpecialAttack
## ($4dcb) ends on A release or expiry before advancing its looping attack objects.
## tick() is the next gameplay update after entry, not a second update on the launch frame.
const DURATION_TICKS := 0x1e0
const COMPLETION_SFX := 0x22

var active := false
var remaining_ticks := 0

func begin() -> void:
	active = true
	remaining_ticks = DURATION_TICKS

func tick(held_buttons: int) -> Dictionary:
	if not active:
		return {"ok": false, "error": "standing sword tick requires an active special"}
	if (held_buttons & InputFrame.A) == 0:
		return _finish("released")
	remaining_ticks -= 1
	if remaining_ticks == 0:
		return _finish("expired")
	return {"ok": true, "completed": false}

func _finish(reason: String) -> Dictionary:
	active = false
	remaining_ticks = 0
	return {"ok": true, "completed": true, "reason": reason, "sfx_request": COMPLETION_SFX}
