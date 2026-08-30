class_name FfaPlayerShieldBlock
extends RefCounted

const CollisionDirection = preload("res://godot/game/object_collision_direction.gd")

const CONTACT_ELEMENT: int = 0x80

## Ports the common directional gate used by bank03:$4659 and bank09:$43cb. The source calls
## checkObjectsCollisionDirection with the player as B and the hostile object as C, reverses that
## result, and intersects it with the player's live direction.
static func contact(player_position: Variant, player_facing: Variant, attacker_position: Variant,
		attacker_direction: Variant, shield_elements: Variant, touch_elements: Variant,
		main_game_state: Variant) -> Dictionary:
	var common := _resolve_direction(player_position, player_facing, attacker_position,
		attacker_direction, shield_elements, touch_elements, main_game_state)
	if not common.ok:
		return common
	common["shielded"] = bool(common.directional) and \
		(int(common.element_overlap) & CONTACT_ELEMENT) != 0
	common["kind"] = "contact"
	return common

static func projectile(player_position: Variant, player_facing: Variant, attacker_position: Variant,
		attacker_direction: Variant, shield_elements: Variant, projectile_elements: Variant,
		main_game_state: Variant) -> Dictionary:
	var common := _resolve_direction(player_position, player_facing, attacker_position,
		attacker_direction, shield_elements, projectile_elements, main_game_state)
	if not common.ok:
		return common
	common["shielded"] = bool(common.directional) and int(shield_elements) != 0 and \
		int(common.element_overlap) != 0
	common["kind"] = "projectile"
	return common

static func _resolve_direction(player_position: Variant, player_facing: Variant,
		attacker_position: Variant, attacker_direction: Variant, shield_elements: Variant,
		attack_elements: Variant, main_game_state: Variant) -> Dictionary:
	if not player_position is Vector3 or not attacker_position is Vector3:
		return _failure("shield positions must be Vector3 values")
	for value in [player_facing, attacker_direction, shield_elements, attack_elements, main_game_state]:
		if not value is int:
			return _failure("shield direction, elements, and main game state must be integers")
	if int(player_facing) < 0 or int(player_facing) > 3:
		return _failure("player facing must be an FFA cardinal index")
	if int(attacker_direction) not in CollisionDirection.CARDINAL_DIRECTIONS:
		return _failure("attacker direction must be an FFA cardinal mask")
	for value in [shield_elements, attack_elements, main_game_state]:
		if int(value) < 0 or int(value) > 0xFF:
			return _failure("shield elements, attack elements, and main game state must be unsigned bytes")
	var player_direction := 1 << int(player_facing)
	var attacker_to_player := CollisionDirection.between(attacker_position, player_position,
		int(attacker_direction))
	var player_to_attacker := CollisionDirection.reverse(attacker_to_player)
	return {"ok": true, "shielded": false, "directional": int(main_game_state) < 2 and
		(player_direction & player_to_attacker) != 0, "collision_direction": player_to_attacker,
		"player_direction": player_direction,
		"element_overlap": int(shield_elements) & int(attack_elements)}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
