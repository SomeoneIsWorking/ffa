class_name FfaProjectileDecoder
extends RefCounted

## Initialization-time decoder for FFA's projectileDataTable at bank09:$4479.
##
## The native game does not execute the ROM projectile code. It copies the bounded definition
## fields and the presentation bytes needed by the native projectile owner, then releases the ROM.

const TABLE_BANK: int = 0x09
const TABLE_CPU_ADDRESS: int = 0x4479
const TABLE_FILE_OFFSET: int = 0x24479
const RECORD_BYTES: int = 0x10
const RECORD_COUNT: int = 40

const COLLISION_FLAGS_OFFSET: int = 0x00
const SPEED_OFFSET: int = 0x01
const SIZE_OFFSET: int = 0x02
const ELEMENT_OFFSET: int = 0x03
const POWER_OFFSET: int = 0x04
const STATUS_OFFSET: int = 0x05
const GRAPHICS_TILE_INDEX_OFFSET: int = 0x06
const GRAPHICS_TILE_UNITS_OFFSET: int = 0x07
const GRAPHICS_POINTER_OFFSET: int = 0x08
const TILE_ORDER_POINTER_OFFSET: int = 0x0A
const METATILE_POINTER_OFFSET: int = 0x0C
const PATTERN_POINTER_OFFSET: int = 0x0E

const GRAPHICS_POINTER_BASE_BANK: int = 0x08
const GRAPHICS_TILE_BYTES: int = 16
const GRAPHICS_TILE_WIDTH: int = 2
const TILE_ORDER_BANK: int = TABLE_BANK
const PATTERN_RECORD_BYTES: int = 4
const PATTERN_MAX_RECORDS: int = 16

static func decode_definition(rom: PackedByteArray, projectile_type: int) -> Dictionary:
	if projectile_type < 0 or projectile_type >= RECORD_COUNT:
		return _failure("projectile type $%02x is outside the 40-entry FFA table" % projectile_type)
	var record_offset := TABLE_FILE_OFFSET + projectile_type * RECORD_BYTES
	var record_end := record_offset + RECORD_BYTES
	if record_end > rom.size():
		return _failure("ROM has %d bytes; projectile row needs bytes $%x..$%x" %
			[rom.size(), record_offset, record_end - 1])
	var record := rom.slice(record_offset, record_end)
	var graphics_pointer := _read_u16(record, GRAPHICS_POINTER_OFFSET)
	var graphics_location := _decode_graphics_pointer(graphics_pointer)
	if not graphics_location.ok:
		return graphics_location
	var tile_count := int(record[GRAPHICS_TILE_UNITS_OFFSET]) * GRAPHICS_TILE_WIDTH
	var graphics_end := int(graphics_location.rom_offset) + tile_count * GRAPHICS_TILE_BYTES
	if graphics_end > rom.size():
		return _failure("ROM has %d bytes; projectile graphics need bytes $%x..$%x" %
			[rom.size(), graphics_location.rom_offset, graphics_end - 1])
	var tile_order := _banked_location(TILE_ORDER_BANK, _read_u16(record, TILE_ORDER_POINTER_OFFSET),
		rom.size(), tile_count, "projectile tile order")
	if not tile_order.ok:
		return tile_order
	var pattern := _decode_pattern(rom, _read_u16(record, PATTERN_POINTER_OFFSET))
	if not pattern.ok:
		return pattern
	return {
		"ok": true,
		"projectile_type": projectile_type,
		"source": {"bank": TABLE_BANK, "cpu_address": TABLE_CPU_ADDRESS + projectile_type * RECORD_BYTES,
			"rom_offset": record_offset},
		"record_bytes": record,
		"collision_flags": int(record[COLLISION_FLAGS_OFFSET]),
		"speed": int(record[SPEED_OFFSET]),
		"size_pixels": int(record[SIZE_OFFSET]),
		"element": int(record[ELEMENT_OFFSET]),
		"power": int(record[POWER_OFFSET]),
		"status_effect": int(record[STATUS_OFFSET]),
		"graphics_tile_index": int(record[GRAPHICS_TILE_INDEX_OFFSET]),
		"graphics": {
			"bank": graphics_location.bank,
			"cpu_address": graphics_location.cpu_address,
			"rom_offset": graphics_location.rom_offset,
			"tile_count": tile_count,
			"bytes": rom.slice(graphics_location.rom_offset, graphics_end),
		},
		"tile_order": {
			"bank": TILE_ORDER_BANK,
			"cpu_address": _read_u16(record, TILE_ORDER_POINTER_OFFSET),
			"rom_offset": tile_order.rom_offset,
			"entries": rom.slice(tile_order.rom_offset, tile_order.rom_offset + tile_count),
		},
		"metatile_pointer": {"bank": TABLE_BANK, "cpu_address": _read_u16(record, METATILE_POINTER_OFFSET)},
		"pattern": {
			"bank": TABLE_BANK,
			"cpu_address": _read_u16(record, PATTERN_POINTER_OFFSET),
			"rom_offset": pattern.rom_offset,
			"bytes": pattern.bytes,
			"records": pattern.records,
		},
	}

