extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var session: Node = game.get_node("Session")
	_check(session.startup_status().ok and
		session._player_stats == {"stamina": 2, "power": 2, "wisdom": 2, "will": 2} and
		session._progression.level == 1 and session._progression.experience == 0,
		"production level-up fixture starts from the canonical native state")
	var initial_music: Dictionary = session.native_audio.request_music(7)
	_check(initial_music.ok and session.native_audio.current_music_request == 7,
		"production level-up fixture starts its evidenced current music")
	var level_tick_before: int = session._player.tick_count
	var xp_reward: Dictionary = session.apply_native_script_event({"op": "give_xp", "amount": 16})
	session._fixed_tick(0)
	_check(session.native_audio.current_music_request == 0x1c and
		session.native_audio.last_music_buffer_sample_count > 0 and
		session.native_audio.last_music_buffer_peak > 0.0,
		"production level-up start streams source fanfare $1c")
	for _tick in session._level_up.FANFARE_SEQUENCE_TICKS:
		session._fixed_tick(0)
	_check(xp_reward.ok and session._level_up.active and session._progression.level == 1 and
		session.level_up_overlay.visible and session.native_audio.current_music_request == 7,
		"production fixed tick restores music 7 after presenting recovery")
	_advance_phase(session, session._level_up.Phase.PRE_LEVEL_STATUS)
	session._fixed_tick(InputFrame.A)
	_advance_phase(session, session._level_up.Phase.GROWTH_MESSAGE)
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.A)
	_advance_phase(session, session._level_up.Phase.SELECT_GROWTH)
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.A)
	_advance_phase(session, session._level_up.Phase.CONFIRM)
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.A)
	_advance_phase(session, session._level_up.Phase.POST_LEVEL_STATUS)
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.A)
	_check(not session._level_up.active and session._player.tick_count == level_tick_before and
		session._player_stats == {"stamina": 3, "power": 4, "wisdom": 2, "will": 3} and
		session._progression.level == 2 and session._level_up.next_experience() == 44 and
		session._player_vitals.current_hp == 19 and session._player_vitals.max_hp == 19 and
		session._player_mana.current_mana == 6 and session._player_mana.max_mana == 6 and
		session._player_defense == 7 and session._weapon_inputs.attack_power == 8,
		("post-status dismissal mismatch: active=%s ticks=%d/%d stats=%s level=%d next=%d " +
		"HP=%d/%d MP=%d/%d AP=%d DP=%d") % [session._level_up.active,
		session._player.tick_count, level_tick_before, session._player_stats,
		session._progression.level, session._level_up.next_experience(),
		session._player_vitals.current_hp, session._player_vitals.max_hp,
		session._player_mana.current_mana, session._player_mana.max_mana,
		session._weapon_inputs.attack_power, session._player_defense])
	game.queue_free()
	print("native level-up session self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _advance_phase(session: Node, target_phase: int) -> void:
	for _tick in 256:
		if session._level_up.phase == target_phase:
			return
		session._fixed_tick(0)
	_check(false, "production level-up did not reach phase %d in 256 ticks" % target_phase)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
