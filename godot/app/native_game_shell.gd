class_name FfaNativeGameShell
extends Node3D

const PhysicalInput = preload("res://godot/app/physical_input.gd")
const SaveStore = preload("res://godot/game/native_save_store.gd")
const StartupMenu = preload("res://godot/game/native_startup_menu.gd")

@export var save_path_format: String = SaveStore.DEFAULT_PATH_FORMAT

@onready var session: Node3D = $Session
@onready var startup_overlay: Control = $StartupHud/StartupOverlay

var _menu: RefCounted
var _physical_input: RefCounted = PhysicalInput.new()
var _selection_pending: bool = false
var _started: bool = false

func _ready() -> void:
	_refresh_slot_summaries()
	var session_status: Dictionary = session.startup_status()
	if not session_status.ok:
		_menu.block(String(session_status.error))
	startup_overlay.present(_menu)

func _process(_delta: float) -> void:
	handle_startup_input(_physical_input.sample_keyboard())

func handle_startup_input(held_buttons: int) -> Dictionary:
	if _started:
		return {"changed": false, "started": true}
	if _selection_pending:
		if held_buttons == 0:
			_start_session()
			return {"changed": true, "started": true}
		return {"changed": false, "started": false, "waiting_for_release": true}
	var result: Dictionary = _menu.handle_input(held_buttons)
	if not bool(result.get("selected", false)):
		if bool(result.get("changed", false)):
			startup_overlay.present(_menu)
		return result
	var command: Dictionary = result.command
	if String(command.operation) == "load":
		var loaded: Dictionary = session.execute_native_save_command(command, save_path_format)
		if not loaded.ok:
			_menu.apply_result(loaded)
			startup_overlay.present(_menu)
			return {"changed": true, "selected": false, "error": loaded.error}
	_menu.message = "Release controls to begin"
	_selection_pending = true
	startup_overlay.present(_menu)
	return {"changed": true, "selected": true, "waiting_for_release": true,
		"command": command}

func refresh_slot_summaries() -> void:
	if _started:
		return
	_refresh_slot_summaries()
	var session_status: Dictionary = session.startup_status()
	if not session_status.ok:
		_menu.block(String(session_status.error))
	startup_overlay.present(_menu)

func _refresh_slot_summaries() -> void:
	var summaries: Array[Dictionary] = []
	for slot in range(1, SaveStore.SLOT_COUNT + 1):
		summaries.append(SaveStore.inspect_slot(slot, save_path_format))
	var previous_cursor := int(_menu.cursor) if _menu != null else 0
	_menu = StartupMenu.new(summaries)
	_menu.cursor = mini(previous_cursor, _menu.entries().size() - 1)

func _start_session() -> void:
	_selection_pending = false
	_started = true
	startup_overlay.visible = false
	session.process_mode = Node.PROCESS_MODE_INHERIT
	set_process(false)
