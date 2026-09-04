class_name FfaNativeModalPresentation
extends RefCounted

const MessageController = preload("res://godot/app/native_message_controller.gd")

## Owns the source-coordinate seam shared by player-relative native dialogs. Gameplay owners
## provide authored positions; overlays receive the unsigned room-local Y consumed by drawWindow.

var validation_error := ""
var message_controller: RefCounted
var _world: Object
var _player: RefCounted
var _level_up_overlay: Object
var _failure: Callable

func _init(world: Object, player: RefCounted, message_overlay: Object,
		level_up_overlay: Object, failure: Callable) -> void:
	_world = world
	_player = player
	_level_up_overlay = level_up_overlay
	_failure = failure
	if _world == null or not _world.has_method("source_pixel_position") or _player == null or \
			_level_up_overlay == null or not _level_up_overlay.has_method("present") or \
			not _failure.is_valid():
		validation_error = "native modal presentation requires world, player, overlays, and failure owners"
		return
	message_controller = MessageController.new(message_overlay)
	validation_error = message_controller.validation_error

func present_level_up(level_up: RefCounted, stats: Dictionary,
		combat_totals: Dictionary = {}) -> bool:
	var source_y := _player_source_y()
	if source_y < 0:
		_failure.call("native level-up player source projection failed")
		return false
	_level_up_overlay.present(level_up, stats, source_y, combat_totals)
	return true

func begin_message(bytes: Variant) -> Dictionary:
	var source_y := _player_source_y()
	if source_y < 0:
		return {"ok": false, "error": "native message player source projection failed"}
	return message_controller.begin(bytes, source_y)

func message_is_active() -> bool:
	return message_controller != null and message_controller.is_active()

func tick_message(held_buttons: int) -> Dictionary:
	return message_controller.tick(held_buttons)

func _player_source_y() -> int:
	var source: Variant = _world.source_pixel_position(_player.position)
	return source.y if source is Vector2i and source.y >= 0 and source.y <= 0xFF else -1
