@tool
extends EditorPlugin

var _dock: Control

func _enter_tree() -> void:
	_dock = preload("res://godot/editor/terrain_authoring_dock.gd").new()
	_dock.preview_requested.connect(_refresh_preview)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)

func _exit_tree() -> void:
	if is_instance_valid(_dock):
		remove_control_from_docks(_dock)
		_dock.queue_free()

func _refresh_preview() -> void:
	var root := get_editor_interface().get_edited_scene_root()
	if root == null:
		return
	var preview := root.get_node_or_null("VoxelWorldPreview")
	if preview != null and preview.has_method("rebuild"):
		preview.rebuild()
