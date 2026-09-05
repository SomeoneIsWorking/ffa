class_name FfaNativeGameShell
extends Node3D

const PhysicalInput = preload("res://godot/app/physical_input.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const SaveStore = preload("res://godot/game/native_save_store.gd")
const StartupMenu = preload("res://godot/game/native_startup_menu.gd")

@export var save_path_format: String = SaveStore.DEFAULT_PATH_FORMAT

@onready var session: Node3D = $Session
@onready var startup_overlay: Control = $StartupHud/StartupOverlay
@onready var rom_setup_overlay: Control = $StartupHud/RomSetupOverlay
@onready var change_rom_button: Button = $StartupHud/ChangeRom

var _menu: RefCounted
var _physical_input: RefCounted = PhysicalInput.new()
var _selection_pending: bool = false
var _pending_operation := ""
var _started: bool = false

func _ready() -> void:
	rom_setup_overlay.rom_selected.connect(_accept_rom_selection)
	rom_setup_overlay.cancel_requested.connect(_cancel_rom_setup)
	change_rom_button.pressed.connect(_show_rom_reselection)
	_refresh_slot_summaries()
	var session_status: Dictionary = session.startup_status()
	if not session_status.ok:
		_menu.block(String(session_status.error))
		startup_overlay.visible = false
		change_rom_button.visible = false
		rom_setup_overlay.present(String(session_status.error))
	else:
		rom_setup_overlay.dismiss()
		change_rom_button.visible = true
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
	_pending_operation = String(command.get("operation", ""))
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

func _accept_rom_selection(path: String) -> void:
	var accepted: Dictionary = RomSource.accept_selection(path)
	if not accepted.ok:
		rom_setup_overlay.present(String(accepted.error))
		return
	get_tree().reload_current_scene()

func _show_rom_reselection() -> void:
	startup_overlay.visible = false
	change_rom_button.visible = false
	rom_setup_overlay.present("Choose a replacement ROM or ZIP. The current selection remains active " +
		"until the replacement passes validation.", true)

func _cancel_rom_setup() -> void:
	if session.startup_status().ok:
		rom_setup_overlay.dismiss()
		change_rom_button.visible = true
		startup_overlay.present(_menu)
	else:
		get_tree().quit()

func _refresh_slot_summaries() -> void:
	var summaries: Array[Dictionary] = []
	for slot in range(1, SaveStore.SLOT_COUNT + 1):
		summaries.append(SaveStore.inspect_slot(slot, save_path_format))
	var previous_cursor := int(_menu.cursor) if _menu != null else 0
	_menu = StartupMenu.new(summaries)
	_menu.cursor = mini(previous_cursor, _menu.entries().size() - 1)

func _start_session() -> void:
	if _pending_operation == "new_game":
		# Source script_0003 begins with sSET_MUSIC 1. Reuse the session's semantic effect boundary;
		# loading a save bypasses this and retains its persisted audio projection.
		var opening_music: Dictionary = session.apply_native_script_event({"op": "set_music", "request": 1})
		if not opening_music.ok:
			_menu.apply_result(opening_music)
			_selection_pending = false
			_pending_operation = ""
			startup_overlay.present(_menu)
			return
	_selection_pending = false
	_pending_operation = ""
	_started = true
	startup_overlay.visible = false
	change_rom_button.visible = false
	session.process_mode = Node.PROCESS_MODE_INHERIT
	set_process(false)
