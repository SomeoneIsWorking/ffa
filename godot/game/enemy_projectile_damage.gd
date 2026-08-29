class_name FfaEnemyProjectileDamage
extends RefCounted

const PlayerHitDamage = preload("res://godot/game/player_hit_damage.gd")

## Port of bank09:$43c3..$4439. Elemental resistance is applied to projectile power before the
## shared bank01:$50ac playerHit arithmetic; the session passes the returned status mask through
## player_status.gd using the second random roll documented by playerHit.
static func resolve(power: Variant, element: Variant, status_effect: Variant,
		player_defense: Variant, elemental_resistances: Variant, random_byte: Variant) -> Dictionary:
	for value in [power, element, status_effect, player_defense, elemental_resistances, random_byte]:
		if not value is int or not _is_u8(int(value)):
			return {"ok": false, "error": "projectile damage inputs must be unsigned bytes"}
	var raw_power := int(power)
	var resisted := (int(elemental_resistances) & int(element)) != 0
	var effective_power := raw_power - (raw_power >> 2) if resisted else raw_power
	var hit := PlayerHitDamage.resolve(effective_power, player_defense, random_byte)
	if not hit.ok:
		return hit
	hit["raw_power"] = raw_power
	hit["effective_power"] = effective_power
	hit["element"] = int(element)
	hit["status_effect"] = int(status_effect)
	hit["element_resisted"] = resisted
	return hit

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF
