class_name FfaNativeAudio
extends AudioStreamPlayer

const Decoder = preload("res://godot/audio/ffa_apu_sfx_decoder.gd")
const Synthesizer = preload("res://godot/audio/ffa_apu_sfx_synthesizer.gd")
const SfxStream = preload("res://godot/audio/ffa_apu_sfx_stream.gd")
const MusicDecoder = preload("res://godot/audio/ffa_apu_music_decoder.gd")
const MusicSynthesizer = preload("res://godot/audio/ffa_apu_music_synthesizer.gd")

@export_range(8000, 192000, 1) var mix_rate := 48000

var validation_error := "native audio has not been configured"
var last_sfx_request := -1
var last_rendered_sample_count := 0
var current_music_request := -1
var persistent_music_request := 0
var last_music_buffer_sample_count := 0
var last_music_buffer_peak := 0.0
var playback_error := ""
var sfx_playback_error := ""
var _programs: Dictionary = {}
var _music_synthesizer: RefCounted = MusicSynthesizer.new()
var _music_playback: AudioStreamGeneratorPlayback
var _sfx_player: AudioStreamPlayer
var _sfx_stream_synthesizer: RefCounted
var _sfx_stream_playback: AudioStreamGeneratorPlayback
var _sfx_remaining_seconds := 0.0
var _restore_music_request := -1
var _has_restore_music := false

func _ready() -> void:
	_ensure_sfx_player()

func _process(_delta: float) -> void:
	if _sfx_stream_playback != null:
		var sfx_pumped := _pump_sfx()
		if not sfx_pumped.ok:
			sfx_playback_error = String(sfx_pumped.error)
			_stop_sfx_playback()
			push_error(sfx_playback_error)
	if _sfx_remaining_seconds > 0.0:
		_sfx_remaining_seconds = maxf(0.0, _sfx_remaining_seconds - _delta)
		if _sfx_remaining_seconds == 0.0:
			_stop_sfx_playback()
	if _music_playback != null and _music_synthesizer.active:
		var pumped := _pump_music()
		if not pumped.ok:
			playback_error = String(pumped.error)
			_stop_music_playback()
			push_error(playback_error)

func configure(decoded: Dictionary, decoded_music: Dictionary) -> String:
	var error := Decoder.validate(decoded)
	if not error.is_empty():
		validation_error = error
		return error
	error = MusicDecoder.validate(decoded_music)
	if not error.is_empty():
		validation_error = error
		return error
	error = _music_synthesizer.configure(decoded_music)
	if not error.is_empty():
		validation_error = error
		return error
	_programs = decoded.programs.duplicate(true)
	_ensure_sfx_player()
	validation_error = ""
	playback_error = ""
	sfx_playback_error = ""
	return ""

func request_sfx(request_id: int) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if request_id < 1 or request_id > Decoder.REQUEST_COUNT or not _programs.has(request_id):
		return _failure("sound-effect request $%02x is outside the decoded 1..$%02x set" %
			[request_id, Decoder.REQUEST_COUNT])
	var program: Dictionary = _programs[request_id]
	if int(program.get("total_ticks", -2)) == -1:
		return _start_streaming_sfx(request_id, program)
	var rendered := Synthesizer.render(program, mix_rate)
	if not rendered.ok:
		return rendered
	_stop_sfx_playback()
	_ensure_sfx_player()
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = float(mix_rate)
	generator.buffer_length = maxf(0.1, float(rendered.sample_count) / float(mix_rate) + 0.05)
	_sfx_player.stream = generator
	_sfx_player.play()
	var playback := _sfx_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if playback == null or not playback.push_buffer(rendered.samples):
		_sfx_player.stop()
		return _failure("native audio could not queue %d synthesized samples" % rendered.sample_count)
	_music_synthesizer.set_channel_1_suppressed(true)
	_sfx_remaining_seconds = float(rendered.sample_count) / float(mix_rate)
	last_sfx_request = request_id
	last_rendered_sample_count = int(rendered.sample_count)
	sfx_playback_error = ""
	return {"ok": true, "request_id": request_id,
		"sample_count": last_rendered_sample_count, "loop_limited": bool(rendered.loop_limited)}

func request_music(request_id: int) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if request_id == 0:
		stop_music()
		return {"ok": true, "request_id": 0, "stopped": true}
	var started := _start_music(request_id)
	if started.ok:
		persistent_music_request = request_id
		_restore_music_request = -1
		_has_restore_music = false
	return started

func request_temporary_music(request_id: int) -> Dictionary:
	var started := _start_music(request_id)
	if started.ok:
		_restore_music_request = persistent_music_request
		_has_restore_music = true
	return started

func restore_music() -> Dictionary:
	if not _has_restore_music:
		return {"ok": true, "request_id": persistent_music_request, "restored": false}
	var request_id := _restore_music_request
	_has_restore_music = false
	if request_id <= 0:
		stop_music()
		return {"ok": true, "request_id": 0, "stopped": true}
	return _start_music(request_id)

func apply_transition(transition: Dictionary) -> Dictionary:
	if transition.has("temporary_music_request"):
		var requested := request_temporary_music(int(transition.temporary_music_request))
		if not requested.ok:
			return requested
	if bool(transition.get("restore_music", false)):
		return restore_music()
	return {"ok": true}

func stop_music() -> void:
	_stop_music_playback()
	persistent_music_request = 0
	playback_error = ""
	_restore_music_request = -1
	_has_restore_music = false

func snapshot() -> Dictionary:
	return {"request": persistent_music_request,
		"temporary_request": current_music_request if _has_restore_music else 0}

