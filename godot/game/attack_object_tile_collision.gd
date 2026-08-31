class_name FfaAttackObjectTileCollision
extends RefCounted

const MapCollision = preload("res://godot/game/map00_tile_collision.gd")

## Bridges `moveGridlessObject`'s raw candidate probe to the native world without treating an
## authored position as a ROM coordinate.  Source collision decides the class/mode verdict; the
## authored floor remains the product's final occupancy authority.
var validation_error := ""
var _collision_data: Dictionary
var _room_query: Callable
var _floor_query: Callable

func _init(collision_data: Dictionary, room_query: Callable, floor_query: Callable) -> void:
	_collision_data = collision_data
	_room_query = room_query
	_floor_query = floor_query
	if not room_query.is_valid():
		validation_error = "attack-object tile collision requires an authored room query"
	elif not floor_query.is_valid():
		validation_error = "attack-object tile collision requires the authored floor query"

func preflight(collision_flags: Variant, runtime_position: Variant, motion_anchor: Variant) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if typeof(collision_flags) != TYPE_INT or int(collision_flags) < 0 or int(collision_flags) > 0xff:
		return _failure("attack-object collision flags must be an unsigned byte")
	if not runtime_position is Vector2i or runtime_position.x < 0 or runtime_position.x > 0xff or \
			runtime_position.y < 0 or runtime_position.y > 0xff:
		return _failure("attack-object runtime position must be unsigned source bytes")
	if not motion_anchor is Vector3 or not motion_anchor.is_finite():
		return _failure("attack-object motion anchor must be finite")
	var room: Variant = _room_query.call(motion_anchor)
	if not room is Vector2i:
		return _failure("attack-object motion anchor has no authored room")
	var source_tile := projectile_probe_tile(runtime_position)
	var source_collision := MapCollision.new(_collision_data, room)
	var source_result := source_collision.projectile_allows(int(collision_flags), source_tile)
	if not source_result.ok:
		return source_result
	if not source_result.allowed:
		return {"ok": true, "allowed": false, "reason": String(source_result.reason),
			"source_tile": source_tile}
	var clamped_tile := Vector2i(clampi(source_tile.x, 0, 0x13), clampi(source_tile.y, 0, 0x0f))
	var probe := Vector3(float(room.x * 10 + (clamped_tile.x >> 1)) + 0.5, motion_anchor.y,
		float(room.y * 8 + (clamped_tile.y >> 1)) + 0.5)
	var floor: Variant = _floor_query.call(probe, probe)
	return {"ok": true, "allowed": floor != null,
		"reason": "authored_floor_occupancy", "source_tile": source_tile, "authored_probe": probe}

## Candidate raw coordinates are incremented by $08 before pixelToTilePosition shifts and removes
## the sprite's +1 X/+2 Y tile origin.  Addition is eight-bit before the logical shifts.
static func projectile_probe_tile(runtime_position: Vector2i) -> Vector2i:
	return Vector2i((((runtime_position.x + 8) & 0xff) >> 3) - 1,
		(((runtime_position.y + 8) & 0xff) >> 3) - 2)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
