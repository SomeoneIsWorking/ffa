class_name FfaApuMusicSynthesizer
extends RefCounted

## Streams the native FFA music sequencer through shared DMG pulse/wave oscillators.
##
## One sequencer frame is applied before its first output sample. Fractional output rates retain
## their frame phase between render calls, so buffer chunk boundaries cannot alter music cadence.

const Decoder = preload("res://godot/audio/ffa_apu_music_decoder.gd")
const Sequencer = preload("res://godot/audio/ffa_apu_music_sequencer.gd")
const Oscillators = preload("res://godot/audio/ffa_dmg_oscillators.gd")

const FRAMES_PER_SECOND := 60.0

var validation_error := "music synthesizer has not been configured"
var playing_request := 0
var rendered_frame_count := 0
var active := false

var _sequencer: RefCounted = Sequencer.new()
var _channel_1: Dictionary = Oscillators.new_pulse_state()
var _channel_2: Dictionary = Oscillators.new_pulse_state()
var _channel_3: Dictionary = Oscillators.new_wave_state()
var _pan := 0xff
var _samples_until_frame := 0.0
var _channel_1_suppressed := false

func configure(decoded: Dictionary) -> String:
	var error: String = Decoder.validate(decoded)
	if not error.is_empty():
		validation_error = error
		return error
	error = _sequencer.configure(decoded)
	if not error.is_empty():
		validation_error = error
		return error
	validation_error = ""
	return ""

func start(request_id: int) -> String:
	if not validation_error.is_empty():
		return validation_error
	var error: String = _sequencer.start(request_id)
	if not error.is_empty():
		return error
	_channel_1 = Oscillators.new_pulse_state()
	_channel_2 = Oscillators.new_pulse_state()
	_channel_3 = Oscillators.new_wave_state()
	_pan = 0xff
	_samples_until_frame = 0.0
	_channel_1_suppressed = false
	playing_request = request_id
	rendered_frame_count = 0
	active = true
	return ""

func stop() -> void:
	playing_request = 0
	rendered_frame_count = 0
	active = false
	_samples_until_frame = 0.0
	_channel_1_suppressed = false

func set_channel_1_suppressed(suppressed: bool) -> void:
	_channel_1_suppressed = suppressed

func render(sample_count: int, mix_rate: int = 48000) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if sample_count < 0:
		return _failure("music synthesis sample count cannot be negative")
	if mix_rate < 8000 or mix_rate > 192000:
		return _failure("music synthesis mix rate %d is outside 8000..192000" % mix_rate)
	var samples := PackedVector2Array()
	samples.resize(sample_count)
	for sample_index in sample_count:
		if active and _samples_until_frame <= 0.0:
			var tick: Dictionary = _sequencer.tick_frame(_channel_1_suppressed)
			if not tick.ok:
				return _failure("music request $%02x failed after %d frames: %s" %
					[playing_request, rendered_frame_count, tick.error])
			var write_error: String = _apply_writes(tick.writes)
			if not write_error.is_empty():
				return _failure(write_error)
			rendered_frame_count += 1
			_samples_until_frame += float(mix_rate) / FRAMES_PER_SECOND
			if bool(tick.halted):
				return _failure("music request $%02x reached the source halt opcode" % playing_request)
			if bool(tick.finished):
				active = false
		var channel_1_sample := Oscillators.sample_pulse(_channel_1, mix_rate)
		var channel_2_sample := Oscillators.sample_pulse(_channel_2, mix_rate)
		var channel_3_sample := Oscillators.sample_wave(_channel_3, mix_rate)
		if _channel_1_suppressed:
			channel_1_sample = 0.0
		var left := _pan_sample(channel_1_sample, channel_2_sample, channel_3_sample, true)
		var right := _pan_sample(channel_1_sample, channel_2_sample, channel_3_sample, false)
		samples[sample_index] = Vector2(clampf(left, -1.0, 1.0), clampf(right, -1.0, 1.0))
		if active:
			_samples_until_frame -= 1.0
	return {"ok": true, "samples": samples, "sample_count": sample_count,
		"rendered_frames": rendered_frame_count, "active": active}

func _apply_writes(writes: Array) -> String:
	for raw_write in writes:
		var write: Dictionary = raw_write
		var register_name := String(write.register)
		var value := int(write.value)
		match register_name:
			"channel_1_duty": Oscillators.set_pulse_duty(_channel_1, value)
			"channel_1_volume": Oscillators.set_pulse_volume(_channel_1, value)
			"channel_1_frequency_low": Oscillators.set_pulse_frequency_low(_channel_1, value)
			"channel_1_frequency_high": Oscillators.set_pulse_frequency_high(_channel_1, value)
			"channel_2_duty": Oscillators.set_pulse_duty(_channel_2, value)
			"channel_2_volume": Oscillators.set_pulse_volume(_channel_2, value)
			"channel_2_frequency_low": Oscillators.set_pulse_frequency_low(_channel_2, value)
			"channel_2_frequency_high": Oscillators.set_pulse_frequency_high(_channel_2, value)
			"channel_3_enable": Oscillators.set_wave_enabled(_channel_3, value)
			"channel_3_volume": Oscillators.set_wave_volume(_channel_3, value)
			"channel_3_frequency_low": Oscillators.set_wave_frequency_low(_channel_3, value)
			"channel_3_frequency_high": Oscillators.set_wave_frequency_high(_channel_3, value)
			"stereo_pan": _pan = value
			_:
				if register_name.begins_with("wave_"):
					var index := register_name.trim_prefix("wave_").to_int()
					Oscillators.set_wave_byte(_channel_3, index, value)
				else:
					return "music synthesizer received unknown register %s" % register_name
	return ""

func _pan_sample(channel_1_sample: float, channel_2_sample: float,
		channel_3_sample: float, left: bool) -> float:
	var shift := 4 if left else 0
	var mixed := 0.0
	if (_pan & (0x01 << shift)) != 0:
		mixed += channel_1_sample
	if (_pan & (0x02 << shift)) != 0:
		mixed += channel_2_sample
	if (_pan & (0x04 << shift)) != 0:
		mixed += channel_3_sample
	return mixed

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
