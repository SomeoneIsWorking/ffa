class_name FfaApuMusicSequencer
extends RefCounted

## Executes decoded FFA music graphs at the source engine's frame/tempo cadence.
##
## Output is an ordered stream of named DMG-register writes. The sequencer consumes only the
## validated private bundle: it has no ROM, guest address, or emulator dependency.

const Decoder = preload("res://godot/audio/ffa_apu_music_decoder.gd")

const INITIAL_TEMPO_COUNTER := 0xff
const INITIAL_TEMPO := 0x3c
const INITIAL_OCTAVE_BASE := 48
const MAX_INSTRUCTIONS_PER_NOTE := 4096

var validation_error := "music sequencer has not been configured"
var playing_request := 0
var frame := 0
var halted := false

var _music: Dictionary = {}
var _tempo_counter := INITIAL_TEMPO_COUNTER
var _tempo := INITIAL_TEMPO
var _double_time := 0
var _envelope_channel_selection := 0
var _pan := 0xff
var _channels: Dictionary = {}

func configure(decoded: Dictionary) -> String:
	var error := Decoder.validate(decoded)
	if not error.is_empty():
		validation_error = error
		return error
	_music = decoded.duplicate(true)
	validation_error = ""
	return ""

func start(request_id: int) -> String:
	if not validation_error.is_empty():
		return validation_error
	if request_id < 1 or request_id > Decoder.REQUEST_COUNT:
		return "music request $%02x is outside the decoded 1..$%02x set" % \
			[request_id, Decoder.REQUEST_COUNT]
	playing_request = request_id
	frame = 0
	halted = false
	_tempo_counter = INITIAL_TEMPO_COUNTER
	_tempo = INITIAL_TEMPO
	_double_time = 0
	_envelope_channel_selection = 0
	_pan = 0xff
	_channels = {}
	for channel_name in ["channel_2", "channel_1", "channel_3"]:
		var track: Dictionary = _music.tracks[channel_name]
		_channels[channel_name] = {
			"track": track,
			"pc": int(track.entries[request_id - 1]),
			"note_duration": 1,
			"note_duration_copy": 0,
			"note_pitch": 0x0f,
			"octave_base": INITIAL_OCTAVE_BASE,
			"counter_1": 0,
			"counter_2": 0,
			"ended": false,
			"duty": 0,
			"stereo_pan": 0,
			"current_pitch": 0,
			"volume_envelope_id": -1,
			"volume_duration": 0xff,
			"volume_event_index": 0,
			"vibrato_envelope_id": -1,
			"vibrato_duration": 1,
			"vibrato_event_index": 0,
			"wave_volume": 0x10,
			"wave_pattern_id": -1,
		}
	return ""

func tick_frame(channel_1_suppressed: bool = false) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if playing_request == 0:
		return _failure("music sequencer has no active request")
	if halted:
		return _failure("music request $%02x reached the source halt opcode" % playing_request)
	var writes: Array[Dictionary] = []
	var total := _tempo_counter + _tempo
	_tempo_counter = total & 0xff
	var tempo_steps := 0
	if total > 0xff:
		# The source contains an unconditional second call where a conditional call was intended.
		for _step in 2:
			var step_error := _tempo_step(writes, channel_1_suppressed)
			if not step_error.is_empty():
				return _failure(step_error)
			tempo_steps += 1
			if halted:
				break
	if halted:
		var halted_result := {"ok": true, "frame": frame, "tempo_steps": tempo_steps,
			"writes": writes, "finished": false, "halted": true}
		frame += 1
		return halted_result
	_envelope_channel_selection = (_envelope_channel_selection + 1) % 3
	var envelope_channel: String = ["channel_2", "channel_1", "channel_3"][_envelope_channel_selection]
	var envelope_error := _tick_envelopes(envelope_channel, writes,
		channel_1_suppressed and envelope_channel == "channel_1")
	if not envelope_error.is_empty():
		return _failure(envelope_error)
	var result := {"ok": true, "frame": frame, "tempo_steps": tempo_steps, "writes": writes,
		"finished": is_finished(), "halted": halted}
	frame += 1
	return result

func is_finished() -> bool:
	if _channels.is_empty():
		return false
	return bool(_channels.channel_2.ended) and bool(_channels.channel_1.ended) and \
		bool(_channels.channel_3.ended)

## Exact key for detecting a repeated boundary state in differential lifecycle traces. Constant
## decoded resources and the diagnostic frame counter are excluded; every value that can affect a
## later register write is included in stable channel order.
func cycle_key() -> String:
	var values: Array[int] = [
		_tempo_counter, _tempo, _double_time, _envelope_channel_selection, _pan,
		1 if halted else 0,
	]
	for channel_name in ["channel_2", "channel_1", "channel_3"]:
		var state: Dictionary = _channels[channel_name]
		for field in [
			"pc", "note_duration", "note_duration_copy", "note_pitch", "octave_base",
			"counter_1", "counter_2", "ended", "duty", "stereo_pan", "current_pitch",
			"volume_envelope_id", "volume_duration", "volume_event_index",
			"vibrato_envelope_id", "vibrato_duration", "vibrato_event_index",
			"wave_volume", "wave_pattern_id",
		]:
			var value: Variant = state[field]
			values.append(1 if value is bool and value else (0 if value is bool else int(value)))
	return JSON.stringify(values)

