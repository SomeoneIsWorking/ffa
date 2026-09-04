class_name FfaApuSfxSynthesizer
extends RefCounted

## Renders a bounded buffer from the same stateful SFX stream used by production playback.

const Stream = preload("res://godot/audio/ffa_apu_sfx_stream.gd")

const DEFAULT_MAX_LOOP_TICKS := 600

static func render(program: Dictionary, mix_rate: int = 48000,
		max_loop_ticks: int = DEFAULT_MAX_LOOP_TICKS) -> Dictionary:
	if max_loop_ticks <= 0:
		return _failure("APU synthesis loop budget must be positive")
	var total_ticks := int(program.get("total_ticks", -2))
	if total_ticks == -1:
		total_ticks = max_loop_ticks
	elif total_ticks < 0:
		return _failure("APU sound-effect program has no valid duration")
	var stream: RefCounted = Stream.new()
	var error: String = stream.start(program, mix_rate)
	if not error.is_empty():
		return _failure(error)
	var sample_count := ceili(float(total_ticks) * float(mix_rate) / Stream.TICKS_PER_SECOND)
	var rendered: Dictionary = stream.render(sample_count)
	if not rendered.ok:
		return rendered
	return {"ok": true, "samples": rendered.samples, "mix_rate": mix_rate,
		"sample_count": sample_count, "rendered_ticks": total_ticks,
		"loop_limited": int(program.get("total_ticks", -2)) == -1}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
