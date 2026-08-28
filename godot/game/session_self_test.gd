extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")

var _failures: Array[String] = []
var _checks: int = 0

func _init() -> void:
	if OS.get_environment("GODOT_FFA_ROM").strip_edges().is_empty():
		print("FFA Godot session self-test: real ROM not supplied; integration case not attempted")
		quit(0)
		return
	call_deferred("_run_real_session")

func _run_real_session() -> void:
	var session: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(session)
	await process_frame
	_check(session._player != null, "real-ROM session initializes its native player")
	_check(session._sword_streams.size() == 16,
		"session prepares every directional attack stream during initialization")
	_check(session._rom.is_empty(), "session releases source ROM bytes after initialization")
	_check(session._player != null and session._player.position == Vector3(77.0, 3.0, 44.5),
		"session starts from the hand-authored native spawn")
	_check(session._active_attack == null, "session begins without an active attack")
	if session._player != null:
		session._fixed_tick(InputFrame.A)
		_check(session._active_attack != null and session._active_attack.active,
			"new A input starts the production sword timeline")
		_check(session._last_hit_target == 7, "production session resolves the hand-authored Rabite first hit")
		for _tick in 64:
			session._fixed_tick(0)
		_check(session._active_attack == null or not session._active_attack.active,
			"production sword timeline eventually completes")
	for failure in _failures:
		push_error("FFA Godot session self-test: " + failure)
	if _failures.is_empty():
		print("FFA Godot session self-test: %d real-ROM checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