func _tempo_step(writes: Array[Dictionary], channel_1_suppressed: bool) -> String:
	for channel_name in ["channel_2", "channel_1", "channel_3"]:
		var state: Dictionary = _channels[channel_name]
		if bool(state.ended):
			continue
		state.note_duration = (int(state.note_duration) - 1) & 0xff
		state.note_duration_copy = int(state.note_duration)
		if int(state.note_duration) != 0:
			continue
		var error := _advance_to_note(channel_name, state, writes,
			channel_1_suppressed and channel_name == "channel_1")
		if not error.is_empty():
			return error
		if halted:
			return ""
	return ""

func _advance_to_note(channel_name: String, state: Dictionary, writes: Array[Dictionary],
		suppressed: bool) -> String:
	for _executed in MAX_INSTRUCTIONS_PER_NOTE:
		var instructions: Array = state.track.instructions
		var pc := int(state.pc)
		if pc < 0 or pc >= instructions.size():
			return "%s instruction index %d is outside 0..%d" % \
				[channel_name, pc, instructions.size() - 1]
		var instruction: Dictionary = instructions[pc]
		var kind := String(instruction.kind)
		if kind == "note":
			state.pc = int(instruction.next)
			state.note_duration = int(instruction.duration_steps)
			state.note_pitch = int(instruction.pitch)
			return _begin_note(channel_name, state, writes, suppressed)
		if kind == "set_octave":
			state.octave_base = int(instruction.semitone_base)
		elif kind == "shift_octave":
			state.octave_base = int(state.octave_base) + int(instruction.semitones)
		elif kind == "set_counter_1":
			state.counter_1 = int(instruction.value)
		elif kind == "set_counter_2":
			state.counter_2 = int(instruction.value)
		elif kind == "repeat_1":
			state.counter_1 = (int(state.counter_1) - 1) & 0xff
			state.pc = int(instruction.next) if int(state.counter_1) == 0 else int(instruction.target)
			continue
		elif kind == "repeat_2":
			state.counter_2 = (int(state.counter_2) - 1) & 0xff
			state.pc = int(instruction.next) if int(state.counter_2) == 0 else int(instruction.target)
			continue
		elif kind == "if_counter_1_equals":
			state.pc = int(instruction.target) if int(state.counter_1) == int(instruction.value) else \
				int(instruction.next)
			continue
		elif kind == "jump":
			state.pc = int(instruction.target)
			continue
		elif kind == "set_volume_envelope":
			state.volume_envelope_id = int(instruction.resource_id)
		elif kind == "set_vibrato_envelope":
			state.vibrato_envelope_id = int(instruction.resource_id)
		elif kind == "set_duty":
			state.duty = int(instruction.value)
			if not suppressed:
				_write(writes, "%s_duty" % channel_name, int(state.duty))
		elif kind == "set_pan":
			state.stereo_pan = int(instruction.value)
			_set_pan(channel_name, int(instruction.value), writes, suppressed)
		elif kind == "set_tempo":
			_tempo = int(instruction.value)
		elif kind == "set_double_time":
			_double_time = int(instruction.value)
		elif kind == "set_wave_volume":
			state.wave_volume = int(instruction.value)
			_write(writes, "channel_3_volume", int(state.wave_volume))
		elif kind == "set_wave_pattern":
			state.wave_pattern_id = int(instruction.resource_id)
			_load_wave_pattern(state, writes)
		elif kind == "end":
			state.ended = true
			_end_channel(channel_name, writes)
			return ""
		elif kind == "halt":
			halted = true
			return ""
		else:
			return "%s encountered unknown decoded operation %s" % [channel_name, kind]
		state.pc = int(instruction.next)
	return "%s executed %d control operations without a note" % \
		[channel_name, MAX_INSTRUCTIONS_PER_NOTE]

