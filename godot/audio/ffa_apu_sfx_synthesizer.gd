class_name FfaApuSfxSynthesizer
extends RefCounted

## Renders FFA's decoded channel-1/channel-4 register programs without executing guest code.
## The oscillator follows the DMG pulse duty, frequency sweep, volume envelope, and noise LFSR
## formulas. Register cadence remains the source engine's 60 Hz tick cadence.

const TICKS_PER_SECOND := 60.0
const ENVELOPE_CLOCK_HZ := 64.0
const SWEEP_CLOCK_HZ := 128.0
const PULSE_CLOCK_HZ := 131072.0
const NOISE_CLOCK_HZ := 524288.0
const CHANNEL_GAIN := 0.18
const DEFAULT_MAX_LOOP_TICKS := 600

static func render(program: Dictionary, mix_rate: int = 48000,
		max_loop_ticks: int = DEFAULT_MAX_LOOP_TICKS) -> Dictionary:
	if mix_rate < 8000 or mix_rate > 192000:
		return _failure("APU synthesis mix rate %d is outside 8000..192000" % mix_rate)
	if max_loop_ticks <= 0:
		return _failure("APU synthesis loop budget must be positive")
	var total_ticks := int(program.get("total_ticks", -2))
	if total_ticks == -1:
		total_ticks = max_loop_ticks
	elif total_ticks < 0:
		return _failure("APU sound-effect program has no valid duration")
	var channel_1: Variant = program.get("channel_1", {})
	var channel_4: Variant = program.get("channel_4", {})
	if not channel_1 is Dictionary or not channel_4 is Dictionary:
		return _failure("APU sound-effect program is missing a channel")
	var sample_count := ceili(float(total_ticks) * float(mix_rate) / TICKS_PER_SECOND)
	var samples := PackedVector2Array()
	samples.resize(sample_count)
	var pulse := _new_pulse_state()
	var noise := _new_noise_state()
	var pulse_cursor := {"event_index": 0, "cycle": 0}
	var noise_cursor := {"event_index": 0, "cycle": 0}
	for sample_index in sample_count:
		var tick := float(sample_index) * TICKS_PER_SECOND / float(mix_rate)
		_apply_due_event(channel_1, pulse_cursor, tick, Callable(FfaApuSfxSynthesizer, "_trigger_pulse"), pulse)
		_apply_due_event(channel_4, noise_cursor, tick, Callable(FfaApuSfxSynthesizer, "_trigger_noise"), noise)
		var value := _sample_pulse(pulse, mix_rate) + _sample_noise(noise, mix_rate)
		value = clampf(value, -1.0, 1.0)
		samples[sample_index] = Vector2(value, value)
	return {"ok": true, "samples": samples, "mix_rate": mix_rate,
		"sample_count": sample_count, "rendered_ticks": total_ticks,
		"loop_limited": int(program.get("total_ticks", -2)) == -1}

static func _apply_due_event(channel: Dictionary, cursor: Dictionary, tick: float,
		trigger: Callable, state: Dictionary) -> void:
	var events: Array = channel.get("events", [])
	if events.is_empty():
		state.active = false
		return
	while int(cursor.event_index) < events.size():
		var event: Dictionary = events[int(cursor.event_index)]
		var event_tick := float(event.start_tick) + \
			float(cursor.cycle) * float(channel.get("loop_period_ticks", 0))
		if tick + 0.000001 < event_tick:
			break
		trigger.call(state, event.registers)
		cursor.event_index = int(cursor.event_index) + 1
		if int(cursor.event_index) >= events.size() and int(channel.get("loop_event_index", -1)) >= 0:
			cursor.event_index = int(channel.loop_event_index)
			cursor.cycle = int(cursor.cycle) + 1
	var channel_end := float(channel.get("total_ticks", 0))
	if int(channel.get("loop_event_index", -1)) < 0 and tick >= channel_end:
		state.active = false

static func _new_pulse_state() -> Dictionary:
	return {"active": false, "phase": 0.0, "frequency_raw": 0, "volume": 0,
		"duty": 0.5, "envelope_period": 0, "envelope_increase": false,
		"envelope_samples": 0.0, "sweep_period": 0, "sweep_negate": false,
		"sweep_shift": 0, "sweep_samples": 0.0, "length_seconds": -1.0}

static func _new_noise_state() -> Dictionary:
	return {"active": false, "lfsr": 0x7fff, "phase": 0.0, "step_hz": 0.0,
		"width_7": false, "volume": 0, "envelope_period": 0,
		"envelope_increase": false, "envelope_samples": 0.0}

