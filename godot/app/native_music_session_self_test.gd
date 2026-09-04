extends SceneTree

const SaveStore = preload("res://godot/game/native_save_store.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var session: Node = game.get_node("Session")
	var selected: Dictionary = session.apply_native_script_event(
		{"op": "set_music", "request": 7})
	_check(selected.ok and session.native_audio.persistent_music_request == 7 and
		session.native_audio.current_music_request == 7 and
		session.native_audio.last_music_buffer_peak > 0.0,
		"production sSET_MUSIC selects and streams persistent request 7")
	var temporary: Dictionary = session.native_audio.request_temporary_music(0x12)
	var snapshot: Dictionary = session.native_snapshot()
	var encoded: Dictionary = SaveStore.encode(snapshot)
	var decoded: Dictionary = SaveStore.decode(encoded.bytes)
	_check(temporary.ok and int(snapshot.music.request) == 7 and
		int(snapshot.music.temporary_request) == 0x12 and decoded.ok and
		int(decoded.payload.music.request) == 7 and
		int(decoded.payload.music.temporary_request) == 0x12,
		"schema v5 encodes persistent and active temporary music requests")
	var stopped: Dictionary = session.apply_native_script_event(
		{"op": "set_music", "request": 0})
	_check(stopped.ok and session.native_audio.persistent_music_request == 0 and
		session.native_audio.current_music_request == -1,
		"production sSET_MUSIC request 0 stops persistent playback")
	var restored: Dictionary = session._restore_native_snapshot(decoded.payload)
	_check(restored.ok and session.native_audio.persistent_music_request == 7 and
		session.native_audio.current_music_request == 0x12,
		"production restore restarts both saved music selections")
	var invalid: Dictionary = snapshot.duplicate(true)
	invalid.music.temporary_request = 31
	var refused: Dictionary = session._restore_native_snapshot(invalid)
	_check(not refused.ok and session.native_audio.persistent_music_request == 7 and
		session.native_audio.current_music_request == 0x12,
		"out-of-range saved music is rejected before changing playback")
	session.native_audio.reset()
	game.queue_free()
	for failure in _failures:
		push_error("native music session self-test: " + failure)
	if _failures.is_empty():
		print("native music session self-test: %d production checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
