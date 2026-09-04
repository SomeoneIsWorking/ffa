extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const StatusInfliction = preload("res://godot/game/player_status_infliction.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	_test_moogle_timing_and_held_input()
	_test_poison_scan_latency()
	_test_multiple_status_order()
	_test_rejections()
	for failure in _failures:
		push_error("FFA status-infliction self-test: " + failure)
	if _failures.is_empty():
		print("FFA status-infliction self-test: %d source-timing checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _test_moogle_timing_and_held_input() -> void:
	var sequence: RefCounted = StatusInfliction.new()
	var begun: Dictionary = sequence.begin(PlayerStatus.MOOGLE, InputFrame.A)
	var initial_rows: int = sequence.view().visible_rows
	var setup: Dictionary = sequence.tick(InputFrame.A)
	var setup_rows: int = sequence.view().visible_rows
	var opening: Dictionary = _tick_count(sequence, InputFrame.A,
		StatusInfliction.WINDOW_OPEN_TICKS - 1)
	_check(begun.ok and begun.started and begun.sfx_id == 0x06 and
			setup.ok and initial_rows == 0 and setup_rows == 0 and opening.ok and
			sequence.phase == sequence.Phase.SCANNING and
			sequence.view().visible_rows == 4 and sequence.view().first_visible_row == 0,
		"Moogle starts SFX $06 and completes the 8x4 outer window's exact five-call open")
	var scanned: Dictionary = sequence.tick(InputFrame.A)
	var held: Dictionary = sequence.tick(InputFrame.A)
	_check(scanned.ok and held.ok and sequence.phase == sequence.Phase.WAITING and
			sequence.current_label == "Moog",
		"Moogle is the first scanned label and the held attack edge cannot dismiss it")
	sequence.tick(0)
	var dismissed: Dictionary = sequence.tick(InputFrame.B)
	_tick_count(sequence, 0, 4)
	var close_setup: Dictionary = sequence.view()
	sequence.tick(0)
	var first_restore: Dictionary = sequence.view()
	var completed: Dictionary = _tick_count(sequence, 0, 3)
	_check(dismissed.ok and completed.ok and completed.completed and
			completed.status_mask == PlayerStatus.MOOGLE and completed.music_id == 0x12 and
			close_setup.visible_rows == 4 and close_setup.first_visible_row == 0 and
			first_restore.visible_rows == 3 and first_restore.first_visible_row == 1 and
			not sequence.is_active(),
		"a fresh button closes Moogle through three scans, setup, then top-down row restores")

func _test_poison_scan_latency() -> void:
	var sequence: RefCounted = StatusInfliction.new()
	sequence.begin(PlayerStatus.POISON)
	_tick_count(sequence, 0, StatusInfliction.WINDOW_OPEN_TICKS)
	_tick_count(sequence, 0, 3)
	_check(sequence.phase == sequence.Phase.SCANNING and sequence.current_label.is_empty(),
		"Poison remains undiscovered for the three source frames after Moogle would display")
	sequence.tick(0)
	_check(sequence.phase == sequence.Phase.WAITING and sequence.current_label == "Pois",
		"the fourth source scan displays Poison")

func _test_multiple_status_order() -> void:
	var sequence: RefCounted = StatusInfliction.new()
	var mask := PlayerStatus.MOOGLE | PlayerStatus.DARK
	sequence.begin(mask)
	_tick_count(sequence, 0, StatusInfliction.WINDOW_OPEN_TICKS)
	sequence.tick(0)
	var first_label: String = sequence.current_label
	sequence.tick(InputFrame.A)
	sequence.tick(0)
	sequence.tick(0)
	var second_label: String = sequence.current_label
	sequence.tick(InputFrame.B)
	var completed: Dictionary = _tick_count(sequence, 0, 6)
	_check(first_label == "Moog" and second_label == "Dark" and completed.completed and
			completed.status_mask == mask and completed.music_id == 0x12,
		"multi-status windows require one fresh dismissal per Moogle-to-Poison label")

func _test_rejections() -> void:
	var sequence: RefCounted = StatusInfliction.new()
	var empty: Dictionary = sequence.begin(0)
	var invalid: Dictionary = sequence.begin(PlayerStatus.FUJI_ASK)
	var begun: Dictionary = sequence.begin(PlayerStatus.STONE)
	var reentrant: Dictionary = sequence.begin(PlayerStatus.DARK)
	_check(empty.ok and not empty.started and not invalid.ok and begun.ok and not reentrant.ok,
		"the window accepts one non-empty clearable transaction and rejects Fuji/reentrancy")

func _tick_count(sequence: RefCounted, held_buttons: int, count: int) -> Dictionary:
	var result: Dictionary = {}
	for _index in count:
		result = sequence.tick(held_buttons)
		if not result.ok or bool(result.get("completed", false)):
			return result
	return result

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