static func _trigger_pulse(state: Dictionary, registers: PackedByteArray) -> void:
	var duty_index := (int(registers[1]) >> 6) & 0x03
	state.duty = [0.125, 0.25, 0.5, 0.75][duty_index]
	state.frequency_raw = int(registers[3]) | ((int(registers[4]) & 0x07) << 8)
	state.volume = (int(registers[2]) >> 4) & 0x0f
	state.envelope_increase = (int(registers[2]) & 0x08) != 0
	state.envelope_period = int(registers[2]) & 0x07
	state.envelope_samples = 0.0
	state.sweep_period = (int(registers[0]) >> 4) & 0x07
	state.sweep_negate = (int(registers[0]) & 0x08) != 0
	state.sweep_shift = int(registers[0]) & 0x07
	state.sweep_samples = 0.0
	state.length_seconds = -1.0
	if (int(registers[4]) & 0x40) != 0:
		state.length_seconds = (64.0 - float(int(registers[1]) & 0x3f)) / 256.0
	state.phase = 0.0
	state.active = state.volume > 0 and state.frequency_raw < 2048

static func _trigger_noise(state: Dictionary, registers: PackedByteArray) -> void:
	var polynomial := int(registers[1])
	var divisor_code := polynomial & 0x07
	var divisor := 0.5 if divisor_code == 0 else float(divisor_code)
	var shift := (polynomial >> 4) & 0x0f
	state.step_hz = NOISE_CLOCK_HZ / (divisor * pow(2.0, float(shift + 1)))
	state.width_7 = (polynomial & 0x08) != 0
	state.volume = (int(registers[0]) >> 4) & 0x0f
	state.envelope_increase = (int(registers[0]) & 0x08) != 0
	state.envelope_period = int(registers[0]) & 0x07
	state.envelope_samples = 0.0
	state.phase = 0.0
	state.lfsr = 0x7fff
	state.active = state.volume > 0

static func _sample_pulse(state: Dictionary, mix_rate: int) -> float:
	if not bool(state.active):
		return 0.0
	if float(state.length_seconds) >= 0.0:
		state.length_seconds = float(state.length_seconds) - 1.0 / float(mix_rate)
		if float(state.length_seconds) <= 0.0:
			state.active = false
			return 0.0
	_clock_envelope(state, mix_rate)
	_clock_sweep(state, mix_rate)
	if not bool(state.active):
		return 0.0
	var frequency := PULSE_CLOCK_HZ / float(2048 - int(state.frequency_raw))
	state.phase = fmod(float(state.phase) + frequency / float(mix_rate), 1.0)
	var wave := 1.0 if float(state.phase) < float(state.duty) else -1.0
	return wave * float(state.volume) / 15.0 * CHANNEL_GAIN

static func _sample_noise(state: Dictionary, mix_rate: int) -> float:
	if not bool(state.active):
		return 0.0
	_clock_envelope(state, mix_rate)
	state.phase = float(state.phase) + float(state.step_hz) / float(mix_rate)
	while float(state.phase) >= 1.0:
		state.phase = float(state.phase) - 1.0
		var feedback := (int(state.lfsr) ^ (int(state.lfsr) >> 1)) & 1
		state.lfsr = (int(state.lfsr) >> 1) | (feedback << 14)
		if bool(state.width_7):
			state.lfsr = (int(state.lfsr) & (~0x40)) | (feedback << 6)
	var wave := 1.0 if (int(state.lfsr) & 1) == 0 else -1.0
	return wave * float(state.volume) / 15.0 * CHANNEL_GAIN

static func _clock_envelope(state: Dictionary, mix_rate: int) -> void:
	var period := int(state.envelope_period)
	if period == 0:
		return
	state.envelope_samples = float(state.envelope_samples) + 1.0
	var interval := float(mix_rate * period) / ENVELOPE_CLOCK_HZ
	if float(state.envelope_samples) < interval:
		return
	state.envelope_samples = float(state.envelope_samples) - interval
	var delta := 1 if bool(state.envelope_increase) else -1
	state.volume = clampi(int(state.volume) + delta, 0, 15)

static func _clock_sweep(state: Dictionary, mix_rate: int) -> void:
	var period := int(state.sweep_period)
	var shift := int(state.sweep_shift)
	if period == 0 or shift == 0:
		return
	state.sweep_samples = float(state.sweep_samples) + 1.0
	var interval := float(mix_rate * period) / SWEEP_CLOCK_HZ
	if float(state.sweep_samples) < interval:
		return
	state.sweep_samples = float(state.sweep_samples) - interval
	var frequency := int(state.frequency_raw)
	var delta := frequency >> shift
	frequency += -delta if bool(state.sweep_negate) else delta
	if frequency < 0 or frequency >= 2048:
		state.active = false
	else:
		state.frequency_raw = frequency

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
