class_name FfaFireHomingSteering
extends RefCounted

## Mirrors bank01:$581e-$5902.  State 5 converts the selected target's live raw position and
## direction into state 6's control byte plus its table-pattern index; table-driven movement stays
## with the later state-6 owner.

static func begin(attack_position: Variant, target_position: Variant, target_direction: Variant) -> Dictionary:
	if not _is_source_position(attack_position):
		return _failure("Fire homing attack position must be unsigned source bytes")
	if not _is_source_position(target_position):
		return _failure("Fire homing target position must be unsigned source bytes")
	if typeof(target_direction) != TYPE_INT or int(target_direction) < 0 or int(target_direction) > 0xff:
		return _failure("Fire homing target direction must be an unsigned byte")
	var direction := int(target_direction)
	if direction == 0xff:
		return {"ok": true, "target_lost": true}
	var attack: Vector2i = attack_position
	var target: Vector2i = target_position
	var delta_y := ((target.y >> 1) - (attack.y >> 1)) & 0xff
	var delta_x := ((target.x >> 1) - (attack.x >> 1)) & 0xff
	var transformed := _transform_delta(delta_y, delta_x, direction)
	var transformed_y := int(transformed.y)
	var transformed_x := int(transformed.x)
	var control := (direction & 0x0f) | int(transformed.control_bits)
	var pattern_index := _pattern_index(transformed_y, transformed_x)
	if pattern_index == 0:
		var direction_low := direction & 0x0f
		control = direction_low | (direction_low << 4)
	return {"ok": true, "target_lost": false, "control": control,
		"pattern_index": pattern_index, "delta": Vector2i(transformed_x, transformed_y)}

static func _transform_delta(delta_y: int, delta_x: int, target_direction: int) -> Dictionary:
	if (target_direction & 0x01) != 0:
		var x_primary := delta_x
		return {"x": delta_y, "y": x_primary,
			"control_bits": 0x20 if _is_negative_byte(x_primary) else 0x10}
	if (target_direction & 0x02) != 0:
		var negated_x := _negate_byte(delta_x)
		return {"x": negated_x, "y": delta_y,
			"control_bits": 0x40 if _is_negative_byte(delta_y) else 0x80}
	if (target_direction & 0x04) != 0:
		var negated_primary := _negate_byte(delta_x)
		var negated_secondary := _negate_byte(delta_y)
		return {"x": negated_secondary, "y": negated_primary,
			"control_bits": 0x10 if _is_negative_byte(negated_primary) else 0x20}
	return {"x": delta_x, "y": delta_y,
		"control_bits": 0x20 if _is_negative_byte(delta_y) else 0x10}

## `$58bb` treats its D operand as signed only for the absolute value and branch, while the
## following `cp A,E` is an unsigned byte comparison.  Preserve that order, including $80's
## two's-complement fixed point and the later two logical shifts.
static func _pattern_index(delta_y: int, delta_x: int) -> int:
	var absolute_y := _absolute_byte(delta_y)
	var speed_input: int
	if absolute_y < delta_x:
		speed_input = absolute_y >> 1
	elif _is_negative_byte(delta_x):
		speed_input = _absolute_byte(delta_x) >> 1
	else:
		speed_input = delta_x
	return speed_input >> 2

static func _is_source_position(value: Variant) -> bool:
	return value is Vector2i and value.x >= 0 and value.x <= 0xff and value.y >= 0 and value.y <= 0xff

static func _is_negative_byte(value: int) -> bool:
	return (value & 0x80) != 0

static func _negate_byte(value: int) -> int:
	return (-value) & 0xff

static func _absolute_byte(value: int) -> int:
	return _negate_byte(value) if _is_negative_byte(value) else value

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
