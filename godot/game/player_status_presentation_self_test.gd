extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var session: Node = game.get_node("Session")
	_check(session.startup_status().ok and session._player != null,
		"production scene initializes the native player and decoded pose cache")
	var start_position: Vector3 = session._player.position
	var inflicted: Dictionary = session._player_status.inflict(PlayerStatus.STONE)
	var input_frame := InputFrame.new(InputFrame.RIGHT, InputFrame.RIGHT)
	var dispatch_requested: bool = session._player.tick_frame(input_frame,
		func(_from: Vector3, destination: Vector3) -> float: return destination.y,
		false, int(session._player_status.flags))
	session._update_presentation()
	_check(inflicted.ok and inflicted.new == PlayerStatus.STONE and not dispatch_requested and
			session._player.position.x > start_position.x and session._player.walking,
		"Stone preserves the native movement tick instead of freezing the player")
	_check(session.player_marker.current_animation == PlayerDecoder.animation_index(0, false),
		"a moving Stone player presents the source-selected standing-east pose")
	var transformed: Dictionary = session._player_status.inflict(PlayerStatus.MOOGLE)
	session._update_presentation()
	_check(transformed.ok and transformed.new == PlayerStatus.MOOGLE and
			session.player_marker.current_animation == PlayerDecoder.animation_index(0, false, true),
		"Stone masks the walking phase after Moogle selects its transformed pose family")
	var cleared: Dictionary = session._player_status.clear(PlayerStatus.STONE)
	session._update_presentation()
	_check(cleared.ok and cleared.removed == PlayerStatus.STONE and
			session.player_marker.current_animation == PlayerDecoder.animation_index(0, true, true),
		"clearing Stone restores the live Moogle walking-east pose without decoding again")
	game.queue_free()
	await process_frame
	for failure in _failures:
		push_error("FFA player-status presentation self-test: " + failure)
	if _failures.is_empty():
		print("FFA player-status presentation self-test: %d real-scene checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
