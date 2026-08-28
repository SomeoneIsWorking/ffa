class_name FfaAuthoredPropDocument
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")


static func load_from_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("authored prop source is missing: %s" % path)
	return parse_text(FileAccess.get_file_as_string(path), path)


static func parse_text(text: String, source_path: String = "native-props.txt") -> Dictionary:
	var entries: Array[Dictionary] = []
	for line_number in range(text.split("\n").size()):
		var raw_line: String = text.split("\n")[line_number]
		var comment_start := raw_line.find("#")
		var content: String = (raw_line if comment_start < 0 else raw_line.substr(0, comment_start)).strip_edges()
		if content.is_empty():
			continue
		var fields: PackedStringArray = content.replace("\t", " ").split(" ", false)
		if fields.size() != 5 or fields[0] != "prop":
			return _failure("%s:%d: prop needs model, x, y, and z" % [source_path, line_number + 1])
		var model_name := fields[1]
		if model_name.is_empty() or model_name.contains("/") or model_name.contains("\\") or \
			model_name.get_extension() != "":
			return _failure("%s:%d: prop model must be a bare .vox name" % [source_path, line_number + 1])
		var coordinates: Array[float] = []
		for field_index in range(2, 5):
			if not fields[field_index].is_valid_float():
				return _failure("%s:%d: prop coordinate is not a number" % [source_path, line_number + 1])
			var coordinate := fields[field_index].to_float()
			if not is_finite(coordinate) or coordinate < 0.0 or not VoxelScale.is_aligned(coordinate):
				return _failure("%s:%d: prop coordinates must be finite, non-negative, and 1/16 aligned" %
					[source_path, line_number + 1])
			coordinates.append(coordinate)
		entries.append({
			"model": model_name,
			"position": Vector3(coordinates[0], coordinates[1], coordinates[2]),
		})
	if entries.is_empty():
		return _failure("%s contains no authored props" % source_path)
	return {"ok": true, "entries": entries, "source_path": source_path}


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
