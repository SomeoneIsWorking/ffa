class_name FfaFireHomingTargetSelector
extends RefCounted

## Mirrors bank01:$5626-$57eb for Fire's auto-target state.  The source does not choose the
## globally nearest NPC: it searches the facing-side half-plane first, then the opposite side only
## when that scan found nothing.  Scores are native unsigned 16-bit arithmetic, including overflow.

const FIRST_NPC_OBJECT := 0x07
const OBJECT_LIMIT := 0x14
const ELIGIBLE_COLLISION_CLASSES: Array[int] = [0x20, 0x90, 0xa0]

static func select(attack_position: Variant, attack_direction: Variant, targets: Variant) -> Dictionary:
	if not attack_position is Vector2i or attack_position.x < 0 or attack_position.x > 0xff or \
			attack_position.y < 0 or attack_position.y > 0xff:
		return _failure("Fire homing attack position must be unsigned source bytes")
	if typeof(attack_direction) != TYPE_INT or int(attack_direction) < 0 or int(attack_direction) > 0xff:
		return _failure("Fire homing attack direction must be an unsigned byte")
	if not targets is Array:
		return _failure("Fire homing targets must be an array")
	var indexed: Dictionary = {}
	for target_value in targets:
		if not target_value is Dictionary:
			return _failure("Fire homing target entries must be dictionaries")
		var target: Dictionary = target_value
		if typeof(target.get("object_id", null)) != TYPE_INT:
			return _failure("Fire homing target needs an integer object ID")
		var object_id := int(target.object_id)
		if object_id < 0 or object_id > 0xff:
			return _failure("Fire homing target object ID must be an unsigned byte")
		if object_id < FIRST_NPC_OBJECT or object_id >= OBJECT_LIMIT:
			continue
		if indexed.has(object_id):
			return _failure("Fire homing target list duplicates object ID $%02x" % object_id)
		indexed[object_id] = target
	var direction := int(attack_direction)
	if (direction & 0x01) != 0:
		return _select_preferred_half(attack_position, indexed, true, true)
	if (direction & 0x02) != 0:
		return _select_preferred_half(attack_position, indexed, true, false)
	if (direction & 0x04) != 0:
		return _select_preferred_half(attack_position, indexed, false, false)
	return _select_preferred_half(attack_position, indexed, false, true)

static func _select_preferred_half(attack_position: Vector2i, indexed: Dictionary, horizontal: bool,
		first_is_greater_or_equal: bool) -> Dictionary:
	var first := _scan_half(attack_position, indexed, horizontal, first_is_greater_or_equal)
	if not first.ok:
		return first
	if first.found:
		return first
	return _scan_half(attack_position, indexed, horizontal, not first_is_greater_or_equal)

static func _scan_half(attack_position: Vector2i, indexed: Dictionary, horizontal: bool,
		is_greater_or_equal: bool) -> Dictionary:
	var best_target: Dictionary = {}
	var best_score := 0xffff
	for object_id in range(FIRST_NPC_OBJECT, OBJECT_LIMIT):
		if not indexed.has(object_id):
			continue
		var target: Dictionary = indexed[object_id]
		var qualification := _qualify_target(target)
		if not qualification.ok:
			return qualification
		if not qualification.eligible:
			continue
		var target_position: Vector2i = qualification.position
		var target_primary := target_position.x if horizontal else target_position.y
		var attack_primary := attack_position.x if horizontal else attack_position.y
		if (target_primary >= attack_primary) != is_greater_or_equal:
			continue
		var target_secondary := target_position.y if horizontal else target_position.x
		var attack_secondary := attack_position.y if horizontal else attack_position.x
		var score := _source_score(abs(target_primary - attack_primary), abs(target_secondary - attack_secondary))
		## `sub_HL_DE` returns carry only when the existing best is strictly lower, so an equal
		## source score replaces it as this scan moves from object $07 through object $13.
		if score <= best_score:
			best_score = score
			best_target = target
	if best_target.is_empty():
		return {"ok": true, "found": false}
	return {"ok": true, "found": true, "target_id": int(best_target.object_id),
		"target_direction": int(best_target.direction), "target_position": best_target.runtime_position,
		"score": best_score}

static func _qualify_target(target: Dictionary) -> Dictionary:
	if typeof(target.get("direction", null)) != TYPE_INT:
		return _failure("Fire homing target needs an integer direction")
	var direction := int(target.direction)
	if direction < 0 or direction > 0xff:
		return _failure("Fire homing target direction must be an unsigned byte")
	if direction == 0xff:
		return {"ok": true, "eligible": false}
	if typeof(target.get("collision_flags", null)) != TYPE_INT:
		return _failure("Fire homing target needs integer collision flags")
	var collision_flags := int(target.collision_flags)
	if collision_flags < 0 or collision_flags > 0xff:
		return _failure("Fire homing target collision flags must be an unsigned byte")
	if (collision_flags & 0xf0) not in ELIGIBLE_COLLISION_CLASSES:
		return {"ok": true, "eligible": false}
	var position: Variant = target.get("runtime_position", null)
	if not position is Vector2i or position.x < 0 or position.x > 0xff or position.y < 0 or position.y > 0xff:
		return _failure("eligible Fire homing target needs unsigned source position bytes")
	return {"ok": true, "eligible": true, "position": position}

## call_01_5626/call_01_56e1 receive A=$01 from call_01_579c, so their bit-zero branch halves
## the selected axis before multiplying.  Both MultiplyHL_by_A calls and add HL,BC are 16-bit.
static func _source_score(primary_distance: int, secondary_distance: int) -> int:
	var weighted_primary := primary_distance >> 1
	return ((weighted_primary * weighted_primary) + (secondary_distance * secondary_distance)) & 0xffff

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
