class_name FfaNativeRoomNpcRoster
extends RefCounted

const RuntimeFactory = preload("res://godot/game/native_npc_runtime_factory.gd")
const SpawnTransaction = preload("res://godot/game/native_room_spawn_transaction.gd")
const TargetState = preload("res://godot/game/target_state.gd")

## Owns the lifetime of NPCs created by one activated source room.  It has no presentation nodes:
## the app-level presentation owner attaches those only after this source transaction has committed.
## The injected placement query must preserve bank03's source collision decision; an authored-floor
## check is deliberately not accepted as a substitute for that pre-spawn rule.

var room: Vector2i
var actors: Array[RefCounted] = []
var targets: Array[Dictionary] = []
var records: Array[Dictionary] = []
var _definitions: Dictionary = {}
var _stats_by_index: Dictionary = {}
var _behavior_table: Dictionary = {}
var _random_state: RefCounted
var _floor_query: Callable

static func create(activation: Dictionary, npc_spawn_table: Dictionary, player_tile: Vector2i,
		placement_query: Callable, definitions: Dictionary, stats_by_index: Dictionary,
		behavior_table: Dictionary, random_state: RefCounted, floor_query: Callable) -> Dictionary:
	if definitions.is_empty() or stats_by_index.is_empty() or behavior_table.is_empty():
		return _failure("room NPC roster requires decoded definitions, stats, and behavior rows")
	if random_state == null or not random_state.has_method("next_byte"):
		return _failure("room NPC roster requires the shared FFA random owner")
	if not floor_query.is_valid():
		return _failure("room NPC roster requires the authored floor query")
	if not placement_query.is_valid():
		return _failure("room NPC roster requires the source placement query")
	var active_room: Variant = activation.get("room", null)
	if not active_room is Vector2i:
		return _failure("room NPC roster activation has no room")
	var roster := new()
	roster.room = active_room
	roster._definitions = definitions
	roster._stats_by_index = stats_by_index
	roster._behavior_table = behavior_table
	roster._random_state = random_state
	roster._floor_query = floor_query
	var transaction := SpawnTransaction.new(npc_spawn_table, random_state)
	var spawned := transaction.execute(activation, player_tile, placement_query,
		Callable(roster, "_create_source_actor"))
	if not spawned.ok:
		return _failure("room NPC spawn transaction failed: %s" % spawned.error)
	return {"ok": true, "roster": roster, "requests": spawned.requests}

func clear() -> Dictionary:
	var removed := actors.size()
	actors.clear()
	targets.clear()
	records.clear()
	return {"ok": true, "room": room, "removed": removed}

func target_states() -> Array[RefCounted]:
	var states: Array[RefCounted] = []
	for record in records:
		states.append(record.target)
	return states

func _create_source_actor(request: Dictionary) -> Dictionary:
	var slot := actors.size()
	if slot >= TargetState.NPC_RUNTIME_RECORD_COUNT:
		return _failure("room NPC spawn exceeds the eight source runtime slots")
	var npc_type := int(request.get("npc_type", -1))
	if not _definitions.has(npc_type):
		return _failure("room NPC type $%02x has no decoded definition" % npc_type)
	var definition: Dictionary = _definitions[npc_type]
	if not definition.get("ok", false):
		return _failure("room NPC type $%02x has an invalid definition" % npc_type)
	var stat_index := int(definition.stat_table_index)
	if not _stats_by_index.has(stat_index):
		return _failure("room NPC type $%02x has no decoded stat row $%02x" % [npc_type, stat_index])
	var stats: Dictionary = _stats_by_index[stat_index]
	if not stats.get("ok", false):
		return _failure("room NPC type $%02x has an invalid stat row" % npc_type)
	var position_xz: Variant = request.get("position_xz", null)
	if not position_xz is Vector2:
		return _failure("room NPC type $%02x has no authored X/Z position" % npc_type)
	var flat_position := Vector3(position_xz.x, 0.0, position_xz.y)
	var floor_value: Variant = _floor_query.call(flat_position, flat_position)
	if floor_value == null or not is_finite(float(floor_value)):
		return _failure("room NPC type $%02x is outside authored walk space" % npc_type)
	var runtime := RuntimeFactory.create_source_runtime(slot, npc_type,
		Vector3(position_xz.x, float(floor_value), position_xz.y), definition, stats, _random_state,
		_floor_query, _behavior_table)
	if not runtime.ok:
		return runtime
	actors.append(runtime.actor)
	targets.append(runtime.target_record)
	records.append({"request": request.duplicate(true), "spawn": runtime.spawn,
		"target": runtime.target, "definition": definition, "stats": stats, "actor": runtime.actor})
	return {"ok": true, "object_id": int(runtime.target_record.object_id)}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
