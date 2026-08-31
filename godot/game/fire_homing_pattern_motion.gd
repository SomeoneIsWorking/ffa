class_name FfaFireHomingPatternMotion
extends RefCounted

const AttackFrameDecoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")

## Mirrors bank01:$5903-$59c9 after state 5 has selected `wCF5E` and `wCF48`.  It exposes one
## decoded E/D pattern step and the direction byte passed to moveGridlessObject; collision, screen
## removal, and the next state-5 selection are deliberately composed by the attack-object owner.

static func advance(pattern_set: Variant, pattern_index: Variant, step_index: Variant,
		control: Variant) -> Dictionary:
	var pattern_error := AttackFrameDecoder.validate_fire_homing_patterns(pattern_set)
	if not pattern_error.is_empty():
		return _failure(pattern_error)
	if typeof(pattern_index) != TYPE_INT or int(pattern_index) < 0 or \
			int(pattern_index) >= AttackFrameDecoder.FIRE_HOMING_PATTERN_COUNT:
		return _failure("Fire homing pattern index is outside the source table")
	if typeof(step_index) != TYPE_INT or int(step_index) < 0:
		return _failure("Fire homing pattern step index must be non-negative")
	if typeof(control) != TYPE_INT or int(control) < 0 or int(control) > 0xff:
		return _failure("Fire homing control must be an unsigned byte")
	var patterns: Array = pattern_set.patterns
	var pattern: Dictionary = patterns[int(pattern_index)]
	var steps: Array = pattern.steps
	if int(step_index) == steps.size():
		return {"ok": true, "reselect_target": true}
	if int(step_index) > steps.size():
		return _failure("Fire homing pattern step is past its source terminator")
	var source_step: Vector2i = steps[int(step_index)]
	var displacement := _transform_step(source_step, int(control))
	return {"ok": true, "reselect_target": false, "next_step": int(step_index) + 1,
		"displacement": displacement, "movement_direction": (int(control) & 0x0f) | 0x10}

## The source loads E then D, then transforms D/E through the low target-direction bits and high
## steering bits in `$5939-$5991`. Keep that byte-level order instead of assigning a generic angle.
static func _transform_step(source_step: Vector2i, control: int) -> Vector2i:
	var d := source_step.y
	var e := source_step.x
	if (control & 0x01) != 0:
		if ((control >> 4) & 0x04) != 0:
			d = -d
	elif (control & 0x02) != 0:
		if ((control >> 4) & 0x08) != 0:
			e = -e
		else:
			d = -d
			e = -e
	elif (control & 0x04) != 0:
		var old_d := d
		var old_e := e
		d = -old_e
		e = -old_d if ((control >> 4) & 0x02) != 0 else old_d
	else:
		var old_d := d
		d = e
		e = old_d if ((control >> 4) & 0x01) != 0 else -old_d
	return Vector2i(e, d)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
