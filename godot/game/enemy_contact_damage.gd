class_name FfaEnemyContactDamage
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## FFA's player collision path tests an eight-pixel contact reach before calling playerHit.
## Positions are native 1/16-cell coordinates, so the conversion stays tied to the shared voxel
## scale rather than introducing a second world unit.
const CONTACT_REACH: float = 8.0 * VoxelScale.VOXEL_SIZE
const PLAYER_DAMAGE_TIMER: int = 0x3C

static func overlaps(player_position: Variant, enemy_position: Variant) -> bool:
	if not player_position is Vector3 or not enemy_position is Vector3:
		return false
	return (absf(player_position.x - enemy_position.x) <= CONTACT_REACH and
		absf(player_position.z - enemy_position.z) <= CONTACT_REACH)

## Port playerHit at bank01:$50ac. The ROM's 16-bit multiply followed by two right shifts of the
## high byte is floor(base * random_byte / 1024); callers own the random-state transition and HP.
static func resolve(touch_power: Variant, player_defense: Variant, random_byte: Variant) -> Dictionary:
	for value in [touch_power, player_defense, random_byte]:
		if not value is int or not _is_u8(int(value)):
			return {"ok": false, "error": "contact damage inputs must be unsigned bytes"}
	var power := int(touch_power)
	var defense := int(player_defense)
	var random := int(random_byte)
	var base_damage := maxi(power - defense, 0) + 1
	var random_contribution := (base_damage * random) >> 10
	return {
		"ok": true,
		"base_damage": base_damage,
		"random_contribution": random_contribution,
		"damage": base_damage + random_contribution,
		"damage_timer": PLAYER_DAMAGE_TIMER,
	}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF
