class_name FfaNativeRoomNpcSpawns
extends RefCounted

## Holds the exact three room-local NPC types selected by setNpcSpawnTable.
##
## A room activation supplies the sSET_NPC_TYPES operand.  This owner consumes the shared FFA
## random sequence in source column order and publishes the retained types used later by the
## death-chest transaction.  It deliberately has no fallback to an authored actor list.

const SpawnDecoder = preload("res://godot/assets/ffa_npc_spawn_decoder.gd")

var active_table_index := -1
var active_types := PackedByteArray()
var validation_error := ""
var _rows: Array = []
var _random: RefCounted

func _init(decoded_table: Dictionary, random_state: RefCounted) -> void:
	validation_error = SpawnDecoder.validate(decoded_table)
	if validation_error.is_empty():
		_rows = decoded_table.rows
	if random_state == null or not random_state.has_method("next_byte"):
		validation_error = "room NPC spawns require the shared FFA random owner"
	else:
		_random = random_state

func activate(table_index: int) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if table_index < 0 or table_index >= _rows.size():
		return _failure("room NPC spawn table index %d is outside 0..%d" %
			[table_index, _rows.size() - 1])
	var selected := PackedByteArray()
	var rolls := PackedByteArray()
	for column_index in SpawnDecoder.COLUMNS_PER_ROW:
		var random_result: Dictionary = _random.next_byte()
		if not random_result.ok or not random_result.has("value"):
			return _failure("room NPC spawn random sequence failed at column %d" % column_index)
		var random_byte := int(random_result.value)
		if random_byte < 0 or random_byte > 0xFF:
			return _failure("room NPC spawn random sequence returned a non-byte at column %d" % column_index)
		var column: Dictionary = _rows[table_index][column_index]
		var choices: PackedByteArray = column.choices
		selected.append(int(choices[random_byte & 0x03]))
		rolls.append(random_byte)
	active_table_index = table_index
	active_types = selected
	return {"ok": true, "table_index": active_table_index, "spawn_types": active_types.duplicate(),
		"random_bytes": rolls}

func clear() -> void:
	active_table_index = -1
	active_types = PackedByteArray()

func has_active_room() -> bool:
	return active_table_index >= 0 and active_types.size() == SpawnDecoder.COLUMNS_PER_ROW

func current_types() -> Dictionary:
	if not has_active_room():
		return _failure("room NPC spawn types are not active")
	return {"ok": true, "table_index": active_table_index, "spawn_types": active_types.duplicate()}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
