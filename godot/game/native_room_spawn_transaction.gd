class_name FfaNativeRoomSpawnTransaction
extends RefCounted

const SpawnDecoder = preload("res://godot/assets/ffa_npc_spawn_decoder.gd")
const Counts = preload("res://godot/game/native_room_spawn_counts.gd")
const Coordinates = preload("res://godot/game/native_room_spawn_coordinates.gd")

var validation_error := ""
var _rows: Array = []
var _random: RefCounted

func _init(npc_spawn_table: Dictionary, random_state: RefCounted) -> void:
	validation_error = SpawnDecoder.validate(npc_spawn_table)
	if validation_error.is_empty():
		_rows = npc_spawn_table.rows
	if random_state == null or not random_state.has_method("next_byte"):
		validation_error = "room spawn transaction requires the shared FFA random owner"
	else:
		_random = random_state

func execute(activation: Dictionary, player_tile: Vector2i, placement_query: Callable,
		actor_factory: Callable) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if not placement_query.is_valid() or not actor_factory.is_valid():
		return _failure("room spawn transaction requires placement and actor factory callbacks")
	var room: Variant = activation.get("room", null)
	var types: Variant = activation.get("spawn_types", null)
	var columns: Variant = activation.get("spawn_columns", null)
	var table_index := int(activation.get("table_index", -1))
	if not room is Vector2i or not types is PackedByteArray or types.size() != SpawnDecoder.COLUMNS_PER_ROW or \
			not columns is PackedByteArray or table_index < 0 or table_index >= _rows.size():
		return _failure("room spawn activation is incomplete")
	var requests: Array[Dictionary] = []
	for column_value in columns:
		var column_index := int(column_value)
		if column_index < 0 or column_index >= SpawnDecoder.COLUMNS_PER_ROW:
			return _failure("room spawn activation names an invalid column")
		var column: Dictionary = _rows[table_index][column_index]
		var count_roll: Variant = null
		if int(column.min_count) != int(column.max_count):
			var roll: Dictionary = _random.next_byte()
			if not roll.ok:
				return _failure("room spawn count roll failed: %s" % roll.error)
			count_roll = int(roll.value)
		var count := Counts.resolve(column, count_roll)
		if not count.ok:
			return count
		for spawn_index in int(count.count):
			var tile := _tile_for_spawn(int(types[column_index]), column, spawn_index, player_tile, placement_query)
			if not tile.ok:
				return tile
			var coordinates := Coordinates.to_authored_xz(room, tile.source_tile)
			if not coordinates.ok:
				return coordinates
			var request := {"npc_type": int(types[column_index]), "column": column_index,
				"source_tile": tile.source_tile, "position_xz": coordinates.position_xz}
			var created: Variant = actor_factory.call(request)
			if not created is Dictionary or not bool(created.get("ok", false)):
				return _failure("room spawn actor factory refused column %d spawn %d" % [column_index, spawn_index])
			requests.append(request)
	return {"ok": true, "room": room, "requests": requests}

func _tile_for_spawn(npc_type: int, column: Dictionary, spawn_index: int, player_tile: Vector2i,
		placement_query: Callable) -> Dictionary:
	var locations: Array = column.locations
	if spawn_index < locations.size():
		return {"ok": true, "source_tile": locations[spawn_index]}
	if not bool(column.random_location):
		return _failure("room spawn count exceeds fixed source locations")
	while true:
		var tile := _random_tile()
		if not tile.ok:
			return tile
		var placement: Variant = placement_query.call(npc_type, tile.source_tile, player_tile)
		if placement is Dictionary and bool(placement.get("ok", false)) and bool(placement.get("allowed", false)):
			return tile
	return _failure("room random placement loop terminated unexpectedly")

func _random_tile() -> Dictionary:
	var x: Dictionary = _random.next_byte()
	while x.ok and (int(x.value) & 0x0F) == 0x0F:
		x = _random.next_byte()
	if not x.ok:
		return _failure("room random X tile roll failed")
	var y: Dictionary = _random.next_byte()
	while y.ok and (int(y.value) & 0x0F) >= 0x0B:
		y = _random.next_byte()
	if not y.ok:
		return _failure("room random Y tile roll failed")
	return {"ok": true, "source_tile": Vector2i((int(x.value) & 0x0F) + 2, (int(y.value) & 0x0F) + 2)}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
