@tool
class_name FfaAuthoredVoxelProps
extends Node3D

const PropDocument = preload("res://godot/world/authored_prop_document.gd")
const VoxelModel = preload("res://godot/world/voxel_model.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

const VOXEL_SIZE: float = VoxelScale.VOXEL_SIZE

@export_file("*.txt") var props_path := "res://data/diorama/native-props.txt"
@export_dir var models_directory := "res://data/diorama/voxels"
@export var rebuild_token := 0:
	set(value):
		rebuild_token = value
		if is_inside_tree():
			rebuild()

var _mesh_instance: MeshInstance3D
var _last_props_path := ""


func _ready() -> void:
	rebuild()


func _process(_delta: float) -> void:
	if props_path != _last_props_path:
		rebuild()


func rebuild() -> void:
	if not is_inside_tree():
		return
	_last_props_path = props_path
	if is_instance_valid(_mesh_instance):
		_mesh_instance.queue_free()
		_mesh_instance = null
	var source := PropDocument.load_from_file(props_path)
	if not source.ok:
		push_error(source.error)
		return
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var model_cache: Dictionary = {}
	for entry in source.entries:
		var model_name: String = entry.model
		var model: Dictionary = model_cache.get(model_name, {})
		if model.is_empty():
			model = VoxelModel.load_from_file(models_directory.path_join(model_name + ".vox"))
			if not model.ok:
				push_error(model.error)
				return
			model_cache[model_name] = model
		_append_model(vertices, normals, colors, model, entry.position)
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
	_mesh_instance.name = "AuthoredVoxelPropsMesh"
	_mesh_instance.mesh = mesh
	add_child(_mesh_instance)
	_mesh_instance.owner = get_tree().edited_scene_root if Engine.is_editor_hint() else get_tree().current_scene


static func _append_model(vertices: PackedVector3Array, normals: PackedVector3Array,
		colors: PackedColorArray, model: Dictionary, anchor: Vector3) -> void:
	var model_size: Vector3i = model.size
	var half_x := float(model_size.x) * VOXEL_SIZE * 0.5
	var half_z := float(model_size.y) * VOXEL_SIZE * 0.5
	var occupancy: Dictionary = model.occupancy
	var palette: Array[Color] = model.palette
	for voxel in model.voxels:
		var file_x: int = voxel.x
		var file_y: int = voxel.y
		var file_z: int = voxel.z
		var x0 := anchor.x - half_x + float(file_x) * VOXEL_SIZE
		var x1 := x0 + VOXEL_SIZE
		var y0 := anchor.y + float(file_z) * VOXEL_SIZE
		var y1 := y0 + VOXEL_SIZE
		var z0 := anchor.z - half_z + float(model_size.y - 1 - file_y) * VOXEL_SIZE
		var z1 := z0 + VOXEL_SIZE
		var color: Color = palette[voxel.color]
		if not occupancy.has(Vector3i(file_x - 1, file_y, file_z)):
			_append_quad(vertices, normals, colors, Vector3(x0, y0, z1), Vector3(x0, y0, z0),
				Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3.LEFT, color)
		if not occupancy.has(Vector3i(file_x + 1, file_y, file_z)):
			_append_quad(vertices, normals, colors, Vector3(x1, y0, z0), Vector3(x1, y0, z1),
				Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3.RIGHT, color)
		if not occupancy.has(Vector3i(file_x, file_y + 1, file_z)):
			_append_quad(vertices, normals, colors, Vector3(x1, y0, z0), Vector3(x0, y0, z0),
				Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3.FORWARD, color)
		if not occupancy.has(Vector3i(file_x, file_y - 1, file_z)):
			_append_quad(vertices, normals, colors, Vector3(x0, y0, z1), Vector3(x1, y0, z1),
				Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.BACK, color)
		if not occupancy.has(Vector3i(file_x, file_y, file_z - 1)):
			_append_quad(vertices, normals, colors, Vector3(x0, y0, z0), Vector3(x1, y0, z0),
				Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN, color)
		if not occupancy.has(Vector3i(file_x, file_y, file_z + 1)):
			_append_quad(vertices, normals, colors, Vector3(x0, y1, z1), Vector3(x1, y1, z1),
				Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.UP, color)


static func _append_quad(vertices: PackedVector3Array, normals: PackedVector3Array,
		colors: PackedColorArray, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		normal: Vector3, color: Color) -> void:
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	vertices.append(a)
	vertices.append(c)
	vertices.append(d)
	for _vertex in range(6):
		normals.append(normal)
		colors.append(color)
