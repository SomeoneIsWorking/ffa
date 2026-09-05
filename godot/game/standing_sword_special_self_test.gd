extends SceneTree

const StandingSword = preload("res://godot/game/standing_sword_special.gd")
const Runtime = preload("res://godot/game/native_player_attack_runtime.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const Will = preload("res://godot/game/will_charge.gd")
const Player = preload("res://godot/game/player_state.gd")

var _checks := 0
var _failures := 0
var _allow_collision := true
var _queries := 0

func _init() -> void:
	_test_release_and_expiry()
	_test_runtime_dispatch()
	print("Standing sword special: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)

func _test_release_and_expiry() -> void:
	var special := StandingSword.new()
	_check(not special.tick(InputFrame.A).ok, "inactive special refuses advancement")
	special.begin()
	for _tick in StandingSword.DURATION_TICKS - 1:
		var result := special.tick(InputFrame.A)
		_check(result.ok and not result.completed, "held A retains the special before expiry")
	var finished := special.tick(InputFrame.A)
	_check(finished.ok and finished.completed and finished.reason == "expired" and
		finished.sfx_request == 0x22 and not special.active, "expiry completes once with source SFX $22")
	special.begin()
	var released := special.tick(InputFrame.B)
	_check(released.ok and released.completed and released.reason == "released" and
		released.sfx_request == 0x22, "B cannot sustain the source held-A lifecycle")
	_check(not special.tick(0).ok, "completion cannot emit a second SFX")

func _test_runtime_dispatch() -> void:
	var frame := _frame()
	var frames := {1: frame}
	var player := Player.new(Vector3(4, 0, 4))
	player.set_facing(Player.Facing.EAST)
	player.last_input = InputFrame.new(InputFrame.A, InputFrame.A)
	var will := Will.new()
	will.charge = Will.MAX_CHARGE
	var runtime := Runtime.new()
	var started := runtime.start(frame, frame.programs, frames, player, will, _project, _collision)
	_check(started.ok and started.clear_player_damage and runtime.standing_sword != null and
		runtime.flying_sword == null and will.charge == 0, "standing full-Will selects the source looping lifecycle")
	for _tick in 10:
		var result := runtime.tick(frames, player, Callable())
		_check(result.ok and not result.completed and runtime.attack_objects.slots[5].function_state == 3,
			"standing sword loops without starting a flying return")
	_allow_collision = false
	for _tick in 4:
		_check(runtime.tick(frames, player, Callable()).ok, "collision retires an individual looping object")
	_check(runtime.is_active() and runtime.attack_objects.active_slots().is_empty(),
		"the held-A lifecycle survives an individual object's collision retirement")
	player.last_input = InputFrame.new(0)
	_queries = 0
	var stopped := runtime.tick(frames, player, Callable())
	_check(stopped.ok and stopped.completed and stopped.sfx_request == 0x22 and
		not runtime.is_active() and _queries == 0, "release destroys all slots before any next record query")
	_allow_collision = true
	will.charge = Will.MAX_CHARGE
	player.last_input = InputFrame.new(InputFrame.A | InputFrame.RIGHT)
	started = runtime.start(frame, frame.programs, frames, player, will, _project, _collision)
	_check(started.ok and runtime.standing_sword == null and runtime.flying_sword != null and
		runtime.attack_objects.slots[5].function_state == 2, "direction-held full-Will preserves the flying branch")
	_allow_collision = false
	will.charge = Will.MAX_CHARGE
	started = runtime.start(frame, frame.programs, frames, player, will, _project, _collision)
	_check(started.ok and runtime.is_active() and runtime.attack_objects.active_slots().is_empty(),
		"flying entry collision retains the pending return lifecycle without an active object")
	var returning := runtime.tick(frames, player, func(_from: Vector3, to: Vector3) -> float: return to.y)
	_check(returning.ok and not returning.completed and runtime.is_active() and
		runtime.attack_objects.active_slots().is_empty(), "colliding return entry still requires completion dispatch")
	var returned := runtime.tick(frames, player, func(_from: Vector3, to: Vector3) -> float: return to.y)
	_check(returned.ok and returned.completed and not runtime.is_active(), "object-free flying return completes once")
	runtime.reset()
	_check(runtime.standing_sword == null and not runtime.is_active(), "reset clears special lifetime")

func _frame() -> Dictionary:
	var programs: Array = []
	for index in 16:
		var records: Array = [{"control": 0x91, "sprite_selector": 0x11,
			"source_x_offset": 0, "source_y_offset": 0},
			{"control": 0x52, "sprite_selector": 0x12, "source_x_offset": 2, "source_y_offset": 0}]
		if index >= 8 and index < 12:
			records = [{"control": 0x65, "sprite_selector": 6, "source_x_offset": 0, "source_y_offset": 0}]
		programs.append({"ok": true, "sprite_offset": 1, "terminator_offset": 1, "records": records})
	return {"ok": true, "object_id": 5, "speed_ticks": 4, "collision_flags": 0x48, "programs": programs}

func _project(position: Vector3) -> Vector2i:
	return Vector2i(roundi(position.x * 16), roundi(position.z * 16))

func _collision(_flags: int, _source: Vector2i, _anchor: Vector3) -> Dictionary:
	_queries += 1
	return {"ok": true, "allowed": _allow_collision}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(description)
