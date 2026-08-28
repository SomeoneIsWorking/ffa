class_name FfaInputTracker
extends RefCounted

const InputFrame = preload("res://godot/game/input_frame.gd")

var _previous_held_buttons: int = 0

func sample(held_buttons: int) -> RefCounted:
	var normalized_buttons := held_buttons & InputFrame.BUTTON_MASK
	var newly_pressed := normalized_buttons & (~_previous_held_buttons)
	_previous_held_buttons = normalized_buttons
	return InputFrame.new(normalized_buttons, newly_pressed)

func reset(held_buttons: int = 0) -> void:
	_previous_held_buttons = held_buttons & InputFrame.BUTTON_MASK
