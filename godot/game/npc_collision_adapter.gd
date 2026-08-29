class_name FfaNpcCollisionAdapter
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## Native boundary for the first half of bank03:$5499, used by the live $c4-$df action family.
## FFA derives an 8-pixel nearest tile, adds an action-specific offset, bounds-checks the 20x16
## collision field, then calls checkObjectTileCollisions. The authored world has no ROM metatile
## attribute bytes, so the final occupancy decision is delegated to its production floor query.
## This owner preserves the call's coordinate arithmetic and collision-mode gates without claiming
## to implement the unresolved call_01_7647 movement continuation.
const ALTERNATE_ACTION_FIRST: int = 0xC4
const ALTERNATE_ACTION_LAST: int = 0xDF
const CHECK_OBJECT_TILE_COLLISIONS_ADDRESS: int = 0x18C0
const CALL_03_5499_ADDRESS: int = 0x5499
const NEAREST_TILE_Y_OFFSET: int = -2
const NEAREST_TILE_X_OFFSET: int = -1
const COLLISION_FIELD_HEIGHT: int = 15
const COLLISION_FIELD_WIDTH: int = 19

# data_01_772f, read as signed (Y, X) pairs by call_01_7639(action & $1f).
const _PREFLIGHT_DELTAS: Array[Vector2i] = [
	Vector2i(4, 4), Vector2i(6, 6), Vector2i(4, -4), Vector2i(6, -6),
	Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2),
	Vector2i(4, 0), Vector2i(-4, 0), Vector2i(0, 4), Vector2i(0, -4),
	Vector2i(2, 2), Vector2i(2, -2), Vector2i(-2, 2), Vector2i(-2, -2),
	Vector2i(8, 0), Vector2i(-8, 0), Vector2i(0, 8), Vector2i(0, -8),
	Vector2i(4, 4), Vector2i(4, -4), Vector2i(-4, 4), Vector2i(-4, -4),
	Vector2i(6, 2), Vector2i(6, -2), Vector2i(2, 6), Vector2i(2, -6),
	Vector2i(-6, 2), Vector2i(-6, -2), Vector2i(-2, 6), Vector2i(-2, -6),
]

static func is_alternate_action(action_code: int) -> bool:
	return action_code >= ALTERNATE_ACTION_FIRST and action_code <= ALTERNATE_ACTION_LAST

static func preflight(action_code: Variant, collision_flags: Variant, position: Variant,
		direction: Variant, floor_query: Callable) -> Dictionary:
	var invalid := _validate_inputs(action_code, collision_flags, position, direction, floor_query)
	if not invalid.is_empty():
		return {"ok": false, "error": invalid}
	var action := int(action_code)
	var nearest := nearest_tile_8px(position)
	var delta_yx: Vector2i = _PREFLIGHT_DELTAS[action & 0x1F]
	var probe := nearest + _oriented_delta(delta_yx, int(direction))
	var result := {
		"ok": true,
		"allowed": false,
		"action": action,
		"collision_flags": int(collision_flags),
		"collision_mode": int(collision_flags) & 0x07,
		"nearest_8px": nearest,
		"probe_8px": probe,
		"rom_call": CALL_03_5499_ADDRESS,
		"collision_call": CHECK_OBJECT_TILE_COLLISIONS_ADDRESS,
	}
	if probe.y < 0 or probe.y >= COLLISION_FIELD_HEIGHT or probe.x < 0 or probe.x >= COLLISION_FIELD_WIDTH:
		result["reason"] = "playfield_boundary"
		return result
	var mode := int(collision_flags) & 0x07
	if mode == 0:
		result["allowed"] = true
		result["reason"] = "no_collision_mode"
		return result
	if mode == 6 or mode == 7:
		result["reason"] = "blocked_collision_mode"
		return result
	var metatile_positions := _metatile_positions(probe)
	result["metatile_positions"] = metatile_positions
	var floor_levels: Array[float] = []
	for metatile in metatile_positions:
		var tile_position := Vector3(float(metatile.x) + 0.5, position.y,
			float(metatile.y) + 0.5)
		var floor_value: Variant = floor_query.call(tile_position, tile_position)
		if floor_value == null:
			result["reason"] = "authored_floor_occupancy"
			result["blocked_position"] = tile_position
			return result
		floor_levels.append(float(floor_value))
	result["allowed"] = true
	result["reason"] = "authored_floor_occupancy"
	result["floor_levels"] = floor_levels
	return result

## Equivalent to getObjectNearestTilePosition's D/E conversion, expressed as (E, D) in source
## 8-pixel coordinates. The source position is the authored X/Z plane; Y is presentation height.
static func nearest_tile_8px(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / (VoxelScale.VOXEL_SIZE * 8.0)) + NEAREST_TILE_X_OFFSET,
		floori(position.z / (VoxelScale.VOXEL_SIZE * 8.0)) + NEAREST_TILE_Y_OFFSET)

static func _oriented_delta(delta_yx: Vector2i, direction: int) -> Vector2i:
	match direction:
		1: # east: D += L, E += H
			return Vector2i(delta_yx.x, delta_yx.y)
		2: # west: D -= L, E -= H
			return Vector2i(-delta_yx.x, -delta_yx.y)
		4: # north: D -= H, E += L
			return Vector2i(delta_yx.y, -delta_yx.x)
		8: # south: D += H, E -= L
			return Vector2i(-delta_yx.y, delta_yx.x)
	return Vector2i.ZERO

static func _metatile_positions(probe_8px: Vector2i) -> Array[Vector2i]:
	var collision_d := probe_8px.y + 1
	return [
		Vector2i(floori(float(probe_8px.x) / 2.0), floori(float(collision_d) / 2.0)),
		Vector2i(floori(float(probe_8px.x + 1) / 2.0), floori(float(collision_d) / 2.0)),
	]

static func _validate_inputs(action_code: Variant, collision_flags: Variant, position: Variant,
		direction: Variant, floor_query: Callable) -> String:
	if typeof(action_code) != TYPE_INT or not is_alternate_action(int(action_code)):
		return "NPC collision preflight requires a $c4-$df action"
	if typeof(collision_flags) != TYPE_INT or int(collision_flags) < 0 or int(collision_flags) > 0xFF:
		return "NPC collision flags must be an unsigned byte"
	if not position is Vector3 or not position.is_finite():
		return "NPC collision preflight position must be a finite Vector3"
	if typeof(direction) != TYPE_INT or int(direction) not in [1, 2, 4, 8]:
		return "NPC collision preflight direction must be one FFA direction mask"
	if not floor_query.is_valid():
		return "NPC collision preflight requires the authored floor query"
	return ""
