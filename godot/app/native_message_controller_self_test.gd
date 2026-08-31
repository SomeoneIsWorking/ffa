extends SceneTree

const Controller = preload("res://godot/app/native_message_controller.gd")

class OverlayProbe extends RefCounted:
	var visible := false
	var message: Dictionary = {}
	func present(next_message: Dictionary, waiting: bool) -> void:
		message = next_message.duplicate(true)
		visible = waiting

var _checks := 0
var _failures := 0

func _init() -> void:
	var overlay := OverlayProbe.new()
	var controller := Controller.new(overlay)
	var begin := controller.begin(PackedByteArray([0x10, 0xBF, 0xE2, 0xE8, 0xE1, 0xD7, 0x12, 0x11]))
	_check(begin.ok and controller.is_active() and overlay.visible and overlay.message.text == "Found",
		"message controller presents one decoded source dialog before acknowledgement")
	_check(controller.tick(0).blocks_gameplay and controller.is_active(),
		"source wait-input does not advance on an empty held-button mask")
	var acknowledged := controller.tick(0x01)
	_check(acknowledged.ok and acknowledged.acknowledged and not controller.is_active() and not overlay.visible,
		"source wait-input advances from a held button and dismisses the dialog")
	var unsupported := controller.begin(PackedByteArray([0x10, 0x1B, 0x12, 0x11]))
	_check(not unsupported.ok and "clear-dialog" in String(unsupported.error),
		"message controller refuses controls whose presentation sequence is not implemented")
	print("native message controller self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
