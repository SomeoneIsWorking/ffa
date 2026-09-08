class_name FfaNpcCollisionAdapter
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const NpcObjectJump = preload("res://godot/game/npc_object_jump.gd")

## Native boundary for the first half of bank03:$5499, used by the live $c4-$df action family.
## FFA derives an 8-pixel nearest tile, adds an action-specific offset, bounds-checks the 20x16
## collision field, then calls checkObjectTileCollisions. The authored world has no ROM metatile
## attribute bytes, so the final occupancy decision is delegated to its production floor query.
## This owner preserves the call's coordinate arithmetic and collision-mode gates, then dispatches
## the one-step call_01_7647 profile selected by the bank03 wrapper.
const ALTERNATE_ACTION_FIRST: int = 0xC4
const ALTERNATE_ACTION_LAST: int = 0xDF
const CHECK_OBJECT_TILE_COLLISIONS_ADDRESS: int = 0x18C0
const CALL_03_5499_ADDRESS: int = 0x5499
const NEAREST_TILE_Y_OFFSET: int = -2
const NEAREST_TILE_X_OFFSET: int = -1
const COLLISION_FIELD_HEIGHT: int = 15
const COLLISION_FIELD_WIDTH: int = 19
const ROOM_METATILE_HEIGHT: int = (COLLISION_FIELD_HEIGHT + 1) >> 1
const ROOM_METATILE_WIDTH: int = (COLLISION_FIELD_WIDTH + 1) >> 1
const ALTERNATE_PROFILE_ARGUMENT_FIRST: int = 0xA4
const ALTERNATE_PROFILE_FIRST_ADDRESS: int = 0x7FAC
const ALTERNATE_PROFILE_LAST_ADDRESS: int = 0x7FFD
const ALTERNATE_PROFILE_STRIDE: int = 3
const PROFILE_PIXEL_SCALE: int = 8

# data_01_772f, read as signed (X, Y) pairs by call_01_7639(action & $1f).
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

static func uses_preflight(action_code: int) -> bool:
	return is_alternate_action(action_code) or \
		(action_code >= 0x90 and action_code <= 0x9F) or \
		(action_code >= 0xB0 and action_code <= 0xBF)

static func preflight(action_code: Variant, collision_flags: Variant, source_pixels: Variant,
		authored_position: Variant, direction: Variant, floor_query: Callable) -> Dictionary:
	var invalid := _validate_inputs(action_code, collision_flags, source_pixels, authored_position,
		direction, floor_query)
	if not invalid.is_empty():
		return {"ok": false, "error": invalid}
	var action := int(action_code)
	var source: Vector2i = source_pixels
	var position: Vector3 = authored_position
	var nearest := nearest_tile_8px(source)
	var delta_yx: Vector2i = _PREFLIGHT_DELTAS[action & 0x1F]
	var probe := nearest + _oriented_delta(delta_yx, int(direction))
	var room_origin := Vector2i(
		floori(position.x / float(ROOM_METATILE_WIDTH)) * ROOM_METATILE_WIDTH,
		floori(position.z / float(ROOM_METATILE_HEIGHT)) * ROOM_METATILE_HEIGHT)
	var result := {
		"ok": true,
		"allowed": false,
		"action": action,
		"collision_flags": int(collision_flags),
		"collision_mode": int(collision_flags) & 0x07,
		"source_pixels": source,
		"room_origin": room_origin,
		"nearest_8px": nearest,
		"probe_8px": probe,
		"rom_call": CALL_03_5499_ADDRESS,
		"collision_call": CHECK_OBJECT_TILE_COLLISIONS_ADDRESS,
		"runtime_direction_byte": _runtime_direction_byte(delta_yx.y, int(direction)),
	}
	if probe.y < 0 or probe.y >= COLLISION_FIELD_HEIGHT or probe.x < 0 or probe.x >= COLLISION_FIELD_WIDTH:
		result["reason"] = "playfield_boundary"
		return result
	result.merge(query_tiles(probe, int(collision_flags), position, floor_query), true)
	return result

