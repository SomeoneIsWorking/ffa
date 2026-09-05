extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const AttackState = preload("res://godot/game/attack_state.gd")

class CollisionVerdict extends RefCounted:
	var allowed := false
	func preflight(_flags: int, _source: Vector2i, _anchor: Vector3) -> Dictionary:
		return {"ok": true, "allowed": allowed}

var _checks := 0
var _failures := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var session: Node = game.get_node("Session")
	var collision := CollisionVerdict.new()
	session._attack_object_tile_collision = collision
	for facing in 4:
		for allowed in [false, true]:
			collision.allowed = allowed
			session._attack_runtime.reset()
			session._player.attack = AttackState.new()
			session._player.synchronize_input(0)
			session._player.set_facing(facing)
			session._will_charge.charge = 0
			session._fixed_tick(InputFrame.A)
			_check(session._attack_runtime.last_attack_charge == 0 and
				session._player.attack.main_state == (2 if allowed else 0),
				"real sword launch applies the collision verdict to dispatch state in the same frame")
			var ticks := 0
			while session._attack_runtime.is_active() and ticks < 128:
				session._fixed_tick(0)
				ticks += 1
			_check(ticks < 128 and session._player.attack.main_state == 0,
				"ordinary sword completion restores normal input without stranding attack state")
			session._fixed_tick(0)
			session._will_charge.charge = 1
			session._fixed_tick(InputFrame.A)
			_check(session._attack_runtime.last_attack_charge == 1 and session._will_charge.charge == 0,
				"a new physical attack edge is admitted after the preceding attack completes")
	session._attack_runtime.reset()
	session._player.attack.main_state = 2
	session._fixed_tick(0)
	_check(session._player.attack.main_state == 0,
		"an already-entered attack dispatch completes even with all object slots empty")
	game.queue_free()
	await process_frame
	print("Native attack session: %d real-ROM checks, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(description)
