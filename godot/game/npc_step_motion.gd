class_name FfaNpcStepMotion
extends RefCounted

const Collision = preload("res://godot/game/npc_collision_adapter.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## npcStepForward/Backward ($4f07/$4f1d), normal non-sliding object physics ($0695),
## and moveObject's grid-completion edge ($09c5). Object stride and NPC cadence are separate.
## The authored floor adapter supplies the source tile verdict; NPC contact dispatch stays with
## the session's collision owner, not this movement state transition.
static func dispatch(backward: bool, direction: int, phase: int, position: Vector3,
		source: Variant, object_speed: Variant, collision_flags: Variant, floor_query: Callable) -> Dictionary:
	if direction < 1 or direction > 15 or phase < 0 or phase > 255 or not position.is_finite():
		return _failure("NPC step requires a direction mask, byte phase and finite position")
	if not source is Vector2i or source.x < 0 or source.x > 255 or source.y < 0 or source.y > 255:
		return _failure("NPC step requires source coordinate bytes")
	for value in [object_speed, collision_flags]:
		if typeof(value) != TYPE_INT or value < 0 or value > 255:
			return _failure("NPC step requires explicit unsigned object speed and collision flags")
	if not floor_query.is_valid():
		return _failure("NPC step requires the authored floor query")
	var result := {"ok": true, "action_result": 0, "complete": phase == 2,
		"direction": direction, "position": position, "source_pixels": source,
		"movement": "step_complete", "preserve_object_direction": phase == 2}
	if phase == 2:
		return result
	var moving := _reverse_axis(direction) if backward and phase == 0 else direction
	var axis := _axis(moving)
	var raw_direction := (0xB0 if backward else 0x90) | moving
	var stopped := false
	if (_boundary_mask(source, int(collision_flags)) & axis) != 0:
		stopped = true
		raw_direction = moving
		result.movement = "playfield_boundary"
	else:
		if ((source.x | source.y) & 7) == 0:
			var probe: Vector2i = Collision.nearest_tile_8px(source) + _vector(axis)
			var collision := Collision.query_tiles(probe, int(collision_flags), position, floor_query)
			if not collision.ok:
				return collision
			result["tile_collision"] = collision
			stopped = not collision.allowed
			if stopped:
				raw_direction &= 0x7F
				result.movement = "tile_collision"
		if not stopped:
			var delta := _vector(axis) * int(object_speed)
			var destination := Vector2i((source.x + delta.x) & 255, (source.y + delta.y) & 255)
			var authored_destination := position + Vector3(float(delta.x), 0.0, float(delta.y)) * VoxelScale.VOXEL_SIZE
			# Authored terrain height/prop continuity is a separate host-world invariant, not
			# another source tile call. Keep its movement verdict out of tile_collision counters.
			var floor_value: Variant = floor_query.call(position, authored_destination)
			if floor_value == null:
				stopped = true
				result.movement = "authored_obstruction"
			else:
				if typeof(floor_value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(floor_value)):
					return _failure("NPC step authored floor must be finite or an explicit obstruction")
				result.source_pixels = destination
				authored_destination.y = float(floor_value)
				result.position = authored_destination
				stopped = ((destination.x | destination.y) & 7) == 0
				result.movement = "grid_complete" if stopped else "backward" if backward else "forward"
			if stopped:
				raw_direction &= 0x7F
	if stopped and backward:
		moving = _reverse_axis(moving)
		raw_direction = moving
	result.direction = moving
	result["object_direction_byte"] = raw_direction
	result.action_result = 2 if stopped else 1
	return result

## Exact zero-distance branch of checkPlayfieldBoundaryCollision ($400e). Its byte arithmetic
## deliberately does not clamp coordinates beyond a boundary; callers stop only on returned Z.
static func _boundary_mask(source: Vector2i, flags: int) -> int:
	var extended := (flags & 0x40) != 0
	var y := (source.y + 0x38) & 255
	var x := (source.x + 0x30) & 255
	var vertical := 4 if (y & 0x80) == 0 else 8
	var horizontal := 1 if (x & 0x80) != 0 else 2
	var dy := ((y - (0x40 if extended else 0x48)) if vertical == 4 else
		((0xC0 if extended else 0xB8) - y)) & 255
	var dx := (((0xD0 if extended else 0xC8) - x) if horizontal == 1 else
		(x - (0x30 if extended else 0x38))) & 255
	if ((dx | dy) & 0x80) != 0:
		return 0
	return (vertical if dy == 0 else 0) | (horizontal if dx == 0 else 0)

static func _axis(direction: int) -> int:
	for axis in [1, 2, 4]:
		if (direction & axis) != 0:
			return axis
	return 8

static func _reverse_axis(direction: int) -> int:
	match _axis(direction):
		1: return 2
		2: return 1
		4: return 8
	return 4

static func _vector(direction: int) -> Vector2i:
	match direction:
		1: return Vector2i.RIGHT
		2: return Vector2i.LEFT
		4: return Vector2i.UP
	return Vector2i.DOWN

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
