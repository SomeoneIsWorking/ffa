class_name FfaAuthoredWorldTopology
extends RefCounted

## Map-wide source for the hand-authored Godot world.
##
## Room files own the editable, cell-level floor surfaces.  The map file owns named support
## polygons in the same source coordinate system.  Keeping those two authorities separate lets
## the editor continue to edit one room while the runtime and preview consume one continuous map.
## No reference ROM or generated geometry is opened here.

const TerrainDocumentClass = preload("res://godot/world/terrain_document.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

const ROOM_WIDTH: int = TerrainDocumentClass.ROOM_WIDTH
const ROOM_HEIGHT: int = TerrainDocumentClass.ROOM_HEIGHT
const VOXELS_PER_CELL: int = VoxelScale.VOXELS_PER_CELL
const VOXEL_SIZE: float = VoxelScale.VOXEL_SIZE
const GEOMETRY_EPSILON := 0.00001

var map_index: int = 0
var source_path := ""
var error_message := ""
var spawn_position: Variant = null

var _room_documents: Dictionary = {}
var _supports: Array[Dictionary] = []
var _support_by_name: Dictionary = {}
var _room_keys: Dictionary = {}
var _support_voxels: Array[Dictionary] = []
var _climbs: Array[Dictionary] = []


static func load_from_directory(directory_path: String, requested_map: int = 0):
	var topology = load("res://godot/world/authored_world_topology.gd").new()
	if not topology._load(directory_path, requested_map):
		return null
	return topology


func room_keys() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for key in _room_keys:
		result.append(key)
	result.sort_custom(func(left: Vector2i, right: Vector2i) -> bool:
		if left.y == right.y:
			return left.x < right.x
		return left.y < right.y
	)
	return result


func room_document(room: Vector2i):
	return _room_documents.get(room)


func supports() -> Array[Dictionary]:
	return _supports.duplicate(true)

func climbs() -> Array[Dictionary]:
	return _climbs.duplicate(true)


func support(name: String):
	return _support_by_name.get(name)


func authored_spawn() -> Variant:
	return spawn_position

func room_for_position(source_position: Vector3) -> Variant:
	if not source_position.is_finite() or source_position.x < 0.0 or source_position.z < 0.0:
		return null
	return Vector2i(floori(source_position.x / float(ROOM_WIDTH)),
		floori(source_position.z / float(ROOM_HEIGHT)))

## Convert an aligned authored map position into the unsigned source pixels consumed by the FFA
## NPC selector. Room dimensions are part of the hand-authored map contract: ten source cells by
## eight source cells, with sixteen shared voxels per cell.
func source_pixel_position(source_position: Vector3) -> Variant:
	if not source_position.is_finite() or source_position.x < 0.0 or source_position.z < 0.0:
		return null
	var room: Variant = room_for_position(source_position)
	if not room is Vector2i:
		return null
	var local_x := (source_position.x - float(room.x * ROOM_WIDTH)) * float(VOXELS_PER_CELL)
	var local_z := (source_position.z - float(room.y * ROOM_HEIGHT)) * float(VOXELS_PER_CELL)
	var pixel_x := roundi(local_x)
	var pixel_y := roundi(local_z)
	if pixel_x < 0 or pixel_x > 0xFF or pixel_y < 0 or pixel_y > 0xFF:
		return null
	return Vector2i(pixel_x, pixel_y)


func supports_touching_room(room: Vector2i) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for candidate in _supports:
		if _support_touches_room(candidate, room):
			result.append(candidate)
	return result


## Return room-owned levels in source/map coordinates.  Support polygons stay separate because
## their outlines are not rectangular cells and must be rasterized as actual 1/16 voxels.
func room_floor_levels() -> Dictionary:
	var result: Dictionary = {}
	for room in _room_documents:
		var document: RefCounted = _room_documents[room]
		for row in range(ROOM_HEIGHT):
			for column in range(ROOM_WIDTH):
				var level: float = document.level_at(column, row)
				if level < 0.0:
					continue
				result[Vector2i(room.x * ROOM_WIDTH + column, room.y * ROOM_HEIGHT + row)] = level
	return result


## Walk-space query.  Source-projected supports remain queried at their source footprint; their
## presentation Z is transformed only by project_position(), matching the authored format.
func floor_level_at(source_position: Vector3, maximum_level: float = INF):
	if not is_finite(source_position.x) or not is_finite(source_position.z) or \
		 (not is_finite(maximum_level) and maximum_level != INF):
		return null
	if source_position.x < 0.0 or source_position.z < 0.0:
		return null
	var room := Vector2i(floori(source_position.x / float(ROOM_WIDTH)), floori(source_position.z / float(ROOM_HEIGHT)))
	var document: RefCounted = _room_documents.get(room)
	var local_x := source_position.x - float(room.x * ROOM_WIDTH)
	var local_z := source_position.z - float(room.y * ROOM_HEIGHT)
	var best: Variant = null
	if document != null:
		var cell_level: float = document.level_at(floori(local_x), floori(local_z))
		if cell_level >= 0.0 and cell_level <= maximum_level:
			best = cell_level
	for candidate in _supports:
		if candidate.level > maximum_level or not _contains(candidate.points, Vector2(source_position.x, source_position.z)):
			continue
		if best == null or candidate.level > float(best):
			best = candidate.level
	return best


## Project a source-space walk position into the authored presentation surface.
func project_position(source_position: Vector3) -> Variant:
	var level: Variant = floor_level_at(source_position)
	if level == null:
		return null
	var result := source_position
	result.y = float(level)
	for candidate in _supports:
		if candidate.level != float(level) or not _contains(candidate.points, Vector2(source_position.x, source_position.z)):
			continue
		if candidate.source_projected:
			result.z += candidate.level
		break
	return result


## One entry per occupied visual voxel of every map-wide support.  The dictionary is deduplicated
## in world voxel coordinates and keeps the highest authored support when outlines overlap.
func support_voxels() -> Array[Dictionary]:
	return _support_voxels.duplicate(true)


## Every cell touched by a room floor or a support is returned once.  This is intentionally a
## coarse connectivity census; exact movement still uses floor_level_at() at the requested point.
func walkable_cells() -> Dictionary:
	var result := room_floor_levels()
	for voxel in _support_voxels:
		var source_cell: Vector2i = voxel.source_cell
		var current: Variant = result.get(source_cell)
		if current == null or voxel.level > float(current):
			result[source_cell] = voxel.level
	return result


## Return connected source-cell component sizes in descending order.  This is an authoring
## diagnostic, not a replacement for the exact floor query: it proves that a room extension joins
## the existing walk space while retaining the intentional elevated support islands as separate
## components until an authored climb or landing connects them.
func walkable_component_sizes() -> Array[int]:
	var remaining: Dictionary = walkable_cells()
	var sizes: Array[int] = []
	var offsets := [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
	while not remaining.is_empty():
		var start: Vector2i = remaining.keys()[0]
		remaining.erase(start)
		var frontier: Array[Vector2i] = [start]
		var frontier_index := 0
		var component_size := 0
		while frontier_index < frontier.size():
			var cell: Vector2i = frontier[frontier_index]
			frontier_index += 1
			component_size += 1
			for offset in offsets:
				var neighbour: Vector2i = cell + offset
				if not remaining.has(neighbour):
					continue
				remaining.erase(neighbour)
				frontier.append(neighbour)
		sizes.append(component_size)
	sizes.sort()
	sizes.reverse()
	return sizes


func _load(directory_path: String, requested_map: int) -> bool:
	map_index = requested_map
	var directory := DirAccess.open(directory_path)
	if directory == null:
		error_message = "cannot open authored terrain directory %s" % directory_path
		return false

	var map_filename := "%02x-map.terrain" % map_index
	var map_file := directory_path.path_join(map_filename)
	if not FileAccess.file_exists(map_file):
		error_message = "missing map-wide support source %s" % map_file
		return false

	for filename in directory.get_files():
		var room: Variant = _room_key(filename, map_index)
		if room == null:
			continue
		var path := directory_path.path_join(filename)
		var document = TerrainDocumentClass.load_from_file(path)
		if document == null:
			error_message = "could not read room terrain %s" % path
			return false
		_room_documents[room] = document
		_room_keys[room] = true
		for climb in document.climbs:
			var global_climb: Dictionary = climb.duplicate(true)
			var room_offset := Vector2(room.x * ROOM_WIDTH, room.y * ROOM_HEIGHT)
			global_climb.world_start = climb.world_start + room_offset
			global_climb.world_end = climb.world_end + room_offset
			_climbs.append(global_climb)

	if not _parse_map_file(map_file):
		return false
	var native_start_file := directory_path.get_base_dir().path_join("native-start.txt")
	if FileAccess.file_exists(native_start_file) and not _parse_spawn_file(native_start_file):
		return false
	_build_support_voxels()
	return true


func _parse_map_file(path: String) -> bool:
	var lines := FileAccess.get_file_as_string(path).split("\n")
	for line_index in range(lines.size()):
		var raw_line: String = lines[line_index]
		var comment_start := raw_line.find("#")
		var content: String = (raw_line if comment_start < 0 else raw_line.substr(0, comment_start)).strip_edges()
		if content.is_empty():
			continue
		var fields: PackedStringArray = content.replace("\t", " ").split(" ", false)
		if fields[0] == "support":
			var candidate = _parse_support(fields, path, line_index + 1)
			if candidate == null:
				return false
			_supports.append(candidate)
			_support_by_name[candidate.name] = candidate
			_add_support_rooms(candidate)
		elif fields[0] == "spawn":
			if not _parse_spawn(fields, path, line_index + 1):
				return false
		else:
			error_message = "%s:%d: map source accepts support and spawn records" % [path, line_index + 1]
			return false
	if _supports.is_empty():
		error_message = "%s contains no support records" % path
		return false
	source_path = path
	return true


func _parse_spawn_file(path: String) -> bool:
	var lines := FileAccess.get_file_as_string(path).split("\n")
	for line_index in range(lines.size()):
		var raw_line: String = lines[line_index]
		var comment_start := raw_line.find("#")
		var content: String = (raw_line if comment_start < 0 else raw_line.substr(0, comment_start)).strip_edges()
		if content.is_empty():
			continue
		var fields: PackedStringArray = content.replace("\t", " ").split(" ", false)
		if fields[0] != "spawn" or not _parse_spawn(fields, path, line_index + 1):
			if error_message.is_empty():
				error_message = "%s:%d: start source accepts one spawn record" % [path, line_index + 1]
			return false
	return true


func _parse_spawn(fields: PackedStringArray, path: String, line_number: int) -> bool:
	if spawn_position != null or fields.size() != 4 or not fields[1].is_valid_float() or \
		 not fields[2].is_valid_float() or not fields[3].is_valid_float():
		error_message = "%s:%d: spawn needs exactly x z level numbers and may appear once" % [path, line_number]
		return false
	var position := Vector3(fields[1].to_float(), fields[3].to_float(), fields[2].to_float())
	if not is_finite(position.x) or not is_finite(position.y) or not is_finite(position.z) or \
		 position.x < 0.0 or position.z < 0.0 or not VoxelScale.is_aligned(position.x) or \
		 not VoxelScale.is_aligned(position.y) or not VoxelScale.is_aligned(position.z):
		error_message = "%s:%d: spawn coordinates must be finite, non-negative, and 1/16 aligned" % [path, line_number]
		return false
	spawn_position = position
	return true


func _parse_support(fields: PackedStringArray, path: String, line_number: int):
	if fields.size() < 10 or fields[0] != "support":
		error_message = "%s:%d: support needs a name, level, wall, and at least three points" % [path, line_number]
		return null
	var name := fields[1]
	if name.is_empty() or _support_by_name.has(name):
		error_message = "%s:%d: duplicate or empty support name" % [path, line_number]
		return null
	if not fields[2].begins_with("level=") or not fields[3].begins_with("wall=$"):
		error_message = "%s:%d: support needs level=N then wall=$NN" % [path, line_number]
		return null
	var level_text := fields[2].substr(6)
	var wall_text := fields[3].substr(6)
	if not level_text.is_valid_float() or not wall_text.is_valid_hex_number():
		error_message = "%s:%d: support level or wall is malformed" % [path, line_number]
		return null
	var level := level_text.to_float()
	var wall := wall_text.hex_to_int()
	if not is_finite(level) or wall < 0 or wall > 255 or not VoxelScale.is_aligned(level):
		error_message = "%s:%d: support level must be finite and aligned to 1/16" % [path, line_number]
		return null

	var source_projected := false
	var closure := "skirts"
	var coordinate_start := 4
	while coordinate_start < fields.size() and fields[coordinate_start].contains("="):
		var option: String = fields[coordinate_start]
		if option.begins_with("projection="):
			var projection := option.substr(11)
			if projection == "source":
				source_projected = true
			elif projection != "world":
				error_message = "%s:%d: projection must be source or world" % [path, line_number]
				return null
		elif option.begins_with("closure="):
			closure = option.substr(8)
			if closure != "skirts" and closure != "facades":
				error_message = "%s:%d: closure must be skirts or facades" % [path, line_number]
				return null
		else:
			error_message = "%s:%d: unknown support option %s" % [path, line_number, option]
			return null
		coordinate_start += 1
	if fields.size() - coordinate_start < 6 or (fields.size() - coordinate_start) % 2 != 0:
		error_message = "%s:%d: support outline needs at least three x/z pairs" % [path, line_number]
		return null

	var points: Array[Vector2] = []
	for index in range(coordinate_start, fields.size(), 2):
		if not fields[index].is_valid_float() or not fields[index + 1].is_valid_float():
			error_message = "%s:%d: support outline has an invalid coordinate" % [path, line_number]
			return null
		var point := Vector2(fields[index].to_float(), fields[index + 1].to_float())
		if not is_finite(point.x) or not is_finite(point.y) or point.x < 0.0 or point.y < 0.0 or \
			 not VoxelScale.is_aligned(point.x) or not VoxelScale.is_aligned(point.y):
			error_message = "%s:%d: support points must be finite, non-negative, and 1/16 aligned" % [path, line_number]
			return null
		points.append(point)
	if _signed_area(points) >= -GEOMETRY_EPSILON or _self_intersects(points):
		error_message = "%s:%d: support outline must be simple and clockwise" % [path, line_number]
		return null
	return {
		"name": name,
		"level": level,
		"wall_metatile": wall,
		"source_projected": source_projected,
		"closure": closure,
		"points": points,
	}


func _add_support_rooms(candidate: Dictionary) -> void:
	var points: Array[Vector2] = candidate.points
	var min_x := points[0].x
	var max_x := points[0].x
	var min_z := points[0].y
	var max_z := points[0].y
	for point in points:
		min_x = minf(min_x, point.x)
		max_x = maxf(max_x, point.x)
		min_z = minf(min_z, point.y)
		max_z = maxf(max_z, point.y)
	var first_room_x := floori(min_x / float(ROOM_WIDTH))
	var last_room_x := ceili(max_x / float(ROOM_WIDTH)) - 1
	var first_room_z := floori(min_z / float(ROOM_HEIGHT))
	var last_room_z := ceili(max_z / float(ROOM_HEIGHT)) - 1
	for room_z in range(first_room_z, last_room_z + 1):
		for room_x in range(first_room_x, last_room_x + 1):
			if room_x < 0 or room_z < 0:
				continue
			_room_keys[Vector2i(room_x, room_z)] = true


func _support_touches_room(candidate: Dictionary, room: Vector2i) -> bool:
	var room_min := Vector2(room.x * ROOM_WIDTH, room.y * ROOM_HEIGHT)
	var room_max := room_min + Vector2(ROOM_WIDTH, ROOM_HEIGHT)
	var points: Array[Vector2] = candidate.points
	for point in points:
		if point.x >= room_min.x and point.x <= room_max.x and point.y >= room_min.y and point.y <= room_max.y:
			return true
	for cell in _rasterize_support(candidate):
		var source_cell: Vector2i = cell.source_cell
		if source_cell.x >= room_min.x and source_cell.x < room_max.x and source_cell.y >= room_min.y and source_cell.y < room_max.y:
			return true
	return false


func _build_support_voxels() -> void:
	var by_world_voxel: Dictionary = {}
	for candidate in _supports:
		for voxel in _rasterize_support(candidate):
			var key: Vector3i = voxel.world_voxel
			var previous: Variant = by_world_voxel.get(key)
			if previous == null or voxel.level > previous.level:
				by_world_voxel[key] = voxel
	_support_voxels.clear()
	for key in by_world_voxel:
		_support_voxels.append(by_world_voxel[key])
	_support_voxels.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		var a: Vector3i = left.world_voxel
		var b: Vector3i = right.world_voxel
		if a.z == b.z:
			return a.x < b.x
		return a.z < b.z
	)


func _rasterize_support(candidate: Dictionary) -> Array[Dictionary]:
	var points: Array[Vector2] = candidate.points
	var min_x := points[0].x
	var max_x := points[0].x
	var min_z := points[0].y
	var max_z := points[0].y
	for point in points:
		min_x = minf(min_x, point.x)
		max_x = maxf(max_x, point.x)
		min_z = minf(min_z, point.y)
		max_z = maxf(max_z, point.y)
	var voxels: Array[Dictionary] = []
	var min_voxel_x := floori(min_x / VOXEL_SIZE)
	var max_voxel_x := ceili(max_x / VOXEL_SIZE)
	var min_voxel_z := floori(min_z / VOXEL_SIZE)
	var max_voxel_z := ceili(max_z / VOXEL_SIZE)
	var level_voxel := roundi(candidate.level / VOXEL_SIZE)
	for voxel_z in range(min_voxel_z, max_voxel_z):
		for voxel_x in range(min_voxel_x, max_voxel_x):
			var source_point := Vector2((float(voxel_x) + 0.5) * VOXEL_SIZE, (float(voxel_z) + 0.5) * VOXEL_SIZE)
			if not _contains(points, source_point):
				continue
			var world_voxel_z := voxel_z + (level_voxel if candidate.source_projected else 0)
			voxels.append({
				"world_voxel": Vector3i(voxel_x, level_voxel, world_voxel_z),
				"source_cell": Vector2i(floori(source_point.x), floori(source_point.y)),
				"level": candidate.level,
				"support_name": candidate.name,
			})
	return voxels


func _room_key(filename: String, requested_map: int):
	if not filename.ends_with(".terrain"):
		return null
	var fields: PackedStringArray = filename.trim_suffix(".terrain").split("-")
	if fields.size() != 3 or not fields[0].is_valid_hex_number() or not fields[1].is_valid_hex_number() or not fields[2].is_valid_hex_number():
		return null
	if fields[0].hex_to_int() != requested_map or fields[1].hex_to_int() < 0 or fields[2].hex_to_int() < 0:
		return null
	return Vector2i(fields[1].hex_to_int(), fields[2].hex_to_int())


func _contains(points: Array[Vector2], point: Vector2) -> bool:
	var inside := false
	for index in points.size():
		var previous: Vector2 = points[(index + points.size() - 1) % points.size()]
		var current: Vector2 = points[index]
		if _on_segment(point, previous, current):
			return true
		if (previous.y > point.y) != (current.y > point.y):
			var crossing_x := (current.x - previous.x) * (point.y - previous.y) / (current.y - previous.y) + previous.x
			if point.x < crossing_x:
				inside = not inside
	return inside


func _on_segment(point: Vector2, start: Vector2, end: Vector2) -> bool:
	return absf(_cross(start, end, point)) <= GEOMETRY_EPSILON and \
		 point.x >= minf(start.x, end.x) - GEOMETRY_EPSILON and point.x <= maxf(start.x, end.x) + GEOMETRY_EPSILON and \
		 point.y >= minf(start.y, end.y) - GEOMETRY_EPSILON and point.y <= maxf(start.y, end.y) + GEOMETRY_EPSILON


func _signed_area(points: Array[Vector2]) -> float:
	var area := 0.0
	for index in points.size():
		var current: Vector2 = points[index]
		var next: Vector2 = points[(index + 1) % points.size()]
		area += current.x * next.y - next.x * current.y
	return area * 0.5


func _self_intersects(points: Array[Vector2]) -> bool:
	for first in points.size():
		var first_end := (first + 1) % points.size()
		for second in range(first + 1, points.size()):
			var second_end := (second + 1) % points.size()
			if second == first_end or second_end == first:
				continue
			if _segments_intersect(points[first], points[first_end], points[second], points[second_end]):
				return true
	return false


func _segments_intersect(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var ab_c := _cross(a, b, c)
	var ab_d := _cross(a, b, d)
	var cd_a := _cross(c, d, a)
	var cd_b := _cross(c, d, b)
	if ((ab_c > GEOMETRY_EPSILON and ab_d < -GEOMETRY_EPSILON) or (ab_c < -GEOMETRY_EPSILON and ab_d > GEOMETRY_EPSILON)) and \
		 ((cd_a > GEOMETRY_EPSILON and cd_b < -GEOMETRY_EPSILON) or (cd_a < -GEOMETRY_EPSILON and cd_b > GEOMETRY_EPSILON)):
		return true
	return _on_segment(c, a, b) or _on_segment(d, a, b) or _on_segment(a, c, d) or _on_segment(b, c, d)


func _cross(a: Vector2, b: Vector2, point: Vector2) -> float:
	return (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
