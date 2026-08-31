class_name FfaNativeNpcRuntimeFactory
extends RefCounted

const NpcActionDispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const NpcSpawnState = preload("res://godot/game/npc_spawn_state.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const NativeNpcActor = preload("res://godot/game/native_npc_actor.gd")

## `initObjects` reserves object slots $00..$06 before room NPC setup.  `spawnNPC` then takes the
## first free object record and first free NPC runtime record, so an empty room pairs slot N with
## object ID $07+N.  This owner keeps that source allocation rule beside the shared native actor
## construction path instead of letting room activation manufacture IDs or directions.
const FIRST_NPC_OBJECT_ID: int = 0x07
const INITIAL_DIRECTION: int = NpcActionDispatcher.DIRECTION_SOUTH

static func source_object_id(runtime_slot: int) -> Dictionary:
	if runtime_slot < 0 or runtime_slot >= TargetState.NPC_RUNTIME_RECORD_COUNT:
		return _failure("source NPC runtime slot %d is outside 0..%d" %
			[runtime_slot, TargetState.NPC_RUNTIME_RECORD_COUNT - 1])
	return {"ok": true, "object_id": FIRST_NPC_OBJECT_ID + runtime_slot}

static func create_source_runtime(runtime_slot: int, npc_type: int, position: Vector3,
		definition: Dictionary, stats: Dictionary, random_state: RefCounted, floor_query: Callable,
		behavior_table: Dictionary) -> Dictionary:
	var object_id := source_object_id(runtime_slot)
	if not object_id.ok:
		return object_id
	return create_runtime(runtime_slot, int(object_id.object_id), npc_type, position, INITIAL_DIRECTION,
		definition, stats, random_state, floor_query, behavior_table)

static func create_runtime(runtime_slot: int, object_id: int, npc_type: int, position: Vector3,
		direction: int, definition: Dictionary, stats: Dictionary, random_state: RefCounted,
		floor_query: Callable, behavior_table: Dictionary) -> Dictionary:
	if npc_type < 0 or npc_type > 0xFF:
		return _failure("native NPC type must be an unsigned byte")
	if object_id < 0 or object_id > 0xFE:
		return _failure("native NPC object ID must be within $00..$fe")
	if not definition.get("ok", false) or not stats.get("ok", false):
		return _failure("native NPC runtime requires decoded definition and stat rows")
	if direction not in [NpcActionDispatcher.DIRECTION_EAST, NpcActionDispatcher.DIRECTION_WEST,
			NpcActionDispatcher.DIRECTION_NORTH, NpcActionDispatcher.DIRECTION_SOUTH]:
		return _failure("native NPC runtime direction is not an FFA direction mask")
	var floor_error := validate_authored_floor(position, floor_query)
	if not floor_error.is_empty():
		return _failure("native NPC object $%02x %s" % [object_id, floor_error])
	var spawn := NpcSpawnState.create(npc_type, definition.record_bytes, stats.record_bytes, random_state)
	if not spawn.ok:
		return _failure("native NPC object $%02x spawn failed: %s" % [object_id, spawn.error])
	var spawned: RefCounted = spawn.state
	var target := TargetState.from_native_values(runtime_slot, object_id, spawned.current_hp,
		spawned.behavior_delay, spawned.movement_speed, 0, int(stats.source.cpu_address),
		int(definition.source.cpu_address), stats.record_bytes)
	if not target.ok:
		return _failure("native NPC object $%02x target state failed: %s" % [object_id, target.error])
	var actor_result := NativeNpcActor.create(target.state, position, direction, floor_query, random_state,
		int(stats.projectile_type), definition.behavior_bytes, behavior_table,
		int(spawned.collision_flags), definition.unknown_bytes)
	if not actor_result.ok:
		return _failure("native NPC object $%02x failed: %s" % [object_id, actor_result.error])
	return {"ok": true, "spawn": spawned, "target": target.state, "actor": actor_result.actor,
		"target_record": {
			"object_id": object_id,
			"collision_flags": spawned.collision_flags,
			"position": position,
			"direction": actor_result.actor.direction,
			"current_hp": target.state.current_hp,
			"pending_damage": target.state.pending_damage,
			"physical_defense": int(stats.physical_defense),
			"weakness_mask": int(stats.weakness_mask),
			"immunity_mask": int(stats.immunity_mask),
			"touch_damage_elements": int(stats.touch_damage_elements),
			"touch_damage": int(stats.touch_damage),
			"touch_status_effect": int(stats.touch_status_effect),
			"has_shield": target.state.has_shield,
			"projectile_type": int(stats.projectile_type),
			"active": true,
		}}

static func validate_authored_floor(position: Vector3, floor_query: Callable) -> String:
	if not floor_query.is_valid():
		return "has no authored floor query"
	var floor_value: Variant = floor_query.call(position, position)
	if floor_value == null:
		return "is outside authored walk space"
	if not is_equal_approx(position.y, float(floor_value)):
		return "height %.4f disagrees with authored floor %.4f" % [position.y, float(floor_value)]
	return ""

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
