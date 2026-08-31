class_name FfaPlayerScriptTouch
extends RefCounted

const Collision = preload("res://godot/game/room_object_collision.gd")
const Direction = preload("res://godot/game/object_collision_direction.gd")

## Pure port of playerCollisionHandling's $80 branch at bank01:$5010. The player is moved one
## source tile away from the target after that target is snapped to its nearest 8-pixel tile. The
## caller owns the resulting world projection and starts the target's script only after it applies
## this position update.

static func resolve(player_source: Variant, target_source: Variant,
		target_facing: Variant) -> Dictionary:
	if not _is_source_position(player_source):
		return _failure("script-on-touch player position must contain unsigned X/Y bytes")
	if not _is_source_position(target_source):
		return _failure("script-on-touch target position must contain unsigned X/Y bytes")
	if typeof(target_facing) != TYPE_INT or int(target_facing) not in Direction.CARDINAL_DIRECTIONS:
		return _failure("script-on-touch target facing must be one cardinal FFA direction")
	var snapped_target: Dictionary = Collision.snap_position_to_nearest_tile_8px(target_source)
	if not snapped_target.ok:
		return snapped_target
	var direction := Direction.between(
		Vector3(float(snapped_target.position.x), 0.0, float(snapped_target.position.y)),
		Vector3(float(player_source.x), 0.0, float(player_source.y)), int(target_facing))
	var player_position: Vector2i = snapped_target.position
	var player_direction: int
	match direction:
		Direction.EAST:
			player_position.x = (player_position.x + 0x10) & 0xFF
			player_direction = Direction.NORTH
		Direction.WEST:
			player_position.x = (player_position.x - 0x10) & 0xFF
			player_direction = Direction.WEST
		Direction.NORTH:
			player_position.y = (player_position.y - 0x10) & 0xFF
			player_direction = Direction.SOUTH
		Direction.SOUTH:
			player_position.y = (player_position.y + 0x10) & 0xFF
			player_direction = Direction.EAST
		_:
			return _failure("script-on-touch collision direction is not cardinal")
	return {"ok": true, "target_source": snapped_target.position, "player_source": player_position,
		"contact_direction": direction, "player_direction": player_direction}

static func _is_source_position(position: Variant) -> bool:
	return position is Vector2i and position.x >= 0 and position.x <= 0xFF and \
		position.y >= 0 and position.y <= 0xFF

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