static func decode_definitions(rom: PackedByteArray) -> Dictionary:
	var definitions: Dictionary = {}
	for projectile_type in RECORD_COUNT:
		var definition := decode_definition(rom, projectile_type)
		if not definition.ok:
			return _failure("projectile type $%02x: %s" % [projectile_type, definition.error])
		definitions[projectile_type] = definition
	return {"ok": true, "definitions": definitions}

static func decode_tile(definition: Dictionary, source_tile: int) -> Dictionary:
	if not definition.get("ok", false) or not definition.has("graphics"):
		return _failure("cannot decode a tile from an invalid projectile definition")
	var graphics: Dictionary = definition.graphics
	if source_tile < 0 or source_tile >= int(graphics.tile_count):
		return _failure("projectile source tile %d is outside its bounded graphics block" % source_tile)
	var bytes: PackedByteArray = graphics.bytes
	var offset := source_tile * GRAPHICS_TILE_BYTES
	if offset + GRAPHICS_TILE_BYTES > bytes.size():
		return _failure("projectile source tile %d extends past its bounded graphics block" % source_tile)
	var pixels := PackedByteArray()
	pixels.resize(64)
	for row in 8:
		var low := bytes[offset + row * 2]
		var high := bytes[offset + row * 2 + 1]
		for column in 8:
			var bit := 7 - column
			pixels[row * 8 + column] = ((high >> bit) & 1) * 2 + ((low >> bit) & 1)
	return {"ok": true, "pixels": pixels, "source_tile": source_tile}

static func _decode_graphics_pointer(packed_pointer: int) -> Dictionary:
	var bank := GRAPHICS_POINTER_BASE_BANK + (packed_pointer >> 14)
	var cpu_address := 0x4000 + (packed_pointer & 0x3FFF)
	if bank < GRAPHICS_POINTER_BASE_BANK or bank > 0x0F:
		return _failure("packed projectile graphics pointer $%04x selects bank $%02x" %
			[packed_pointer, bank])
	return {"ok": true, "bank": bank, "cpu_address": cpu_address,
		"rom_offset": bank * 0x4000 + (cpu_address - 0x4000)}

static func _banked_location(bank: int, cpu_address: int, rom_size: int, byte_count: int,
		label: String) -> Dictionary:
	if cpu_address < 0x4000 or cpu_address >= 0x8000:
		return _failure("%s pointer $%04x is outside the bank window" % [label, cpu_address])
	var rom_offset := bank * 0x4000 + (cpu_address - 0x4000)
	var end := rom_offset + byte_count
	if rom_offset < 0 or end > rom_size:
		return _failure("ROM has %d bytes; %s needs bytes $%x..$%x" %
			[rom_size, label, rom_offset, end - 1])
	return {"ok": true, "bank": bank, "cpu_address": cpu_address, "rom_offset": rom_offset}

static func _decode_pattern(rom: PackedByteArray, cpu_address: int) -> Dictionary:
	var location := _banked_location(TABLE_BANK, cpu_address, rom.size(), PATTERN_RECORD_BYTES,
		"projectile pattern")
	if not location.ok:
		return location
	var bytes := PackedByteArray()
	var records: Array[Dictionary] = []
	for record_index in PATTERN_MAX_RECORDS:
		var offset := int(location.rom_offset) + record_index * PATTERN_RECORD_BYTES
		if offset >= rom.size():
			return _failure("projectile pattern at $%04x is truncated before its terminator" % cpu_address)
		if int(rom[offset]) == 0:
			bytes.append(0)
			return {"ok": true, "bank": TABLE_BANK, "cpu_address": cpu_address,
				"rom_offset": location.rom_offset, "bytes": bytes, "records": records}
		if offset + 3 > rom.size():
			return _failure("projectile pattern at $%04x has a truncated record" % cpu_address)
		var vector_bytes := rom.slice(offset, offset + 3)
		var unknown := 0
		if offset + PATTERN_RECORD_BYTES <= rom.size():
			unknown = int(rom[offset + 3])
		bytes.append_array(vector_bytes)
		records.append({"direction": int(vector_bytes[0]), "vector": Vector2i(
			_signed_byte(int(vector_bytes[1])), _signed_byte(int(vector_bytes[2]))),
			"unknown": unknown})
		if unknown == 0:
			bytes.append(0)
			return {"ok": true, "bank": TABLE_BANK, "cpu_address": cpu_address,
				"rom_offset": location.rom_offset, "bytes": bytes, "records": records}
		bytes.append(unknown)
	return _failure("projectile pattern at $%04x exceeds %d records without a terminator" %
		[cpu_address, PATTERN_MAX_RECORDS])

static func _read_u16(bytes: PackedByteArray, offset: int) -> int:
	return int(bytes[offset]) | (int(bytes[offset + 1]) << 8)

static func _signed_byte(value: int) -> int:
	return value - 0x100 if value >= 0x80 else value

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
