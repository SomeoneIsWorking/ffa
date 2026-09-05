class_name FfaAttackRecordPlacement
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## bank01:$5538-$5591 moves a normal record to player + signed offset through
## moveGridlessObject. Source coordinates wrap before the tile query; unlike moving
## projectile states, this entry does not retire at the screen boundary.
static func place(slot: Dictionary, anchor: Vector3, projector: Callable,
		collision_query: Callable) -> Dictionary:
	if not anchor.is_finite():
		return _failure("attack record requires a finite authored anchor")
	if not projector.is_valid():
		return _failure("attack record requires a runtime source-position projector")
	if not collision_query.is_valid():
		return _failure("attack record requires a projectile tile-collision preflight")
	var source: Variant = projector.call(anchor)
	if not source is Vector2i or source.x < 0 or source.x > 0xff or source.y < 0 or source.y > 0xff:
		return _failure("attack record has no unsigned-byte source anchor")
	var record: Dictionary = slot.record
	var offset := Vector2i(int(record.source_x_offset), int(record.source_y_offset))
	var candidate := Vector2i((source.x + offset.x) & 0xff, (source.y + offset.y) & 0xff)
	# Collision tiles belong to the anchor's source room even when the offset crosses an
	# authored seam. The world position and the source-byte candidate are separate domains.
	var collision: Variant = collision_query.call(int(slot.collision_flags), candidate, anchor)
	if not collision is Dictionary or not collision.get("ok", false) or \
			typeof(collision.get("allowed")) != TYPE_BOOL:
		return _failure("attack record projectile tile-collision preflight failed")
	if not bool(collision.allowed):
		return {"ok": true, "remove": true}
	var next := slot.duplicate()
	next.position = position(anchor, record)
	next.runtime_position = candidate
	next.direction = direction(record)
	next.sprite_direction = int(record.sprite_selector)
	return {"ok": true, "slot": next}

static func position(anchor: Vector3, record: Dictionary) -> Vector3:
	return anchor + Vector3(int(record.source_x_offset), 0, int(record.source_y_offset)) * VoxelScale.VOXEL_SIZE

static func direction(record: Dictionary) -> int:
	return int(record.sprite_selector) & 0x7f

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
