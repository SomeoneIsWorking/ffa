class_name FfaNpcProjectile
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")

## Native owner for the bounded enemy projectile paths at bank09:$4031. It keeps the source
## runtime's delay/pattern-step fields while using the authored voxel world for movement
## collision. The $62 path is cardinal; the $72 path aims at the player and applies the ROM's
## eight-step free-angle vector adjustment.

var definition: Dictionary
var position: Vector3
var direction: int
var movement_delay: int = 1
var _movement_speed: int = 1
var pattern_step: int = 0
var active: bool = true
var owner_object_id: int = -1
var _free_vector: Vector2i = Vector2i.ZERO
var _melee_records: Array[Dictionary] = []
var _melee_step: int = 0

static func create(projectile_definition: Dictionary, start_position: Vector3, start_direction: int,
		owner_id: int = -1, target_position: Variant = null) -> Dictionary:
	if not projectile_definition.get("ok", false):
		return _failure("projectile requires a valid decoded definition")
	var collision_flags := int(projectile_definition.get("collision_flags", -1))
	if collision_flags not in [0x60, 0x62, 0x72]:
		return _failure("projectile collision flags $%02x are outside the native enemy paths" % collision_flags)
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
	var melee_records: Variant = pattern.get("records", [])
	if collision_flags == 0x60 and (not melee_records is Array or melee_records.is_empty()):
		return _failure("melee projectile pattern has no decoded attack records")
	var decoded_melee_records: Array[Dictionary] = []
	if collision_flags == 0x60:
		for record in melee_records:
			if not record is Dictionary or not record.get("vector", null) is Vector2i:
				return _failure("melee projectile pattern contains an invalid attack record")
			decoded_melee_records.append(record)
	var free_vector := Vector2i.ZERO
	if collision_flags == 0x72:
		if not target_position is Vector3 or not target_position.is_finite() or \
			not VoxelScale.is_aligned(target_position.x) or not VoxelScale.is_aligned(target_position.z):
			return _failure("free-direction projectile requires an aligned player position")
		var free_motion := _decode_free_direction(start_position, target_position)
		free_vector = free_motion.vector
	var projectile := new()
	projectile.definition = projectile_definition
	projectile.position = start_position
	projectile.direction = start_direction
	projectile.owner_object_id = owner_id
	projectile._movement_speed = int(projectile_definition.speed)
	projectile._melee_records = decoded_melee_records
	if collision_flags == 0x72:
		projectile._movement_speed = _free_movement_speed(free_vector)
	projectile._free_vector = free_vector
	return {"ok": true, "projectile": projectile}

## Advance one fixed FFA tick. The projectile moves immediately when its initial delay of one
## expires, then waits the decoded speed byte between subsequent moves.
func tick(floor_query: Callable, player_position: Variant, owner_state: Variant = null) -> Dictionary:
	if not active:
		return {"ok": true, "phase": "inactive"}
	if not floor_query.is_valid():
		return _failure("projectile requires the authored floor query")
	if movement_delay != 1:
		movement_delay = (movement_delay - 1) & 0xFF
		return {"ok": true, "phase": "waiting", "movement_delay": movement_delay}
	movement_delay = _movement_speed
	if int(definition.collision_flags) == 0x60:
		return _tick_melee(floor_query, player_position, owner_state)
	var vector: Vector2i
	if int(definition.collision_flags) == 0x72:
		vector = _free_direction_step()
	else:
		vector = _rotated_vector(_pattern_vector(), direction)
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

