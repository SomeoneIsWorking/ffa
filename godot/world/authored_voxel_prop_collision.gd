@tool
class_name FfaAuthoredVoxelPropCollision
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

var _footprints: Dictionary = {}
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
	_footprints.clear()
	var source := PropDocument.load_from_file(props_path)
	if not source.ok:
		push_error(source.error)
		return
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
		_index_model(model, entry.position)


## Return true when an authored solid voxel intersects the proposed actor feet column. The
## session supplies the already-resolved terrain floor, so this owner does not decide height or
## alter the topology's floor semantics.
func blocks_step(destination: Vector3, floor_level: Variant) -> bool:
	if not destination.is_finite() or floor_level == null or not is_finite(float(floor_level)):
		return false
	var grid := Vector2i(roundi(destination.x / VOXEL_SIZE), roundi(destination.z / VOXEL_SIZE))
	var vertical: Variant = _footprints.get(grid)
	if vertical == null:
		return false
	var floor_grid_y := roundi(float(floor_level) / VOXEL_SIZE)
	return floor_grid_y >= int(vertical.min_y) and floor_grid_y <= int(vertical.max_y)


func occupied_footprint_count() -> int:
	return _footprints.size()


func _index_model(model: Dictionary, anchor: Vector3) -> void:
	var model_size: Vector3i = model.size
	var half_x := float(model_size.x) * VOXEL_SIZE * 0.5
	var half_z := float(model_size.y) * VOXEL_SIZE * 0.5
	var anchor_x := roundi((anchor.x - half_x) / VOXEL_SIZE)
	var anchor_y := roundi(anchor.y / VOXEL_SIZE)
	var anchor_z := roundi((anchor.z - half_z) / VOXEL_SIZE)
	for voxel in model.voxels:
		var file_x: int = voxel.x
		var file_y: int = voxel.y
		var file_z: int = voxel.z
		var grid := Vector3i(anchor_x + file_x, anchor_y + file_z,
			anchor_z + model_size.y - 1 - file_y)
		var footprint := Vector2i(grid.x, grid.z)
		var vertical: Variant = _footprints.get(footprint)
		if vertical == null:
			_footprints[footprint] = {"min_y": grid.y, "max_y": grid.y}
			continue
		vertical.min_y = mini(int(vertical.min_y), grid.y)
		vertical.max_y = maxi(int(vertical.max_y), grid.y)
