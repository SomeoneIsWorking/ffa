class_name FfaRoomObjectCollision
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## Pure port of checkNpcsForCollisions at bank02:$4244. It scans object records $07..$13
## in source order and accepts only strict sub-$10-pixel separation on both axes. Dispatch
## remains with the player/NPC collision owner; this class only identifies the first object.

const FIRST_SCANNED_OBJECT_ID: int = 0x07
const OBJECT_LIMIT: int = 0x14
const OVERLAP_REACH: float = 16.0 * VoxelScale.VOXEL_SIZE

## Exact byte arithmetic from snapPositionToNearestTile8 at bank00:$29dc. The source adds
## four after clearing the low two bits when bit two is set, then stores the wrapped byte.
static func snap_position_to_nearest_tile_8px(source_position: Variant) -> Dictionary:
	if not source_position is Vector2i or source_position.x < 0 or source_position.x > 0xFF or \
			source_position.y < 0 or source_position.y > 0xFF:
		return _failure("source object position must contain unsigned X/Y bytes")
	return {"ok": true, "position": Vector2i(_snap_byte_to_nearest_tile_8px(source_position.x),
		_snap_byte_to_nearest_tile_8px(source_position.y))}

static func first_overlap(moving_object_id: int, moving_position: Variant,
		targets: Array[Dictionary]) -> Dictionary:
	if moving_object_id < 0 or moving_object_id >= OBJECT_LIMIT:
		return _failure("moving source object ID $%02x is outside $00..$13" % moving_object_id)
	if not moving_position is Vector3 or not moving_position.is_finite():
		return _failure("moving source object position must be finite")
	var by_object_id: Dictionary = {}
	for target in targets:
		if not bool(target.get("active", true)):
			continue
		var object_id: int = int(target.get("object_id", -1))
		if object_id < FIRST_SCANNED_OBJECT_ID or object_id >= OBJECT_LIMIT:
			return _failure("scanned source object ID $%02x is outside $07..$13" % object_id)
		if by_object_id.has(object_id):
			return _failure("source object $%02x appears more than once in collision candidates" % object_id)
		var target_position: Variant = target.get("position", null)
		if not target_position is Vector3 or not target_position.is_finite():
			return _failure("source object $%02x has no finite collision position" % object_id)
		by_object_id[object_id] = target
	for object_id in range(FIRST_SCANNED_OBJECT_ID, OBJECT_LIMIT):
		if object_id == moving_object_id or not by_object_id.has(object_id):
			continue
		var target: Dictionary = by_object_id[object_id]
		var target_position: Vector3 = target.position
		if absf(target_position.x - moving_position.x) < OVERLAP_REACH and \
				absf(target_position.z - moving_position.z) < OVERLAP_REACH:
			return {"ok": true, "overlaps": true, "target": target.duplicate(true),
				"object_id": object_id}
	return {"ok": true, "overlaps": false}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _snap_byte_to_nearest_tile_8px(value: int) -> int:
	var snapped := value & 0xFC
	if (snapped & 0x04) != 0:
		snapped = (snapped + 0x04) & 0xFF
	return snapped
