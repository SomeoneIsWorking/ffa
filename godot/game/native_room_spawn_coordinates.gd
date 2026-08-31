class_name FfaNativeRoomSpawnCoordinates
extends RefCounted

## Converts FFA's room-local 8-pixel NPC spawn tiles into the authored map coordinate system.
##
## FFA rooms are 20 by 16 8-pixel tiles (160 by 128 pixels). The authored world represents the
## same room as 10 by 8 cells and its topology maps each cell back to 16 source pixels. Keeping
## this inverse projection separate prevents a room-spawn owner from guessing a second scale.

const SOURCE_TILES_PER_ROOM := Vector2i(20, 16)
const AUTHORED_CELLS_PER_ROOM := Vector2i(10, 8)
const SOURCE_PIXELS_PER_TILE := 8
const SOURCE_PIXELS_PER_AUTHORED_CELL := 16

static func to_authored_xz(room: Variant, source_tile: Variant) -> Dictionary:
	if not room is Vector2i or room.x < 0 or room.y < 0:
		return _failure("room spawn coordinates require a non-negative room")
	if not source_tile is Vector2i or source_tile.x < 0 or source_tile.x >= SOURCE_TILES_PER_ROOM.x or \
			source_tile.y < 0 or source_tile.y >= SOURCE_TILES_PER_ROOM.y:
		return _failure("source spawn tile is outside the 20x16 room")
	var scale := float(SOURCE_PIXELS_PER_TILE) / float(SOURCE_PIXELS_PER_AUTHORED_CELL)
	return {"ok": true, "room": room, "source_tile": source_tile,
		"position_xz": Vector2(float(room.x * AUTHORED_CELLS_PER_ROOM.x) + float(source_tile.x) * scale,
			float(room.y * AUTHORED_CELLS_PER_ROOM.y) + float(source_tile.y) * scale)}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
