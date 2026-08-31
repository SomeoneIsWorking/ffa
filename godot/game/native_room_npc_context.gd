class_name FfaNativeRoomNpcContext
extends RefCounted

## Activates the map-$00 room-local NPC type row selected by its source script flags.
##
## This owner resolves the cached room-entry script candidate against durable native flags, then
## delegates the exact three-roll transaction to FfaNativeRoomNpcSpawns. Actor construction,
## count/location rolls, and lifetime binding remain separate room-runtime responsibilities.

const MapScripts = preload("res://godot/assets/ffa_map00_room_script_decoder.gd")
const FlagConditions = preload("res://godot/game/script_flag_conditions.gd")
const RoomSpawns = preload("res://godot/game/native_room_npc_spawns.gd")

var active_room := Vector2i(-1, -1)
var validation_error := ""
var _rooms: Array = []
var _progression: RefCounted
var _spawns: RefCounted

func _init(map00_room_scripts: Dictionary, npc_spawn_table: Dictionary, progression: RefCounted,
		random_state: RefCounted) -> void:
	validation_error = MapScripts.validate(map00_room_scripts)
	if validation_error.is_empty():
		_rooms = map00_room_scripts.rooms
	if progression == null or not progression.has_method("get_script_flag"):
		validation_error = "room NPC context requires the progression flag owner"
	else:
		_progression = progression
	_spawns = RoomSpawns.new(npc_spawn_table, random_state)
	if validation_error.is_empty() and not _spawns.validation_error.is_empty():
		validation_error = _spawns.validation_error

func activate(room: Vector2i) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if room.x < 0 or room.x >= MapScripts.MAP_ROOM_WIDTH or room.y < 0 or room.y >= MapScripts.MAP_ROOM_HEIGHT:
		return _failure("map $00 room %d,%d is outside the 16x16 source table" % [room.x, room.y])
	var record: Dictionary = _rooms[room.y * MapScripts.MAP_ROOM_WIDTH + room.x]
	var matches: Array[Dictionary] = []
	for raw_candidate in record.npc_type_candidates:
		var candidate: Dictionary = raw_candidate
		var result := FlagConditions.matches(_progression, candidate.conditions)
		if not result.ok:
			return result
		if result.matched:
			matches.append(candidate)
	if matches.size() > 1:
		return _failure("map $00 room %d,%d has multiple matching NPC setup candidates" % [room.x, room.y])
	active_room = room
	if matches.is_empty():
		_spawns.clear()
		return {"ok": true, "room": active_room, "active": false, "script_index": record.script_index}
	var candidate: Dictionary = matches[0]
	var activation: Dictionary = _spawns.activate(int(candidate.table_index))
	if not activation.ok:
		return activation
	activation["room"] = active_room
	activation["active"] = true
	activation["script_index"] = record.script_index
	activation["conditions"] = candidate.conditions.duplicate()
	activation["spawn_columns"] = candidate.spawn_columns.duplicate()
	activation["candidate_source"] = candidate.source.duplicate(true)
	return activation

func current_types() -> Dictionary:
	var selected: Dictionary = _spawns.current_types()
	if not selected.ok:
		return selected
	selected["room"] = active_room
	return selected

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
