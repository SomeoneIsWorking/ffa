class_name FfaNativeAudio
extends AudioStreamPlayer

const Decoder = preload("res://godot/audio/ffa_apu_sfx_decoder.gd")
const Synthesizer = preload("res://godot/audio/ffa_apu_sfx_synthesizer.gd")

@export_range(8000, 192000, 1) var mix_rate := 48000

var validation_error := "native audio has not been configured"
var last_sfx_request := -1
var last_rendered_sample_count := 0
var _programs: Dictionary = {}

func configure(decoded: Dictionary) -> String:
	var error := Decoder.validate(decoded)
	if not error.is_empty():
		validation_error = error
		return error
	_programs = decoded.programs.duplicate(true)
	validation_error = ""
	return ""

func request_sfx(request_id: int) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if request_id < 1 or request_id > Decoder.REQUEST_COUNT or not _programs.has(request_id):
		return _failure("sound-effect request $%02x is outside the decoded 1..$%02x set" %
			[request_id, Decoder.REQUEST_COUNT])
	var program: Dictionary = _programs[request_id]
	if int(program.get("total_ticks", -2)) < 0:
		return _failure("sound-effect request $%02x loops indefinitely and requires streaming playback" %
			request_id)
	var rendered := Synthesizer.render(program, mix_rate)
	if not rendered.ok:
		return rendered
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = float(mix_rate)
	generator.buffer_length = maxf(0.1, float(rendered.sample_count) / float(mix_rate) + 0.05)
	stream = generator
	play()
	var playback := get_stream_playback() as AudioStreamGeneratorPlayback
	if playback == null or not playback.push_buffer(rendered.samples):
		stop()
		return _failure("native audio could not queue %d synthesized samples" % rendered.sample_count)
	last_sfx_request = request_id
	last_rendered_sample_count = int(rendered.sample_count)
	return {"ok": true, "request_id": request_id,
		"sample_count": last_rendered_sample_count, "loop_limited": bool(rendered.loop_limited)}

func reset() -> void:
	stop()
	last_sfx_request = -1
	last_rendered_sample_count = 0

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
