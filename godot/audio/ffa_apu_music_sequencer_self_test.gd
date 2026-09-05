extends SceneTree

const Decoder = preload("res://godot/audio/ffa_apu_music_decoder.gd")
const Sequencer = preload("res://godot/audio/ffa_apu_music_sequencer.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	# Reuse the decoder's shipping schema with one compact hand-authored graph per channel.
	var music := _fixture()
	var sequencer := Sequencer.new()
	_check(sequencer.configure(music).is_empty() and sequencer.start(1).is_empty(),
		"a validated one-based request starts all three native tracks")
	var first: Dictionary = sequencer.tick_frame()
	_check(first.ok and first.tempo_steps == 2 and
		first.writes.any(func(write: Dictionary) -> bool:
			return write.register == "channel_2_frequency_low" and write.value == 0x35),
		"the source accumulator overflow performs its unconditional double tempo step")
	var second: Dictionary = sequencer.tick_frame()
	_check(second.ok and second.tempo_steps == 0,
		"a frame without accumulator carry emits no note step")
	var repeated := Sequencer.new()
	repeated.configure(music)
	repeated.start(1)
	var repeat_first: Dictionary = repeated.tick_frame()
	_check(repeat_first.writes == first.writes,
		"fresh native sequencing is deterministic")
	var halted_music := music.duplicate(true)
	halted_music.tracks.channel_2.instructions = [{"kind": "halt"}]
	var halt_sequencer := Sequencer.new()
	halt_sequencer.configure(halted_music)
	halt_sequencer.start(1)
	var halted: Dictionary = halt_sequencer.tick_frame()
	_check(halted.ok and halted.halted and halted.writes.is_empty(),
		"a source halt stops the current tempo pass before later channels or envelopes write")
	_check(not sequencer.start(31).is_empty(), "a request outside 1..30 is refused")
	for failure in _failures:
		push_error("FFA APU music sequencer self-test: " + failure)
	if _failures.is_empty():
		print("FFA APU music sequencer self-test: %d checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _fixture() -> Dictionary:
	var frequencies := PackedInt32Array()
	for index in Decoder.NOTE_FREQUENCY_COUNT:
		frequencies.append(0x8000 + index)
	var tracks := {}
	for channel_name in ["channel_2", "channel_1", "channel_3"]:
		var entries := PackedInt32Array()
		for _request in Decoder.REQUEST_COUNT:
			entries.append(0)
		var setup: Array[Dictionary]
		if channel_name == "channel_3":
			setup = [
				{"kind": "set_vibrato_envelope", "resource_id": 0, "next": 1},
				{"kind": "set_wave_pattern", "resource_id": 0, "next": 2},
				{"kind": "set_wave_volume", "value": 0x40, "next": 3},
				{"kind": "note", "duration_steps": 2, "pitch": 5, "next": 4},
				{"kind": "end"},
			]
		else:
			setup = [
				{"kind": "set_vibrato_envelope", "resource_id": 0, "next": 1},
				{"kind": "set_volume_envelope", "resource_id": 0, "next": 2},
				{"kind": "set_duty", "value": 0x40, "next": 3},
				{"kind": "note", "duration_steps": 2, "pitch": 5, "next": 4},
				{"kind": "end"},
			]
		if channel_name == "channel_2":
			setup.insert(0, {"kind": "set_tempo", "value": 0x7d, "next": 1})
			for index in range(1, setup.size() - 1):
				setup[index].next = index + 1
		tracks[channel_name] = {"entries": entries, "instructions": setup}
	return {
		"ok": true,
		"request_count": Decoder.REQUEST_COUNT,
		"note_frequencies": frequencies,
		"tracks": tracks,
		"volume_envelopes": [{"events": [{"duration": 0xff, "value": 0xf0}],
			"loop_event_index": -1, "terminal": true}],
		"vibrato_envelopes": [{"events": [{"duration": 1, "value": 0}],
			"loop_event_index": 0, "terminal": false}],
		"wave_patterns": [PackedByteArray([0xff, 0xff, 0, 0, 0, 0, 0, 0,
			0, 0, 0, 0, 0, 0, 0, 0])],
	}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
