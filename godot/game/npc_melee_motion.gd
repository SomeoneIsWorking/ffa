class_name FfaNpcMeleeMotion
extends RefCounted

const GridlessProfile = preload("res://godot/game/npc_object_jump.gd")
const CollisionPreflight = preload("res://godot/game/npc_collision_adapter.gd")

## Port of bank03:$5377-$5418 for public actions $b0-$bf. Returned $7647 profile phase
## selects the transient NPC_DATA pose row at runtime +3. Table bit 7 schedules the exact
## modulo-256 $80/$80 local-coordinate toggle used at returned phases 9 and 27.
const ACTION_FIRST: int = 0xB0
const ACTION_LAST: int = 0xBF
const CALL_03_53DA_ADDRESS: int = 0x53DA
const POSE_TABLE_ADDRESS: int = 0x53B7

const _POSE_STATES: Array = []  # taken out of the history: it was the ROM's

static func is_action(action_code: int) -> bool:
	return action_code >= ACTION_FIRST and action_code <= ACTION_LAST

static func dispatch(action_code: Variant, action_phase: Variant, collision_flags: Variant,
		direction: Variant, position: Variant, source_pixels: Variant, floor_query: Callable) -> Dictionary:
	var invalid := _validate(action_code, action_phase, collision_flags, direction, position,
		source_pixels, floor_query)
	if not invalid.is_empty():
		return {"ok": false, "error": invalid}
	var action := int(action_code)
	var phase := int(action_phase)
	var result := {"ok": true, "action": action, "direction": int(direction),
		"position": position, "profile_argument": action - 0x20,
		"rom_call": CALL_03_53DA_ADDRESS, "pose_table": POSE_TABLE_ADDRESS}
	if phase == 0:
		var collision := CollisionPreflight.preflight(action, collision_flags, source_pixels, position,
			direction, floor_query)
		if not collision.ok:
			return collision
		result["collision_preflight"] = collision
		if not collision.allowed:
			result.merge({"action_result": 0, "complete": true,
				"coordinate_toggle_count": 0, "movement": "preflight_blocked"})
			return result

	var profile := GridlessProfile.dispatch_unobstructed_profile(action - 0x20,
		action, phase, direction, position)
	if not profile.ok:
		return profile
	var next_phase := int(profile.action_result)
	if next_phase < 0 or next_phase >= _POSE_STATES.size():
		return {"ok": false, "error": "melee profile phase %d indexes past data_03_53b7" % next_phase}
	var pose_state := int(_POSE_STATES[next_phase])
	result.merge({"action_result": next_phase, "complete": next_phase == 0,
		"restore_collision_flags": next_phase == 0,
		"position": profile.position, "profile_step": profile,
		"pending_pose_selector": pose_state & 0x7F,
		"coordinate_toggle_count": 1 if (pose_state & 0x80) != 0 else 0,
		"movement": "melee_gridless"}, true)
	return result

static func _validate(action_code: Variant, action_phase: Variant, collision_flags: Variant,
		direction: Variant, position: Variant, source_pixels: Variant, floor_query: Callable) -> String:
	if typeof(action_code) != TYPE_INT or not is_action(int(action_code)):
		return "melee motion requires an action in $b0-$bf"
	if typeof(action_phase) != TYPE_INT or int(action_phase) < 0 or int(action_phase) > 0xFF:
		return "melee motion phase must be an unsigned byte"
	if typeof(collision_flags) != TYPE_INT or int(collision_flags) < 0 or int(collision_flags) > 0xFF:
		return "melee motion collision flags must be an unsigned byte"
	if typeof(direction) != TYPE_INT or int(direction) not in [1, 2, 4, 8]:
		return "melee motion direction must be one FFA direction mask"
	if not position is Vector3 or not position.is_finite():
		return "melee motion position must be a finite Vector3"
	if not source_pixels is Vector2i or source_pixels.x < 0 or source_pixels.x > 0xFF or \
			source_pixels.y < 0 or source_pixels.y > 0xFF:
		return "melee motion source pixels must be unsigned bytes"
	if not floor_query.is_valid():
		return "melee motion requires the authored floor query"
	return ""
