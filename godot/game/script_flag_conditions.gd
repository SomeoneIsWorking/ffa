class_name FfaScriptFlagConditions
extends RefCounted

## Shared FFA sIF_FLAG condition evaluator.
##
## Each byte names flag 0..127 in its low seven bits. Bit 7 requires that flag to be clear;
## without it the flag must be set. This is the polarity implemented by bank00:testScriptFlag:
## its zero result means the encoded condition passed. Consumers decide whether an empty condition list is valid:
## unconditional room setup accepts one, while the explicit IfFlags command does not.

static func matches(progression: RefCounted, raw_conditions: Variant,
		require_conditions: bool = false) -> Dictionary:
	if progression == null or not progression.has_method("get_script_flag"):
		return _failure("script flag conditions require the progression owner")
	if not raw_conditions is Array and not raw_conditions is PackedByteArray:
		return _failure("IfFlags conditions must be an array of unsigned bytes")
	if require_conditions and raw_conditions.is_empty():
		return _failure("IfFlags requires at least one condition")
	for raw_condition in raw_conditions:
		if typeof(raw_condition) != TYPE_INT or int(raw_condition) < 0 or int(raw_condition) > 0xFF:
			return _failure("IfFlags conditions must be unsigned bytes")
		var encoded := int(raw_condition)
		var flag_result: Dictionary = progression.get_script_flag(encoded & 0x7F)
		if not flag_result.ok:
			return flag_result
		var requires_set := (encoded & 0x80) == 0
		if bool(flag_result.set) != requires_set:
			return {"ok": true, "matched": false, "condition": encoded}
	return {"ok": true, "matched": true}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
