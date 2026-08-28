class_name FfaPlayerHitDamage
extends RefCounted

## Shared port of playerHit at bank01:$50ac. Contact and projectile collision paths both call this
## owner because the ROM hands both paths the same power/defense/random arithmetic.

const DAMAGE_TIMER: int = 0x3C

static func resolve(power: Variant, player_defense: Variant, random_byte: Variant) -> Dictionary:
	for value in [power, player_defense, random_byte]:
		if not value is int or not _is_u8(int(value)):
			return {"ok": false, "error": "playerHit inputs must be unsigned bytes"}
	var base_damage := maxi(int(power) - int(player_defense), 0) + 1
	var random_contribution := (base_damage * int(random_byte)) >> 10
	return {
		"ok": true,
		"base_damage": base_damage,
		"random_contribution": random_contribution,
		"damage": base_damage + random_contribution,
		"damage_timer": DAMAGE_TIMER,
	}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF
