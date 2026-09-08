class_name FfaNativeNpcRoster
extends RefCounted

const NpcBillboard = preload("res://godot/app/npc_billboard.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const RuntimeFactory = preload("res://godot/game/native_npc_runtime_factory.gd")
const NpcDeathRewards = preload("res://godot/game/npc_death_rewards.gd")
const NpcActionDispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const SpawnTransaction = preload("res://godot/game/native_room_spawn_transaction.gd")
const RoomObjectSlots = preload("res://godot/game/room_object_slots.gd")
const DeathChest = preload("res://godot/game/native_death_chest.gd")
const DeathChestConversion = preload("res://godot/game/death_chest_conversion.gd")
const CollisionAdapter = preload("res://godot/game/npc_collision_adapter.gd")
const SpawnCoordinates = preload("res://godot/game/native_room_spawn_coordinates.gd")

const ACTOR_IDS: Dictionary = {
	"chibidevil": 0x10,
	"rabite": 0x11,
	"goblin": 0x12,
	"mushroom": 0x13,
	"jellyfish": 0x14,
	"swampman": 0x15,
}

## Owns the authored set of native NPC instances. Simulation remains in NativeNpcActor and
## TargetState; this owner only binds decoded FFA definitions to authored placements and their
## presentation markers, then exposes the bounded collection to the session orchestrator.

var actors: Array[RefCounted] = []
var targets: Array[Dictionary] = []
var markers: Array[Sprite3D] = []
var records: Array[Dictionary] = []
var death_chests: Array[RefCounted] = []
var chest_markers: Array[Sprite3D] = []
var last_death_reward: Dictionary = {}
var death_dispatch_counts: Dictionary = {}
var _floor_query: Callable
var _behavior_table: Dictionary = {}
var _death_rewards: RefCounted
var _definitions: Dictionary = {}
var _stats_by_index: Dictionary = {}
var _random_state: RefCounted
var _marker_parent: Node3D
var _primary_marker: Sprite3D
var _room_object_slots: RefCounted
var _room_spawn_types := PackedByteArray()
var room := Vector2i(-1, -1)

static func load_from_file(path: String = "res://data/diorama/native-actors.txt") -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("native actor source is missing: %s" % path)
	return parse_text(FileAccess.get_file_as_string(path), path)

static func required_actor_ids(entries: Array[Dictionary]) -> Dictionary:
	var unique: Dictionary = {}
	for entry in entries:
		var kind := String(entry.get("kind", ""))
		if not ACTOR_IDS.has(kind):
			return _failure("native actor kind %s has no FFA actor ID" % kind)
		unique[int(ACTOR_IDS[kind])] = true
	var actor_ids: Array[int] = []
	for actor_id in unique:
		actor_ids.append(int(actor_id))
	actor_ids.sort()
	return {"ok": true, "actor_ids": actor_ids}

static func parse_text(text: String, path: String = "native-actors.txt") -> Dictionary:
	var entries: Array[Dictionary] = []
	var object_ids: Dictionary = {}
	var lines := text.split("\n")
	for line_index in range(lines.size()):
		var raw_line: String = lines[line_index]
		var comment_start := raw_line.find("#")
		var content: String = (raw_line if comment_start < 0 else raw_line.substr(0, comment_start)).strip_edges()
		if content.is_empty():
			continue
		var fields: PackedStringArray = content.replace("\t", " ").split(" ", false)
		if fields.size() != 7 or fields[0] != "actor":
			return _failure("%s:%d: actor needs kind, object-id, x, y, z, and direction" %
				[path, line_index + 1])
		if not ACTOR_IDS.has(fields[1]):
			return _failure("%s:%d: unsupported native actor kind %s" %
				[path, line_index + 1, fields[1]])
		if not fields[2].is_valid_int():
			return _failure("%s:%d: object-id must be an integer" % [path, line_index + 1])
		var object_id := fields[2].to_int()
		if object_id < 1 or object_id > 0xFE or object_ids.has(object_id):
			return _failure("%s:%d: object-id must be unique and within 1..254" %
				[path, line_index + 1])
		var coordinates: Array[float] = []
		for field_index in range(3, 6):
			if not fields[field_index].is_valid_float():
				return _failure("%s:%d: actor coordinate is not a float" % [path, line_index + 1])
			var coordinate := fields[field_index].to_float()
			if not is_finite(coordinate) or coordinate < 0.0 or not VoxelScale.is_aligned(coordinate):
				return _failure("%s:%d: actor coordinates must be finite, non-negative, and 1/16 aligned" %
					[path, line_index + 1])
			coordinates.append(coordinate)
		var direction_result := _parse_direction(fields[6])
		if not direction_result.ok:
			return _failure("%s:%d: %s" % [path, line_index + 1, direction_result.error])
		object_ids[object_id] = true
		entries.append({
			"kind": fields[1],
			"object_id": object_id,
			"position": Vector3(coordinates[0], coordinates[1], coordinates[2]),
			"direction": int(direction_result.direction),
		})
	if entries.is_empty():
		return _failure("%s: actor source contains no actors" % path)
	if entries.size() > TargetState.NPC_RUNTIME_RECORD_COUNT:
		return _failure("%s: actor source exceeds the eight FFA NPC runtime slots" % path)
	return {"ok": true, "entries": entries}

static func create(entries: Array[Dictionary], definitions: Dictionary, stats_by_index: Dictionary,
		behavior_table: Dictionary, random_state: RefCounted, progression: RefCounted, floor_query: Callable,
		marker_parent: Node3D, primary_marker: Sprite3D) -> Dictionary:
	if entries.is_empty():
		return _failure("native NPC roster needs at least one authored actor")
	if definitions.is_empty() or stats_by_index.is_empty() or behavior_table.is_empty():
		return _failure("native NPC roster needs decoded NPC definitions, stats, and behavior rows")
	if random_state == null or not random_state.has_method("next_byte"):
		return _failure("native NPC roster requires the shared FFA random owner")
	if progression == null or not progression.has_method("add_experience") or \
			not progression.has_method("add_money"):
		return _failure("native NPC roster requires the shared progression owner")
	if not floor_query.is_valid():
		return _failure("native NPC roster requires the authored floor query")
	if (marker_parent == null) != (primary_marker == null):
		return _failure("native NPC roster requires both presentation marker inputs or neither")

	var created: Dictionary = _create_empty(definitions, stats_by_index, behavior_table, random_state, progression,
		floor_query, marker_parent, primary_marker)
	if not created.ok:
		return created
	var roster: RefCounted = created.roster
	for slot in range(entries.size()):
		var entry: Dictionary = entries[slot]
		var actor_id: int = int(ACTOR_IDS[entry.kind])
		var appended: Dictionary = roster._append_authored_actor(slot, entry, actor_id, random_state)
		if not appended.ok:
			roster.clear()
			return appended
	return {"ok": true, "roster": roster}

## Starts the source room transaction on the same collection used by the representative migration
## roster.  The transaction calls _spawn_source_actor immediately for each accepted source tile, so
## its next count/location roll observes spawnNPC's two RNG rolls rather than a batched substitute.
static func create_room(activation: Dictionary, npc_spawn_table: Dictionary, player_tile: Vector2i,
		placement_query: Callable, definitions: Dictionary, stats_by_index: Dictionary,
		behavior_table: Dictionary, random_state: RefCounted, progression: RefCounted, floor_query: Callable,
		marker_parent: Node3D, primary_marker: Sprite3D) -> Dictionary:
	var active_room: Variant = activation.get("room", null)
	if not active_room is Vector2i:
		return _failure("room NPC roster activation has no room")
	if not placement_query.is_valid():
		return _failure("room NPC roster requires the source placement query")
	var created: Dictionary = _create_empty(definitions, stats_by_index, behavior_table, random_state, progression,
		floor_query, marker_parent, primary_marker)
	if not created.ok:
		return created
	var roster: RefCounted = created.roster
	roster.room = active_room
	roster._room_object_slots = RoomObjectSlots.new()
	var spawn_types: Variant = activation.get("spawn_types", null)
	if not spawn_types is PackedByteArray or spawn_types.size() != DeathChestConversion.SPAWN_TYPE_COUNT:
		return _failure("room NPC roster activation requires exactly three retained spawn types")
	roster._room_spawn_types = spawn_types.duplicate()
	var transaction := SpawnTransaction.new(npc_spawn_table, random_state)
	var spawned: Dictionary = transaction.execute(activation, player_tile, placement_query,
		Callable(roster, "_spawn_source_actor"))
	if not spawned.ok:
		roster.clear()
		return _failure("room NPC spawn transaction failed: %s" % spawned.error)
	return {"ok": true, "roster": roster, "requests": spawned.requests}

static func _create_empty(definitions: Dictionary, stats_by_index: Dictionary, behavior_table: Dictionary,
		random_state: RefCounted, progression: RefCounted, floor_query: Callable, marker_parent: Node3D,
		primary_marker: Sprite3D) -> Dictionary:
	if definitions.is_empty() or stats_by_index.is_empty() or behavior_table.is_empty():
		return _failure("native NPC roster needs decoded NPC definitions, stats, and behavior rows")
	if random_state == null or not random_state.has_method("next_byte"):
		return _failure("native NPC roster requires the shared FFA random owner")
	if progression == null or not progression.has_method("add_experience") or \
			not progression.has_method("add_money"):
		return _failure("native NPC roster requires the shared progression owner")
	if not floor_query.is_valid():
		return _failure("native NPC roster requires the authored floor query")
	if (marker_parent == null) != (primary_marker == null):
		return _failure("native NPC roster requires both presentation marker inputs or neither")
	var roster := new()
	roster._floor_query = floor_query
	roster._behavior_table = behavior_table
	roster._death_rewards = NpcDeathRewards.new(progression, random_state)
	roster._definitions = definitions
	roster._stats_by_index = stats_by_index
	roster._random_state = random_state
	roster._marker_parent = marker_parent
	roster._primary_marker = primary_marker
	return {"ok": true, "roster": roster}

func _append_authored_actor(slot: int, entry: Dictionary, actor_id: int, random_state: RefCounted) -> Dictionary:
	var resolved: Dictionary = _resolve_definition_and_stats(actor_id, "native actor kind %s" % entry.kind)
	if not resolved.ok:
		return resolved
	var runtime: Dictionary = _create_runtime_slot(slot, entry, actor_id, resolved.definition, resolved.stats,
		random_state, _floor_query, _behavior_table)
	if not runtime.ok:
		return runtime
	return _append_runtime(entry, actor_id, resolved.definition, resolved.stats, runtime)

func _spawn_source_actor(request: Dictionary) -> Dictionary:
	if _room_object_slots == null:
		return _failure("source room NPC spawn has no object-slot owner")
	var npc_type := int(request.get("npc_type", -1))
	var resolved: Dictionary = _resolve_definition_and_stats(npc_type, "room NPC type $%02x" % npc_type)
	if not resolved.ok:
		return resolved
	var position_xz: Variant = request.get("position_xz", null)
	if not position_xz is Vector2:
		return _failure("room NPC type $%02x has no authored X/Z position" % npc_type)
	var flat_position := Vector3(position_xz.x, 0.0, position_xz.y)
	var floor_value: Variant = _floor_query.call(flat_position, flat_position)
	if floor_value == null or not is_finite(float(floor_value)):
		return _failure("room NPC type $%02x is outside authored walk space" % npc_type)
	var allocation: Dictionary = _room_object_slots.allocate_npc()
	if not allocation.ok:
		return allocation
	var runtime_slot: int = int(allocation.runtime_slot)
	var object_id: int = int(allocation.object_id)
	var runtime: Dictionary = RuntimeFactory.create_source_runtime(runtime_slot, object_id, npc_type,
		Vector3(position_xz.x, float(floor_value), position_xz.y), resolved.definition, resolved.stats,
		_random_state, _floor_query, _behavior_table)
	if not runtime.ok:
		_room_object_slots.release_npc(object_id)
		return runtime
	var entry := {"object_id": object_id, "position": runtime.target_record.position,
		"direction": RuntimeFactory.INITIAL_DIRECTION, "source_spawn": true,
		"request": request.duplicate(true)}
	var appended: Dictionary = _append_runtime(entry, npc_type, resolved.definition, resolved.stats, runtime)
	if not appended.ok:
		_room_object_slots.release_npc(object_id)
		return appended
	return {"ok": true, "object_id": object_id, "runtime_slot": runtime_slot}

func _resolve_definition_and_stats(actor_id: int, label: String) -> Dictionary:
	if _definitions.is_empty() or _stats_by_index.is_empty() or _behavior_table.is_empty() or \
			not _floor_query.is_valid():
		return _failure("native NPC roster is not initialized")
	if not _definitions.has(actor_id):
		return _failure("%s has no decoded NPC definition" % label)
	var definition: Dictionary = _definitions[actor_id]
	if not definition.get("ok", false):
		return _failure("%s has an invalid NPC definition" % label)
	var stat_index := int(definition.stat_table_index)
	if not _stats_by_index.has(stat_index):
		return _failure("%s has no decoded stat row $%02x" % [label, stat_index])
	var stats: Dictionary = _stats_by_index[stat_index]
	if not stats.get("ok", false):
		return _failure("%s has an invalid stat row" % label)
	return {"ok": true, "definition": definition, "stats": stats}

func _append_runtime(entry: Dictionary, actor_id: int, definition: Dictionary, stats: Dictionary,
		runtime: Dictionary) -> Dictionary:
	if _marker_parent != null:
		var uses_primary := not markers.has(_primary_marker)
		var marker: Sprite3D = _primary_marker if uses_primary else NpcBillboard.new()
		if not uses_primary:
			marker.name = "Npc_%02X" % int(entry.object_id)
			_marker_parent.add_child(marker)
		var billboard_error: Error = marker.load_from_definition(definition, _pose_direction(int(entry.direction)))
		if billboard_error != OK:
			if not uses_primary:
				marker.queue_free()
			return _failure("native actor $%02x presentation failed: %s" % [int(entry.object_id),
				error_string(billboard_error)])
		marker.visible = true
		markers.append(marker)
	actors.append(runtime.actor)
	targets.append(runtime.target_record)
	records.append({"entry": entry, "actor_id": actor_id, "spawn": runtime.spawn,
		"target": runtime.target, "definition": definition, "stats": stats,
		"pose_direction": _pose_direction(int(entry.direction)), "pose_row": 0,
		"actor": runtime.actor, "runtime_slot": runtime.target.runtime_slot})
	return {"ok": true}

func clear() -> Dictionary:
	var removed := actors.size() + death_chests.size()
	for index in range(markers.size()):
		var marker: Sprite3D = markers[index]
		if marker == _primary_marker:
			marker.visible = false
		else:
			marker.queue_free()
	actors.clear()
	targets.clear()
	markers.clear()
	records.clear()
	for marker in chest_markers:
		marker.queue_free()
	death_chests.clear()
	chest_markers.clear()
	_room_spawn_types.clear()
	last_death_reward = {}
	death_dispatch_counts.clear()
	return {"ok": true, "room": room, "removed": removed}

## FFA loads only durable SRAM fields, then runs a room-load script which recreates the room's
## actor records. Rebuild all room-local actor state from authored placements and the current RNG;
## the random owner itself is deliberately not rewound to the saved game's earlier state.
func reset_transient_state(random_state: RefCounted) -> Dictionary:
	if random_state == null or not random_state.has_method("next_byte"):
		return _failure("native NPC roster reset requires the shared FFA random owner")
	if records.size() != actors.size() or records.size() != targets.size() or \
			(not markers.is_empty() and records.size() != markers.size()):
		return _failure("native NPC roster collections disagree before room reset")
	var random_state0: int = int(random_state.state0)
	var random_state1: int = int(random_state.state1)
	var rebuilt: Array[Dictionary] = []
	for slot in range(records.size()):
		var record: Dictionary = records[slot]
		var entry: Dictionary = record.entry
		if bool(entry.get("source_spawn", false)):
			return _failure("source room NPC records must be rebuilt through their room transaction")
		var definition: Dictionary = record.definition
		var stats: Dictionary = record.stats
		var actor_id: int = int(record.actor_id)
		var runtime := _create_runtime_slot(slot, entry, actor_id, definition, stats, random_state,
			_floor_query, _behavior_table)
		if not runtime.ok:
			random_state.state0 = random_state0
			random_state.state1 = random_state1
			return runtime
		rebuilt.append(runtime)
	if not markers.is_empty():
		for slot in range(rebuilt.size()):
			var old_record: Dictionary = records[slot]
			var entry: Dictionary = old_record.entry
			var marker: Sprite3D = markers[slot]
			var marker_error: Error = marker.load_from_definition(old_record.definition,
				_pose_direction(int(entry.direction)))
			if marker_error != OK:
				random_state.state0 = random_state0
				random_state.state1 = random_state1
				return _failure("native actor $%02x reset presentation failed: %s" %
					[int(entry.object_id), error_string(marker_error)])
	for slot in range(rebuilt.size()):
		var runtime: Dictionary = rebuilt[slot]
		var old_record: Dictionary = records[slot]
		var entry: Dictionary = old_record.entry
		actors[slot] = runtime.actor
		targets[slot] = runtime.target_record
		records[slot] = {"entry": entry, "actor_id": int(old_record.actor_id),
			"spawn": runtime.spawn, "target": runtime.target,
			"definition": old_record.definition, "stats": old_record.stats,
			"pose_direction": _pose_direction(int(entry.direction)), "pose_row": 0,
			"actor": runtime.actor}
		if not markers.is_empty():
			markers[slot].visible = true
	last_death_reward = {}
	death_dispatch_counts.clear()
	return {"ok": true, "count": rebuilt.size()}

static func _create_runtime_slot(slot: int, entry: Dictionary, actor_id: int,
		definition: Dictionary, stats: Dictionary, random_state: RefCounted, floor_query: Callable,
		behavior_table: Dictionary) -> Dictionary:
	return RuntimeFactory.create_runtime(slot, int(entry.object_id), actor_id, entry.position,
		int(entry.direction), definition, stats, random_state, floor_query, behavior_table)

static func validate_authored_floor(position: Vector3, floor_query: Callable) -> String:
	return RuntimeFactory.validate_authored_floor(position, floor_query)

func tick(source_position_query: Callable, player_source: Vector2i, player_hp: int,
		status_effects: RefCounted = null) -> Dictionary:
	if not source_position_query.is_valid():
		return _failure("native NPC roster requires the source-position query")
	var results: Array[Dictionary] = []
	var spawn_requests: Array[Dictionary] = []
	var index := 0
	while index < actors.size():
		var source_death_conversion: Dictionary = {}
		var removes_source_actor := false
		var actor: RefCounted = actors[index]
		var npc_source: Variant = source_position_query.call(actor.position)
		if not npc_source is Vector2i:
			return _failure("native actor $%02x source coordinate conversion failed" %
				int(targets[index].object_id))
		var selector_path_ready: bool = _floor_query.call(actor.position, actor.position) != null
		var result: Dictionary = actor.tick(npc_source, player_source, player_hp, selector_path_ready,
			status_effects)
		if not result.ok:
			return _failure("native actor $%02x failed: %s" % [int(targets[index].object_id), result.error])
		if result.get("phase", "") == "dead":
			var death := _death_record(index)
			var object_id: int = int(death.object_id)
			if death_dispatch_counts.has(object_id):
				return _failure("native actor $%02x dispatched death more than once" % object_id)
			var reward: Dictionary = _death_rewards.apply(death)
			if not reward.ok:
				return _failure("native actor $%02x death reward failed: %s" %
					[int(targets[index].object_id), reward.error])
			result["death"] = death
			result["death_reward"] = reward
			last_death_reward = reward
			death_dispatch_counts[object_id] = 1
			if bool(records[index].entry.get("source_spawn", false)):
				result["death"]["source_spawn"] = true
				var conversion := _resolve_source_death_conversion(index, source_position_query, reward)
				if not conversion.ok:
					return conversion
				result["death_chest_conversion"] = conversion
				source_death_conversion = conversion
				removes_source_actor = true
		var presentation_source: Variant = source_position_query.call(actor.position)
		if not presentation_source is Vector2i:
			return _failure("native actor $%02x presentation coordinate conversion failed" %
				int(targets[index].object_id))
		var presentation: Dictionary = actor.sync_presentation_source(presentation_source)
		if not presentation.ok:
			return _failure("native actor $%02x presentation state failed: %s" %
				[int(targets[index].object_id), presentation.error])
		results.append(result)
		if removes_source_actor:
			var removed := _remove_source_runtime(index, source_death_conversion)
			if not removed.ok:
				return removed
			continue
		if result.has("action") and result.action.get("projectile_spawn_request", false):
			spawn_requests.append({"position": actor.presentation_position, "direction": actor.direction,
				"owner_object_id": int(targets[index].object_id),
				"projectile_type": int(result.action.projectile_type)})
		index += 1
	return {"ok": true, "results": results, "spawn_requests": spawn_requests}

func _resolve_source_death_conversion(index: int, source_position_query: Callable,
		reward: Dictionary) -> Dictionary:
	if not bool(reward.get("drop_roll_hit", false)):
		return {"ok": true, "converted": false, "reason": "drop_roll_missed"}
	if _room_spawn_types.size() != DeathChestConversion.SPAWN_TYPE_COUNT:
		return _failure("source death chest has no retained three-type room spawn context")
	var source_position: Variant = source_position_query.call(actors[index].position)
	if not source_position is Vector2i:
		return _failure("source death chest coordinate conversion failed")
	var source_tile := CollisionAdapter.nearest_tile_8px(source_position)
	var placement := SpawnCoordinates.to_authored_xz(room, source_tile)
	if not placement.ok:
		return _failure("source death chest nearest-tile projection failed: %s" % placement.error)
	var flat_position := Vector3(placement.position_xz.x, 0.0, placement.position_xz.y)
	var floor_value: Variant = _floor_query.call(flat_position, flat_position)
	if floor_value == null or not is_finite(float(floor_value)):
		return _failure("source death chest is outside authored walk space")
	var record: Dictionary = records[index]
	return DeathChestConversion.resolve(true, int(record.actor_id), _room_spawn_types,
		int(record.definition.chest_script_index),
		Vector3(placement.position_xz.x, float(floor_value), placement.position_xz.y))

func _remove_source_runtime(index: int, conversion: Dictionary = {}) -> Dictionary:
	if _room_object_slots == null or index < 0 or index >= records.size():
		return _failure("source NPC removal has no matching room object record")
	var object_id: int = int(targets[index].object_id)
	var released: Dictionary = _room_object_slots.release_npc(object_id)
	if not released.ok:
		return released
	if index < markers.size():
		var marker: Sprite3D = markers[index]
		if marker == _primary_marker:
			marker.visible = false
		else:
			marker.queue_free()
		markers.remove_at(index)
	actors.remove_at(index)
	targets.remove_at(index)
	records.remove_at(index)
	if bool(conversion.get("converted", false)):
		var spawned := _spawn_death_chest(conversion)
		if not spawned.ok:
			return spawned
		return {"ok": true, "object_id": object_id, "runtime_slot": int(released.runtime_slot),
			"death_chest": spawned.chest}
	return {"ok": true, "object_id": object_id, "runtime_slot": int(released.runtime_slot)}

func _spawn_death_chest(conversion: Dictionary) -> Dictionary:
	return _spawn_static_death_chest(int(conversion.get("chest_actor_id", -1)),
		conversion.get("position", null), int(conversion.get("open_script_index", -1)))

## Port of scriptOpCodeChangeIntoEmptyChest's object side: nearest-tile the dynamic chest, free
## its source records, and spawn NPC $0f through the same first-free allocation path. The caller
## owns runner confirmation only after this transaction succeeds.
func replace_dynamic_death_chest(object_id: int, source_position_query: Callable) -> Dictionary:
	if not source_position_query.is_valid():
		return _failure("empty-chest replacement requires the source-position query")
	var chest_index := _death_chest_index(object_id)
	if chest_index < 0:
		return _failure("empty-chest replacement names no live death chest $%02x" % object_id)
	var chest: RefCounted = death_chests[chest_index]
	if not chest.is_dynamic():
		return _failure("empty-chest replacement requires a live dynamic death chest")
	var source_position: Variant = source_position_query.call(chest.position)
	if not source_position is Vector2i:
		return _failure("empty-chest source coordinate conversion failed")
	var source_tile := CollisionAdapter.nearest_tile_8px(source_position)
	var placement := SpawnCoordinates.to_authored_xz(room, source_tile)
	if not placement.ok:
		return _failure("empty-chest nearest-tile projection failed: %s" % placement.error)
	var flat_position := Vector3(placement.position_xz.x, 0.0, placement.position_xz.y)
	var floor_value: Variant = _floor_query.call(flat_position, flat_position)
	if floor_value == null or not is_finite(float(floor_value)):
		return _failure("empty chest is outside authored walk space")
	var removed := _remove_death_chest(chest_index)
	if not removed.ok:
		return removed
	return _spawn_static_death_chest(DeathChestConversion.EMPTY_CHEST_ACTOR_ID,
		Vector3(placement.position_xz.x, float(floor_value), placement.position_xz.y), -1)

func _spawn_static_death_chest(chest_actor_id: int, position: Variant,
		open_script_index: int) -> Dictionary:
	if _room_object_slots == null:
		return _failure("source death chest spawn has no object-slot owner")
	var resolved := _resolve_definition_and_stats(chest_actor_id,
		"source death chest actor $%02x" % chest_actor_id)
	if not resolved.ok:
		return resolved
	var allocation: Dictionary = _room_object_slots.allocate_npc()
	if not allocation.ok:
		return allocation
	var chest := DeathChest.create(int(allocation.object_id), int(allocation.runtime_slot), chest_actor_id,
		position, resolved.definition, resolved.stats, _random_state, open_script_index)
	if not chest.ok:
		_room_object_slots.release_npc(int(allocation.object_id))
		return chest
	death_chests.append(chest.chest)
	if _marker_parent != null:
		var marker := NpcBillboard.new()
		marker.name = "DeathChest_%02X" % int(chest.chest.object_id)
		_marker_parent.add_child(marker)
		var billboard_error: Error = marker.load_from_definition(chest.chest.definition,
			_pose_direction(chest.chest.direction))
		if billboard_error != OK:
			marker.queue_free()
			death_chests.pop_back()
			_room_object_slots.release_npc(int(allocation.object_id))
			return _failure("death chest $%02x presentation failed: %s" %
				[int(allocation.object_id), error_string(billboard_error)])
		chest_markers.append(marker)
	return {"ok": true, "chest": chest.chest}

func _death_chest_index(object_id: int) -> int:
	for index in range(death_chests.size()):
		if int(death_chests[index].object_id) == object_id:
			return index
	return -1

func _remove_death_chest(index: int) -> Dictionary:
	if _room_object_slots == null or index < 0 or index >= death_chests.size():
		return _failure("death chest removal has no matching source object record")
	var chest: RefCounted = death_chests[index]
	var released: Dictionary = _room_object_slots.release_npc(int(chest.object_id))
	if not released.ok:
		return released
	if index < chest_markers.size():
		chest_markers[index].queue_free()
		chest_markers.remove_at(index)
	death_chests.remove_at(index)
	return {"ok": true, "object_id": int(chest.object_id), "runtime_slot": int(released.runtime_slot)}

func target_states() -> Array[RefCounted]:
	var states: Array[RefCounted] = []
	for record in records:
		states.append(record.target)
	return states

## All source object records that can participate in checkNpcsForCollisions. Combat targets stay
## separate so a static chest cannot be damaged through the enemy-target interface.
func room_object_collision_targets() -> Array[Dictionary]:
	var collision_targets: Array[Dictionary] = []
	for target in targets:
		collision_targets.append(target.duplicate(true))
	for chest in death_chests:
		collision_targets.append(chest.collision_target())
	return collision_targets

func _death_record(index: int) -> Dictionary:
	var record: Dictionary = records[index]
	return {"object_id": int(targets[index].object_id),
		"actor_id": int(record.definition.actor_id),
		"collision_flags": int(actors[index].runtime_collision_flags),
		"experience": int(record.stats.experience), "gold": int(record.stats.gold)}

func target_index(object_id: int) -> int:
	for index in range(targets.size()):
		if int(targets[index].get("object_id", -1)) == object_id:
			return index
	return -1

func projectile_owner_state(object_id: int) -> Dictionary:
	var index := target_index(object_id)
	if index < 0 or index >= actors.size():
		return _failure("projectile owner names unknown NPC object $%02x" % object_id)
	var actor: RefCounted = actors[index]
	return {"ok": true, "active": actor.active, "position": actor.position,
		"direction": actor.direction}

func apply_player_shield_contact(object_id: int, player: RefCounted) -> Dictionary:
	var index := target_index(object_id)
	if index < 0:
		return _failure("native shield contact names unknown actor $%02x" % object_id)
	if player == null or not player.has_method("apply_shield_contact_direction"):
		return _failure("native shield contact requires the player state owner")
	var player_direction := 1 << int(player.facing)
	var player_object_direction := (int(player.runtime_direction_byte) & 0xF0) | player_direction
	var actor: RefCounted = actors[index]
	var reaction: Dictionary = actor.apply_shield_contact_reaction(player_direction,
		player_object_direction)
	if not reaction.ok:
		return reaction
	if not player.apply_shield_contact_direction(int(reaction.player_direction)):
		return _failure("native shield contact produced an invalid player direction byte")
	targets[index]["position"] = actor.position
	targets[index]["direction"] = actor.direction
	targets[index]["collision_flags"] = actor.runtime_collision_flags
	reaction["object_id"] = object_id
	return reaction

func sync(project_query: Callable, status_effects: RefCounted = null) -> void:
	if not project_query.is_valid():
		return
	for index in range(actors.size()):
		var actor: RefCounted = actors[index]
		targets[index]["position"] = actor.presentation_position
		targets[index]["direction"] = actor.direction
		targets[index]["current_hp"] = actor.target_state.current_hp
		targets[index]["pending_damage"] = actor.target_state.pending_damage
		targets[index]["collision_flags"] = actor.runtime_collision_flags
		targets[index]["active"] = actor.active
		if index >= markers.size():
			continue
		var marker: Sprite3D = markers[index]
		var projected: Variant = project_query.call(actor.presentation_position)
		marker.position = (projected if projected is Vector3 else actor.presentation_position) + \
			Vector3(0.0, 0.55, 0.0)
		var definition: Dictionary = records[index].definition
		var pose_direction: int = _pose_direction(actor.direction)
		if int(records[index].pose_direction) != pose_direction or \
			int(records[index].pose_row) != actor.presentation_pose_row:
			var pose_error: Error = marker.load_from_definition(definition,
				pose_direction, actor.presentation_pose_row)
			if pose_error != OK:
				push_error("native actor $%02x pose refresh failed: %s" %
					[int(targets[index].object_id), error_string(pose_error)])
			else:
				records[index]["pose_direction"] = pose_direction
				records[index]["pose_row"] = actor.presentation_pose_row
		if marker.has_method("present_status"):
			var status: Dictionary = {"mute": false, "sleep": false}
			if status_effects != null and status_effects.has_method("presentation_flags"):
				var status_result: Dictionary = status_effects.presentation_flags(actor.target_state)
				if status_result.ok:
					status = status_result
			marker.present_status(status)
		marker.visible = actor.active
	for chest_index in range(death_chests.size()):
		if chest_index >= chest_markers.size():
			continue
		var chest: RefCounted = death_chests[chest_index]
		var chest_marker: Sprite3D = chest_markers[chest_index]
		var chest_projected: Variant = project_query.call(chest.position)
		chest_marker.position = (chest_projected if chest_projected is Vector3 else chest.position) + \
			Vector3(0.0, 0.55, 0.0)
		chest_marker.visible = true

static func _parse_direction(value: String) -> Dictionary:
	match value:
		"east":
			return {"ok": true, "direction": NpcActionDispatcher.DIRECTION_EAST}
		"west":
			return {"ok": true, "direction": NpcActionDispatcher.DIRECTION_WEST}
		"north":
			return {"ok": true, "direction": NpcActionDispatcher.DIRECTION_NORTH}
		"south":
			return {"ok": true, "direction": NpcActionDispatcher.DIRECTION_SOUTH}
		_:
			return _failure("direction must be east, west, north, or south")

static func _pose_direction(direction: int) -> int:
	match direction:
		NpcActionDispatcher.DIRECTION_EAST:
			return 0
		NpcActionDispatcher.DIRECTION_WEST:
			return 1
		NpcActionDispatcher.DIRECTION_NORTH:
			return 2
		_:
			return 3

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
