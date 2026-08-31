class_name FfaNativeRoomSpawnPlacement
extends RefCounted

const CollisionDecoder = preload("res://godot/assets/ffa_map00_collision_decoder.gd")

## Native counterpart of bank03:$4488 checkNpcPotentialPlacement for map-$00 room scripts.
## It uses the immutable source room/metatile data held in the asset bundle; authored terrain only
## supplies the later 3D floor height for a created actor and cannot decide this source verdict.
var validation_error := ""
var _attributes := PackedInt32Array()
var _rooms: Array = []
var _definitions: Dictionary = {}
var _room := Vector2i(-1, -1)

func _init(collision_data: Dictionary, definitions: Dictionary, room: Vector2i) -> void:
	validation_error = CollisionDecoder.validate(collision_data)
	if validation_error.is_empty() and (room.x < 0 or room.x >= CollisionDecoder.ROOM_WIDTH or \
			room.y < 0 or room.y >= CollisionDecoder.ROOM_HEIGHT):
		validation_error = "room placement is outside map $00"
	if validation_error.is_empty() and definitions.is_empty():
		validation_error = "room placement requires decoded NPC definitions"
	if validation_error.is_empty():
		_attributes = collision_data.metatile_attributes
		_rooms = collision_data.rooms
		_definitions = definitions
		_room = room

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
	var d := source_tile.y + 1 # checkObjectTileCollisions:$18c0
	var e := source_tile.x
	var attributes := _attribute(d, e) & _attribute(d, e + 1)
	var mode := flags & 0x07
	match mode:
		0:
			return {"ok": true, "allowed": true, "reason": "no_collision_mode"}
		1:
			return {"ok": true, "allowed": _land(attributes, npc_type, d, e), "reason": "land"}
		2:
			return {"ok": true, "allowed": (attributes & 0x0100) != 0, "reason": "mode_2"}
		3:
			return {"ok": true, "allowed": (attributes & 0x0400) != 0, "reason": "air"}
		4:
			return {"ok": true, "allowed": (attributes & 0x0200) != 0, "reason": "mode_4"}
		5:
			return {"ok": true, "allowed": _water(attributes, d), "reason": "water"}
		_:
			return {"ok": true, "allowed": false, "reason": "blocked_collision_mode"}

func _land(attributes: int, npc_type: int, d: int, e: int) -> bool:
	var land_bits := attributes & 0x0030
	if land_bits == 0:
		return _door_path(npc_type, d, e)
	if land_bits == 0x0030:
		return true
	if (attributes & 0x0020) == 0:
		return ((d & e) & 1) != 0
	if (attributes & 0x0010) != 0:
		return true
	return (((d + 1) & e) & 1) != 0

func _water(attributes: int, d: int) -> bool:
	var water_bits := attributes & 0x00C0
	if water_bits == 0:
		return false
	if (attributes & 0x0080) == 0:
		return (d & 1) != 0
	if (attributes & 0x0040) != 0:
		return true
	return ((d + 1) & 1) != 0

## Map $00's encoding is zero, so getDoorStatus returns immediately and leaves C untouched.
## Here C is the NPC type inherited from checkNpcPotentialPlacement, not a guessed player heading.
func _door_path(npc_type: int, d: int, e: int) -> bool:
	var e1 := e + 1
	if (npc_type & 0x03) != 0:
		return _door_19bc(npc_type, d, e1)
	if (e1 & 1) != 0:
		return false
	return (_attribute(d, e1) & 0x0008) != 0

func _door_19bc(npc_type: int, d: int, e1: int) -> bool:
	if (((npc_type >> 7) ^ d) & 1) != 0:
		return false
	var e2 := e1 + 1 if (npc_type & 1) != 0 else e1 - 1
	return (_attribute(d, e2) & 0x0008) != 0

func _attribute(d: int, e: int) -> int:
	var bounded_d := clampi(d, 0, 0x0F)
	var bounded_e := clampi(e, 0, 0x13)
	var tiles: PackedByteArray = _rooms[_room.y * CollisionDecoder.ROOM_WIDTH + _room.x]
	var metatile_index := int(tiles[(bounded_d >> 1) * CollisionDecoder.ROOM_METATILE_WIDTH +
		(bounded_e >> 1)])
	return int(_attributes[metatile_index])

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
