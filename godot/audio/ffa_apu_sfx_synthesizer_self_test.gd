extends SceneTree

const Synthesizer = preload("res://godot/audio/ffa_apu_sfx_synthesizer.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var pulse_event := {"start_tick": 0, "duration_ticks": 2,
		"registers": PackedByteArray([0x11, 0x80, 0xf2, 0x00, 0x84])}
	var noise_event := {"start_tick": 0, "duration_ticks": 1,
		"registers": PackedByteArray([0x82, 0x08])}
	var program := {
		"total_ticks": 2,
		"channel_1": _channel([pulse_event], 2),
		"channel_4": _channel([noise_event], 1),
	}
	var rendered: Dictionary = Synthesizer.render(program, 48000)
	_check(rendered.ok and rendered.sample_count == 1600 and rendered.samples.size() == 1600 and
		not rendered.loop_limited, "two source ticks render exactly 1,600 samples at 48 kHz")
	var minimum := 1.0
	var maximum := -1.0
	for sample in rendered.samples:
		minimum = minf(minimum, sample.x)
		maximum = maxf(maximum, sample.x)
	_check(minimum < 0.0 and maximum > 0.0,
		"the shipping pulse/noise path produces both waveform polarities")
	var repeated: Dictionary = Synthesizer.render(program, 48000)
	_check(repeated.ok and repeated.samples == rendered.samples,
		"the native synthesizer is deterministic")
	var looped := program.duplicate(true)
	looped.total_ticks = -1
	looped.channel_1.loop_event_index = 0
	looped.channel_1.loop_start_tick = 0
	looped.channel_1.loop_period_ticks = 2
	var bounded: Dictionary = Synthesizer.render(looped, 12000, 5)
	_check(bounded.ok and bounded.loop_limited and bounded.rendered_ticks == 5 and
		bounded.sample_count == 1000, "an endless source effect is rendered only to the explicit budget")
	var invalid_rate: Dictionary = Synthesizer.render(program, 1000)
	_check(not invalid_rate.ok and String(invalid_rate.error).contains("8000..192000"),
		"invalid output rates are refused explicitly")
	for failure in _failures:
		push_error("FFA APU SFX synthesizer self-test: " + failure)
	if _failures.is_empty():
		print("FFA APU SFX synthesizer self-test: %d checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _channel(events: Array, total_ticks: int) -> Dictionary:
	return {"ok": true, "events": events, "total_ticks": total_ticks,
		"loop_event_index": -1, "loop_start_tick": -1, "loop_period_ticks": 0}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
