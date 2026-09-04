extends SceneTree

const ModalPresentation = preload("res://godot/app/native_modal_presentation.gd")

class WorldProbe extends RefCounted:
	var source: Variant = Vector2i(24, 80)
	func source_pixel_position(_position: Vector3) -> Variant:
		return source

class PlayerProbe extends RefCounted:
	var position := Vector3(1.0, 2.0, 3.0)

class OverlayProbe extends RefCounted:
	var player_source_y := -1
	var visible := false
	var message: Dictionary = {}
	func present(first: Variant, second: Variant, third: Variant = null) -> void:
		if third == null:
			message = first.duplicate(true)
			visible = bool(second)
			player_source_y = int(message.get("player_source_y", -1))
		else:
			player_source_y = int(third)

var _checks := 0
var _failures := 0
var _last_failure := ""

func _init() -> void:
	var world := WorldProbe.new()
	var player := PlayerProbe.new()
	var message_overlay := OverlayProbe.new()
	var level_overlay := OverlayProbe.new()
	var presentation := ModalPresentation.new(world, player, message_overlay, level_overlay,
		Callable(self, "_record_failure"))
	_check(presentation.validation_error.is_empty() and presentation.present_level_up(null, {}) and
		level_overlay.player_source_y == 80,
		"modal presentation projects the live authored player through the world for level-up placement")
	var message := presentation.begin_message(
		PackedByteArray([0x10, 0xBF, 0xE2, 0xE8, 0xE1, 0xD7, 0x12, 0x11]))
	_check(message.ok and presentation.message_is_active() and message_overlay.player_source_y == 80,
		"modal presentation gives the source dialog controller the same live player Y")
	presentation.tick_message(0)
	world.source = null
	_check(not presentation.present_level_up(null, {}) and
		_last_failure == "native level-up player source projection failed",
		"modal presentation reports a missing source projection through the session failure boundary")
	print("native modal presentation self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _record_failure(message: String) -> void:
	_last_failure = message

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
