class_name FfaNpcDamageReaction
extends RefCounted

## Pure processHitNpc ($4a26) and due-tick npcDamageKnockback ($4107) transitions.
## The actor owns snapping, live object mutation and SFX; the target owns marked damage/HP.
## tick receives the speed already used to reload the behavior delay, before any speed restore.

const CollisionDirection = preload("res://godot/game/object_collision_direction.gd")
const DAMAGE_TIMER: int = 0x3C
const REVERSE_THRESHOLD: int = 0x2C
const DAMAGE_SFX: int = 0x0D
const BYTE_FIELDS := ["collision_flags", "default_collision_flags", "current_behavior",
	"action_phase", "movement_speed", "saved_speed", "damage_timer", "direction"]

static func begin(state: Dictionary, collision_direction: Variant) -> Dictionary:
	var error := _validate(state)
	if not error.is_empty():
		return _failure(error)
	if not _is_unsigned(collision_direction, 0xFF):
		return _failure("NPC hit collision direction must be an unsigned byte")
	var next := state.duplicate(true)
	if int(next.collision_flags) != 0xA9:
		next.collision_flags = (int(next.collision_flags) & 0x0F) | 0x10
	next.damage_timer = DAMAGE_TIMER
	var snap_to_grid := int(next.current_behavior) < 0x20
	if snap_to_grid:
		next.current_behavior = 0
		next.action_phase = 0
		next.saved_speed = int(next.movement_speed)
		next.movement_speed = 1
		next.direction = int(collision_direction)
	return _result(next, snap_to_grid, false, DAMAGE_SFX)

static func tick(state: Dictionary) -> Dictionary:
	var error := _validate(state)
	if not error.is_empty():
		return _failure(error)
	var next := state.duplicate(true)
	var timer := int(next.damage_timer)
	if timer == 0:
		return _result(next)
	var speed := int(next.movement_speed)
	var remaining := (timer - speed) & 0xFF
	# $410d subtracts into A before comparing with $2c; this comparison is byte-wrapped.
	if timer == REVERSE_THRESHOLD or (timer > REVERSE_THRESHOLD and remaining < REVERSE_THRESHOLD):
		if int(next.saved_speed) != 0:
			next.movement_speed = int(next.saved_speed)
			next.saved_speed = 0
		next.direction = CollisionDirection.reverse(int(next.direction))
		next.damage_timer = remaining
		return _result(next, false, _has_marked_damage(next))
	if timer > REVERSE_THRESHOLD and int(next.current_behavior) == 0:
		next.current_behavior = 5
	if timer <= speed:
		next.damage_timer = 0
		next.collision_flags = (int(next.collision_flags) & 0x0F) | \
			(int(next.default_collision_flags) & 0xF0)
		return _result(next, false, _has_marked_damage(next))
	next.damage_timer = remaining
	return _result(next)

static func _validate(state: Dictionary) -> String:
	for field in BYTE_FIELDS:
		if not _is_unsigned(state.get(field), 0xFF):
			return "NPC damage reaction %s must be an unsigned byte" % field
	if not _is_unsigned(state.get("pending_damage"), 0xFFFF):
		return "NPC damage reaction pending_damage must be an unsigned word"
	return ""

static func _is_unsigned(value: Variant, maximum: int) -> bool:
	return typeof(value) == TYPE_INT and int(value) >= 0 and int(value) <= maximum

static func _has_marked_damage(state: Dictionary) -> bool:
	return (int(state.pending_damage) & 0x8000) != 0

static func _result(state: Dictionary, snap_to_grid: bool = false,
		apply_pending_damage: bool = false, play_sfx: int = -1) -> Dictionary:
	return {"ok": true, "state": state, "snap_to_grid": snap_to_grid,
		"apply_pending_damage": apply_pending_damage, "play_sfx": play_sfx}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
