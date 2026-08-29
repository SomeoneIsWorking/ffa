extends RefCounted

const ROOM_WIDTH := 10
const ROOM_HEIGHT := 8
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

var file_path: String
var lines: PackedStringArray
var levels: Array[Array] = []
var level_line_by_row: Dictionary = {}
var climbs: Array[Dictionary] = []
var error_message: String = ""

static func load_from_file(path: String):
	if not FileAccess.file_exists(path):
		return null
	var document = preload("res://godot/world/terrain_document.gd").new()
	document.file_path = path
	document.lines = FileAccess.get_file_as_string(path).split("\n")
	for row_index in range(ROOM_HEIGHT):
		var row: Array[float] = []
		for _column in range(ROOM_WIDTH):
			row.append(-1.0)
		document.levels.append(row)

	for line_index in range(document.lines.size()):
		var fields: PackedStringArray = document.lines[line_index].strip_edges().replace("\t", " ").split(" ", false)
		if fields.is_empty():
			continue
		if fields[0] == "climb":
			var climb: Variant = document._parse_climb(fields)
			if climb == null:
				return null
			document.climbs.append(climb)
			continue
		if fields.size() < ROOM_WIDTH + 2 or fields[0] != "level-row":
			continue
		var row_index := int(fields[1])
		if row_index < 0 or row_index >= ROOM_HEIGHT:
			continue
		document.level_line_by_row[row_index] = line_index
		for column in range(ROOM_WIDTH):
			var token: String = fields[column + 2]
			document.levels[row_index][column] = -1.0 if token == "." else float(token)
	return document

func _parse_climb(fields: PackedStringArray):
	if fields.size() != 12:
		error_message = "climb record needs twelve fields"
		return null
	var values: Array[float] = []
	for index in range(1, fields.size()):
		if not fields[index].is_valid_float():
			error_message = "climb record has a non-numeric field"
			return null
		values.append(fields[index].to_float())
	for value in values.slice(0, 10):
		if not is_finite(value) or not VoxelScale.is_aligned(value):
			error_message = "climb endpoints and levels must be finite and 1/16 aligned"
			return null
	if not is_finite(values[10]) or values[10] <= 0.0:
		error_message = "climb half-width must be positive and finite"
		return null
	return {
		"guest_start": Vector2(values[0], values[1]),
		"guest_end": Vector2(values[2], values[3]),
		"world_start": Vector2(values[4], values[5]),
		"world_end": Vector2(values[6], values[7]),
		"bottom_level": int(values[8]),
		"top_level": int(values[9]),
		"half_width": values[10],
	}

func level_at(column: int, row: int) -> float:
	if column < 0 or column >= ROOM_WIDTH or row < 0 or row >= ROOM_HEIGHT:
		return -1.0
	return levels[row][column]

func set_level(column: int, row: int, value: float) -> void:
	if column < 0 or column >= ROOM_WIDTH or row < 0 or row >= ROOM_HEIGHT:
		return
	levels[row][column] = value

func save() -> Error:
	var output := lines.duplicate()
	for row in range(ROOM_HEIGHT):
		var fields: Array[String] = ["level-row", str(row)]
		for column in range(ROOM_WIDTH):
			var value: float = levels[row][column]
			fields.append("." if value < 0.0 else _format_number(value))
		if level_line_by_row.has(row):
			output[level_line_by_row[row]] = " ".join(fields)
		else:
			output.append(" ".join(fields))
	var file := FileAccess.open(file_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string("\n".join(output))
	return OK

func _format_number(value: float) -> String:
	if is_equal_approx(value, round(value)):
		return str(int(round(value)))
	return String.num(value, 4).strip_edges()
