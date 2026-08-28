class_name FfaCombatResolver
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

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
				return {"hit": true, "target_id": object_id}
	return {"hit": false}

static func _contains_class(classes: Array[int], collision_flags: int) -> bool:
	var collision_class := collision_flags & COLLISION_CLASS_MASK
	return collision_class in classes
