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
	var dark_world: WorldEnvironment = session.get_node("WorldEnvironment")
	var sun: DirectionalLight3D = session.get_node("Sun")
	var normal_background: Color = dark_world.environment.background_color
	var normal_ambient: float = dark_world.environment.ambient_light_energy
	var normal_sun: float = sun.light_energy
	_check(dark_world.present(0x100) == ERR_INVALID_PARAMETER and not dark_world.current_dark and
			dark_world.environment.background_color.is_equal_approx(normal_background) and
			is_equal_approx(dark_world.environment.ambient_light_energy, normal_ambient) and
			is_equal_approx(sun.light_energy, normal_sun),
		"world status presentation rejects an invalid flag byte without mutating the scene")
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
	var normal_moogle_texture: Texture2D = session.player_marker.texture
	var darkened: Dictionary = session._player_status.inflict(PlayerStatus.DARK)
	session._update_presentation()
	session._update_presentation()
	_check(darkened.ok and darkened.new == PlayerStatus.DARK and
			session.player_marker.current_dark and
			session.player_marker.texture != normal_moogle_texture,
		"production Dark status selects the source-remapped player palette")
	_check(dark_world.current_dark and
			is_equal_approx(dark_world.environment.ambient_light_energy,
				normal_ambient * dark_world.DARK_LIGHT_FRACTION) and
			is_equal_approx(sun.light_energy, normal_sun * dark_world.DARK_LIGHT_FRACTION) and
			dark_world.environment.background_color.is_equal_approx(Color(
				normal_background.r * dark_world.DARK_LIGHT_FRACTION,
				normal_background.g * dark_world.DARK_LIGHT_FRACTION,
				normal_background.b * dark_world.DARK_LIGHT_FRACTION,
				normal_background.a)),
		"production Dark status applies the source-derived one-in-four world light fraction once")
	var lightened: Dictionary = session._player_status.clear(PlayerStatus.DARK)
	session._update_presentation()
	_check(lightened.ok and lightened.removed == PlayerStatus.DARK and
			not session.player_marker.current_dark and
			session.player_marker.texture == normal_moogle_texture,
		"clearing Dark restores the cached Moogle palette without decoding again")
	_check(not dark_world.current_dark and
			dark_world.environment.background_color.is_equal_approx(normal_background) and
			is_equal_approx(dark_world.environment.ambient_light_energy, normal_ambient) and
			is_equal_approx(sun.light_energy, normal_sun),
		"clearing Dark restores the authored world environment and direct light")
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
