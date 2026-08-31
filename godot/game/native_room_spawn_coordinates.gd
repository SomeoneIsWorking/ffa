class_name FfaNativeRoomSpawnCoordinates
extends RefCounted

## Converts FFA's raw DE NPC spawn tiles into the authored map coordinate system.
##
## FFA rooms are 20 by 16 8-pixel tiles (160 by 128 pixels). The authored world represents the
## same room as 10 by 8 cells and its topology maps each cell back to 16 source pixels. `createObject`
## at bank00:$0aae adds one X tile and two Y tiles before it stores the object runtime position;
## keeping that projection here prevents spawn and death-chest paths from inventing different origins.

const SOURCE_TILES_PER_ROOM := Vector2i(20, 16)
const AUTHORED_CELLS_PER_ROOM := Vector2i(10, 8)
const SOURCE_PIXELS_PER_TILE := 8
const SOURCE_PIXELS_PER_AUTHORED_CELL := 16
const CREATE_OBJECT_RUNTIME_TILE_OFFSET := Vector2i(1, 2)
const MAXIMUM_RAW_SPAWN_TILE := SOURCE_TILES_PER_ROOM - CREATE_OBJECT_RUNTIME_TILE_OFFSET - Vector2i.ONE

static func to_authored_xz(room: Variant, source_tile: Variant) -> Dictionary:
	if not room is Vector2i or room.x < 0 or room.y < 0:
		return _failure("room spawn coordinates require a non-negative room")
	if not source_tile is Vector2i or source_tile.x < 0 or source_tile.x > MAXIMUM_RAW_SPAWN_TILE.x or \
			source_tile.y < 0 or source_tile.y > MAXIMUM_RAW_SPAWN_TILE.y:
		return _failure("raw source spawn tile cannot survive createObject's +1/+2 runtime offset")
	var scale := float(SOURCE_PIXELS_PER_TILE) / float(SOURCE_PIXELS_PER_AUTHORED_CELL)
	var runtime_tile: Vector2i = source_tile + CREATE_OBJECT_RUNTIME_TILE_OFFSET
	return {"ok": true, "room": room, "source_tile": source_tile,
		"runtime_tile": runtime_tile,
		"position_xz": Vector2(float(room.x * AUTHORED_CELLS_PER_ROOM.x) + float(runtime_tile.x) * scale,
			float(room.y * AUTHORED_CELLS_PER_ROOM.y) + float(runtime_tile.y) * scale)}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
