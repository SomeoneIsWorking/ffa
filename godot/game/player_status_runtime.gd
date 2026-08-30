class_name FfaPlayerStatusRuntime
extends RefCounted

const PlayerStatus = preload("res://godot/game/player_status.gd")

## Compose FFA's status state with the shared RNG, player HP, and current equipment-derived DP.
## PlayerStatus owns its byte/timers; this boundary owns only consequences that cross those owners.

## FFA stores the latest equipment/stat-derived DP separately while Moogle exposes zero through
## wTotalDP. Recomputing equipment while transformed updates that base and still exposes zero.
static func resolve_effective_defense(base_defense: int, status_flags: int) -> Dictionary:
	if not _is_u8(base_defense) or not _is_u8(status_flags):
		return {"ok": false, "error": "Moogle defense inputs must be unsigned bytes"}
	var moogle_active := (status_flags & PlayerStatus.MOOGLE) != 0
	return {"ok": true, "base_defense": base_defense,
		"effective_defense": 0 if moogle_active else base_defense,
		"moogle_active": moogle_active}

## Resolve playerHit's post-damage status roll and apply the resulting flags.
static func resolve_after_hit(status: RefCounted, random_state: RefCounted,
		status_mask: int, damage: int) -> Dictionary:
	if status == null or random_state == null:
		return _failure("status hit resolution requires status and random owners")
	if damage <= 0 or status_mask & PlayerStatus.CLEARABLE_MASK == 0:
		return {"ok": true, "inflicted": 0}
	var random_result: Dictionary = random_state.next_byte()
	if not random_result.ok:
		return random_result
	var roll: Dictionary = PlayerStatus.resolve_infliction(status_mask, int(random_result.value))
	if not roll.ok:
		return roll
	var inflicted := int(roll.inflicted)
	if inflicted != 0:
		var status_result: Dictionary = status.inflict(inflicted)
		if not status_result.ok:
			return status_result
	return {"ok": true, "inflicted": inflicted, "random_byte": int(random_result.value)}

## Advance timers and apply their bounded HP deltas through the authoritative vitals owner.
static func tick(status: RefCounted, vitals: RefCounted, main_game_state: int = 0) -> Dictionary:
	if status == null or vitals == null:
		return _failure("status tick requires status and vitals owners")
	var result: Dictionary = status.tick(vitals.max_hp, vitals.current_hp, main_game_state)
	if not result.ok:
		return result
	if int(result.damage) > 0:
		var damaged: Dictionary = vitals.subtract_damage(int(result.damage))
		if not damaged.ok:
			return damaged
	if int(result.healing) > 0:
		var healed: Dictionary = vitals.restore_health(int(result.healing))
		if not healed.ok:
			return healed
	result["remaining_hp"] = int(vitals.current_hp)
	result["defeated"] = bool(vitals.is_defeated())
	return result

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF
