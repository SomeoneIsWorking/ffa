class_name FfaApuSfxStream
extends RefCounted

## Streams one decoded FFA channel-1/channel-4 sound-effect program.
##
## Event cursors and oscillator phases survive buffer boundaries. Finite programs stop at their
## decoded duration; source-looping programs remain active until their lifecycle owner stops them.

const Oscillators = preload("res://godot/audio/ffa_dmg_oscillators.gd")

const TICKS_PER_SECOND := 60.0

var active := false
var looping := false
var rendered_sample_count := 0
var total_sample_count := -1
var validation_error := "APU sound-effect stream has not been started"

var _mix_rate := 48000
var _channel_1: Dictionary = {}
var _channel_4: Dictionary = {}
var _pulse: Dictionary = Oscillators.new_pulse_state()
var _noise: Dictionary = Oscillators.new_noise_state()
var _pulse_cursor := {"event_index": 0, "cycle": 0}
var _noise_cursor := {"event_index": 0, "cycle": 0}

func start(program: Dictionary, mix_rate: int = 48000) -> String:
	if mix_rate < 8000 or mix_rate > 192000:
		return "APU synthesis mix rate %d is outside 8000..192000" % mix_rate
	var channel_1: Variant = program.get("channel_1", {})
	var channel_4: Variant = program.get("channel_4", {})
	if not channel_1 is Dictionary or not channel_4 is Dictionary:
		return "APU sound-effect program is missing a channel"
	var total_ticks := int(program.get("total_ticks", -2))
	if total_ticks < -1:
		return "APU sound-effect program has no valid duration"
	_mix_rate = mix_rate
	_channel_1 = channel_1
	_channel_4 = channel_4
	_pulse = Oscillators.new_pulse_state()
	_noise = Oscillators.new_noise_state()
	_pulse_cursor = {"event_index": 0, "cycle": 0}
	_noise_cursor = {"event_index": 0, "cycle": 0}
	looping = total_ticks == -1
	total_sample_count = -1 if looping else ceili(
		float(total_ticks) * float(_mix_rate) / TICKS_PER_SECOND)
	rendered_sample_count = 0
	active = looping or total_sample_count > 0
	validation_error = ""
	return ""

func render(sample_count: int) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if sample_count < 0:
		return _failure("APU synthesis sample count cannot be negative")
	if not active:
		return {"ok": true, "samples": PackedVector2Array(), "sample_count": 0,
			"rendered_sample_count": rendered_sample_count, "active": false, "looping": looping}
	var render_count := sample_count
	if not looping:
		render_count = mini(render_count, maxi(0, total_sample_count - rendered_sample_count))
	var samples := PackedVector2Array()
	samples.resize(render_count)
	for sample_index in render_count:
		var tick := float(rendered_sample_count + sample_index) * TICKS_PER_SECOND / float(_mix_rate)
		_apply_due_event(_channel_1, _pulse_cursor, tick, _pulse, true)
		_apply_due_event(_channel_4, _noise_cursor, tick, _noise, false)
		var value := Oscillators.sample_pulse(_pulse, _mix_rate) + \
			Oscillators.sample_noise(_noise, _mix_rate)
		value = clampf(value, -1.0, 1.0)
		samples[sample_index] = Vector2(value, value)
	rendered_sample_count += render_count
	if not looping and rendered_sample_count >= total_sample_count:
		active = false
	return {"ok": true, "samples": samples, "sample_count": render_count,
		"rendered_sample_count": rendered_sample_count, "active": active, "looping": looping}

func stop() -> void:
	active = false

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
