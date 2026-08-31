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

## gameStateNormal skips its A/B equipped-action branch while the projected Moogle flag is active.
## Directional movement remains available through the following d-pad branch.
static func blocks_player_actions(player_special_flags: int) -> bool:
	return _is_u8(player_special_flags) and (player_special_flags & PlayerStatus.MOOGLE) != 0

## A successful status cure changes Moogle's derived defense projection. Keep that consequence here
## so every item/spell caller uses the same refresh condition and authoritative combat callback.
static func refresh_after_clear(effect_result: Dictionary, refresh_totals: Callable) -> Dictionary:
	if not effect_result.get("ok", false) or int(effect_result.get("status_cleared", 0)) == 0:
		return {"ok": true, "refreshed": false}
	if not refresh_totals.is_valid():
		return _failure("status clearing requires a valid combat refresh callback")
	var refreshed: Variant = refresh_totals.call()
	if not refreshed is Dictionary:
		return _failure("status combat refresh must return a result dictionary")
	if not refreshed.get("ok", false):
		return refreshed
	refreshed["refreshed"] = true
	return refreshed

## Resolve playerHit's post-damage status roll without applying it. The production status-window
## transaction uses this seam because FFA waits until its modal closes before starting timers.
static func roll_after_hit(random_state: RefCounted, status_mask: int, damage: int) -> Dictionary:
	if random_state == null:
		return _failure("status hit roll requires a random owner")
	if damage <= 0 or status_mask & PlayerStatus.CLEARABLE_MASK == 0:
		return {"ok": true, "inflicted": 0}
	var random_result: Dictionary = random_state.next_byte()
	if not random_result.ok:
		return random_result
	var roll: Dictionary = PlayerStatus.resolve_infliction(status_mask, int(random_result.value))
	if not roll.ok:
		return roll
	return {"ok": true, "inflicted": int(roll.inflicted),
		"random_byte": int(random_result.value)}

## Compatibility composition for non-window callers that deliberately need immediate application.
static func resolve_after_hit(status: RefCounted, random_state: RefCounted,
		status_mask: int, damage: int) -> Dictionary:
	if status == null:
		return _failure("status hit resolution requires a status owner")
	var result: Dictionary = roll_after_hit(random_state, status_mask, damage)
	if not result.ok:
		return result
	var inflicted := int(result.inflicted)
	if inflicted != 0:
		var status_result: Dictionary = status.inflict(inflicted)
		if not status_result.ok:
			return status_result
	return result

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
