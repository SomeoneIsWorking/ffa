class_name FfaApuSfxSynthesizer
extends RefCounted

## Renders FFA's decoded channel-1/channel-4 register programs without executing guest code.
## The oscillator follows the DMG pulse duty, frequency sweep, volume envelope, and noise LFSR
## formulas. Register cadence remains the source engine's 60 Hz tick cadence.

const Oscillators = preload("res://godot/audio/ffa_dmg_oscillators.gd")

const TICKS_PER_SECOND := 60.0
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
	var pulse := Oscillators.new_pulse_state()
	var noise := Oscillators.new_noise_state()
	var pulse_cursor := {"event_index": 0, "cycle": 0}
	var noise_cursor := {"event_index": 0, "cycle": 0}
	for sample_index in sample_count:
		var tick := float(sample_index) * TICKS_PER_SECOND / float(mix_rate)
		_apply_due_event(channel_1, pulse_cursor, tick, pulse, true)
		_apply_due_event(channel_4, noise_cursor, tick, noise, false)
		var value := Oscillators.sample_pulse(pulse, mix_rate) + \
			Oscillators.sample_noise(noise, mix_rate)
		value = clampf(value, -1.0, 1.0)
		samples[sample_index] = Vector2(value, value)
	return {"ok": true, "samples": samples, "mix_rate": mix_rate,
		"sample_count": sample_count, "rendered_ticks": total_ticks,
		"loop_limited": int(program.get("total_ticks", -2)) == -1}

static func _apply_due_event(channel: Dictionary, cursor: Dictionary, tick: float,
		state: Dictionary, pulse_channel: bool) -> void:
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
		if pulse_channel:
			Oscillators.trigger_pulse(state, event.registers)
		else:
			Oscillators.trigger_noise(state, event.registers)
		cursor.event_index = int(cursor.event_index) + 1
		if int(cursor.event_index) >= events.size() and int(channel.get("loop_event_index", -1)) >= 0:
			cursor.event_index = int(channel.loop_event_index)
			cursor.cycle = int(cursor.cycle) + 1
	var channel_end := float(channel.get("total_ticks", 0))
	if int(channel.get("loop_event_index", -1)) < 0 and tick >= channel_end:
		state.active = false

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
