class_name FfaVoxelModel
extends RefCounted

## Bounded reader for the MagicaVoxel files authored for the native world.
##
## The model file supplies occupancy and colour only. Placement and world-axis conversion belong to
## AuthoredVoxelProps, so a file cannot quietly become terrain or gameplay collision by being loaded.

const CHUNK_HEADER_BYTES := 12
const PALETTE_BYTES := 256 * 4


static func load_from_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("voxel model is missing: %s" % path)
	return parse(FileAccess.get_file_as_bytes(path), path)


static func parse(bytes: PackedByteArray, source_path: String = "memory") -> Dictionary:
	if bytes.size() < 8 or not _id_is(bytes, 0, "VOX "):
		return _failure("%s is not a MagicaVoxel file" % source_path)
	var cursor := 8
	var model_size := Vector3i.ZERO
	var have_size := false
	var voxels: Array[Dictionary] = []
	var occupancy: Dictionary = {}
	var have_voxels := false
	var palette: Array[Color] = []
	palette.resize(256)
	for index in range(palette.size()):
		palette[index] = Color.TRANSPARENT
	var have_palette := false

	while cursor + CHUNK_HEADER_BYTES <= bytes.size():
		var chunk_start := cursor
		var content_size := _u32(bytes, cursor + 4)
		cursor += CHUNK_HEADER_BYTES
		var content_end := cursor + content_size
		if content_end > bytes.size():
			return _failure("%s has a chunk past EOF" % source_path)
		if _id_is(bytes, chunk_start, "SIZE") and not have_size:
			if content_size < 12:
				return _failure("%s has a truncated SIZE chunk" % source_path)
			model_size = Vector3i(_u32(bytes, cursor), _u32(bytes, cursor + 4),
				_u32(bytes, cursor + 8))
			if model_size.x <= 0 or model_size.y <= 0 or model_size.z <= 0 or \
				model_size.x > 256 or model_size.y > 256 or model_size.z > 256:
				return _failure("%s declares an invalid model size %s" % [source_path, model_size])
			have_size = true
		elif _id_is(bytes, chunk_start, "XYZI") and not have_voxels:
			if content_size < 4:
				return _failure("%s has a truncated XYZI chunk" % source_path)
			var count := _u32(bytes, cursor)
			if count == 0 or count > 256 * 256 * 256 or 4 + count * 4 > content_size:
				return _failure("%s has an invalid XYZI voxel count %d" % [source_path, count])
			for index in range(count):
				var offset := cursor + 4 + index * 4
				var voxel := {
					"x": int(bytes[offset]),
					"y": int(bytes[offset + 1]),
					"z": int(bytes[offset + 2]),
					"color": int(bytes[offset + 3]),
				}
				if int(voxel.color) == 0:
					return _failure("%s uses transparent palette index 0 for a solid voxel" % source_path)
				voxels.append(voxel)
				occupancy[Vector3i(voxel.x, voxel.y, voxel.z)] = true
			have_voxels = true
		elif _id_is(bytes, chunk_start, "RGBA") and not have_palette:
			if content_size < PALETTE_BYTES:
				return _failure("%s has a truncated RGBA chunk" % source_path)
			for index in range(255):
				var offset := cursor + index * 4
				palette[index + 1] = Color(float(bytes[offset]) / 255.0,
					float(bytes[offset + 1]) / 255.0, float(bytes[offset + 2]) / 255.0,
					float(bytes[offset + 3]) / 255.0)
			have_palette = true
		cursor = content_end

	if not have_size or not have_voxels:
		return _failure("%s has no bounded SIZE/XYZI model" % source_path)
	if not have_palette:
		return _failure("%s has no RGBA palette" % source_path)
	for voxel in voxels:
		if voxel.x >= model_size.x or voxel.y >= model_size.y or voxel.z >= model_size.z:
			return _failure("%s contains a voxel outside its declared size" % source_path)
	return {
		"ok": true,
		"source_path": source_path,
		"size": model_size,
		"voxels": voxels,
		"occupancy": occupancy,
		"palette": palette,
	}


static func _id_is(bytes: PackedByteArray, offset: int, expected: String) -> bool:
	if offset < 0 or offset + expected.length() > bytes.size():
		return false
	for index in expected.length():
		if int(bytes[offset + index]) != expected.unicode_at(index):
			return false
	return true


static func _u32(bytes: PackedByteArray, offset: int) -> int:
	return int(bytes[offset]) | (int(bytes[offset + 1]) << 8) | \
		(int(bytes[offset + 2]) << 16) | (int(bytes[offset + 3]) << 24)


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
