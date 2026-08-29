extends SceneTree

const TopologyClass = preload("res://godot/world/authored_world_topology.gd")
const TerrainDocumentClass = preload("res://godot/world/terrain_document.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const NavigationClass = preload("res://godot/world/authored_world_navigation.gd")

const TERRAIN_DIRECTORY := "res://data/diorama/terrain"

var _checks := 0
var _failures := 0


func _init() -> void:
	var topology = TopologyClass.new()
	var loaded: bool = topology._load(TERRAIN_DIRECTORY, 0)
	_check(loaded, "map-wide authored terrain topology loads")
	if not loaded:
		printerr("topology error: %s" % topology.error_message)
		quit(1)
		return

	_test_room_cluster(topology)
	_test_map_support_source(topology)
	_test_navigation_boundary(topology)
	_test_continuity(topology)
	_test_spawn_record()
	_test_editor_document_boundary()
	print("authored_world_topology_self_test: %d checks run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		return
	_failures += 1
	printerr("FAIL  " + description)


func _test_room_cluster(topology) -> void:
	var expected := [
		Vector2i(5, 2), Vector2i(6, 2), Vector2i(7, 2), Vector2i(8, 2),
		Vector2i(5, 3), Vector2i(6, 3), Vector2i(7, 3), Vector2i(8, 3),
		Vector2i(3, 4), Vector2i(4, 4), Vector2i(5, 4), Vector2i(6, 4), Vector2i(7, 4), Vector2i(8, 4), Vector2i(9, 4), Vector2i(10, 4),
		Vector2i(3, 5), Vector2i(4, 5), Vector2i(5, 5), Vector2i(6, 5), Vector2i(7, 5), Vector2i(8, 5), Vector2i(9, 5), Vector2i(10, 5),
		Vector2i(3, 6), Vector2i(4, 6), Vector2i(5, 6), Vector2i(6, 6), Vector2i(7, 6), Vector2i(8, 6), Vector2i(9, 6), Vector2i(10, 6), Vector2i(11, 6), Vector2i(12, 6), Vector2i(13, 6),
		Vector2i(5, 7), Vector2i(6, 7), Vector2i(7, 7), Vector2i(8, 7),
		Vector2i(11, 7), Vector2i(12, 7), Vector2i(13, 7), Vector2i(11, 8), Vector2i(12, 8), Vector2i(13, 8), Vector2i(11, 9), Vector2i(12, 9), Vector2i(13, 9),
	]
	_check(topology.room_keys() == expected, "room files and map supports form the forty-eight-room authored cluster")
	_check(topology.room_document(Vector2i(7, 5)) != null, "an editable room document remains available")
	_check(topology.room_document(Vector2i(8, 5)) != null and
		topology.room_document(Vector2i(6, 6)) != null and
		topology.room_document(Vector2i(8, 6)) != null,
		"every support-crossing room has an editable authored floor document")
	_check(topology.room_floor_levels().size() == 3764,
		"room floor levels retain the forty-eight authored room views and intentional voids")
	var components: Array[int] = topology.walkable_component_sizes()
	_check(not components.is_empty() and components[0] * 100 >= topology.walkable_cells().size() * 98,
		"the authored room extension joins at least 98 percent of walkable source cells")


func _test_map_support_source(topology) -> void:
	_check(topology.source_path.ends_with("00-map.terrain"), "topology records the hand-authored map source")
	_check(topology.authored_spawn() == Vector3(77.0, 3.0, 44.5),
		"topology loads the hand-authored native spawn source")
	_check(topology.supports().size() == 8, "all eight named map supports are loaded")
	var expected_names := [
		"upper-west", "upper-east", "lower-east", "southeast", "northwest-contour",
		"top-island-07-04", "bottom-left-07-04", "bottom-right-07-04",
	]
	for name in expected_names:
		var support = topology.support(name)
		_check(support != null, "named support %s is addressable" % name)
		if support == null:
			continue
		_check(VoxelScale.is_aligned(support.level), "%s level is on the shared 1/16 lattice" % name)
		for point in support.points:
			_check(VoxelScale.is_aligned(point.x) and VoxelScale.is_aligned(point.y),
				"%s outline point is on the shared 1/16 lattice" % name)

	var lower_east = topology.support("lower-east")
	_check(lower_east.source_projected, "source-projected support retains its authored presentation transform")
	_check(lower_east.wall_metatile == 0x51, "support keeps its hand-authored FFA wall-art identifier")
	_check(topology.supports_touching_room(Vector2i(8, 5)).size() == 2,
		"support-only room (8,5) is created by the two contours that cross into it")
	_check(topology.supports_touching_room(Vector2i(6, 6)).size() == 1,
		"support-only room (6,6) is created by the shared northwest contour")


func _test_continuity(topology) -> void:
	var lower_east = topology.support("lower-east")
	var lower_voxels := _voxels_for_support(topology.support_voxels(), "lower-east")
	_check(lower_voxels.size() > 0, "lower-east produces visible 1/16 support voxels")
	_check(_contains_source_cell(lower_voxels, Vector2i(79, 44)) and _contains_source_cell(lower_voxels, Vector2i(80, 44)),
		"lower-east keeps occupied source cells on both sides of the room X=80 seam")
	_check(topology.floor_level_at(Vector3(79.5, 0.0, 44.5)) == 3.0 and
		 topology.floor_level_at(Vector3(80.5, 0.0, 44.5)) == 3.0,
		"walk-space floor queries cross the lower-east room seam at one authored level")
	var projected: Variant = topology.project_position(Vector3(79.5, 0.0, 44.5))
	_check(projected != null and projected.y == 3.0 and projected.z == 47.5,
		"source-projected support moves presentation Z while preserving source navigation coordinates")

	var southeast_voxels := _voxels_for_support(topology.support_voxels(), "southeast")
	_check(_contains_source_cell(southeast_voxels, Vector2i(79, 46)) and
		 _contains_source_cell(southeast_voxels, Vector2i(80, 46)),
		"the southeast contour remains one voxelized support across its room seam")
	var walkable: Dictionary = topology.walkable_cells()
	_check(walkable.size() == topology.room_floor_levels().size() and
		walkable[Vector2i(79, 44)] == 3.0,
		"map supports raise overlapping cells without replacing room-owned levels")
	_check(lower_east.points.size() >= 3 and topology.support_voxels().size() > 1000,
		"support rasterization has a positive denominator at the selected 1/16 resolution")


func _test_navigation_boundary(topology) -> void:
	_check(topology.climbs().size() == 21, "all authored climb records are parsed into the topology")
	for climb in topology.climbs():
		_check(VoxelScale.is_aligned(climb.guest_start.x) and VoxelScale.is_aligned(climb.guest_start.y) and
			VoxelScale.is_aligned(climb.guest_end.x) and VoxelScale.is_aligned(climb.guest_end.y) and
			VoxelScale.is_aligned(climb.world_start.x) and VoxelScale.is_aligned(climb.world_start.y) and
			VoxelScale.is_aligned(climb.world_end.x) and VoxelScale.is_aligned(climb.world_end.y),
			"climb endpoints remain on the shared 1/16 lattice")
	var navigation = NavigationClass.new(topology)
	var flat_step: Variant = navigation.floor_for_step(Vector3(77.0, 3.0, 44.5),
		Vector3(77.0 + VoxelScale.VOXEL_SIZE, 3.0, 44.5))
	_check(flat_step == 3.0, "navigation accepts an aligned same-floor voxel step")
	var cliff_step: Variant = navigation.floor_for_step(Vector3(77.0, 3.0, 42.01),
		Vector3(77.0, 3.0, 42.01 - VoxelScale.VOXEL_SIZE))
	_check(cliff_step == null, "navigation rejects a one-voxel step into an unlinked height change")
	_check(navigation.floor_for_step(Vector3(100.0, 0.0, 52.5),
		Vector3(100.5, 0.0, 52.5)) == 0.0,
		"navigation preserves same-floor decoded sub-cell movement for projectiles")


func _test_spawn_record() -> void:
	var fixture = TopologyClass.new()
	var loaded: bool = fixture._load("res://godot/world/test_data/spawn_map", 0)
	_check(loaded, "map parser accepts a hand-authored support followed by spawn")
	if not loaded:
		printerr("spawn fixture error: %s" % fixture.error_message)
		return
	_check(fixture.authored_spawn() == Vector3(77.0, 3.0, 44.5),
		"spawn record preserves source x/z and stores the authored level as world Y")


func _test_editor_document_boundary() -> void:
	var document = TerrainDocumentClass.load_from_file("res://data/diorama/terrain/00-07-05.terrain")
	_check(document != null, "the editor room parser still loads a room source")
	if document == null:
		return
	_check(document.level_at(0, 0) == 4.0 and document.level_at(9, 0) < 0.0,
		"room editing keeps its existing level-row and void semantics")
	_check(document.level_line_by_row.size() == TerrainDocumentClass.ROOM_HEIGHT,
		"room document retains all editable rows for the authoring dock")


func _voxels_for_support(voxels: Array[Dictionary], name: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for voxel in voxels:
		if voxel.support_name == name:
			result.append(voxel)
	return result


func _contains_source_cell(voxels: Array[Dictionary], cell: Vector2i) -> bool:
	for voxel in voxels:
		if voxel.source_cell == cell:
			return true
	return false