func _begin_note(channel_name: String, state: Dictionary, writes: Array[Dictionary],
		suppressed: bool) -> String:
	var pitch := int(state.note_pitch)
	if pitch == 0x0e or suppressed:
		return ""
	if pitch == 0x0f:
		if channel_name == "channel_3":
			_write(writes, "channel_3_volume", 0)
		else:
			_write(writes, "%s_frequency_low" % channel_name, 0xff)
			_write(writes, "%s_frequency_high" % channel_name, 0x07)
		return ""
	var frequency_index := int(state.octave_base) + pitch
	if frequency_index < 0 or frequency_index >= _music.note_frequencies.size():
		return "%s note selects frequency index %d outside 0..%d" % \
			[channel_name, frequency_index, _music.note_frequencies.size() - 1]
	var frequency := int(_music.note_frequencies[frequency_index])
	state.current_pitch = frequency
	state.vibrato_duration = 1
	state.vibrato_event_index = 0
	if channel_name == "channel_3":
		if int(state.wave_pattern_id) < 0:
			return "channel_3 note has no wave pattern"
		_write(writes, "channel_3_volume", int(state.wave_volume))
		_write(writes, "channel_3_frequency_low", frequency & 0xff)
		_write(writes, "channel_3_frequency_high", (frequency >> 8) & 0x07)
		return ""
	if int(state.volume_envelope_id) < 0:
		return "%s note has no volume envelope" % channel_name
	var envelope: Dictionary = _music.volume_envelopes[int(state.volume_envelope_id)]
	var first: Dictionary = envelope.events[0]
	# musicStartEnvelope deliberately replaces the just-read source duration with one tick and
	# rewinds the current pointer to the envelope root.
	state.volume_duration = 1
	state.volume_event_index = 0
	_write(writes, "%s_volume" % channel_name, int(first.value))
	_write(writes, "%s_frequency_low" % channel_name, frequency & 0xff)
	_write(writes, "%s_frequency_high" % channel_name, (frequency >> 8) & 0xff)
	return ""

func _tick_envelopes(channel_name: String, writes: Array[Dictionary], suppressed: bool) -> String:
	var state: Dictionary = _channels[channel_name]
	if bool(state.ended) or suppressed or int(state.note_duration_copy) == 0 or \
			int(state.note_pitch) == 0x0f:
		return ""
	if int(state.vibrato_envelope_id) < 0:
		return "%s active note has no vibrato envelope" % channel_name
	state.vibrato_duration = (int(state.vibrato_duration) - 1) & 0xff
	if int(state.vibrato_duration) == 0:
		var vibrato: Dictionary = _music.vibrato_envelopes[int(state.vibrato_envelope_id)]
		var vibrato_event := _next_envelope_event(vibrato, int(state.vibrato_event_index))
		state.vibrato_event_index = int(vibrato_event.next_index)
		state.vibrato_duration = int(vibrato_event.event.duration)
		var delta := int(vibrato_event.event.value)
		if delta >= 0x80:
			delta -= 0x100
		var frequency := int(state.current_pitch) + delta
		_write(writes, "%s_frequency_low" % channel_name, frequency & 0xff)
		_write(writes, "%s_frequency_high" % channel_name, (frequency >> 8) & 0x07)
	if channel_name == "channel_3" or int(state.volume_duration) == 0xff:
		return ""
	state.volume_duration = (int(state.volume_duration) - 1) & 0xff
	if int(state.volume_duration) != 0:
		return ""
	var volume: Dictionary = _music.volume_envelopes[int(state.volume_envelope_id)]
	var volume_event := _next_envelope_event(volume, int(state.volume_event_index))
	state.volume_event_index = int(volume_event.next_index)
	state.volume_duration = int(volume_event.event.duration)
	_write(writes, "%s_volume" % channel_name, int(volume_event.event.value))
	_write(writes, "%s_frequency_high" % channel_name, (int(state.current_pitch) >> 8) & 0xff)
	return ""

func _next_envelope_event(envelope: Dictionary, index: int) -> Dictionary:
	var resolved := index
	if resolved >= envelope.events.size():
		resolved = int(envelope.loop_event_index)
	return {"event": envelope.events[resolved], "next_index": resolved + 1}

func _set_pan(channel_name: String, selection: int, writes: Array[Dictionary],
		suppressed: bool) -> void:
	if suppressed:
		return
	var values: Array
	var mask: int
	if channel_name == "channel_2":
		values = [0x00, 0x02, 0x20, 0x22]
		mask = 0xdd
	elif channel_name == "channel_1":
		values = [0x00, 0x01, 0x10, 0x11]
		mask = 0xee
	else:
		values = [0x00, 0x04, 0x40, 0x44]
		mask = 0xbb
	_pan = (_pan & mask) | int(values[selection])
	_write(writes, "stereo_pan", _pan)

func _load_wave_pattern(state: Dictionary, writes: Array[Dictionary]) -> void:
	_write(writes, "channel_3_enable", 0)
	var pattern: PackedByteArray = _music.wave_patterns[int(state.wave_pattern_id)]
	for index in pattern.size():
		_write(writes, "wave_%02d" % index, int(pattern[index]))
	_write(writes, "channel_3_enable", 0x80)
	_write(writes, "channel_3_volume", 0)
	_write(writes, "channel_3_frequency_high", 0x87)

func _end_channel(channel_name: String, writes: Array[Dictionary]) -> void:
	if channel_name == "channel_3":
		_write(writes, "channel_3_frequency_low", 0xff)
		_write(writes, "channel_3_frequency_high", 0x07)
	else:
		# The source's channel-1 terminator also writes channel 2.
		var register_channel := "channel_2" if channel_name == "channel_1" else channel_name
		_write(writes, "%s_frequency_low" % register_channel, 0xff)
		_write(writes, "%s_frequency_high" % register_channel, 0x07)

func _write(writes: Array[Dictionary], register_name: String, value: int) -> void:
	writes.append({"register": register_name, "value": value})

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
