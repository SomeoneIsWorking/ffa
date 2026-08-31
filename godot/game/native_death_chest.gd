class_name FfaNativeDeathChest
extends RefCounted

const Conversion = preload("res://godot/game/death_chest_conversion.gd")
const SpawnState = preload("res://godot/game/npc_spawn_state.gd")
const Direction = preload("res://godot/game/npc_action_dispatcher.gd")

## Static NPC runtime for the dynamic death-chest selectors ($0c..$0e) and their empty
## replacement ($0f). It deliberately does not inherit enemy behaviour: spawnNPC still owns the
## two random initialization reads, while this object owns only the static collision/script data
## that survives until the chest's script converts it again.

var object_id := -1
var runtime_slot := -1
var actor_id := -1
var position := Vector3.ZERO
var direction := Direction.DIRECTION_SOUTH
var collision_flags := 0
var definition: Dictionary = {}
var spawn_state: RefCounted
var open_script_index := -1

static func create(source_object_id: Variant, source_runtime_slot: Variant, chest_actor_id: Variant,
		start_position: Variant, decoded_definition: Variant, decoded_stats: Variant,
		random_state: RefCounted, dynamic_open_script_index: int = -1) -> Dictionary:
	if typeof(source_object_id) != TYPE_INT or int(source_object_id) < 0x07 or int(source_object_id) >= 0x14:
		return _failure("death chest requires an allocatable source object ID")
	if typeof(source_runtime_slot) != TYPE_INT or int(source_runtime_slot) < 0 or int(source_runtime_slot) >= 8:
		return _failure("death chest requires one source NPC runtime slot")
	if typeof(chest_actor_id) != TYPE_INT or int(chest_actor_id) < Conversion.FIRST_CHEST_ACTOR_ID or \
			int(chest_actor_id) > Conversion.EMPTY_CHEST_ACTOR_ID:
		return _failure("death chest actor ID is outside the source chest family")
	if not start_position is Vector3 or not start_position.is_finite():
		return _failure("death chest requires a finite authored position")
	if not decoded_definition is Dictionary or not bool(decoded_definition.get("ok", false)) or \
			int(decoded_definition.get("actor_id", -1)) != int(chest_actor_id):
		return _failure("death chest requires its matching decoded NPC definition")
	if not decoded_stats is Dictionary or not bool(decoded_stats.get("ok", false)):
		return _failure("death chest requires its decoded stat row")
	var is_dynamic := int(chest_actor_id) != Conversion.EMPTY_CHEST_ACTOR_ID
	if is_dynamic and (dynamic_open_script_index < 0 or dynamic_open_script_index > 0xFFFF):
		return _failure("dynamic death chest requires an unsigned source open-script index")
	if not is_dynamic and dynamic_open_script_index != -1:
		return _failure("empty death chest cannot retain a dynamic open-script index")
	var spawned: Dictionary = SpawnState.create(int(chest_actor_id), decoded_definition.record_bytes,
		decoded_stats.record_bytes, random_state)
	if not spawned.ok:
		return _failure("death chest spawnNPC initialization failed: %s" % spawned.error)
	var chest := new()
	chest.object_id = int(source_object_id)
	chest.runtime_slot = int(source_runtime_slot)
	chest.actor_id = int(chest_actor_id)
	chest.position = start_position
	chest.collision_flags = int(spawned.state.collision_flags)
	chest.definition = decoded_definition.duplicate(true)
	chest.spawn_state = spawned.state
	chest.open_script_index = dynamic_open_script_index
	return {"ok": true, "chest": chest}

func is_dynamic() -> bool:
	return actor_id != Conversion.EMPTY_CHEST_ACTOR_ID

func collision_target() -> Dictionary:
	return {"object_id": object_id, "actor_id": actor_id, "position": position,
		"direction": direction, "collision_flags": collision_flags, "active": true,
		"open_script_index": open_script_index}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
