class_name FfaMap00TileCollision
extends RefCounted

const CollisionDecoder = preload("res://godot/assets/ffa_map00_collision_decoder.gd")

## Source-faithful map-$00 metatile collision lookup.  This retains decoded words only; callers
## decide how a source verdict maps onto the authored native world.
var validation_error := ""
var _attributes := PackedInt32Array()
var _rooms: Array = []
var _room := Vector2i(-1, -1)

func _init(collision_data: Dictionary, room: Vector2i) -> void:
	validation_error = CollisionDecoder.validate(collision_data)
	if validation_error.is_empty() and (room.x < 0 or room.x >= CollisionDecoder.ROOM_WIDTH or \
			room.y < 0 or room.y >= CollisionDecoder.ROOM_HEIGHT):
		validation_error = "map-$00 collision room is outside the decoded map"
	if validation_error.is_empty():
		_attributes = collision_data.metatile_attributes
		_rooms = collision_data.rooms
		_room = room

## `checkObjectTileCollisions`: its two horizontal half-tile samples must both permit entry.
func object_allows(collision_flags: int, collision_context: int, source_tile: Vector2i) -> Dictionary:
	var invalid := _validate(collision_flags, collision_context, source_tile)
	if not invalid.is_empty():
		return _failure(invalid)
	var d := source_tile.y + 1
	var e := source_tile.x
	var attributes := attribute_at(d, e) & attribute_at(d, e + 1)
	return _check_tile_collision(collision_flags, collision_context, attributes, d, e)

## `checkProjectileTileCollisions`: $4x classes fetch one attribute before applying the ordinary
## low-three-bit collision mode; other nonzero modes do the same after their no-collision fast path.
func projectile_allows(collision_flags: int, source_tile: Vector2i) -> Dictionary:
	var invalid := _validate(collision_flags, collision_flags, source_tile)
	if not invalid.is_empty():
		return _failure(invalid)
	var mode := collision_flags & 0x07
	var projectile_class := collision_flags & 0xf0
	if projectile_class != 0x40 and mode == 0:
		return {"ok": true, "allowed": true, "reason": "no_collision_mode", "source_tile": source_tile}
	var attributes := attribute_at(source_tile.y, source_tile.x)
	var result := _check_tile_collision(collision_flags, collision_flags, attributes, source_tile.y, source_tile.x)
	result["source_tile"] = source_tile
	result["attributes"] = attributes
	result["projectile_class"] = projectile_class
	return result

## `getRoomMetaTileAttributes` clamps source half-tile bytes before selecting a 10x8 metatile.
func attribute_at(d: int, e: int) -> int:
	if not validation_error.is_empty():
		return 0
	var bounded_d := clampi(d, 0, 0x0f)
	var bounded_e := clampi(e, 0, 0x13)
	var tiles: PackedByteArray = _rooms[_room.y * CollisionDecoder.ROOM_WIDTH + _room.x]
	var metatile_index := int(tiles[(bounded_d >> 1) * CollisionDecoder.ROOM_METATILE_WIDTH +
		(bounded_e >> 1)])
	return int(_attributes[metatile_index])

func _check_tile_collision(flags: int, context: int, attributes: int, d: int, e: int) -> Dictionary:
	match flags & 0x07:
		0:
			return {"ok": true, "allowed": true, "reason": "no_collision_mode"}
		1:
			return {"ok": true, "allowed": _land(attributes, context, d, e), "reason": "land"}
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

func _land(attributes: int, context: int, d: int, e: int) -> bool:
	var land_bits := attributes & 0x0030
	if land_bits == 0:
		return _door_path(context, d, e)
	if land_bits == 0x0030:
		return true
	if (attributes & 0x0020) == 0:
		return ((d & e) & 1) != 0
	if (attributes & 0x0010) != 0:
		return true
	return (((d + 1) & e) & 1) != 0

func _water(attributes: int, d: int) -> bool:
	var water_bits := attributes & 0x00c0
	if water_bits == 0:
		return false
	if (attributes & 0x0080) == 0:
		return (d & 1) != 0
	if (attributes & 0x0040) != 0:
		return true
	return ((d + 1) & 1) != 0

## Map $00's encoding is zero, so getDoorStatus returns immediately and leaves C untouched.
func _door_path(context: int, d: int, e: int) -> bool:
	var e1 := e + 1
	if (context & 0x03) != 0:
		if (((context >> 7) ^ d) & 1) != 0:
			return false
		var e2 := e1 + 1 if (context & 1) != 0 else e1 - 1
		return (attribute_at(d, e2) & 0x0008) != 0
	if (e1 & 1) != 0:
		return false
	return (attribute_at(d, e1) & 0x0008) != 0

func _validate(collision_flags: int, collision_context: int, source_tile: Vector2i) -> String:
	if not validation_error.is_empty():
		return validation_error
	if collision_flags < 0 or collision_flags > 0xff or collision_context < 0 or collision_context > 0xff:
		return "map-$00 collision flags and context must be unsigned bytes"
	if source_tile.x < -2 or source_tile.x > 0xff or source_tile.y < -2 or source_tile.y > 0xff:
		return "map-$00 collision tiles must come from source bytes"
	return ""

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
