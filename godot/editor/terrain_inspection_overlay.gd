@tool
extends Node3D

## Editor-only inspection surface for one hand-authored terrain document.
##
## This node deliberately owns presentation only. TerrainDocumentClass remains the
## sole parser and source writer; the overlay reads its public level_at() method and
## never opens AoM, DX, or any other reference data.

const TerrainDocumentClass = preload("res://godot/world/terrain_document.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

const VOXELS_PER_CELL: int = VoxelScale.VOXELS_PER_CELL
const VOXEL_SIZE: float = VoxelScale.VOXEL_SIZE
const LATTICE_EPSILON: float = 0.00001

const MINOR_LATTICE_COLOR := Color(0.30, 0.56, 0.92, 0.32)
const MAJOR_LATTICE_COLOR := Color(0.55, 0.78, 1.0, 0.78)
const ROOM_BOUNDARY_COLOR := Color(1.0, 0.76, 0.28, 0.95)
const VOID_LATTICE_COLOR := Color(0.40, 0.45, 0.54, 0.22)

@export_category("Terrain inspection")
@export_file("*.terrain") var terrain_path: String = "":
	set(value):
		if terrain_path == value:
			return
		terrain_path = value
		_request_reload()

@export var room_coordinate: Vector3i = Vector3i.ZERO:
	set(value):
		room_coordinate = value
		_request_rebuild()

@export_multiline var room_label: String = "":
	set(value):
		room_label = value
		_request_rebuild()

@export_category("Visible guides")
@export var show_lattice := true:
	set(value):
		show_lattice = value
		_request_rebuild()

@export var show_room_boundary := true:
	set(value):
		show_room_boundary = value
		_request_rebuild()

@export var show_cell_labels := true:
	set(value):
		show_cell_labels = value
		_request_rebuild()

@export var show_void_cells := false:
	set(value):
		show_void_cells = value
		_request_rebuild()

@export_category("Editor refresh")
@export var rebuild_token: int = 0:
	set(value):
		rebuild_token = value
		_request_reload()

var _document: RefCounted
var _loaded_path := ""
var _display_name := ""
var _pending_reload := false
var _pending_rebuild := false
var _lattice_mesh: MeshInstance3D
var _labels_root: Node3D


func _ready() -> void:
	if not terrain_path.is_empty():
		_pending_reload = true
	else:
		rebuild()


func _process(_delta: float) -> void:
	if _pending_reload:
		_pending_reload = false
		reload()
	elif _pending_rebuild:
		_pending_rebuild = false
		rebuild()


## Load a terrain source through the shared document parser and rebuild the overlay.
## Returns false when the source is absent or malformed enough for the parser to reject it.
func inspect_path(path: String, coordinate: Vector3i = Vector3i.ZERO, label: String = "") -> bool:
	var document: RefCounted = TerrainDocumentClass.load_from_file(path)
	if document == null:
		clear()
		return false
	terrain_path = path
	room_coordinate = coordinate
	room_label = label
	_document = document
	_loaded_path = path
	_display_name = label if not label.is_empty() else path.get_file().trim_suffix(".terrain")
	rebuild()
	return true


## Bind an already-loaded TerrainDocument without parsing it a second time.
## The caller owns the document; this node only reads its level_at() method.
func inspect_document(document: RefCounted, coordinate: Vector3i, label: String = "") -> void:
	_document = document
	terrain_path = ""
	room_coordinate = coordinate
	room_label = label
	_loaded_path = ""
	_display_name = label
	rebuild()


## Re-read terrain_path using TerrainDocumentClass and redraw the guides.
func reload() -> bool:
	if terrain_path.is_empty():
		rebuild()
		return _document != null
	var document: RefCounted = TerrainDocumentClass.load_from_file(terrain_path)
	if document == null:
		clear()
		return false
	_document = document
	_loaded_path = terrain_path
	if room_label.is_empty():
		_display_name = terrain_path.get_file().trim_suffix(".terrain")
	rebuild()
	return true


## Remove the current document and all generated editor visuals.
func clear() -> void:
	_document = null
	_loaded_path = ""
	_display_name = ""
	_remove_visuals()


## Return facts that a dock or an external authoring tool can display without
## knowing the terrain file format.
func get_inspection_summary() -> Dictionary:
	var summary := {
		"has_document": _document != null,
		"room_coordinate": room_coordinate,
		"room_size_cells": Vector2i(TerrainDocumentClass.ROOM_WIDTH, TerrainDocumentClass.ROOM_HEIGHT),
		"voxel_subdivisions_per_cell": VOXELS_PER_CELL,
		"voxel_size": VOXEL_SIZE,
		"source_path": _loaded_path,
		"display_name": _display_name,
		"authored_cells": 0,
		"void_cells": 0,
		"minimum_level": 0.0,
		"maximum_level": 0.0,
		"off_lattice_cells": 0,
	}
	if _document == null:
		return summary

	var first_level := true
	for row in range(TerrainDocumentClass.ROOM_HEIGHT):
		for column in range(TerrainDocumentClass.ROOM_WIDTH):
			var level: float = _document.level_at(column, row)
			if level < 0.0:
				summary["void_cells"] += 1
				continue
			summary["authored_cells"] += 1
			if first_level:
				summary["minimum_level"] = level
				summary["maximum_level"] = level
				first_level = false
			else:
				summary["minimum_level"] = minf(summary["minimum_level"], level)
				summary["maximum_level"] = maxf(summary["maximum_level"], level)
			if not _is_on_lattice(level):
				summary["off_lattice_cells"] += 1
	return summary


## Rebuild generated mesh and labels from the currently bound document.
func rebuild() -> void:
	_remove_visuals()
	if _document == null or not is_inside_tree():
		return

	if show_lattice or show_room_boundary:
		_lattice_mesh = _build_lattice_mesh()
		add_child(_lattice_mesh)
		_lattice_mesh.name = "LatticeGuides"

	if show_cell_labels:
		_labels_root = Node3D.new()
		_labels_root.name = "CellLevelLabels"
		add_child(_labels_root)
		_build_cell_labels()


func _request_reload() -> void:
	_pending_reload = true


func _request_rebuild() -> void:
	_pending_rebuild = true


func _remove_visuals() -> void:
	if is_instance_valid(_lattice_mesh):
		_lattice_mesh.queue_free()
	_lattice_mesh = null
	if is_instance_valid(_labels_root):
		_labels_root.queue_free()
		_labels_root = null


func _build_lattice_mesh() -> MeshInstance3D:
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)

	for row in range(TerrainDocumentClass.ROOM_HEIGHT):
		for column in range(TerrainDocumentClass.ROOM_WIDTH):
			var level: float = _document.level_at(column, row)
			if level < 0.0:
				if show_void_cells:
					_append_cell_lattice(mesh, column, row, 0.0, VOID_LATTICE_COLOR)
				continue
			if show_lattice:
				_append_cell_lattice(mesh, column, row, _snap_to_lattice(level), MINOR_LATTICE_COLOR)

	if show_room_boundary:
		_append_room_boundary(mesh)
	mesh.surface_end()

	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	return instance


