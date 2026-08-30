class_name FfaNativeNpcRoster
extends RefCounted

const NpcBillboard = preload("res://godot/app/npc_billboard.gd")
const NpcSpawnState = preload("res://godot/game/npc_spawn_state.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const NativeNpcActor = preload("res://godot/game/native_npc_actor.gd")
const NpcDeathRewards = preload("res://godot/game/npc_death_rewards.gd")
const NpcActionDispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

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
var last_death_reward: Dictionary = {}
var death_dispatch_counts: Dictionary = {}
var _floor_query: Callable
var _behavior_table: Dictionary = {}
var _death_rewards: RefCounted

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
	if marker_parent == null or primary_marker == null:
		return _failure("native NPC roster requires its marker parent and primary marker")

	var roster := new()
	roster._floor_query = floor_query
	roster._behavior_table = behavior_table
	roster._death_rewards = NpcDeathRewards.new(progression, random_state)
	for slot in range(entries.size()):
		var entry: Dictionary = entries[slot]
		var actor_id: int = int(ACTOR_IDS[entry.kind])
		if not definitions.has(actor_id):
			return _failure("native actor kind %s has no decoded NPC definition" % entry.kind)
		var definition: Dictionary = definitions[actor_id]
		if not definition.get("ok", false):
			return _failure("native actor kind %s has an invalid NPC definition" % entry.kind)
		var stat_index: int = int(definition.stat_table_index)
		if not stats_by_index.has(stat_index):
			return _failure("native actor kind %s has no decoded stat row $%02x" % [entry.kind, stat_index])
		var stats: Dictionary = stats_by_index[stat_index]
		if not stats.get("ok", false):
			return _failure("native actor kind %s has an invalid stat row" % entry.kind)
		var runtime := _create_runtime_slot(slot, entry, actor_id, definition, stats, random_state,
			floor_query, behavior_table)
		if not runtime.ok:
			return runtime
		var marker: Sprite3D = primary_marker if slot == 0 else NpcBillboard.new()
		if slot > 0:
			marker.name = "Npc_%02X" % int(entry.object_id)
			marker_parent.add_child(marker)
		var billboard_error: Error = marker.load_from_definition(definition,
			_pose_direction(int(entry.direction)))
		if billboard_error != OK:
			return _failure("native actor $%02x presentation failed: %s" % [int(entry.object_id),
				error_string(billboard_error)])
		marker.visible = true
		roster.actors.append(runtime.actor)
		roster.targets.append(runtime.target_record)
		roster.markers.append(marker)
		roster.records.append({"entry": entry, "spawn": runtime.spawn, "target": runtime.target,
			"definition": definition, "stats": stats,
			"pose_direction": _pose_direction(int(entry.direction)), "pose_row": 0,
			"actor": runtime.actor, "marker": marker})
	return {"ok": true, "roster": roster}

## FFA loads only durable SRAM fields, then runs a room-load script which recreates the room's
## actor records. Rebuild all room-local actor state from authored placements and the current RNG;
## the random owner itself is deliberately not rewound to the saved game's earlier state.
func reset_transient_state(random_state: RefCounted) -> Dictionary:
	if random_state == null or not random_state.has_method("next_byte"):
		return _failure("native NPC roster reset requires the shared FFA random owner")
	if records.size() != actors.size() or records.size() != targets.size() or \
			records.size() != markers.size():
		return _failure("native NPC roster collections disagree before room reset")
	var random_state0: int = int(random_state.state0)
	var random_state1: int = int(random_state.state1)
	var rebuilt: Array[Dictionary] = []
	for slot in range(records.size()):
		var record: Dictionary = records[slot]
		var entry: Dictionary = record.entry
		var definition: Dictionary = record.definition
		var stats: Dictionary = record.stats
		var actor_id: int = int(ACTOR_IDS[entry.kind])
		var runtime := _create_runtime_slot(slot, entry, actor_id, definition, stats, random_state,
			_floor_query, _behavior_table)
		if not runtime.ok:
			random_state.state0 = random_state0
			random_state.state1 = random_state1
			return runtime
		rebuilt.append(runtime)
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
		var marker: Sprite3D = markers[slot]
		actors[slot] = runtime.actor
		targets[slot] = runtime.target_record
		records[slot] = {"entry": entry, "spawn": runtime.spawn, "target": runtime.target,
			"definition": old_record.definition, "stats": old_record.stats,
			"pose_direction": _pose_direction(int(entry.direction)), "pose_row": 0,
			"actor": runtime.actor, "marker": marker}
		marker.visible = true
	last_death_reward = {}
	death_dispatch_counts.clear()
	return {"ok": true, "count": rebuilt.size()}

static func _create_runtime_slot(slot: int, entry: Dictionary, actor_id: int,
		definition: Dictionary, stats: Dictionary, random_state: RefCounted, floor_query: Callable,
		behavior_table: Dictionary) -> Dictionary:
	var position: Vector3 = entry.position
	var floor_error := validate_authored_floor(position, floor_query)
	if not floor_error.is_empty():
		return _failure("native actor $%02x %s" % [int(entry.object_id), floor_error])
	var spawn := NpcSpawnState.create(actor_id, definition.record_bytes, stats.record_bytes,
		random_state)
	if not spawn.ok:
		return _failure("native actor $%02x spawn failed: %s" % [int(entry.object_id), spawn.error])
	var spawned: RefCounted = spawn.state
	var target := TargetState.from_native_values(slot, int(entry.object_id), spawned.current_hp,
		spawned.behavior_delay, spawned.movement_speed, 0,
		int(stats.source.cpu_address), int(definition.source.cpu_address), stats.record_bytes)
	if not target.ok:
		return _failure("native actor $%02x target state failed: %s" %
			[int(entry.object_id), target.error])
	var actor_result := NativeNpcActor.create(target.state, position, int(entry.direction),
		floor_query, random_state, int(stats.projectile_type), definition.behavior_bytes, behavior_table,
		int(spawned.collision_flags), definition.unknown_bytes)
	if not actor_result.ok:
		return _failure("native actor $%02x failed: %s" % [int(entry.object_id), actor_result.error])
	return {"ok": true, "spawn": spawned, "target": target.state, "actor": actor_result.actor,
		"target_record": {
			"object_id": int(entry.object_id),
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

func tick(source_position_query: Callable, player_source: Vector2i, player_hp: int,
		status_effects: RefCounted = null) -> Dictionary:
	if not source_position_query.is_valid():
		return _failure("native NPC roster requires the source-position query")
	var results: Array[Dictionary] = []
	var spawn_requests: Array[Dictionary] = []
	for index in range(actors.size()):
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
		var presentation_source: Variant = source_position_query.call(actor.position)
		if not presentation_source is Vector2i:
			return _failure("native actor $%02x presentation coordinate conversion failed" %
				int(targets[index].object_id))
		var presentation: Dictionary = actor.sync_presentation_source(presentation_source)
		if not presentation.ok:
			return _failure("native actor $%02x presentation state failed: %s" %
				[int(targets[index].object_id), presentation.error])
		results.append(result)
		if result.has("action") and result.action.get("projectile_spawn_request", false):
			spawn_requests.append({"position": actor.presentation_position, "direction": actor.direction,
				"owner_object_id": int(targets[index].object_id),
				"projectile_type": int(result.action.projectile_type)})
	return {"ok": true, "results": results, "spawn_requests": spawn_requests}

func target_states() -> Array[RefCounted]:
	var states: Array[RefCounted] = []
	for record in records:
		states.append(record.target)
	return states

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

func sync(project_query: Callable) -> void:
	if not project_query.is_valid():
		return
	for index in range(actors.size()):
		var actor: RefCounted = actors[index]
		targets[index]["position"] = actor.presentation_position
		targets[index]["direction"] = actor.direction
		targets[index]["current_hp"] = actor.target_state.current_hp
		targets[index]["pending_damage"] = actor.target_state.pending_damage
		targets[index]["active"] = actor.active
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
		marker.visible = actor.active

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
