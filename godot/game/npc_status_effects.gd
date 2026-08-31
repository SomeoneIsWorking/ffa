class_name FfaNpcStatusEffects
extends RefCounted

## FFA's global Mute/Sleep timers and per-NPC vulnerability transaction.
##
## bank02:$70f0 selects the spell/item family and computes offset-$b + 16*Will;
## bank03:$4a9f sets the target bit only when its immunity mask does not intersect
## the attack element. The runtime status bits remain stored after expiry, while
## the global timers decide whether npcRunBehavior still observes them.

const TargetState = preload("res://godot/game/target_state.gd")
const STATUS_MUTE: int = 1 << TargetState.STATUS_MUTE_BIT
const STATUS_SLEEP: int = 1 << TargetState.STATUS_SLEEP_BIT
const MAX_WILL_CHARGE: int = 0x40
const WILL_DURATION_MULTIPLIER: int = 16

var mute_remaining_ticks: int = 0
var sleep_remaining_ticks: int = 0

func apply(status_mask: int, element_mask: int, duration_base: int, will_charge: int,
		targets: Array) -> Dictionary:
	var error := _validate_apply(status_mask, element_mask, duration_base, will_charge, targets)
	if not error.is_empty():
		return _failure(error)
	var affected := 0
	for target_value in targets:
		var target: RefCounted = target_value as RefCounted
		if (int(target.immunity_mask) & element_mask) != 0:
			continue
		var added: Dictionary = target.add_status_flags(status_mask)
		if not added.ok:
			return added
		affected += 1
	var duration := duration_base + will_charge * WILL_DURATION_MULTIPLIER
	if status_mask == STATUS_MUTE:
		mute_remaining_ticks = duration
	else:
		sleep_remaining_ticks = duration
	return {"ok": true, "status_mask": status_mask, "affected": affected,
		"remaining_ticks": duration}

## Generic FFA timers are active only during the unpaused gameplay loop.
func advance() -> Dictionary:
	var mute_expired := mute_remaining_ticks == 1
	var sleep_expired := sleep_remaining_ticks == 1
	if mute_remaining_ticks > 0:
		mute_remaining_ticks -= 1
	if sleep_remaining_ticks > 0:
		sleep_remaining_ticks -= 1
	return {"ok": true, "mute_expired": mute_expired, "sleep_expired": sleep_expired,
		"mute_remaining_ticks": mute_remaining_ticks,
		"sleep_remaining_ticks": sleep_remaining_ticks}

## Mirrors call_03_418b's exact selected-action gates.
func resolve_action(target: RefCounted, action: int) -> Dictionary:
	if target == null or not bool(target.is_valid) or action < 0 or action > 0xFF:
		return _failure("NPC status action resolution requires a valid target and unsigned action")
	var sleeping := sleep_remaining_ticks > 0 and bool(target.is_sleeping)
	var muted := mute_remaining_ticks > 0 and bool(target.is_muted)
	var sleep_suppressed := sleeping and action >= 0x04
	var mute_suppressed := muted and action == 0x02
	return {"ok": true, "suppressed": sleep_suppressed or mute_suppressed,
		"sleep": sleep_suppressed, "mute": mute_suppressed, "action": action}

## Stored status bits survive expiry; presentation must expose only effects still active in FFA's
## corresponding global timer.
func presentation_flags(target: RefCounted) -> Dictionary:
	if target == null or not bool(target.is_valid):
		return _failure("NPC status presentation requires a valid target")
	return {"ok": true, "mute": mute_remaining_ticks > 0 and bool(target.is_muted),
		"sleep": sleep_remaining_ticks > 0 and bool(target.is_sleeping)}

func reset() -> void:
	mute_remaining_ticks = 0
	sleep_remaining_ticks = 0

func _validate_apply(status_mask: int, element_mask: int, duration_base: int,
		will_charge: int, targets: Array) -> String:
	if status_mask not in [STATUS_MUTE, STATUS_SLEEP]:
		return "NPC status mask must select Mute or Sleep"
	if not _is_u8(element_mask) or not _is_u8(duration_base):
		return "NPC status element and duration base must be unsigned bytes"
	if will_charge < 0 or will_charge > MAX_WILL_CHARGE:
		return "NPC status Will charge must be in the range 0..$40"
	if targets.size() > 8:
		return "NPC status target list exceeds the eight FFA runtime slots"
	for target_value in targets:
		var target: RefCounted = target_value as RefCounted
		if target == null or not bool(target.is_valid) or not target.has_method("add_status_flags"):
			return "NPC status target list contains an invalid runtime state"
	return ""

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF
