extends SceneTree

const PropDocument = preload("res://godot/world/authored_prop_document.gd")
const VoxelModel = preload("res://godot/world/voxel_model.gd")
const PropsClass = preload("res://godot/world/authored_voxel_props.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	var source := PropDocument.load_from_file("res://data/diorama/native-props.txt")
	_check(source.ok, "authored prop placement source loads")
	if not source.ok:
		quit(1)
		return
	_check(source.entries.size() == 8, "authored prop source contains the eight placed landmarks")
	for entry in source.entries:
		var position: Vector3 = entry.position
		_check(VoxelScale.is_aligned(position.x) and VoxelScale.is_aligned(position.y) and
			VoxelScale.is_aligned(position.z), "prop anchor remains on the shared 1/16 lattice")
	var model := VoxelModel.load_from_file("res://data/diorama/voxels/broadleaf.vox")
	_check(model.ok, "MagicaVoxel broadleaf model loads")
	if model.ok:
		_check(model.size == Vector3i(16, 16, 15) and model.voxels.size() == 1824,
			"broadleaf keeps its authored dimensions and voxel count")
		_check(model.palette[1].a > 0.0 and model.occupancy.size() == model.voxels.size(),
			"model palette and occupancy are positive and bounded")
	var props := PropsClass.new()
	root.add_child(props)
	await process_frame
	_check(props._mesh_instance != null, "authored prop owner builds a production mesh")
	if props._mesh_instance != null:
		var mesh: ArrayMesh = props._mesh_instance.mesh
		var arrays: Array = mesh.surface_get_arrays(0)
		_check(mesh.get_surface_count() == 1 and arrays[Mesh.ARRAY_VERTEX].size() > 0,
			"production prop mesh contains exposed voxel faces")
	props.queue_free()
	print("authored_voxel_props_self_test: %d checks run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		return
	_failures += 1
	printerr("FAIL  " + description)
