class_name FfaDeathChestConversion
extends RefCounted

## Pure semantic owner for the chest-conversion suffix of processNpcDeath.
##
## The reward owner has already consumed the drop roll. This boundary scans the three
## current room spawn types exactly as bank03:$4853-$4865 does, selects the corresponding
## chest actor/open-script slot, and preserves the dying actor's nearest-tile position.
## Supplying those room-local spawn types and executing the selected chest script belong
## to separate runtime owners.

const SPAWN_TYPE_COUNT: int = 3
const FIRST_CHEST_ACTOR_ID: int = 0x0C
const DYNAMIC_CHEST_COUNT: int = 3
const EMPTY_CHEST_ACTOR_ID: int = FIRST_CHEST_ACTOR_ID + DYNAMIC_CHEST_COUNT

## NPC_DATA entries needed for the complete death-chest lifetime: the three dynamic script
## selectors and the empty chest that `sCHANGE_INTO_EMPTY_CHEST` replaces them with.
static func required_actor_ids() -> Array[int]:
	return [FIRST_CHEST_ACTOR_ID, FIRST_CHEST_ACTOR_ID + 1, FIRST_CHEST_ACTOR_ID + 2,
		EMPTY_CHEST_ACTOR_ID]

static func resolve(drop_roll_hit: bool, actor_id: int, spawn_types: PackedByteArray,
		chest_script_index: int, nearest_tile_position: Vector3) -> Dictionary:
	if actor_id < 0 or actor_id > 0xFF:
		return _failure("death-chest actor ID must be an unsigned byte")
	if spawn_types.size() != SPAWN_TYPE_COUNT:
		return _failure("death-chest selection requires exactly three current spawn types")
	if chest_script_index < 0 or chest_script_index > 0xFFFF:
		return _failure("death-chest script index must be an unsigned 16-bit value")
	if not nearest_tile_position.is_finite():
		return _failure("death-chest nearest-tile position must be finite")
	if not drop_roll_hit:
		return {"ok": true, "converted": false, "reason": "drop_roll_missed"}
	if chest_script_index == 0:
		return {"ok": true, "converted": false, "reason": "no_chest_script"}

	var spawn_slot := 0
	for index in SPAWN_TYPE_COUNT:
		if int(spawn_types[index]) == actor_id:
			spawn_slot = index
			break
	return {
		"ok": true,
		"converted": true,
		"spawn_slot": spawn_slot,
		"chest_actor_id": FIRST_CHEST_ACTOR_ID + spawn_slot,
		"open_script_slot": spawn_slot,
		"open_script_index": chest_script_index,
		"position": nearest_tile_position,
	}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
