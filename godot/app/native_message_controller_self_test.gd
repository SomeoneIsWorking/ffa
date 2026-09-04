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
	var begin := controller.begin(PackedByteArray([0x10, 0xBF, 0xE2, 0xE8, 0xE1, 0xD7, 0x12, 0x11]), 80)
	_check(begin.ok and controller.is_active() and overlay.visible and overlay.message.text.is_empty() and
			not begin.awaiting_input and overlay.message.player_source_y == 80 and
			begin.visible_rows == 0 and begin.first_visible_row == 0,
		"message controller starts a hidden source dialog with its player-relative placement input")
	var open_setup: Dictionary = controller.tick(0)
	for _row in Controller.WINDOW_OUTER_ROWS:
		controller.tick(0)
	_check(open_setup.opening and open_setup.visible_rows == 0 and not controller.view().opening and
			controller.view().visible_rows == Controller.WINDOW_OUTER_ROWS,
		"dialog opening takes one setup plus eight top-to-bottom row calls before text starts")
	for tick in Controller.TEXT_DELAY_TICKS - 1:
		controller.tick(0)
	_check(overlay.message.text.is_empty(), "source text delay waits five fixed ticks before the first glyph")
	for tick in 1 + (4 * Controller.TEXT_DELAY_TICKS):
		controller.tick(0)
	_check(overlay.message.text == "Found" and controller.view().awaiting_input,
		"message controller reveals every source glyph at the source timer cadence")
	_check(controller.tick(0).blocks_gameplay and controller.is_active(),
		"source wait-input does not advance on an empty held-button mask after text completes")
	var close_setup := controller.tick(0x01)
	var first_restore := controller.tick(0)
	var acknowledged: Dictionary = _tick_count(controller, 0, Controller.WINDOW_OUTER_ROWS - 1)
	_check(close_setup.ok and close_setup.closing and
			close_setup.visible_rows == Controller.WINDOW_OUTER_ROWS and
			first_restore.first_visible_row == 1 and first_restore.visible_rows == 7 and
			acknowledged.acknowledged and not controller.is_active() and not overlay.visible,
		"held input starts close setup before eight top-down restores acknowledge the message")
	var invalid_position := controller.begin(
		PackedByteArray([0x10, 0xBF, 0xE2, 0xE8, 0xE1, 0xD7, 0x12, 0x11]), 256)
	_check(not invalid_position.ok and not controller.is_active(),
		"message controller rejects a player position outside getPlayerY's unsigned range")
	var cleared := controller.begin(PackedByteArray([
		0x10, 0xBF, 0xE2, 0xE8, 0xE1, 0xD7, 0x12, 0x1B, 0xBB, 0xC8, 0xD2, 0x12, 0x11]), 79)
	_tick_count(controller, 0, Controller.WINDOW_OPEN_TICKS)
	for tick in 5 * Controller.TEXT_DELAY_TICKS:
		controller.tick(0)
	_check(cleared.ok and cleared.page_count == 2 and overlay.message.text == "Found",
		"message controller completes the source page before a clear-dialog control")
	var advanced := controller.tick(0x01)
	_check(advanced.ok and not advanced.get("acknowledged", false) and controller.is_active() and overlay.visible and
		overlay.message.text.is_empty() and advanced.page_index == 1 and not advanced.awaiting_input,
		"clear-dialog clears the visible page after its preceding source wait-input")
	for tick in 3 * Controller.TEXT_DELAY_TICKS:
		controller.tick(0)
	_check(overlay.message.text == "BOY" and controller.view().awaiting_input,
		"the clear-dialog replacement page uses the same source text cadence")
	var final_close := controller.tick(0x01)
	var completed: Dictionary = _tick_count(controller, 0, Controller.WINDOW_OUTER_ROWS)
	_check(final_close.ok and final_close.closing and completed.acknowledged and
			not controller.is_active() and not overlay.visible,
		"the final source page closes through its full row transition after acknowledgement")
	print("native message controller self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)

func _tick_count(controller: RefCounted, held_buttons: int, count: int) -> Dictionary:
	var result: Dictionary = {}
	for _tick in count:
		result = controller.tick(held_buttons)
	return result
