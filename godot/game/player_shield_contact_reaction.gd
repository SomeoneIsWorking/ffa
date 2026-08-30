class_name FfaPlayerShieldContactReaction
extends RefCounted

## Pure state transition for bank03:$469b-$46d0 after contact shielding succeeds. The caller owns
## the authored-world push verdict; this owner preserves the guest's byte transitions and source-
## pixel displacement for both the blocked and successful push outcomes.

const DIRECTION_EAST: int = 0x01
const DIRECTION_WEST: int = 0x02
const DIRECTION_NORTH: int = 0x04
const DIRECTION_SOUTH: int = 0x08
const CARDINAL_DIRECTIONS: Array[int] = [
	DIRECTION_EAST, DIRECTION_WEST, DIRECTION_NORTH, DIRECTION_SOUTH,
]

static func resolve(player_direction: Variant, player_object_direction: Variant,
		target_direction: Variant, target_collision_flags: Variant, target_speed: Variant,
		push_succeeds: Variant) -> Dictionary:
	for value in [player_direction, player_object_direction, target_direction,
			target_collision_flags, target_speed]:
		if typeof(value) != TYPE_INT or int(value) < 0 or int(value) > 0xFF:
			return _failure("shield contact reaction bytes must be unsigned")
	if typeof(push_succeeds) != TYPE_BOOL:
		return _failure("shield contact reaction push verdict must be boolean")
	var direction := int(player_direction)
	if direction not in CARDINAL_DIRECTIONS:
		return _failure("shield contact reaction requires one cardinal player direction")
	if (int(player_object_direction) & 0x0F) != direction:
		return _failure("player object direction must preserve the facing direction")
	if (int(target_direction) & 0x0F) not in CARDINAL_DIRECTIONS:
		return _failure("target object direction must contain one cardinal direction")

	var source_delta := Vector2i.ZERO
	if bool(push_succeeds):
		source_delta = _direction_vector(direction) * int(target_speed)
	return {
		"ok": true,
		"behavior_delay": 1,
		"damage_timer": 1,
		"target_collision_flags": (int(target_collision_flags) & 0x0F) | 0xB0,
		"push_direction": direction | 0x80,
		"push_succeeds": bool(push_succeeds),
		"source_delta": source_delta,
		"target_direction": (0x90 | direction) if bool(push_succeeds) else int(target_direction),
		"player_direction": (int(player_object_direction) | 0x40) if bool(push_succeeds) else \
			int(player_object_direction),
	}

static func _direction_vector(direction: int) -> Vector2i:
	match direction:
		DIRECTION_EAST:
			return Vector2i.RIGHT
		DIRECTION_WEST:
			return Vector2i.LEFT
		DIRECTION_NORTH:
			return Vector2i.UP
		_:
			return Vector2i.DOWN

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
