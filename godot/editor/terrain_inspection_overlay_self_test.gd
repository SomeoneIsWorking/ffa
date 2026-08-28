extends SceneTree

const TerrainDocumentClass = preload("res://godot/world/terrain_document.gd")
const OverlayClass = preload("res://godot/editor/terrain_inspection_overlay.gd")

const SAMPLE_PATH := "res://data/diorama/terrain/00-06-04.terrain"

var _failures: Array[String] = []


func _init() -> void:
	var document: RefCounted = TerrainDocumentClass.load_from_file(SAMPLE_PATH)
	_check(document != null, "terrain document loads through the shared parser")
	if document == null:
		_finish()
		return

	var overlay = OverlayClass.new()
	overlay.inspect_document(document, Vector3i(0x00, 0x06, 0x04), "sample")
	var summary: Dictionary = overlay.get_inspection_summary()
	_check(summary["has_document"], "overlay retains the supplied document")
	_check(summary["room_coordinate"] == Vector3i(0x00, 0x06, 0x04), "room coordinates survive the bind")
	_check(summary["room_size_cells"] == Vector2i(10, 8), "overlay reports the document room dimensions")
	_check(summary["voxel_subdivisions_per_cell"] == 16, "overlay exposes the shared 1/16 subdivision")
	_check(is_equal_approx(summary["voxel_size"], 1.0 / 16.0), "overlay exposes the shared voxel size")
	_check(summary["authored_cells"] == 80, "overlay counts authored cells")
	_check(summary["void_cells"] == 0, "overlay distinguishes authored cells from void cells")
	_check(summary["off_lattice_cells"] == 0, "sample terrain lies on the shared lattice")

	overlay.clear()
	_check(not overlay.get_inspection_summary()["has_document"], "clear removes the bound document")
	overlay.free()
	_finish()


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)


func _finish() -> void:
	if _failures.is_empty():
		print("terrain_inspection_overlay_self_test: 10 checks passed")
		quit(0)
		return
	for failure in _failures:
		printerr("FAIL: %s" % failure)
	printerr("terrain_inspection_overlay_self_test: %d checks failed" % _failures.size())
	quit(1)
