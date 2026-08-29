class_name FfaAuthoredEventTriggers
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## Resolves hand-authored source-space trigger records into semantic event IDs.
##
## This owner deliberately knows only room/cell placement and one-shot consumption. It does not
## decode ROM scripts, mutate progression, or decide how an event executes. Source positions use
## the same 1/16 lattice as player movement; the room dimensions are the authored FFA cell grid,
## not a second world scale.
const ROOM_WIDTH: int = 10
const ROOM_HEIGHT: int = 8

var validation_error: String = ""
var _records: Array[Dictionary] = []
var _consumed: Dictionary = {}

static func create(records: Array) -> Dictionary:
	var resolver := new()
	var error := resolver._load_records(records)
	if not error.is_empty():
		return {"ok": false, "error": error}
	return {"ok": true, "triggers": resolver}

func resolve_position(source_position: Variant, trigger_kind: String = "position") -> Dictionary:
	if not source_position is Vector3 or not source_position.is_finite():
		return _failure("event trigger position must be a finite Vector3")
	if source_position.x < 0.0 or source_position.z < 0.0 or \
			not VoxelScale.is_aligned(source_position.x) or not VoxelScale.is_aligned(source_position.z):
		return _failure("event trigger position must be non-negative and aligned to the shared 1/16 lattice")
	var room := Vector2i(floori(source_position.x / float(ROOM_WIDTH)),
		floori(source_position.z / float(ROOM_HEIGHT)))
	var cell := Vector2i(floori(source_position.x) % ROOM_WIDTH,
		floori(source_position.z) % ROOM_HEIGHT)
	for index in range(_records.size()):
		var record: Dictionary = _records[index]
		if record.room != room or record.cell != cell or record.kind != trigger_kind:
			continue
		var key := StringName(record.event_id)
		if bool(record.once) and _consumed.has(key):
			continue
		if bool(record.once):
			_consumed[key] = true
		return {"ok": true, "triggered": true, "event_id": key, "record_index": index,
			"room": room, "cell": cell, "kind": trigger_kind}
	return {"ok": true, "triggered": false, "room": room, "cell": cell, "kind": trigger_kind}

func reset_consumed() -> void:
	_consumed.clear()

func _load_records(records: Array) -> String:
	if records.is_empty():
		return "authored event trigger records cannot be empty"
	var seen: Dictionary = {}
	for raw_record in records:
		if not raw_record is Dictionary:
			return "authored event trigger records must be dictionaries"
		var record: Dictionary = raw_record
		var event_id := String(record.get("event_id", ""))
		var kind := String(record.get("kind", "position"))
		var room: Variant = record.get("room", null)
		var cell: Variant = record.get("cell", null)
		if event_id.is_empty() or kind.is_empty() or not room is Vector2i or not cell is Vector2i:
			return "authored event trigger requires event_id, kind, room, and cell"
		if cell.x < 0 or cell.x >= ROOM_WIDTH or cell.y < 0 or cell.y >= ROOM_HEIGHT:
			return "authored event trigger cell is outside the 10x8 room grid"
		var key := "%s|%s|%d|%d" % [event_id, kind, room.x, room.y]
		key += "|%d|%d" % [cell.x, cell.y]
		if seen.has(key):
			return "duplicate authored event trigger %s" % key
		seen[key] = true
		_records.append({"event_id": event_id, "kind": kind, "room": room, "cell": cell,
			"once": bool(record.get("once", true))})
	return ""

func _failure(message: String) -> Dictionary:
	validation_error = message
	return {"ok": false, "error": message}
