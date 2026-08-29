class_name FfaNativeNpcRoster
extends RefCounted

const NpcBillboard = preload("res://godot/app/npc_billboard.gd")
const NpcSpawnState = preload("res://godot/game/npc_spawn_state.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const NativeNpcActor = preload("res://godot/game/native_npc_actor.gd")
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
var _floor_query: Callable

static func load_from_file(path: String = "res://data/diorama/native-actors.txt") -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("native actor source is missing: %s" % path)
	return parse_text(FileAccess.get_file_as_string(path), path)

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
		behavior_table: Dictionary, random_state: RefCounted, floor_query: Callable,
		marker_parent: Node3D, primary_marker: Sprite3D) -> Dictionary:
	if entries.is_empty():
		return _failure("native NPC roster needs at least one authored actor")
	if definitions.is_empty() or stats_by_index.is_empty() or behavior_table.is_empty():
		return _failure("native NPC roster needs decoded NPC definitions, stats, and behavior rows")
	if random_state == null or not random_state.has_method("next_byte"):
		return _failure("native NPC roster requires the shared FFA random owner")
	if not floor_query.is_valid():
		return _failure("native NPC roster requires the authored floor query")
	if marker_parent == null or primary_marker == null:
		return _failure("native NPC roster requires its marker parent and primary marker")

	var roster := new()
	roster._floor_query = floor_query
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
		var position: Vector3 = entry.position
		var floor_level: Variant = floor_query.call(position, position)
		if floor_level == null:
			return _failure("native actor $%02x is outside authored walk space" % int(entry.object_id))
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
		var target_record := {
			"object_id": int(entry.object_id),
			"collision_flags": spawned.collision_flags,
			"position": position,
			"current_hp": target.state.current_hp,
			"pending_damage": target.state.pending_damage,
			"physical_defense": int(stats.physical_defense),
			"weakness_mask": int(stats.weakness_mask),
			"immunity_mask": int(stats.immunity_mask),
			"touch_damage_elements": int(stats.touch_damage_elements),
			"touch_damage": int(stats.touch_damage),
			"touch_status_effect": int(stats.touch_status_effect),
			"projectile_type": int(stats.projectile_type),
			"active": true,
		}
		roster.actors.append(actor_result.actor)
		roster.targets.append(target_record)
		roster.markers.append(marker)
		roster.records.append({"entry": entry, "spawn": spawned, "target": target.state,
			"definition": definition,
			"pose_direction": _pose_direction(int(entry.direction)), "pose_row": 0,
			"actor": actor_result.actor, "marker": marker})
	return {"ok": true, "roster": roster}

func tick(source_position_query: Callable, player_source: Vector2i, player_hp: int) -> Dictionary:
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
		var result: Dictionary = actor.tick(npc_source, player_source, player_hp, selector_path_ready)
		if not result.ok:
			return _failure("native actor $%02x failed: %s" % [int(targets[index].object_id), result.error])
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

func sync(project_query: Callable) -> void:
	if not project_query.is_valid():
		return
	for index in range(actors.size()):
		var actor: RefCounted = actors[index]
		targets[index]["position"] = actor.presentation_position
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