## Shared checkObjectTileCollisions ($18c0) occupancy seam. Callers own their distinct probe
## construction and bounds/cadence; this owner maps the two source feet tiles to authored floors.
static func query_tiles(probe: Vector2i, collision_flags: int, position: Vector3,
		floor_query: Callable) -> Dictionary:
	if collision_flags < 0 or collision_flags > 0xFF or not position.is_finite() or not floor_query.is_valid():
		return {"ok": false, "error": "NPC tile query requires valid flags, position and floor query"}
	var room_origin := Vector2i(
		floori(position.x / float(ROOM_METATILE_WIDTH)) * ROOM_METATILE_WIDTH,
		floori(position.z / float(ROOM_METATILE_HEIGHT)) * ROOM_METATILE_HEIGHT)
	var result := {"ok": true, "allowed": false, "probe_8px": probe, "room_origin": room_origin}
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
	var authored_metatile_positions: Array[Vector2i] = []
	var floor_levels: Array[float] = []
	for metatile in metatile_positions:
		var authored_metatile := room_origin + metatile
		authored_metatile_positions.append(authored_metatile)
		var tile_position := Vector3(float(authored_metatile.x) + 0.5, position.y,
			float(authored_metatile.y) + 0.5)
		var floor_value: Variant = floor_query.call(tile_position, tile_position)
		if floor_value == null:
			result["reason"] = "authored_floor_occupancy"
			result["blocked_position"] = tile_position
			return result
		floor_levels.append(float(floor_value))
	result["authored_metatile_positions"] = authored_metatile_positions
	result["allowed"] = true
	result["reason"] = "authored_floor_occupancy"
	result["floor_levels"] = floor_levels
	return result

## Complete the evidence-backed $c4-$df action. The public action table rewrites $c4-$df to
## profile arguments $a4-$bf before calling $7647. Those 28 pointer entries select 28 consecutive
## three-byte records at $7fac-$7ffd: one signed (X, Y) pair followed by $80. Their movement pair
## is exactly the matching $772f preflight pair scaled from one 8-pixel tile to source pixels.
static func dispatch_alternate(action_code: Variant, action_phase: Variant, collision_flags: Variant,
		position: Variant, source_pixels: Variant, direction: Variant, floor_query: Callable) -> Dictionary:
	var invalid := _validate_dispatch_inputs(action_code, action_phase, collision_flags, position,
		source_pixels, direction, floor_query)
	if not invalid.is_empty():
		return {"ok": false, "error": invalid}
	var action := int(action_code)
	var phase := int(action_phase)
	var result := {"ok": true, "action": action, "action_phase": phase,
		"direction": int(direction), "position": position,
		"profile_argument": ALTERNATE_PROFILE_ARGUMENT_FIRST + action - ALTERNATE_ACTION_FIRST,
		"profile_address": _profile_address(action)}
	if phase == 1:
		result["action_result"] = 0
		result["complete"] = true
		result["restore_collision_flags"] = true
		result["movement"] = "profile_complete"
		return result
	var collision := preflight(action, collision_flags, source_pixels, position, direction, floor_query)
	if not bool(collision.get("ok", false)):
		return collision
	result["collision_preflight"] = collision
	if not bool(collision.allowed):
		result["action_result"] = 0
		result["complete"] = true
		result["movement"] = "preflight_blocked"
		return result
	var profile_xy: Vector2i = _PREFLIGHT_DELTAS[action & 0x1F] * PROFILE_PIXEL_SCALE
	var delta := NpcObjectJump.oriented_delta(profile_xy.x, profile_xy.y, int(direction))
	result["action_result"] = 1
	result["complete"] = false
	result["position"] = position + Vector3(delta.x, 0.0, delta.y) * VoxelScale.VOXEL_SIZE
	result["movement"] = "alternate_gridless"
	result["source_delta"] = profile_xy
	return result

