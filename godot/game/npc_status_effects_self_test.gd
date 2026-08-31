extends SceneTree

const NpcStatus = preload("res://godot/game/npc_status_effects.gd")
const TargetState = preload("res://godot/game/target_state.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var vulnerable := _target(0, 0x11)
	var immune := _target(0x80, 0x12)
	var effects: RefCounted = NpcStatus.new()
	var mute: Dictionary = effects.apply(NpcStatus.STATUS_MUTE, 0x80, 0x80, 0x40,
		[vulnerable, immune])
	_check(mute.ok and mute.affected == 1 and mute.remaining_ticks == 0x480 and
		vulnerable.is_muted and not immune.is_muted,
		"Mute uses offset-$b plus 16*Will and skips intersecting NPC immunities")
	_check(effects.resolve_action(vulnerable, 0x02).suppressed and
		not effects.resolve_action(vulnerable, 0x04).suppressed,
		"Mute suppresses only selected action $02")
	var sleep: Dictionary = effects.apply(NpcStatus.STATUS_SLEEP, 0x80, 0x80, 1,
		[vulnerable, immune])
	_check(sleep.ok and sleep.affected == 1 and sleep.remaining_ticks == 0x90 and
		vulnerable.is_sleeping and not immune.is_sleeping,
		"Sleep owns an independent global timer and the same vulnerability filter")
	_check(not effects.resolve_action(vulnerable, 0x03).suppressed and
		effects.resolve_action(vulnerable, 0x04).suppressed,
		"Sleep preserves actions below four and suppresses actions four or above")
	var active_presentation: Dictionary = effects.presentation_flags(vulnerable)
	_check(active_presentation.ok and active_presentation.mute and active_presentation.sleep,
		"presentation exposes only the currently active source status timers")
	for _tick in 0x8F:
		effects.advance()
	_check(effects.sleep_remaining_ticks == 1 and effects.resolve_action(vulnerable, 0x04).suppressed,
		"Sleep remains active through its penultimate tick")
	var expired: Dictionary = effects.advance()
	_check(expired.sleep_expired and effects.sleep_remaining_ticks == 0 and
		not effects.resolve_action(vulnerable, 0x04).suppressed and vulnerable.is_sleeping,
		"timer expiry disables the behavior gate without rewriting stored NPC status bits")
	var expired_presentation: Dictionary = effects.presentation_flags(vulnerable)
	_check(expired_presentation.ok and expired_presentation.mute and not expired_presentation.sleep,
		"presentation clears expired Sleep while preserving still-active Mute")
	effects.advance()
	var recast: Dictionary = effects.apply(NpcStatus.STATUS_MUTE, 0x80, 0x80, 2, [vulnerable])
	_check(recast.ok and recast.remaining_ticks == 0xA0 and effects.mute_remaining_ticks == 0xA0,
		"recasting Mute replaces its prior global timer")
	effects.reset()
	_check(effects.mute_remaining_ticks == 0 and effects.sleep_remaining_ticks == 0,
		"transient reset clears both global timers")
	_check(not effects.apply(1, 0x80, 0x80, 0, [vulnerable]).ok and
		not effects.resolve_action(null, 2).ok,
		"invalid status families and targets fail explicitly")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _target(immunity: int, object_id: int) -> RefCounted:
	var stats := PackedByteArray()
	stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
	stats[TargetState.STATS_IMMUNITY_MASK_OFFSET] = immunity
	return TargetState.from_native_values(0, object_id, 10, 1, 1, 0,
		0x59FE, 0x6000, stats).state

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
