class_name FfaMap00CollisionDecoder
extends RefCounted

## Immutable map-$00 data required by bank03's random NPC placement check.  The runtime never
## keeps ROM bytes: it receives only the decoded 10x8 metatile grids and six-byte metatile words.
const MAP_HEADER_BANK := 0x08
const MAP_HEADER_CPU_ADDRESS := 0x4000
const MAP_HEADER_FILE_OFFSET := MAP_HEADER_BANK * 0x4000
const MAP_HEADER_BYTES := 0x0B
const METATILE_POINTER_OFFSET := 0x03
const METATILE_COUNT_OFFSET := 0x05
const ROOM_BANK_OFFSET := 0x06
const ROOM_POINTER_OFFSET := 0x07
const METATILE_BYTES := 6
const ATTRIBUTE_OFFSET := 4
const ROOM_HEADER_BYTES := 4
const ROOM_ENTRY_BYTES := 4
const ROOM_TILE_POINTER_OFFSET := 2
const ROOM_WIDTH := 16
const ROOM_HEIGHT := 16
const ROOM_COUNT := ROOM_WIDTH * ROOM_HEIGHT
const ROOM_METATILE_WIDTH := 10
const ROOM_METATILE_HEIGHT := 8
const ROOM_TILE_COUNT := ROOM_METATILE_WIDTH * ROOM_METATILE_HEIGHT

static func decode(rom: PackedByteArray) -> Dictionary:
	if MAP_HEADER_FILE_OFFSET + MAP_HEADER_BYTES > rom.size():
		return _failure("ROM has %d bytes; map $00 header is incomplete" % rom.size())
	var metatile_address := _u16(rom, MAP_HEADER_FILE_OFFSET + METATILE_POINTER_OFFSET)
	var metatile_count := int(rom[MAP_HEADER_FILE_OFFSET + METATILE_COUNT_OFFSET])
	var room_bank := int(rom[MAP_HEADER_FILE_OFFSET + ROOM_BANK_OFFSET])
	var room_address := _u16(rom, MAP_HEADER_FILE_OFFSET + ROOM_POINTER_OFFSET)
	if metatile_count <= 0 or metatile_address < 0x4000 or metatile_address >= 0x8000:
		return _failure("map $00 metatile header is malformed")
	var metatile_offset := _file_offset(MAP_HEADER_BANK, metatile_address)
	var metatile_end := metatile_offset + metatile_count * METATILE_BYTES
	if metatile_end > rom.size():
		return _failure("map $00 metatile table exceeds the ROM")
	var attributes := PackedInt32Array()
	for metatile_index in metatile_count:
		var offset := metatile_offset + metatile_index * METATILE_BYTES + ATTRIBUTE_OFFSET
		attributes.append(int(rom[offset]) | (int(rom[offset + 1]) << 8))
	if room_bank <= 0 or room_address < 0x4000 or room_address >= 0x8000:
		return _failure("map $00 room header is malformed")
	var room_offset := _file_offset(room_bank, room_address)
	var room_table_end := room_offset + ROOM_HEADER_BYTES + ROOM_COUNT * ROOM_ENTRY_BYTES
	if room_table_end > rom.size():
		return _failure("map $00 room table exceeds the ROM")
	if int(rom[room_offset]) != 0 or int(rom[room_offset + 1]) < 2 or \
			int(rom[room_offset + 2]) != ROOM_HEIGHT or int(rom[room_offset + 3]) != ROOM_WIDTH:
		return _failure("map $00 room encoding is not the expected 16x16 RLE grid")
	var rle_size := int(rom[room_offset + 1])
	var rooms: Array = []
	for room_index in ROOM_COUNT:
		var entry_offset := room_offset + ROOM_HEADER_BYTES + room_index * ROOM_ENTRY_BYTES
		var tile_address := _u16(rom, entry_offset + ROOM_TILE_POINTER_OFFSET)
		var grid := _decode_room_grid(rom, room_bank, tile_address, rle_size, metatile_count)
		if not grid.ok:
			return _failure("map $00 room %d,%d: %s" % [room_index % ROOM_WIDTH,
				room_index / ROOM_WIDTH, grid.error])
		rooms.append(grid.tiles)
	return {"ok": true, "source": _source(MAP_HEADER_BANK, MAP_HEADER_CPU_ADDRESS,
		MAP_HEADER_FILE_OFFSET), "metatile_source": _source(MAP_HEADER_BANK, metatile_address,
		metatile_offset), "room_source": _source(room_bank, room_address, room_offset),
		"metatile_attributes": attributes, "rooms": rooms}

static func validate(decoded: Variant) -> String:
	if not decoded is Dictionary:
		return "map $00 collision data is missing"
	var attributes: Variant = decoded.get("metatile_attributes", PackedInt32Array())
	var rooms: Variant = decoded.get("rooms", [])
	if not attributes is PackedInt32Array or attributes.is_empty():
		return "map $00 metatile attributes are missing"
	if not rooms is Array or rooms.size() != ROOM_COUNT:
		return "map $00 collision room count is not %d" % ROOM_COUNT
	for room_index in rooms.size():
		var tiles: Variant = rooms[room_index]
		if not tiles is PackedByteArray or tiles.size() != ROOM_TILE_COUNT:
			return "map $00 collision room %d tile count is not %d" % [room_index, ROOM_TILE_COUNT]
		for tile in tiles:
			if int(tile) >= attributes.size():
				return "map $00 collision room %d names unknown metatile $%02x" % [room_index, tile]
	return ""

static func _decode_room_grid(rom: PackedByteArray, bank: int, address: int, rle_size: int,
		metatile_count: int) -> Dictionary:
	if address < 0x4000 or address >= 0x8000:
		return _failure("tile stream pointer $%04x is outside bank $%02x" % [address, bank])
	var tiles := PackedByteArray()
	var cursor := _file_offset(bank, address)
	var bank_end := (bank + 1) * 0x4000
	while tiles.size() < ROOM_TILE_COUNT:
		if cursor >= bank_end or cursor >= rom.size():
			return _failure("tile stream runs past bank $%02x" % bank)
		var value := int(rom[cursor])
		cursor += 1
		var repeat := rle_size if (value & 0x80) != 0 else 1
		value &= 0x7F
		if value >= metatile_count:
			return _failure("tile stream names metatile $%02x outside source table" % value)
		for _repeat in repeat:
			if tiles.size() == ROOM_TILE_COUNT:
				break
			tiles.append(value)
	return {"ok": true, "tiles": tiles}

static func _file_offset(bank: int, address: int) -> int:
	return bank * 0x4000 + (address - 0x4000)

static func _u16(bytes: PackedByteArray, offset: int) -> int:
	return int(bytes[offset]) | (int(bytes[offset + 1]) << 8)

static func _source(bank: int, address: int, offset: int) -> Dictionary:
	return {"bank": bank, "cpu_address": address, "rom_offset": offset}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
