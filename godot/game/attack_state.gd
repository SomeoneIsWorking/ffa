class_name FfaAttackState
extends RefCounted

const InputFrame = preload("res://godot/game/input_frame.gd")
const PlayerStatusRuntime = preload("res://godot/game/player_status_runtime.gd")

## These values mirror the FFA main-game-state values used by the native attack
## seam.  The dispatcher itself is intentionally a later composition point.
enum State {
	NORMAL = 0,
	NORMAL_ALTERNATE = 1,
	ATTACK = 2,
}

const A_BUTTON: int = InputFrame.A
const B_BUTTON: int = InputFrame.B
var main_state: int = State.NORMAL
var last_dispatch_requested: bool = false

func route_input(input_frame: RefCounted, attack_objects_active: bool = false,
		player_special_flags: int = 0) -> bool:
	last_dispatch_requested = false
	if main_state != State.NORMAL and main_state != State.NORMAL_ALTERNATE:
		return false
	if attack_objects_active or PlayerStatusRuntime.blocks_player_actions(player_special_flags):
		return false
	if not input_frame.has_attack_edge():
		return false

	main_state = State.ATTACK
	last_dispatch_requested = true
	return true

func finish_dispatch(dispatcher_returned_nonzero: bool) -> int:
	last_dispatch_requested = false
	if main_state != State.ATTACK:
		return main_state
	main_state = State.ATTACK if dispatcher_returned_nonzero else State.NORMAL
	return main_state
