class_name FfaCombatResolver
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const CollisionDirection = preload("res://godot/game/object_collision_direction.gd")

const COLLISION_CLASS_MASK: int = 0xF0
const FIRST_NPC_OBJECT: int = 7
const OBJECT_LIMIT: int = 20
const NPC_OVERLAP_PIXELS: int = 16
const PLAYER_ATTACK_CLASSES: Array[int] = [0x30, 0x40, 0x50]
const ATTACKABLE_TARGET_CLASSES: Array[int] = [0x10, 0x20, 0x80, 0x90, 0xA0, 0xB0]

## Mirrors bank02:$4244 and bank01:$5cc6. The target dictionaries are semantic snapshots supplied
## by the caller; this resolver only identifies the first eligible object and never applies damage.
static func first_player_attack_hit(attack: Dictionary, targets: Array[Dictionary]) -> Dictionary:
	var attack_flags: int = int(attack.get("collision_flags", 0))
	if not _contains_class(PLAYER_ATTACK_CLASSES, attack_flags):
		return {"hit": false}
	var attack_id: int = int(attack.get("object_id", 0))
	var attack_position: Variant = attack.get("position", null)
	var range_pixels: int = int(attack.get("range_pixels", 0))
	if not attack_position is Vector3 or range_pixels < 0:
		return {"hit": false}
	var broad_phase := float(NPC_OVERLAP_PIXELS) * VoxelScale.VOXEL_SIZE
	var range := float(range_pixels) * VoxelScale.VOXEL_SIZE
	for object_id in range(FIRST_NPC_OBJECT, OBJECT_LIMIT):
		if object_id == attack_id:
			continue
		for target in targets:
			if int(target.get("object_id", -1)) != object_id:
				continue
			if not bool(target.get("active", true)) or int(target.get("current_hp", 1)) <= 0:
				continue
			if not _contains_class(ATTACKABLE_TARGET_CLASSES, int(target.get("collision_flags", 0))):
				continue
			var target_position: Variant = target.get("position", null)
			if not target_position is Vector3:
				continue
			var x_distance := absf(target_position.x - attack_position.x)
			var z_distance := absf(target_position.z - attack_position.z)
			if x_distance >= broad_phase or z_distance >= broad_phase:
				continue
			if x_distance <= range and z_distance <= range:
				var collision_direction := CollisionDirection.between(target_position,
					attack_position, int(target.get("direction", 0)))
				return {"hit": true, "target_id": object_id,
					"shielded": _shield_blocks(target, collision_direction),
					"collision_direction": collision_direction}
	return {"hit": false}

## NPC stat-record byte +$05 bit $40 enables the shield. npcTestShield blocks only when the
## target's live FFA direction overlaps the direction from that target toward the attack object.
static func _shield_blocks(target: Dictionary, collision_direction: int) -> bool:
	if not bool(target.get("has_shield", false)):
		return false
	var target_direction := int(target.get("direction", 0))
	if target_direction not in [0x01, 0x02, 0x04, 0x08]:
		return false
	return (target_direction & collision_direction) != 0

static func _contains_class(classes: Array[int], collision_flags: int) -> bool:
	var collision_class := collision_flags & COLLISION_CLASS_MASK
	return collision_class in classes