func _tick_melee(floor_query: Callable, player_position: Variant, owner_state: Variant) -> Dictionary:
	if not owner_state is Dictionary or not bool(owner_state.get("ok", false)):
		return _failure("melee projectile requires its live NPC owner")
	if not bool(owner_state.get("active", false)):
		active = false
		return {"ok": true, "phase": "owner_inactive"}
	if _melee_step >= _melee_records.size():
		active = false
		return {"ok": true, "phase": "expired"}
	var owner_position_value: Variant = owner_state.get("position", null)
	var owner_direction := int(owner_state.get("direction", 0))
	if not owner_position_value is Vector3 or not owner_position_value.is_finite() or \
		owner_direction not in [Dispatcher.DIRECTION_EAST, Dispatcher.DIRECTION_WEST,
			Dispatcher.DIRECTION_NORTH, Dispatcher.DIRECTION_SOUTH]:
		return _failure("melee projectile owner state is malformed")
	var owner_position: Vector3 = owner_position_value
	var record: Dictionary = _melee_records[_melee_step]
	var source_vector: Vector2i = record.vector
	var vector := _rotated_vector(source_vector, owner_direction)
	var destination := owner_position + Vector3(float(vector.x) * VoxelScale.VOXEL_SIZE, 0.0,
		float(vector.y) * VoxelScale.VOXEL_SIZE)
	var floor_value: Variant = floor_query.call(owner_position, destination)
	if floor_value == null:
		active = false
		return {"ok": true, "phase": "blocked", "position": position}
	position = Vector3(destination.x, float(floor_value), destination.z)
	_melee_step += 1
	pattern_step = _melee_step
	if _overlaps_player(player_position):
		active = false
		return {"ok": true, "phase": "hit_player", "position": position,
			"projectile_type": int(definition.projectile_type), "power": int(definition.power),
			"element": int(definition.element), "status_effect": int(definition.status_effect),
			"direction": owner_direction, "owner_object_id": owner_object_id}
	if _melee_step >= _melee_records.size():
		active = false
	return {"ok": true, "phase": "melee_moved", "position": position,
		"movement_delay": movement_delay, "direction": owner_direction,
		"owner_object_id": owner_object_id}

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

func _free_direction_step() -> Vector2i:
	var step := pattern_step & 0x07
	var y_byte := (_free_vector.y + step) & 0xFF
	var x_byte := (_free_vector.x + step) & 0xFF
	return Vector2i(_arithmetic_shift_right(x_byte, 3), _arithmetic_shift_right(y_byte, 3))

static func _decode_free_direction(start_position: Vector3, target_position: Vector3) -> Dictionary:
	var start_y := (roundi(start_position.z / VoxelScale.VOXEL_SIZE) >> 1) & 0xFF
	var start_x := (roundi(start_position.x / VoxelScale.VOXEL_SIZE) >> 1) & 0xFF
	var target_y := (roundi(target_position.z / VoxelScale.VOXEL_SIZE) >> 1) & 0xFF
	var target_x := (roundi(target_position.x / VoxelScale.VOXEL_SIZE) >> 1) & 0xFF
	var y_delta := (target_y - start_y) & 0xFF
	var x_delta := (target_x - start_x) & 0xFF
	for _iteration in 6:
		if _quadrant_component(y_delta) or _quadrant_component(x_delta):
			break
		y_delta = _rotate_left_byte(y_delta)
		x_delta = _rotate_left_byte(x_delta)
	var vector := Vector2i(_arithmetic_shift_right(x_delta, 1), _arithmetic_shift_right(y_delta, 1))
	return {"vector": vector}

static func _free_movement_speed(vector: Vector2i) -> int:
	var doubled_y := absi(vector.y) * 2
	var doubled_x := absi(vector.x) * 2
	var magnitude_high := (doubled_y * doubled_y + doubled_x * doubled_x) >> 8
	var thresholds := [0x40, 0x31, 0x24, 0x19]
	var bucket := 4
	for threshold in thresholds:
		if magnitude_high >= threshold:
			break
		bucket -= 1
	return 4 + bucket

static func _quadrant_component(value: int) -> bool:
	var quadrant := value & 0xC0
	return quadrant == 0x40 or quadrant == 0x80

static func _rotate_left_byte(value: int) -> int:
	return ((value << 1) | (value >> 7)) & 0xFF

static func _arithmetic_shift_right(value: int, count: int) -> int:
	var signed_value := _signed_byte(value & 0xFF)
	return signed_value >> count

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
