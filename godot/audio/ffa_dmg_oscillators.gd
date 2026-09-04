class_name FfaDmgOscillators
extends RefCounted

## Shared native DMG oscillator state and sampling formulas.
##
## Program decoders and lifecycle owners decide when registers change. This module owns only the
## title-neutral pulse, noise, and wave-channel response to those writes.

const ENVELOPE_CLOCK_HZ := 64.0
const SWEEP_CLOCK_HZ := 128.0
const PULSE_CLOCK_HZ := 131072.0
const NOISE_CLOCK_HZ := 524288.0
const WAVE_SAMPLE_CLOCK_HZ := 2097152.0
const CHANNEL_GAIN := 0.18
const DUTY_CYCLES := [0.125, 0.25, 0.5, 0.75]

static func new_pulse_state() -> Dictionary:
	return {"active": false, "phase": 0.0, "frequency_raw": 0, "volume": 0,
		"duty": 0.5, "envelope_period": 0, "envelope_increase": false,
		"envelope_samples": 0.0, "sweep_period": 0, "sweep_negate": false,
		"sweep_shift": 0, "sweep_samples": 0.0, "length_seconds": -1.0}

static func new_noise_state() -> Dictionary:
	return {"active": false, "lfsr": 0x7fff, "phase": 0.0, "step_hz": 0.0,
		"width_7": false, "volume": 0, "envelope_period": 0,
		"envelope_increase": false, "envelope_samples": 0.0}

static func new_wave_state() -> Dictionary:
	var wave_ram := PackedByteArray()
	wave_ram.resize(16)
	return {"active": false, "enabled": false, "phase": 0.0, "frequency_raw": 0,
		"volume_register": 0, "wave_ram": wave_ram}

static func trigger_pulse(state: Dictionary, registers: PackedByteArray) -> void:
	state.sweep_period = (int(registers[0]) >> 4) & 0x07
	state.sweep_negate = (int(registers[0]) & 0x08) != 0
	state.sweep_shift = int(registers[0]) & 0x07
	state.sweep_samples = 0.0
	set_pulse_duty(state, int(registers[1]))
	set_pulse_volume(state, int(registers[2]))
	state.frequency_raw = int(registers[3]) | ((int(registers[4]) & 0x07) << 8)
	state.length_seconds = -1.0
	if (int(registers[4]) & 0x40) != 0:
		state.length_seconds = (64.0 - float(int(registers[1]) & 0x3f)) / 256.0
	state.phase = 0.0
	state.active = int(state.volume) > 0 and int(state.frequency_raw) < 2048

static func trigger_noise(state: Dictionary, registers: PackedByteArray) -> void:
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
	state.active = int(state.volume) > 0

static func set_pulse_duty(state: Dictionary, value: int) -> void:
	state.duty = DUTY_CYCLES[(value >> 6) & 0x03]

static func set_pulse_volume(state: Dictionary, value: int) -> void:
	state.volume = (value >> 4) & 0x0f
	state.envelope_increase = (value & 0x08) != 0
	state.envelope_period = value & 0x07
	state.envelope_samples = 0.0
	if int(state.volume) == 0:
		state.active = false

static func set_pulse_frequency_low(state: Dictionary, value: int) -> void:
	state.frequency_raw = (int(state.frequency_raw) & 0x0700) | (value & 0xff)
	if int(state.frequency_raw) == 0x07ff:
		state.active = false

static func set_pulse_frequency_high(state: Dictionary, value: int) -> void:
	state.frequency_raw = (int(state.frequency_raw) & 0x00ff) | ((value & 0x07) << 8)
	if int(state.frequency_raw) == 0x07ff:
		state.active = false
	elif (value & 0x80) != 0:
		state.phase = 0.0
		state.active = int(state.volume) > 0

static func set_wave_enabled(state: Dictionary, value: int) -> void:
	state.enabled = (value & 0x80) != 0
	if not bool(state.enabled):
		state.active = false

static func set_wave_volume(state: Dictionary, value: int) -> void:
	state.volume_register = value & 0xff

static func set_wave_frequency_low(state: Dictionary, value: int) -> void:
	state.frequency_raw = (int(state.frequency_raw) & 0x0700) | (value & 0xff)
	if int(state.frequency_raw) == 0x07ff:
		state.active = false

static func set_wave_frequency_high(state: Dictionary, value: int) -> void:
	state.frequency_raw = (int(state.frequency_raw) & 0x00ff) | ((value & 0x07) << 8)
	if int(state.frequency_raw) == 0x07ff:
		state.active = false
	elif (value & 0x80) != 0 and bool(state.enabled):
		state.phase = 0.0
		state.active = true

static func set_wave_byte(state: Dictionary, index: int, value: int) -> void:
	if index >= 0 and index < 16:
		state.wave_ram[index] = value & 0xff

static func sample_pulse(state: Dictionary, mix_rate: int) -> float:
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

static func sample_noise(state: Dictionary, mix_rate: int) -> float:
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

static func sample_wave(state: Dictionary, mix_rate: int) -> float:
	if not bool(state.active) or not bool(state.enabled):
		return 0.0
	var volume_code := (int(state.volume_register) >> 5) & 0x03
	if volume_code == 0:
		return 0.0
	var sample_hz := WAVE_SAMPLE_CLOCK_HZ / float(2048 - int(state.frequency_raw))
	state.phase = fmod(float(state.phase) + sample_hz / float(mix_rate), 32.0)
	var sample_index := int(state.phase) & 0x1f
	var packed := int(state.wave_ram[sample_index >> 1])
	var nibble := (packed >> 4) & 0x0f if (sample_index & 1) == 0 else packed & 0x0f
	var scale: float = [0.0, 1.0, 0.5, 0.25][volume_code]
	return ((float(nibble) - 7.5) / 7.5) * scale * CHANNEL_GAIN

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
