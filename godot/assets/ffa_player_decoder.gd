class_name FfaPlayerDecoder
extends RefCounted

## Production decoder for FFA's player presentation data.
##
## The constants and table walk mirror the existing native player presentation seam:
## bank 08:$5a40 (file offset $21a40) stores 16-byte Game Boy 2bpp tiles, while bank 01:$4752
## and bank 01:$475e select the metasprite and tile order. The caller is expected to pass bytes
## accepted by FfaRomSource.validate_base_rom; this class still bounds-checks every read.

const TILE_BYTES := 16
const TILE_WIDTH := 8
const TILE_HEIGHT := 8
const PLAYER_GRAPHICS_OFFSET := 0x21A40
const PLAYER_TILE_COUNT := 0xCC
const METASPRITE_TABLE_OFFSET := 0x4752
const TILE_ORDER_TABLE_OFFSET := 0x475E

static func decode_tile(rom: PackedByteArray, source_tile: int) -> Dictionary:
	if source_tile < 0 or source_tile >= PLAYER_TILE_COUNT:
		return _failure("player tile $%02x is outside $00..$%02x" % [source_tile, PLAYER_TILE_COUNT - 1])
	var source := PLAYER_GRAPHICS_OFFSET + source_tile * TILE_BYTES
	if source + TILE_BYTES > rom.size():
		return _failure("ROM has %d bytes; player tile $%02x needs bytes $%x..$%x" %
			[rom.size(), source_tile, source, source + TILE_BYTES - 1])

	var pixels := PackedByteArray()
	pixels.resize(TILE_WIDTH * TILE_HEIGHT)
	for row in TILE_HEIGHT:
		var low := rom[source + row * 2]
		var high := rom[source + row * 2 + 1]
		for column in TILE_WIDTH:
			var bit := 7 - column
			pixels[row * TILE_WIDTH + column] = ((high >> bit) & 1) * 2 + ((low >> bit) & 1)
	return {"ok": true, "pixels": pixels, "source_tile": source_tile, "rom_offset": source}

static func decode_pose(rom: PackedByteArray, direction: int, walking: bool) -> Dictionary:
	if direction < 0 or direction > 3:
		return _failure("player direction %d is outside 0..3" % direction)
	var animation := direction * 4 + (0x10 if walking else 0)
	var order := TILE_ORDER_TABLE_OFFSET + ((animation & 3) << 8) + (animation & 0xFC)
	if order + 4 > rom.size():
		return _failure("ROM has %d bytes; player tile-order entry needs bytes $%x..$%x" %
			[rom.size(), order, order + 3])

	var source_tiles: Array[int] = []
	var tiles: Array[PackedByteArray] = []
	for destination in 4:
		var source_tile: int = rom[order + destination]
		if source_tile == 0xFF:
			return _failure("base player pose $%02x suppresses tile %d" % [animation, destination])
		var decoded := decode_tile(rom, source_tile)
		if not decoded.ok:
			return decoded
		source_tiles.append(source_tile)
		tiles.append(decoded.pixels)

	var metasprite := METASPRITE_TABLE_OFFSET + direction * 3
	if metasprite + 3 > rom.size():
		return _failure("ROM has %d bytes; player metasprite entry needs bytes $%x..$%x" %
			[rom.size(), metasprite, metasprite + 2])
	return {
		"ok": true,
		"direction": direction,
		"walking": walking,
		"animation": animation,
		"tile_order_offset": order,
		"source_tiles": source_tiles,
		"tiles": tiles,
		"metasprite": {
			"rom_offset": metasprite,
			"attr_left": rom[metasprite],
			"attr_right": rom[metasprite],
			"tile_left": rom[metasprite + 1],
			"tile_right": rom[metasprite + 2],
		},
	}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
