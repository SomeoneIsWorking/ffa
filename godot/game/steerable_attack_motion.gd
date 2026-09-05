class_name FfaSteerableAttackMotion
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const ScreenBounds = preload("res://godot/game/attack_object_screen_bounds.gd")

## bank01:$52e0-$5390: Ice's state 8 steers from the full held direction nibble. It keeps
## its own source coordinates after entry; moving the player never reanchors this projectile.
static func initialize(slot: Dictionary, projector: Callable) -> Dictionary:
	if not projector.is_valid():
		return _failure("steerable attack requires the source-position projector")
	var source: Variant = projector.call(slot.position)
	if not source is Vector2i or source.x < 0 or source.x > 0xff or source.y < 0 or source.y > 0xff:
		return _failure("steerable attack has no unsigned-byte source position")
	var next := slot.duplicate()
	next.function_state = 8
	next.runtime_position = source
	next.sprite_direction = int(slot.record.sprite_selector)
	return {"ok": true, "slot": next}

static func tick(slot: Dictionary, held_directions: int, collision_query: Callable,
		window_y: int) -> Dictionary:
	if held_directions < 0 or held_directions > 0x0f:
		return _failure("steerable attack input must be a direction nibble")
	if not collision_query.is_valid():
		return _failure("steerable attack requires the projectile collision boundary")
	var next := slot.duplicate()
	next.speed_timer = (int(slot.speed_timer) - 1) & 0xff
	if int(next.speed_timer) != 0:
		return {"ok": true, "slot": next}
	next.speed_timer = int(slot.speed_ticks)
	var direction := held_directions if held_directions != 0 else int(slot.direction) & 0x0f
	var movement := _movement(direction)
	var delta: Vector2i = movement.displacement
	var source: Vector2i = slot.runtime_position
	var candidate := Vector2i((source.x + delta.x) & 0xff, (source.y + delta.y) & 0xff)
	var position: Vector3 = slot.position + Vector3(delta.x, 0, delta.y) * VoxelScale.VOXEL_SIZE
	# The guest tests tile collision before committing the move, then tests screen bounds.
	var collision: Variant = collision_query.call(int(slot.collision_flags), candidate, position)
	if not collision is Dictionary or not collision.get("ok", false) or \
			typeof(collision.get("allowed")) != TYPE_BOOL:
		return _failure("steerable attack projectile collision query failed")
	if not bool(collision.allowed):
		return {"ok": true, "remove": true}
	var bounds := ScreenBounds.evaluate(candidate, window_y)
	if not bounds.ok:
		return _failure(String(bounds.error))
	if bounds.remove:
		return {"ok": true, "remove": true}
	next.position = position
	next.runtime_position = candidate
	next.direction = direction
	next.sprite_direction = int(movement.sprite_direction)
	return {"ok": true, "slot": next}

## The source explicitly uses three pixels on cardinals and two on diagonals. Conflicting
## nonzero inputs take its zero-displacement/default-sprite branch rather than input priority.
static func _movement(direction: int) -> Dictionary:
	match direction:
		0x01: return {"displacement": Vector2i(3, 0), "sprite_direction": 0x01}
		0x05: return {"displacement": Vector2i(2, -2), "sprite_direction": 0x81}
		0x04: return {"displacement": Vector2i(0, -3), "sprite_direction": 0x04}
		0x06: return {"displacement": Vector2i(-2, -2), "sprite_direction": 0x84}
		0x02: return {"displacement": Vector2i(-3, 0), "sprite_direction": 0x02}
		0x0a: return {"displacement": Vector2i(-2, 2), "sprite_direction": 0x82}
		0x08: return {"displacement": Vector2i(0, 3), "sprite_direction": 0x08}
		0x09: return {"displacement": Vector2i(2, 2), "sprite_direction": 0x88}
		_: return {"displacement": Vector2i.ZERO, "sprite_direction": 0}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
