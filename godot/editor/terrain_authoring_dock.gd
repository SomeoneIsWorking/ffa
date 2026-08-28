@tool
extends VBoxContainer

const TerrainDocumentClass = preload("res://godot/world/terrain_document.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

signal preview_requested

var _room_select: OptionButton
var _cell_grid: GridContainer
var _status: Label
var _document: RefCounted
var _room_paths: Array[String] = []

func _ready() -> void:
	custom_minimum_size = Vector2(260, 0)
	var title := Label.new()
	title.text = "FFA voxel terrain"
	title.add_theme_font_size_override("font_size", 16)
	add_child(title)
	_room_select = OptionButton.new()
	_room_select.tooltip_text = "Select a hand-authored room on the shared 1/16 lattice"
	_room_select.item_selected.connect(_on_room_selected)
	add_child(_room_select)
	var actions := HBoxContainer.new()
	var reload := Button.new()
	reload.text = "Reload"
	reload.pressed.connect(_reload_rooms)
	actions.add_child(reload)
	var save := Button.new()
	save.text = "Save terrain"
	save.pressed.connect(_save_document)
	actions.add_child(save)
	add_child(actions)
	_cell_grid = GridContainer.new()
	_cell_grid.columns = TerrainDocumentClass.ROOM_WIDTH
	_cell_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_cell_grid)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_reload_rooms()

func _reload_rooms() -> void:
	_room_paths.clear()
	_room_select.clear()
	var directory := DirAccess.open("res://data/diorama/terrain")
	if directory == null:
		_status.text = "Missing res://data/diorama/terrain"
		return
	for filename in directory.get_files():
		var fields: PackedStringArray = filename.trim_suffix(".terrain").split("-")
		if filename.ends_with(".terrain") and fields.size() == 3:
			_room_paths.append("res://data/diorama/terrain".path_join(filename))
	_room_paths.sort()
	for path in _room_paths:
		_room_select.add_item(path.get_file().trim_suffix(".terrain"))
	if not _room_paths.is_empty():
		_room_select.select(0)
		_load_room(0)
	else:
		_status.text = "No room terrain files found"

func _on_room_selected(index: int) -> void:
	_load_room(index)

func _load_room(index: int) -> void:
	if index < 0 or index >= _room_paths.size():
		return
	_document = TerrainDocumentClass.load_from_file(_room_paths[index])
	if _document == null:
		_status.text = "Could not read terrain source"
		return
	for child in _cell_grid.get_children():
		child.queue_free()
	for row in range(TerrainDocumentClass.ROOM_HEIGHT):
		for column in range(TerrainDocumentClass.ROOM_WIDTH):
			var spin := SpinBox.new()
			spin.custom_minimum_size = Vector2(54, 26)
			spin.min_value = -1.0
			spin.max_value = 64.0
			spin.step = VoxelScale.VOXEL_SIZE
			spin.allow_greater = false
			spin.allow_lesser = false
			spin.value = _document.level_at(column, row)
			spin.tooltip_text = "cell (%d,%d), -1 is void" % [column, row]
			spin.set_meta("cell_x", column)
			spin.set_meta("cell_y", row)
			spin.value_changed.connect(_on_cell_changed.bind(spin))
			_cell_grid.add_child(spin)
	_status.text = "Editing %s — values are world units, snapped to 1/16 in geometry" % _room_select.get_item_text(index)

func _on_cell_changed(value: float, spin: SpinBox) -> void:
	if _document == null:
		return
	_document.set_level(int(spin.get_meta("cell_x")), int(spin.get_meta("cell_y")), value)
	_status.text = "Unsaved changes — Save terrain writes the existing .terrain source"
	preview_requested.emit()

func _save_document() -> void:
	if _document == null:
		return
	var error: Error = _document.save()
	if error != OK:
		_status.text = "Save failed: %s" % error_string(error)
		return
	_status.text = "Saved %s" % _document.file_path.get_file()
	preview_requested.emit()
