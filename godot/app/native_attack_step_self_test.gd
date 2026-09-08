extends SceneTree

const AttackStep = preload("res://godot/app/native_attack_step.gd")
const Runtime = preload("res://godot/game/native_player_attack_runtime.gd")
const Player = preload("res://godot/game/player_state.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const Will = preload("res://godot/game/will_charge.gd")

class TestAudio extends Node:
	var requests: Array[int] = []
	func request_sfx(request: int) -> Dictionary:
		requests.append(request)
		return {"ok": true}

var _checks := 0
var _failures := 0
var _collision_allowed := true
var _published_probes := 0

func _init() -> void:
	for facing in 4:
		for allowed in [false, true]:
			_test_normal_completion(facing, allowed)
	print("Native attack completion: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)

func _test_normal_completion(facing: int, allowed: bool) -> void:
	_collision_allowed = allowed
	_published_probes = 0
	var player := Player.new(Vector3(4, 0, 4))
	player.set_facing(facing)
	var runtime := Runtime.new()
	var audio := TestAudio.new()
	var frame := _frame()
	var frames := {1: frame}
	var will := Will.new()
	_check(player.tick(InputFrame.A, _floor, runtime.is_active()), "fresh A enters ordinary dispatch")
	var started := runtime.start(frame, frame.programs, frames, player, will, _project, _collision)
	AttackStep.publish(started, player, _publish_probe)
	_check(started.ok and player.attack.main_state == (2 if allowed else 0) and runtime.is_active() == allowed,
		"launch completes in the same frame if collision retires its first object")
	_check(runtime.attack_objects.active_slots().is_empty() == not allowed,
		"the production placement verdict controls object presence independently of dispatch")
	var completion_ticks := 4 if allowed else 0
	for tick in completion_ticks:
		_check(not player.tick(0, _floor, runtime.is_active()), "continuation does not dispatch another attack")
		var result := AttackStep.advance(runtime, frames, player, _floor, audio, _publish_probe)
		var should_complete := tick == completion_ticks - 1
		_check(result.ok and result.completed == should_complete and runtime.is_active() != should_complete and
			player.attack.main_state == (0 if should_complete else 2),
			"completion restores normal input exactly when the executor has no remaining work")
	_check(_published_probes == (1 if allowed else 0) and audio.requests.is_empty(),
		"ordinary completion scans only its entry placement, never the three timer-wait frames")
	_check(not AttackStep.needs_advance(runtime, player), "normal idle state does not schedule a second completion")
	player.tick(0, _floor, runtime.is_active())
	_check(player.tick(InputFrame.A, _floor, runtime.is_active()), "completion admits the next fresh attack edge")
	runtime.reset()
	_check(not runtime.is_active(), "reset clears object and special lifetimes")
	_check(AttackStep.needs_advance(runtime, player), "entered player attack state schedules its empty dispatcher")
	var empty := AttackStep.advance(runtime, frames, player, _floor, audio, _publish_probe)
	_check(empty.ok and empty.completed and player.attack.main_state == 0,
		"empty dispatcher returns normal within its current continuation frame")
	audio.free()

func _frame() -> Dictionary:
	var programs: Array = []
	for _index in 16:
		programs.append({"ok": true, "sprite_offset": 1, "terminator_offset": 5,
			"records": [{"control": 0x90, "sprite_selector": 1,
				"source_x_offset": 0, "source_y_offset": 0}]})
	return {"ok": true, "object_id": 5, "speed_ticks": 4, "collision_flags": 0x48, "programs": programs}

func _floor(_from: Vector3, to: Vector3) -> float:
	return to.y

func _project(position: Vector3) -> Vector2i:
	return Vector2i(roundi(position.x * 16), roundi(position.z * 16))

func _collision(_flags: int, _source: Vector2i, _anchor: Vector3) -> Dictionary:
	return {"ok": true, "allowed": _collision_allowed}

func _publish_probe(_probe: Dictionary) -> void:
	_published_probes += 1

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(description)
