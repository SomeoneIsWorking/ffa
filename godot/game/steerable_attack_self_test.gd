extends SceneTree

const AttackObjects = preload("res://godot/game/player_attack_objects.gd")
const AttackRuntime = preload("res://godot/game/native_player_attack_runtime.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")

class TestPlayer extends RefCounted:
	var position := Vector3(4, 0, 4)
	var facing := 0
	var last_input: RefCounted = InputFrame.new()

var _checks := 0
var _failures := 0
var _collision_allowed := true
var _collision_calls := 0
var _last_collision_source := Vector2i.ZERO
var _last_collision_anchor := Vector3.ZERO

func _init() -> void:
	_test_steering_and_timing()
	_test_collision_and_bounds()
	_test_record_placement()
	_test_runtime_input_handoff()
	print("Steerable attack: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_steering_and_timing() -> void:
	var frames := _frames(3)
	var objects := AttackObjects.new()
	_check(objects.begin(0x1d, frames, 0, Vector3(4, 0, 4), 1,
		_project, 0x80, _collision), "control $03 enters the shipping steerable state")
	if objects.active_slots().is_empty():
		return
	_check(objects.slots[5].function_state == 8 and objects.slots[5].direction == 0x11,
		"entry retains sprite direction $11 independently of control $53")
	for _index in 2:
		_check(objects.tick(frames, Vector3.ZERO, 2, 5) and objects.slots[5].position == Vector3(4, 0, 4),
			"held input waits for the decoded header timer")
	_check(objects.tick(frames, Vector3.ZERO, 2, 5) and
		objects.slots[5].runtime_position == Vector2i(66, 62) and objects.slots[5].direction == 5 and
		objects.slots[5].sprite_direction == 0x81,
		"diagonal input moves two source pixels per axis and selects the diagonal sprite")
	for _index in 3:
		_check(objects.tick(frames, Vector3(7, 0, 7), 8, 0), "released steering advances")
	_check(objects.slots[5].runtime_position == Vector2i(68, 60) and
		objects.slots[5].position == Vector3(4.25, 0, 3.75),
		"release retains the projectile heading and never reanchors to the player")
	objects.slots[5].speed_timer = 1
	_check(objects.tick(frames, Vector3.ZERO, 1, 2) and
		objects.slots[5].runtime_position == Vector2i(65, 60) and objects.slots[5].sprite_direction == 2,
		"opposite held input turns immediately on a ready tick")
	objects.slots[5].speed_timer = 1
	_check(objects.tick(frames, Vector3.ZERO, 1, 3) and
		objects.slots[5].runtime_position == Vector2i(65, 60) and objects.slots[5].direction == 3 and
		objects.slots[5].sprite_direction == 0, "conflicting inputs take the source no-displacement branch")
	objects.slots[5].speed_timer = 0
	_check(objects.tick(frames) and objects.slots[5].speed_timer == 255,
		"zero timer wraps as a byte instead of moving prematurely")
	var before: Dictionary = objects.slots[5].duplicate(true)
	_check(not objects.tick(frames, Vector3.ZERO, 1, 16) and objects.slots[5] == before,
		"invalid input fails without mutating the active slot")

func _test_collision_and_bounds() -> void:
	for collision_allowed in [true, false]:
		_collision_allowed = true
		var frames := _frames(1)
		var objects := AttackObjects.new()
		_check(objects.begin(0x1d, frames, 0, Vector3(158.0 / 16.0, 0, 4), 1,
			_project, 0x80, _collision), "edge fixture initializes")
		_collision_allowed = collision_allowed
		_collision_calls = 0
		_check(objects.tick(frames, Vector3.ZERO, 1, 1) and objects.active_slots().is_empty(),
			"blocked or offscreen projectile retires its reserved attack slot")
		_check(_collision_calls == 1, "tile preflight executes before screen retirement")
	_collision_allowed = true

func _test_runtime_input_handoff() -> void:
	var runtime := AttackRuntime.new()
	runtime.configure_attack_object_seams(_project, _collision, {}, Callable())
	var player := TestPlayer.new()
	var frames := _frames(1)
	var started: Dictionary = runtime.start_spell(6, 0x1d, frames, player,
		{"will_used": 0, "attack_elements": 4, "magic_power": 12})
	_check(started.ok, "equipped Ice uses the same native attack runtime: %s" % str(started.get("error", "")))
	if not started.ok:
		return
	player.last_input = InputFrame.new(InputFrame.UP | InputFrame.RIGHT)
	_check(runtime.tick(frames, player, Callable()).ok and
		runtime.attack_objects.slots[5].runtime_position == Vector2i(66, 62),
		"runtime supplies the complete held diagonal, independently of facing priority")

func _test_record_placement() -> void:
	var frames := _frames(1)
	_collision_allowed = false
	_collision_calls = 0
	var objects := AttackObjects.new()
	_check(objects.begin(0x1d, frames, 0, Vector3(4, 0, 4), 1, _project, 0x80, _collision) and
		objects.active_slots().is_empty() and _collision_calls == 1,
		"blocked normal entry retires Ice before its first steering tick")
	_collision_allowed = true
	frames[0x1d].programs[0].records[0].source_x_offset = -10
	objects = AttackObjects.new()
	_check(objects.begin(0x1d, frames, 0, Vector3.ZERO, 1, _project, 0x80, _collision) and
		objects.slots[5].active and objects.slots[5].runtime_position == Vector2i(246, 0),
		"normal entry wraps source bytes without applying state-8 screen retirement")
	_check(_last_collision_source == Vector2i(246, 0) and _last_collision_anchor == Vector3.ZERO and
		objects.slots[5].position == Vector3(-0.625, 0, 0),
		"wrapped tile queries retain the anchor room while authored placement keeps its signed offset")
	# The shared normal-record path must check later records, not just Ice's transition.
	frames[0x1d].programs[0].records = [
		{"control": 0x50, "sprite_selector": 0x11, "source_x_offset": 0, "source_y_offset": 0},
		{"control": 0x50, "sprite_selector": 0x12, "source_x_offset": 2, "source_y_offset": 3}]
	objects = AttackObjects.new()
	_check(objects.begin(0x1d, frames, 0, Vector3(4, 0, 4), 1, _project, 0x80, _collision),
		"ordinary state-1 record starts through the same placement owner")
	_collision_allowed = false
	_collision_calls = 0
	_check(objects.tick(frames, Vector3(5, 0, 4), 1) and objects.active_slots().is_empty() and
		_collision_calls == 1 and _last_collision_source == Vector2i(82, 67),
		"later normal records query their current player anchor and retire on collision")
	_collision_allowed = true

func _frames(speed: int) -> Dictionary:
	var programs: Array[Dictionary] = []
	for _index in 16:
		programs.append({"ok": true, "sprite_offset": 1, "terminator_offset": 5,
			"records": [{"control": 0x53, "sprite_selector": 0x11,
				"source_y_offset": 0, "source_x_offset": 0}]})
	return {0x1d: {"ok": true, "object_id": 5, "speed_ticks": speed, "collision_flags": 0x5a,
		"programs": programs}}

func _project(position: Vector3) -> Vector2i:
	return Vector2i(roundi(position.x * 16), roundi(position.z * 16))

func _collision(_flags: int, source: Vector2i, anchor: Vector3) -> Dictionary:
	_collision_calls += 1
	_last_collision_source = source
	_last_collision_anchor = anchor
	return {"ok": true, "allowed": _collision_allowed}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(description)
