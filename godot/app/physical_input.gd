class_name FfaPhysicalInput
extends RefCounted

const InputFrame = preload("res://godot/game/input_frame.gd")

## OS input translation only. Game rules consume the returned held-button bitmask through
## FfaPlayerState; this owner has no player or attack state.
func sample_keyboard() -> int:
	var held := 0
	if Input.is_key_pressed(KEY_RIGHT):
		held |= InputFrame.RIGHT
	if Input.is_key_pressed(KEY_LEFT):
		held |= InputFrame.LEFT
	if Input.is_key_pressed(KEY_UP):
		held |= InputFrame.UP
	if Input.is_key_pressed(KEY_DOWN):
		held |= InputFrame.DOWN
	if Input.is_key_pressed(KEY_Z):
		held |= InputFrame.A
	if Input.is_key_pressed(KEY_X):
		held |= InputFrame.B
	if Input.is_key_pressed(KEY_C):
		held |= InputFrame.ITEM
	if Input.is_key_pressed(KEY_M):
		held |= InputFrame.MENU
	if Input.is_key_pressed(KEY_V):
		held |= InputFrame.SPELL
	return held
