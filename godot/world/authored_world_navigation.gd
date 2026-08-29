class_name FfaAuthoredWorldNavigation
extends RefCounted

## Exact movement transition owner for the authored 1/16 world.
##
## A normal step is legal when both positions resolve to the same authored floor. A height
## change requires a parsed climb corridor; destination floor lookup alone is never permission
## to snap across a cliff. The caller owns its horizontal cadence: players use one voxel while
## FFA projectiles use their decoded movement vector.

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

var _topology: RefCounted

func _init(topology: RefCounted) -> void:
	_topology = topology

func floor_for_step(from: Vector3, destination: Vector3):
	if _topology == null:
		return null
	var source_level: Variant = _topology.floor_level_at(from)
	var destination_level: Variant = _topology.floor_level_at(destination)
	if source_level == null or destination_level == null:
		return null
	if is_equal_approx(float(source_level), float(destination_level)):
		return float(destination_level)
	if _climb_allows(from, destination, float(source_level), float(destination_level)):
		return float(destination_level)
	return null

func _climb_allows(from: Vector3, destination: Vector3, source_level: float,
		destination_level: float) -> bool:
	for climb in _topology.climbs():
		var bottom := float(climb.bottom_level)
		var top := float(climb.top_level)
		if not ((is_equal_approx(source_level, bottom) and is_equal_approx(destination_level, top)) or
				(is_equal_approx(source_level, top) and is_equal_approx(destination_level, bottom))):
			continue
		var start: Vector2 = climb.world_start
		var end: Vector2 = climb.world_end
		var from_distance := _distance_to_segment(Vector2(from.x, from.z), start, end)
		var destination_distance := _distance_to_segment(Vector2(destination.x, destination.z), start, end)
		if maxf(from_distance, destination_distance) <= float(climb.half_width) + VoxelScale.VOXEL_SIZE:
			return true
	return false

static func _distance_to_segment(point: Vector2, start: Vector2, end: Vector2) -> float:
	var segment := end - start
	var length_squared := segment.length_squared()
	if length_squared <= 0.0:
		return point.distance_to(start)
	var amount := clampf((point - start).dot(segment) / length_squared, 0.0, 1.0)
	return point.distance_to(start + segment * amount)