func _append_cell_lattice(mesh: ImmediateMesh, column: int, row: int, level: float, minor_color: Color) -> void:
	var y := level + 0.006
	var x0 := float(column)
	var x1 := x0 + 1.0
	var z0 := float(row)
	var z1 := z0 + 1.0
	for step in range(VOXELS_PER_CELL + 1):
		var coordinate := float(step) * VOXEL_SIZE
		var color := MAJOR_LATTICE_COLOR if step % 4 == 0 else minor_color
		_append_line(mesh, Vector3(x0 + coordinate, y, z0), Vector3(x0 + coordinate, y, z1), color)
		_append_line(mesh, Vector3(x0, y, z0 + coordinate), Vector3(x1, y, z0 + coordinate), color)


func _append_room_boundary(mesh: ImmediateMesh) -> void:
	var maximum_level := 0.0
	for row in range(TerrainDocumentClass.ROOM_HEIGHT):
		for column in range(TerrainDocumentClass.ROOM_WIDTH):
			maximum_level = maxf(maximum_level, _snap_to_lattice(_document.level_at(column, row)))
	var y := maximum_level + 0.012
	var width := float(TerrainDocumentClass.ROOM_WIDTH)
	var height := float(TerrainDocumentClass.ROOM_HEIGHT)
	_append_line(mesh, Vector3(0.0, y, 0.0), Vector3(width, y, 0.0), ROOM_BOUNDARY_COLOR)
	_append_line(mesh, Vector3(width, y, 0.0), Vector3(width, y, height), ROOM_BOUNDARY_COLOR)
	_append_line(mesh, Vector3(width, y, height), Vector3(0.0, y, height), ROOM_BOUNDARY_COLOR)
	_append_line(mesh, Vector3(0.0, y, height), Vector3(0.0, y, 0.0), ROOM_BOUNDARY_COLOR)


