extends SceneTree

const Decoder = preload("res://godot/audio/ffa_apu_music_decoder.gd")
const Synthesizer = preload("res://godot/audio/ffa_apu_music_synthesizer.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var music := _fixture()
	var synthesizer := Synthesizer.new()
	_check(synthesizer.configure(music).is_empty() and synthesizer.start(1).is_empty(),
		"a validated one-based request starts the native oscillator stream")
	var rendered: Dictionary = synthesizer.render(1600, 48000)
	_check(rendered.ok and rendered.sample_count == 1600 and rendered.rendered_frames == 2,
		"1,600 samples advance exactly two source frames at 48 kHz")
	var minimum := 1.0
	var maximum := -1.0
	var stereo_difference := false
	for sample in rendered.samples:
		minimum = minf(minimum, minf(sample.x, sample.y))
		maximum = maxf(maximum, maxf(sample.x, sample.y))
		stereo_difference = stereo_difference or not is_equal_approx(sample.x, sample.y)
	_check(minimum < 0.0 and maximum > 0.0 and stereo_difference,
		"pulse/wave synthesis produces both polarities and honors source stereo pan")
	var chunked := Synthesizer.new()
	chunked.configure(music)
	chunked.start(1)
	var first_chunk: Dictionary = chunked.render(400, 48000)
	var second_chunk: Dictionary = chunked.render(1200, 48000)
	var combined: PackedVector2Array = first_chunk.samples
	combined.append_array(second_chunk.samples)
	_check(first_chunk.ok and second_chunk.ok and combined == rendered.samples,
		"stream chunk boundaries do not alter the deterministic waveform")
	var invalid: Dictionary = synthesizer.render(-1, 48000)
	_check(not invalid.ok and String(invalid.error).contains("cannot be negative"),
		"an invalid render request is refused explicitly")
	for failure in _failures:
		push_error("FFA APU music synthesizer self-test: " + failure)
	if _failures.is_empty():
		print("FFA APU music synthesizer self-test: %d checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _fixture() -> Dictionary:
	var frequencies := PackedInt32Array()
	for index in Decoder.NOTE_FREQUENCY_COUNT:
		frequencies.append(0x8000 + index)
	var tracks := {}
	tracks.channel_2 = _track([
		{"kind": "set_tempo", "value": 0x7d},
		{"kind": "set_vibrato_envelope", "resource_id": 0},
		{"kind": "set_volume_envelope", "resource_id": 0},
		{"kind": "set_duty", "value": 0x40},
		{"kind": "set_pan", "value": 1},
		{"kind": "note", "duration_steps": 4, "pitch": 5},
		{"kind": "end"},
	])
	tracks.channel_1 = _track([
		{"kind": "set_vibrato_envelope", "resource_id": 0},
		{"kind": "set_volume_envelope", "resource_id": 0},
		{"kind": "set_duty", "value": 0x80},
		{"kind": "set_pan", "value": 2},
		{"kind": "note", "duration_steps": 4, "pitch": 8},
		{"kind": "end"},
	])
	tracks.channel_3 = _track([
		{"kind": "set_vibrato_envelope", "resource_id": 0},
		{"kind": "set_wave_pattern", "resource_id": 0},
		{"kind": "set_wave_volume", "value": 0x20},
		{"kind": "set_pan", "value": 3},
		{"kind": "note", "duration_steps": 4, "pitch": 3},
		{"kind": "end"},
	])
	return {
		"ok": true,
		"request_count": Decoder.REQUEST_COUNT,
		"note_frequencies": frequencies,
		"tracks": tracks,
		"volume_envelopes": [{"events": [{"duration": 0xff, "value": 0xf0}],
			"loop_event_index": -1, "terminal": true}],
		"vibrato_envelopes": [{"events": [{"duration": 1, "value": 0}],
			"loop_event_index": 0, "terminal": false}],
		"wave_patterns": [PackedByteArray([0xf0, 0xe1, 0xd2, 0xc3, 0xb4, 0xa5, 0x96, 0x87,
			0x78, 0x69, 0x5a, 0x4b, 0x3c, 0x2d, 0x1e, 0x0f])],
	}

func _track(raw_instructions: Array[Dictionary]) -> Dictionary:
	var instructions := raw_instructions.duplicate(true)
	for index in range(instructions.size() - 1):
		instructions[index].next = index + 1
	var entries := PackedInt32Array()
	for _request in Decoder.REQUEST_COUNT:
		entries.append(0)
	return {"entries": entries, "instructions": instructions}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