func validate_snapshot(snapshot_data: Dictionary) -> String:
	if not snapshot_data.has("request") or not snapshot_data.has("temporary_request"):
		return "native music snapshot is missing a request field"
	for key in ["request", "temporary_request"]:
		var raw: Variant = snapshot_data[key]
		if (typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT) or \
				(typeof(raw) == TYPE_FLOAT and not is_equal_approx(float(raw), roundf(float(raw)))):
			return "native music snapshot %s must be an integer" % key
	var request_id := int(snapshot_data.request)
	var temporary_request := int(snapshot_data.temporary_request)
	if request_id < 0 or request_id > MusicDecoder.REQUEST_COUNT or \
			temporary_request < 0 or temporary_request > MusicDecoder.REQUEST_COUNT:
		return "native music snapshot requests must be in the range 0..%d" % \
			MusicDecoder.REQUEST_COUNT
	return ""

func restore(snapshot_data: Dictionary) -> Dictionary:
	var validation := validate_snapshot(snapshot_data)
	if not validation.is_empty():
		return _failure(validation)
	var request_id := int(snapshot_data.request)
	var temporary_request := int(snapshot_data.temporary_request)
	var restored := request_music(request_id)
	if not restored.ok or temporary_request == 0:
		return restored
	return request_temporary_music(temporary_request)

func reset() -> void:
	stop_music()
	_stop_sfx_playback()
	last_sfx_request = -1
	last_rendered_sample_count = 0
	sfx_playback_error = ""
	_restore_music_request = -1
	_has_restore_music = false

func _start_music(request_id: int) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	var error: String = _music_synthesizer.start(request_id)
	if not error.is_empty():
		return _failure(error)
	_music_synthesizer.set_channel_1_suppressed(_sfx_is_active())
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = float(mix_rate)
	generator.buffer_length = 0.25
	stream = generator
	play()
	_music_playback = get_stream_playback() as AudioStreamGeneratorPlayback
	if _music_playback == null:
		_stop_music_playback()
		return _failure("native audio could not start the music stream")
	current_music_request = request_id
	last_music_buffer_sample_count = 0
	last_music_buffer_peak = 0.0
	playback_error = ""
	var pumped := _pump_music()
	if not pumped.ok:
		_stop_music_playback()
		return pumped
	return {"ok": true, "request_id": request_id,
		"sample_count": int(pumped.sample_count)}

func _pump_music() -> Dictionary:
	if _music_playback == null:
		return _failure("native music has no generator playback")
	var available := _music_playback.get_frames_available()
	if available <= 0:
		return {"ok": true, "sample_count": 0}
	var rendered: Dictionary = _music_synthesizer.render(available, mix_rate)
	if not rendered.ok:
		return rendered
	if not _music_playback.push_buffer(rendered.samples):
		return _failure("native audio could not queue %d music samples" % available)
	last_music_buffer_sample_count = available
	last_music_buffer_peak = 0.0
	for sample in rendered.samples:
		last_music_buffer_peak = maxf(last_music_buffer_peak, maxf(absf(sample.x), absf(sample.y)))
	return {"ok": true, "sample_count": available}

func _start_streaming_sfx(request_id: int, program: Dictionary) -> Dictionary:
	var synthesizer: RefCounted = SfxStream.new()
	var error: String = synthesizer.start(program, mix_rate)
	if not error.is_empty():
		return _failure(error)
	_stop_sfx_playback()
	_ensure_sfx_player()
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = float(mix_rate)
	generator.buffer_length = 0.25
	_sfx_player.stream = generator
	_sfx_player.play()
	_sfx_stream_playback = _sfx_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _sfx_stream_playback == null:
		_sfx_player.stop()
		return _failure("native audio could not start the sound-effect stream")
	_sfx_stream_synthesizer = synthesizer
	var pumped := _pump_sfx()
	if not pumped.ok:
		_stop_sfx_playback()
		return pumped
	_sfx_remaining_seconds = 0.0
	_music_synthesizer.set_channel_1_suppressed(true)
	last_sfx_request = request_id
	last_rendered_sample_count = int(synthesizer.rendered_sample_count)
	sfx_playback_error = ""
	return {"ok": true, "request_id": request_id,
		"sample_count": int(pumped.sample_count), "streaming": true}

func _pump_sfx() -> Dictionary:
	if _sfx_stream_playback == null or _sfx_stream_synthesizer == null:
		return _failure("native sound effect has no generator playback")
	var available := _sfx_stream_playback.get_frames_available()
	if available <= 0:
		return {"ok": true, "sample_count": 0}
	var rendered: Dictionary = _sfx_stream_synthesizer.render(available)
	if not rendered.ok:
		return rendered
	if not _sfx_stream_playback.push_buffer(rendered.samples):
		return _failure("native audio could not queue %d sound-effect samples" % available)
	last_rendered_sample_count = int(_sfx_stream_synthesizer.rendered_sample_count)
	return {"ok": true, "sample_count": int(rendered.sample_count)}

func _sfx_is_active() -> bool:
	return _sfx_remaining_seconds > 0.0 or \
		(_sfx_stream_synthesizer != null and _sfx_stream_synthesizer.active)

func _stop_sfx_playback() -> void:
	if _sfx_player != null:
		_sfx_player.stop()
	if _sfx_stream_synthesizer != null:
		_sfx_stream_synthesizer.stop()
	_sfx_stream_synthesizer = null
	_sfx_stream_playback = null
	_sfx_remaining_seconds = 0.0
	_music_synthesizer.set_channel_1_suppressed(false)

func _stop_music_playback() -> void:
	stop()
	_music_playback = null
	_music_synthesizer.stop()
	current_music_request = -1
	last_music_buffer_sample_count = 0
	last_music_buffer_peak = 0.0

func _ensure_sfx_player() -> void:
	if _sfx_player != null:
		return
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "SoundEffects"
	add_child(_sfx_player)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