## Equivalent to getObjectNearestTilePosition's D/E conversion, expressed as (E, D) in source
## 8-pixel coordinates. These are the object's room-local bytes, never authored map coordinates.
static func nearest_tile_8px(source_pixels: Vector2i) -> Vector2i:
	return Vector2i(floori(float(source_pixels.x) / 8.0) + NEAREST_TILE_X_OFFSET,
		floori(float(source_pixels.y) / 8.0) + NEAREST_TILE_Y_OFFSET)

static func _oriented_delta(delta_xy: Vector2i, direction: int) -> Vector2i:
	var delta := NpcObjectJump.oriented_delta(delta_xy.x, delta_xy.y, direction)
	return Vector2i(int(delta.x), int(delta.y))

## Runtime +6 encodes the selected facing/path variant. The low direction nibble remains the
## actor's real facing; bits 4-7 select the source animation variant from the lateral sign.
static func _runtime_direction_byte(lateral_delta: int, direction: int) -> int:
	var negative := lateral_delta < 0
	match direction:
		1:
			return 0x41 if negative else 0x81
		2:
			return 0x82 if negative else 0x42
		4:
			return 0x24 if negative else 0x14
		_:
			return 0x18 if negative else 0x28

static func _profile_address(action_code: int) -> int:
	return ALTERNATE_PROFILE_FIRST_ADDRESS + \
		(action_code - ALTERNATE_ACTION_FIRST) * ALTERNATE_PROFILE_STRIDE

static func _metatile_positions(probe_8px: Vector2i) -> Array[Vector2i]:
	# $18c0 increments D, then $16af independently clamps each byte-sized feet sample.
	var collision_d := _clamped_tile_byte(probe_8px.y + 1, 16)
	return [
		Vector2i(_clamped_tile_byte(probe_8px.x, 20) >> 1, collision_d >> 1),
		Vector2i(_clamped_tile_byte(probe_8px.x + 1, 20) >> 1, collision_d >> 1),
	]

static func _clamped_tile_byte(value: int, extent: int) -> int:
	var byte := value & 0xFF
	if byte < extent:
		return byte
	return 0 if (byte & 0x80) != 0 else extent - 1

static func _validate_inputs(action_code: Variant, collision_flags: Variant, source_pixels: Variant,
		authored_position: Variant, direction: Variant, floor_query: Callable) -> String:
	if typeof(action_code) != TYPE_INT or not uses_preflight(int(action_code)):
		return "NPC collision preflight requires a live $90-$9f, $b0-$bf, or $c4-$df action"
	if typeof(collision_flags) != TYPE_INT or int(collision_flags) < 0 or int(collision_flags) > 0xFF:
		return "NPC collision flags must be an unsigned byte"
	if not source_pixels is Vector2i or source_pixels.x < 0 or source_pixels.x > 0xFF or \
			source_pixels.y < 0 or source_pixels.y > 0xFF:
		return "NPC collision preflight source pixels must be unsigned bytes"
	if not authored_position is Vector3 or not authored_position.is_finite() or \
			authored_position.x < 0.0 or authored_position.z < 0.0:
		return "NPC collision preflight authored position must be finite and non-negative"
	if typeof(direction) != TYPE_INT or int(direction) not in [1, 2, 4, 8]:
		return "NPC collision preflight direction must be one FFA direction mask"
	if not floor_query.is_valid():
		return "NPC collision preflight requires the authored floor query"
	return ""

static func _validate_dispatch_inputs(action_code: Variant, action_phase: Variant,
		collision_flags: Variant, position: Variant, source_pixels: Variant, direction: Variant,
		floor_query: Callable) -> String:
	var invalid := _validate_inputs(action_code, collision_flags, source_pixels, position, direction,
		floor_query)
	if not invalid.is_empty():
		return invalid
	if typeof(action_phase) != TYPE_INT or int(action_phase) < 0 or int(action_phase) > 1:
		return "alternate NPC action phase must select its movement pair or terminal byte"
	return ""
