class_name FfaNpcCadencedMotion
extends RefCounted

const GridlessProfile = preload("res://godot/game/npc_object_jump.gd")
const CollisionPreflight = preload("res://godot/game/npc_collision_adapter.gd")

## Port of bank03:$52a4-$535d for public actions $90-$9f. Profile phase (runtime +5)
## and cadence counter (runtime +7) are independent. The latter schedules $7647 movement,
## behavior-delay writes, and modulo-256 $80/$80 coordinate toggles.
const ACTION_FIRST: int = 0x90
const ACTION_LAST: int = 0x9F
const CALL_03_52F8_ADDRESS: int = 0x52F8
const DELAY_TABLE_ADDRESS: int = 0x52B4

const _DELAYS: Array = []  # taken out of the history: it was the ROM's

static func is_action(action_code: int) -> bool:
	return action_code >= ACTION_FIRST and action_code <= ACTION_LAST

static func dispatch(action_code: Variant, action_phase: Variant, action_counter: Variant,
		movement_speed: Variant, collision_flags: Variant, direction: Variant,
		position: Variant, source_pixels: Variant, floor_query: Callable) -> Dictionary:
	var invalid := _validate(action_code, action_phase, action_counter, movement_speed,
		collision_flags, direction, position, source_pixels, floor_query)
	if not invalid.is_empty():
		return {"ok": false, "error": invalid}
	var action := int(action_code)
	var phase := int(action_phase)
	var counter := int(action_counter)
	var result := {"ok": true, "action": action, "direction": int(direction),
		"position": position, "profile_argument": action - 0x20,
		"rom_call": CALL_03_52F8_ADDRESS, "delay_table": DELAY_TABLE_ADDRESS}
	if phase == 0:
		var collision := CollisionPreflight.preflight(action, collision_flags, source_pixels, position,
			direction, floor_query)
		if not collision.ok:
			return collision
		result["collision_preflight"] = collision
		if not collision.allowed:
			result.merge({"action_result": 0, "complete": true,
				"action_counter": counter, "coordinate_toggle_count": 0,
				"movement": "preflight_blocked"})
			return result
		counter = 0

	var cadence := _advance_cadence(action, phase, counter, int(movement_speed),
		int(direction), position)
	if not cadence.ok:
		return cadence
	result.merge({"action_result": cadence.action_result,
		"complete": cadence.action_result == 0,
		"position": cadence.position,
		"action_counter": cadence.action_counter,
		"coordinate_toggle_count": cadence.coordinate_toggle_count,
		"behavior_delay": cadence.behavior_delay,
		"movement": "cadenced_gridless"}, true)
	if cadence.has("profile_step"):
		result["profile_step"] = cadence.profile_step
		result["restore_collision_flags"] = bool(cadence.profile_step.complete)
	return result

static func _advance_cadence(action: int, phase: int, counter: int, movement_speed: int,
		direction: int, position: Vector3) -> Dictionary:
	var toggle_count := 0
	var current_phase := phase
	var current_counter := counter
	var current_position := position
	var last_profile: Variant = null
	var visited_states: Dictionary = {}
	# A zero delay recurses into call_03_52f8 itself. That distinction matters when the
	# counter reset to zero: the recursive entry advances $7647 before scheduling again.
	# The profile phase and byte-sized counter are the complete scheduling state, so exhausting
	# their finite product proves that recursion cannot reach a nonzero delay.
	var scheduling_state_count := GridlessProfile.profile_for_action(action - 0x20).size() * 256
	for _entry in scheduling_state_count:
		var state_key := Vector2i(current_phase, current_counter)
		if visited_states.has(state_key):
			return {"ok": false,
				"error": "cadence recursion repeated phase/counter state %s" % state_key}
		visited_states[state_key] = true
		if current_counter == 0:
			var profile := GridlessProfile.dispatch_unobstructed_profile(action - 0x20,
				action, current_phase, direction, current_position)
			if not profile.ok:
				return profile
			current_phase = int(profile.action_result)
			current_position = profile.position
			last_profile = profile
		current_counter = (current_counter + 1) & 0xFF
		toggle_count += 1
		var delay := _delay(current_counter, movement_speed, current_phase)
		if not delay.ok:
			return delay
		current_counter = int(delay.action_counter)
		if int(delay.value) != 0:
			var result := {"ok": true, "action_result": current_phase,
				"position": current_position, "action_counter": current_counter,
				"coordinate_toggle_count": toggle_count, "behavior_delay": int(delay.value)}
			if last_profile != null:
				result["profile_step"] = last_profile
			return result
	return {"ok": false, "error": "cadence recursion exhausted its scheduling state space"}

static func _delay(counter: int, movement_speed: int, phase: int) -> Dictionary:
	var adjusted_counter := counter
	var parity: int
	if (counter & 1) != 0:
		parity = (counter - 1) & 1
	else:
		var doubled := (counter * 2) & 0xFF
		if doubled >= movement_speed:
			adjusted_counter = 0
		parity = ((doubled >> 1) - 1) & 1
	var base := 0x42 if phase == 0 else ((phase - 1) * 2)
	var index := base + parity
	if index < 0 or index >= _DELAYS.size():
		return {"ok": false, "error": "cadence phase %d indexes past data_03_52b4" % phase}
	return {"ok": true, "value": int(_DELAYS[index]), "action_counter": adjusted_counter,
		"table_index": index}

static func _validate(action_code: Variant, action_phase: Variant, action_counter: Variant,
		movement_speed: Variant, collision_flags: Variant, direction: Variant,
		position: Variant, source_pixels: Variant, floor_query: Callable) -> String:
	if typeof(action_code) != TYPE_INT or not is_action(int(action_code)):
		return "cadenced motion requires an action in $90-$9f"
	for value in [action_phase, action_counter, movement_speed, collision_flags]:
		if typeof(value) != TYPE_INT or int(value) < 0 or int(value) > 0xFF:
			return "cadenced phase, counter, speed, and collision flags must be unsigned bytes"
	if typeof(direction) != TYPE_INT or int(direction) not in [1, 2, 4, 8]:
		return "cadenced motion direction must be one FFA direction mask"
	if not position is Vector3 or not position.is_finite():
		return "cadenced motion position must be a finite Vector3"
	if not source_pixels is Vector2i or source_pixels.x < 0 or source_pixels.x > 0xFF or \
			source_pixels.y < 0 or source_pixels.y > 0xFF:
		return "cadenced motion source pixels must be unsigned bytes"
	if not floor_query.is_valid():
		return "cadenced motion requires the authored floor query"
	return ""
