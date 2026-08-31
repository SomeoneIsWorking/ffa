class_name FfaStatusTestSupport
extends RefCounted

const PlayerStatus = preload("res://godot/game/player_status.gd")

static func find_infliction_seed(random_state: RefCounted, status_mask: int) -> Vector2i:
	var original := Vector2i(int(random_state.state0), int(random_state.state1))
	for state0 in 0x100:
		for state1 in 0x100:
			random_state.state0 = state0
			random_state.state1 = state1
			var sample: Dictionary = random_state.next_byte()
			var resolved: Dictionary = PlayerStatus.resolve_infliction(status_mask, int(sample.value))
			if resolved.ok and int(resolved.inflicted) == status_mask:
				random_state.state0 = original.x
				random_state.state1 = original.y
				return Vector2i(state0, state1)
	random_state.state0 = original.x
	random_state.state1 = original.y
	return Vector2i(-1, -1)
