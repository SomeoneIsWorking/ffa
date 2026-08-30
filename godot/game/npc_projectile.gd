class_name FfaNpcProjectile
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")

## Native owner for the bounded enemy-cardinal projectile path at bank09:$4031. It keeps the
## source runtime's delay/pattern-step fields while using the authored voxel world for movement
## collision. Only the decoded FFA $62 cardinal pattern is accepted here.

var definition: Dictionary
var position: Vector3
var direction: int
var movement_delay: int = 1
var pattern_step: int = 0
var active: bool = true
var owner_object_id: int = -1

static func create(projectile_definition: Dictionary, start_position: Vector3, start_direction: int,
		owner_id: int = -1) -> Dictionary:
	if not projectile_definition.get("ok", false):
		return _failure("projectile requires a valid decoded definition")
	if int(projectile_definition.get("collision_flags", -1)) != 0x62:
		return _failure("projectile collision flags $%02x are outside the native cardinal enemy path" %
			int(projectile_definition.get("collision_flags", -1)))
	if int(projectile_definition.get("speed", 0)) <= 0 or int(projectile_definition.speed) > 0xFF:
		return _failure("projectile speed is outside the FFA byte range")
	if start_direction not in [Dispatcher.DIRECTION_EAST, Dispatcher.DIRECTION_WEST,
		Dispatcher.DIRECTION_NORTH, Dispatcher.DIRECTION_SOUTH]:
		return _failure("projectile direction is not an FFA cardinal direction")
	if not start_position.is_finite() or not VoxelScale.is_aligned(start_position.x) or \
			not VoxelScale.is_aligned(start_position.y) or not VoxelScale.is_aligned(start_position.z):
		return _failure("projectile position must be finite and 1/16 aligned")
	var pattern: Dictionary = projectile_definition.get("pattern", {})
	var pattern_bytes: PackedByteArray = pattern.get("bytes", PackedByteArray())
	if pattern_bytes.size() < 3 or int(pattern_bytes[1]) == 0:
		return _failure("projectile pattern has no evidenced movement vector")
	var projectile := new()
	projectile.definition = projectile_definition
	projectile.position = start_position
	projectile.direction = start_direction
	projectile.owner_object_id = owner_id
	return {"ok": true, "projectile": projectile}

## Advance one fixed FFA tick. The projectile moves immediately when its initial delay of one
## expires, then waits the decoded speed byte between subsequent moves.
func tick(floor_query: Callable, player_position: Variant) -> Dictionary:
	if not active:
		return {"ok": true, "phase": "inactive"}
	if not floor_query.is_valid():
		return _failure("projectile requires the authored floor query")
	if movement_delay != 1:
		movement_delay = (movement_delay - 1) & 0xFF
		return {"ok": true, "phase": "waiting", "movement_delay": movement_delay}
	movement_delay = int(definition.speed)
	var vector := _rotated_vector(_pattern_vector(), direction)
	pattern_step = (pattern_step + 1) & 0xFF
	var destination := position + Vector3(float(vector.x) * VoxelScale.VOXEL_SIZE, 0.0,
		float(vector.y) * VoxelScale.VOXEL_SIZE)
	var floor_value: Variant = floor_query.call(position, destination)
	if floor_value == null:
		active = false
		return {"ok": true, "phase": "blocked", "position": position}
	position = Vector3(destination.x, float(floor_value), destination.z)
	if _overlaps_player(player_position):
		active = false
		return {"ok": true, "phase": "hit_player", "position": position,
			"projectile_type": int(definition.projectile_type), "power": int(definition.power),
			"element": int(definition.element), "status_effect": int(definition.status_effect),
			"direction": direction, "owner_object_id": owner_object_id}
	return {"ok": true, "phase": "moved", "position": position,
		"movement_delay": movement_delay}

func _pattern_vector() -> Vector2i:
	var pattern: Dictionary = definition.pattern
	var bytes: PackedByteArray = pattern.bytes
	return Vector2i(_signed_byte(int(bytes[1])), _signed_byte(int(bytes[2])))

func _overlaps_player(player_position: Variant) -> bool:
	if not player_position is Vector3:
		return false
	var reach := float(definition.size_pixels) * VoxelScale.VOXEL_SIZE
	return absf(position.x - player_position.x) <= reach and \
		absf(position.z - player_position.z) <= reach

static func _rotated_vector(vector: Vector2i, facing: int) -> Vector2i:
	match facing:
		Dispatcher.DIRECTION_EAST:
			return vector
		Dispatcher.DIRECTION_WEST:
			return Vector2i(-vector.x, -vector.y)
		Dispatcher.DIRECTION_NORTH:
			return Vector2i(-vector.y, vector.x)
		Dispatcher.DIRECTION_SOUTH:
			return Vector2i(vector.y, -vector.x)
	return Vector2i.ZERO

static func _signed_byte(value: int) -> int:
	return value - 0x100 if value >= 0x80 else value

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