func _append_line(mesh: ImmediateMesh, start: Vector3, end: Vector3, color: Color) -> void:
	mesh.surface_set_color(color)
	mesh.surface_add_vertex(start)
	mesh.surface_add_vertex(end)


func _build_cell_labels() -> void:
	var maximum_level := 0.0
	for row in range(TerrainDocumentClass.ROOM_HEIGHT):
		for column in range(TerrainDocumentClass.ROOM_WIDTH):
			var level: float = _document.level_at(column, row)
			if level >= 0.0:
				maximum_level = maxf(maximum_level, _snap_to_lattice(level))

	var room_title := Label3D.new()
	room_title.name = "RoomCoordinate"
	room_title.text = _room_title_text()
	room_title.position = Vector3(
			float(TerrainDocumentClass.ROOM_WIDTH) * 0.5,
			maximum_level + 0.35,
			-0.30
		)
	room_title.font_size = 42
	room_title.outline_size = 10
	room_title.pixel_size = 0.0035
	room_title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	room_title.no_depth_test = true
	room_title.modulate = Color(1.0, 0.88, 0.62, 1.0)
	room_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_labels_root.add_child(room_title)

	for row in range(TerrainDocumentClass.ROOM_HEIGHT):
		for column in range(TerrainDocumentClass.ROOM_WIDTH):
			var level: float = _document.level_at(column, row)
			if level < 0.0 and not show_void_cells:
				continue
			var lattice_level := 0.0 if level < 0.0 else _snap_to_lattice(level)
			var label := Label3D.new()
			label.name = "Cell_%02d_%02d" % [column, row]
			label.text = _cell_label_text(column, row, level)
			label.position = Vector3(float(column) + 0.5, lattice_level + 0.055, float(row) + 0.5)
			label.font_size = 22
			label.outline_size = 6
			label.pixel_size = 0.0022
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.no_depth_test = true
			label.modulate = Color(0.84, 0.93, 1.0, 0.95) if level >= 0.0 else Color(0.58, 0.63, 0.72, 0.75)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_labels_root.add_child(label)


func _room_title_text() -> String:
	var title := "ROOM %s" % _format_room_coordinate(room_coordinate)
	if not _display_name.is_empty() and _display_name != _format_room_coordinate(room_coordinate):
		title += "  %s" % _display_name
	return "%s\ncell 1.000 = 16 voxels  |  voxel = 1/16" % title


func _cell_label_text(column: int, row: int, level: float) -> String:
	if level < 0.0:
		return "(%d,%d)\nVOID" % [column, row]
	var voxel_level := _lattice_voxel_count(level)
	var suffix := "" if _is_on_lattice(level) else "  !"
	return "(%d,%d)\nL %.4g  [%dv]%s" % [column, row, level, voxel_level, suffix]


func _format_room_coordinate(coordinate: Vector3i) -> String:
	return "%s-%s-%s" % [
		_format_hex_byte(coordinate.x),
		_format_hex_byte(coordinate.y),
		_format_hex_byte(coordinate.z),
	]


func _format_hex_byte(value: int) -> String:
	var digits := "0123456789ABCDEF"
	var byte_value := value & 0xff
	return "%s%s" % [digits[byte_value >> 4], digits[byte_value & 0x0f]]


func _lattice_voxel_count(level: float) -> int:
	return int(round(level / VOXEL_SIZE))


func _snap_to_lattice(level: float) -> float:
	return float(_lattice_voxel_count(level)) * VOXEL_SIZE


func _is_on_lattice(level: float) -> bool:
	return absf(level - _snap_to_lattice(level)) <= LATTICE_EPSILON
