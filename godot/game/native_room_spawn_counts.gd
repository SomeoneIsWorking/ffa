class_name FfaNativeRoomSpawnCounts
extends RefCounted

## Exact count selection from spawnNpcsFromTable at bank03:$4506.
##
## Random ownership stays with the enclosing room-spawn transaction. This owner only maps the
## already-consumed byte to its inclusive source count range.

static func resolve(column: Variant, random_byte: Variant = null) -> Dictionary:
	if not column is Dictionary:
		return _failure("room spawn count requires a decoded column")
	var minimum := int(column.get("min_count", -1))
	var maximum := int(column.get("max_count", -1))
	if minimum < 0 or maximum < minimum or maximum > 0xFF:
		return _failure("room spawn count range is invalid")
	if minimum == maximum:
		return {"ok": true, "count": minimum, "consumes_random": false}
	if typeof(random_byte) != TYPE_INT or int(random_byte) < 0 or int(random_byte) > 0xFF:
		return _failure("variable room spawn count requires one random byte")
	var range_size := maximum - minimum + 1
	return {"ok": true, "count": minimum + (int(random_byte) * range_size >> 8),
		"consumes_random": true, "random_byte": int(random_byte)}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
