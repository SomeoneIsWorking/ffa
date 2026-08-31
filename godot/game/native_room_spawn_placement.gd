class_name FfaNativeRoomSpawnPlacement
extends RefCounted

const CollisionDecoder = preload("res://godot/assets/ffa_map00_collision_decoder.gd")
const MapCollision = preload("res://godot/game/map00_tile_collision.gd")

## Native counterpart of bank03:$4488 checkNpcPotentialPlacement for map-$00 room scripts.
## It uses the immutable source room/metatile data held in the asset bundle; authored terrain only
## supplies the later 3D floor height for a created actor and cannot decide this source verdict.
var validation_error := ""
var _definitions: Dictionary = {}
var _room := Vector2i(-1, -1)
var _map_collision: RefCounted

func _init(collision_data: Dictionary, definitions: Dictionary, room: Vector2i) -> void:
	validation_error = CollisionDecoder.validate(collision_data)
	if validation_error.is_empty() and (room.x < 0 or room.x >= CollisionDecoder.ROOM_WIDTH or \
			room.y < 0 or room.y >= CollisionDecoder.ROOM_HEIGHT):
		validation_error = "room placement is outside map $00"
	if validation_error.is_empty() and definitions.is_empty():
		validation_error = "room placement requires decoded NPC definitions"
	if validation_error.is_empty():
		_definitions = definitions
		_room = room
		_map_collision = MapCollision.new(collision_data, room)
		if not _map_collision.validation_error.is_empty():
			validation_error = _map_collision.validation_error

func allow(npc_type: int, source_tile: Vector2i, player_tile: Vector2i) -> Dictionary:
	if not validation_error.is_empty():
		return _failure(validation_error)
	if not _definitions.has(npc_type):
		return _failure("room placement type $%02x has no decoded definition" % npc_type)
	if source_tile.x < 0 or source_tile.x > 0xFF or source_tile.y < 0 or source_tile.y > 0xFF or \
			player_tile.x < 0 or player_tile.x > 0xFF or player_tile.y < 0 or player_tile.y > 0xFF:
		return _failure("room placement tiles must be source bytes")
	var definition: Dictionary = _definitions[npc_type]
	if not definition.get("ok", false):
		return _failure("room placement type $%02x has an invalid definition" % npc_type)
	var collision_flags := int(definition.collision_byte)
	var terrain := _check_object_tile_collision(collision_flags, npc_type, source_tile)
	if not terrain.ok:
		return terrain
	if not terrain.allowed:
		return {"ok": true, "allowed": false, "reason": terrain.reason}
	var far_y: bool = abs(source_tile.y - player_tile.y) >= 4
	var far_x: bool = abs(source_tile.x - player_tile.x) >= 4
	return {"ok": true, "allowed": far_y or far_x,
		"reason": "player_proximity" if not (far_y or far_x) else "source_collision"}

func _check_object_tile_collision(flags: int, npc_type: int, source_tile: Vector2i) -> Dictionary:
	return _map_collision.object_allows(flags, npc_type, source_tile)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
