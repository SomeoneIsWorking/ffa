@tool
extends Node3D

const TerrainDocumentClass = preload("res://godot/world/terrain_document.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const ROOM_WIDTH = TerrainDocumentClass.ROOM_WIDTH
const ROOM_HEIGHT = TerrainDocumentClass.ROOM_HEIGHT
const VOXELS_PER_CELL: int = VoxelScale.VOXELS_PER_CELL
const VOXEL_SIZE: float = VoxelScale.VOXEL_SIZE

@export_dir var terrain_directory := "res://data/diorama/terrain"
@export var rebuild_token := 0:
	set(value):
		rebuild_token = value
		if is_inside_tree():
			rebuild()

var _mesh_instance: MeshInstance3D
var _heights: Dictionary = {}
var _last_terrain_directory := ""

func _ready() -> void:
	rebuild()

func _process(_delta: float) -> void:
	if terrain_directory != _last_terrain_directory:
		rebuild()

func rebuild() -> void:
	if not is_inside_tree():
		return
	_last_terrain_directory = terrain_directory
	if is_instance_valid(_mesh_instance):
		_mesh_instance.queue_free()
		_mesh_instance = null

	var heights: Dictionary = {}
	var directory := DirAccess.open(terrain_directory)
	if directory == null:
		return
	for filename in directory.get_files():
		var room: Variant = _room_key(filename)
		if room == null:
			continue
		var document = TerrainDocumentClass.load_from_file(terrain_directory.path_join(filename))
		if document == null:
			continue
		for row in range(ROOM_HEIGHT):
			for column in range(ROOM_WIDTH):
				var level: float = document.level_at(column, row)
				if level >= 0.0:
					heights[Vector2i(room.x * ROOM_WIDTH + column, room.y * ROOM_HEIGHT + row)] = level
	_heights = heights.duplicate()

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for cell_key in heights:
		var cell: Vector2i = cell_key
		var level: float = heights[cell]
		_append_cell_top(vertices, normals, colors, cell, level)
		_append_cell_edges(vertices, normals, colors, heights, cell, level)

	if vertices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_BACK
	mesh.surface_set_material(0, material)
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "AuthoredVoxelSurfaces"
	_mesh_instance.mesh = mesh
	add_child(_mesh_instance)
	_mesh_instance.owner = get_tree().edited_scene_root if Engine.is_editor_hint() else get_tree().current_scene

## Native gameplay floor query. Only authored cells are traversable; void remains void until it
## receives hand-authored topology in the terrain source.
func floor_for_step(_from: Vector3, destination: Vector3):
	if not is_finite(destination.x) or not is_finite(destination.z) or destination.x < 0.0 or destination.z < 0.0:
		return null
	var cell := Vector2i(floori(destination.x), floori(destination.z))
	if not _heights.has(cell):
		return null
	return float(_heights[cell])

func _append_cell_top(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray,
		cell: Vector2i, level: float) -> void:
	var color := _top_color(level)
	for local_z in range(VOXELS_PER_CELL):
		for local_x in range(VOXELS_PER_CELL):
			var x0 := float(cell.x) + float(local_x) * VOXEL_SIZE
			var x1 := x0 + VOXEL_SIZE
			var z0 := float(cell.y) + float(local_z) * VOXEL_SIZE
			var z1 := z0 + VOXEL_SIZE
			_append_quad(vertices, normals, colors,
				Vector3(x0, level, z0), Vector3(x1, level, z0),
				Vector3(x1, level, z1), Vector3(x0, level, z1), Vector3.UP, color)

func _append_cell_edges(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray,
		heights: Dictionary, cell: Vector2i, level: float) -> void:
	var neighbors := [
		[Vector2i(-1, 0), Vector3.LEFT],
		[Vector2i(1, 0), Vector3.RIGHT],
		[Vector2i(0, -1), Vector3.FORWARD],
		[Vector2i(0, 1), Vector3.BACK],
	]
	for neighbor_data in neighbors:
		var offset: Vector2i = neighbor_data[0]
		var neighbor_level: float = heights.get(cell + offset, 0.0)
		if neighbor_level >= level:
			continue
		var bottom := maxf(0.0, neighbor_level)
		var bottom_voxel := int(floor(bottom / VOXEL_SIZE))
		var top_voxel := int(ceil(level / VOXEL_SIZE))
		for vertical in range(bottom_voxel, top_voxel):
			var y0 := float(vertical) * VOXEL_SIZE
			var y1 := y0 + VOXEL_SIZE
			var x0 := float(cell.x)
			var x1 := x0 + 1.0
			var z0 := float(cell.y)
			var z1 := z0 + 1.0
			var normal: Vector3 = neighbor_data[1]
			var color := _side_color(level)
			if normal == Vector3.LEFT:
				_append_quad(vertices, normals, colors, Vector3(x0, y0, z1), Vector3(x0, y0, z0),
					Vector3(x0, y1, z0), Vector3(x0, y1, z1), normal, color)
			elif normal == Vector3.RIGHT:
				_append_quad(vertices, normals, colors, Vector3(x1, y0, z0), Vector3(x1, y0, z1),
					Vector3(x1, y1, z1), Vector3(x1, y1, z0), normal, color)
			elif normal == Vector3.FORWARD:
				_append_quad(vertices, normals, colors, Vector3(x1, y0, z0), Vector3(x0, y0, z0),
					Vector3(x0, y1, z0), Vector3(x1, y1, z0), normal, color)
			else:
				_append_quad(vertices, normals, colors, Vector3(x0, y0, z1), Vector3(x1, y0, z1),
					Vector3(x1, y1, z1), Vector3(x0, y1, z1), normal, color)

func _append_quad(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray,
		a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	vertices.append(a)
	vertices.append(c)
	vertices.append(d)
	for _vertex in range(6):
		normals.append(normal)
		colors.append(color)

func _top_color(level: float) -> Color:
	var grade := clampf(level / 12.0, 0.0, 1.0)
	return Color(0.22 + grade * 0.18, 0.42 + grade * 0.22, 0.22 + grade * 0.12, 1.0)

func _side_color(level: float) -> Color:
	var grade := clampf(level / 12.0, 0.0, 1.0)
	return Color(0.15 + grade * 0.12, 0.25 + grade * 0.16, 0.18 + grade * 0.08, 1.0)

func _room_key(filename: String):
	if not filename.ends_with(".terrain"):
		return null
	var fields: PackedStringArray = filename.trim_suffix(".terrain").split("-")
	if fields.size() != 3:
		return null
	if not fields[0].is_valid_hex_number() or not fields[1].is_valid_hex_number() or not fields[2].is_valid_hex_number():
		return null
	return Vector2i(fields[1].hex_to_int(), fields[2].hex_to_int())
