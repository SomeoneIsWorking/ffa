class_name FfaNativeRomSetupOverlay
extends Control

signal rom_selected(path: String)
signal cancel_requested

@onready var message: Label = $Panel/Message
@onready var browse_button: Button = $Panel/Browse
@onready var quit_button: Button = $Panel/Quit
@onready var picker: FileDialog = $Picker

func _ready() -> void:
	browse_button.pressed.connect(_open_picker)
	quit_button.pressed.connect(func() -> void: cancel_requested.emit())
	picker.file_selected.connect(func(path: String) -> void: rom_selected.emit(path))

func present(error: String, can_cancel: bool = false) -> void:
	message.text = error
	quit_button.text = "Back" if can_cancel else "Quit"
	visible = true
	browse_button.grab_focus()

func dismiss() -> void:
	visible = false
	picker.hide()

func _open_picker() -> void:
	picker.popup_centered_ratio(0.72)
