extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const StatusTestSupport = preload("res://godot/game/status_test_support.gd")
const SfxDecoder = preload("res://godot/audio/ffa_apu_sfx_decoder.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var session: Node = game.get_node("Session")
	var initial_music: Dictionary = session.native_audio.request_music(7)
	_check(initial_music.ok and session.native_audio.persistent_music_request == 7,
		"the status fixture starts an evidenced persistent music request")
	var seed: Vector2i = StatusTestSupport.find_infliction_seed(
		session._random_state, PlayerStatus.MOOGLE)
	_check(seed.x >= 0 and seed.y >= 0,
		"the production random table contains a positive Moogle infliction case")
	session._random_state.state0 = seed.x
	session._random_state.state1 = seed.y
	session._player.synchronize_input(InputFrame.A)
	var tick_before: int = session._player.tick_count
	var result: Dictionary = session._resolve_status_after_hit(PlayerStatus.MOOGLE, 1)
	_check(result.ok and result.inflicted == PlayerStatus.MOOGLE and result.deferred and
		session._status_infliction.is_active() and
		session._status_infliction.last_sfx_request == 0x06 and
		session.native_audio.last_sfx_request == 0x06 and
		session.native_audio.last_rendered_sample_count == 16000 and
		session.status_infliction_overlay.visible and
		not session._player_status.has(PlayerStatus.MOOGLE) and session._player_defense == 6,
		"the shipping hit boundary defers status/DP and requests source SFX $06")
	var endless: Dictionary = session.native_audio.request_sfx(0x17)
	_check(endless.ok and endless.streaming and endless.sample_count > 0 and
		session.native_audio.last_sfx_request == 0x17 and
		session.native_audio._sfx_stream_synthesizer.active,
		"the production audio owner continuously streams decoded endless effect $17")
	var first_streamed_count: int = session.native_audio.last_rendered_sample_count
	session.native_audio._process(0.1)
	_check(session.native_audio.last_rendered_sample_count >= first_streamed_count and
		session.native_audio._music_synthesizer._channel_1_suppressed,
		"endless SFX streaming retains its source loop and music suppression across buffers")
	var rejected_sfx: Dictionary = session.native_audio.request_sfx(SfxDecoder.REQUEST_COUNT + 1)
	_check(not rejected_sfx.ok and session.native_audio.last_sfx_request == 0x17 and
		session.native_audio._sfx_stream_synthesizer.active,
		"an invalid request is rejected without truncating the active source loop")
	var finite_replacement: Dictionary = session.native_audio.request_sfx(0x06)
	_check(finite_replacement.ok and session.native_audio.last_sfx_request == 0x06 and
		session.native_audio._sfx_stream_synthesizer == null,
		"a later finite source request replaces and terminates the endless stream")
	for _tick in 5:
		session._fixed_tick(InputFrame.A)
	session._fixed_tick(InputFrame.A)
	session._fixed_tick(InputFrame.A)
	_check(session._player.tick_count == tick_before and
		session._status_infliction.view().waiting and
		session._status_infliction.view().label == "Moog" and
		not session._player_status.has(PlayerStatus.MOOGLE),
		"the exact five-call open pauses gameplay and cannot consume the held damage-frame button")
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.B)
	for _tick in 8:
		session._fixed_tick(0)
	session._update_presentation()
	_check(session._player_status.has(PlayerStatus.MOOGLE) and
		session._weapon_inputs.base_dp == 6 and session._player_defense == 0 and
		session._status_infliction.last_music_request == 0x12 and
		session.native_audio.current_music_request == 0x12 and
		session.native_audio.last_music_buffer_sample_count > 0 and
		session.native_audio.last_music_buffer_peak > 0.0 and
		not session._status_infliction.is_active() and
		not session.status_infliction_overlay.visible,
		"the exact residual scan/close applies Moogle and requests source music $12")
	_check(session.native_audio._music_synthesizer._channel_1_suppressed,
		"music requested during an active SFX preserves source channel-1 suppression")
	session.native_audio._process(1.0)
	_check(session.native_audio._sfx_remaining_seconds == 0.0 and
		not session.native_audio._sfx_player.playing and
		not session.native_audio._music_synthesizer._channel_1_suppressed,
		"the finite SFX duration releases its music-channel suppression")
	var layered: Dictionary = session._player_status.inflict(PlayerStatus.DARK)
	var cleared: Dictionary = session._player_status.clear(PlayerStatus.MOOGLE)
	var clear_effect := {"ok": bool(cleared.ok), "status_cleared": int(cleared.removed)}
	_check(layered.ok and cleared.ok and session._refresh_cleared_status(clear_effect, "fixture") and
		session.native_audio.current_music_request == 0x12,
		"clearing Moogle does not restore music while another lower status remains")
	cleared = session._player_status.clear(PlayerStatus.DARK)
	clear_effect = {"ok": bool(cleared.ok), "status_cleared": int(cleared.removed)}
	_check(cleared.ok and session._refresh_cleared_status(clear_effect, "fixture") and
		session.native_audio.current_music_request == 7,
		"clearing the final lower status restores the persistent music selection")
	var ordinary: Dictionary = session._status_infliction.queue(PlayerStatus.DARK)
	_dismiss_status_infliction(session)
	_check(ordinary.ok and session.native_audio.current_music_request == 0x1e and
		session.native_audio.persistent_music_request == 7 and
		session.native_audio.last_music_buffer_peak > 0.0,
		"an ordinary completed status window streams temporary source music $1e")
	cleared = session._player_status.clear(PlayerStatus.DARK)
	clear_effect = {"ok": bool(cleared.ok), "status_cleared": int(cleared.removed)}
	_check(cleared.ok and session._refresh_cleared_status(clear_effect, "fixture") and
		session.native_audio.current_music_request == 7,
		"ordinary lower-status music restores after its final clear")
	session._random_state.state0 = seed.x
	session._random_state.state1 = seed.y
	var lethal_result: Dictionary = session._resolve_status_after_hit(PlayerStatus.MOOGLE, 1)
	session._player_defeated = true
	_dismiss_status_infliction(session)
	_check(lethal_result.ok and session._player_status.has(PlayerStatus.MOOGLE),
		"a status window already started by a lethal hit still completes before the defeat freeze")
	session.native_audio.reset()
	game.queue_free()
	for failure in _failures:
		push_error("FFA status-infliction session self-test: " + failure)
	if _failures.is_empty():
		print("FFA status-infliction session self-test: %d production checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)
func _dismiss_status_infliction(session: Node) -> void:
	var ticks: int = 0
	while session._status_infliction.is_active() and ticks < 64:
		var held: int = InputFrame.B if session._status_infliction.view().waiting else 0
		session._fixed_tick(held)
		ticks += 1
	_check(not session._status_infliction.is_active(),
		"the lethal-hit status window completes within its bounded source timing")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
