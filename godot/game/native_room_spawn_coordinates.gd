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

## Projects an already-runtime source X/Y pixel pair back into the authored coordinate system.
## Unlike to_authored_xz, this path must not apply createObject's spawn-only offset: it is used by
## playerCollisionHandling after it has snapped/displaced a live object position.
static func runtime_pixels_to_authored_xz(room: Variant, source_pixels: Variant) -> Dictionary:
	if not room is Vector2i or room.x < 0 or room.y < 0:
		return _failure("runtime source coordinates require a non-negative room")
	if not source_pixels is Vector2i or source_pixels.x < 0 or source_pixels.x >= \
			SOURCE_TILES_PER_ROOM.x * SOURCE_PIXELS_PER_TILE or source_pixels.y < 0 or \
			source_pixels.y >= SOURCE_TILES_PER_ROOM.y * SOURCE_PIXELS_PER_TILE:
		return _failure("runtime source pixels are outside the active 20x16-tile room")
	var scale := 1.0 / float(SOURCE_PIXELS_PER_AUTHORED_CELL)
	return {"ok": true, "room": room, "source_pixels": source_pixels,
		"position_xz": Vector2(float(room.x * AUTHORED_CELLS_PER_ROOM.x) + float(source_pixels.x) * scale,
			float(room.y * AUTHORED_CELLS_PER_ROOM.y) + float(source_pixels.y) * scale)}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
