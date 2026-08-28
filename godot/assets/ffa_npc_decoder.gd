class_name FfaNpcDecoder
extends RefCounted

## Decoder for one immutable FFA actor definition: NPC_RABBITE (type $11).
##
## The source record is NPC_DATA at bank03:$60f2.  The record layout comes from
## data/npc/main.asm and the packed graphics-pointer layout comes from NPC_DATA in
## include/macros.inc.  npcLoadTiles (bank03:$43dc) doubles the record's tile-load
## count when walking the tile-order bytes, so the six-unit Rabite definition uses
## twelve source tiles.  Raw bytes and source locations are retained for fields that
## are not needed by presentation; this decoder does not assign combat or topology meaning.

const TARGET_ACTOR_ID: int = 0x11
const TARGET_ACTOR_NAME: String = "NPC_RABBITE"

const NPC_TABLE_BANK: int = 0x03
const NPC_TABLE_CPU_ADDRESS: int = 0x5F5A
const NPC_TABLE_FILE_OFFSET: int = 0xDF5A
const NPC_DATA_RECORD_BYTES: int = 0x18
const NPC_DATA_RECORD_COUNT: int = 191
const TARGET_RECORD_FILE_OFFSET: int = NPC_TABLE_FILE_OFFSET + TARGET_ACTOR_ID * NPC_DATA_RECORD_BYTES

const GRAPHICS_POINTER_OFFSET: int = 0x04
const TILE_ORDER_POINTER_OFFSET: int = 0x06
const METASPRITE_POINTER_OFFSET: int = 0x08
const UNKNOWN_BYTES_OFFSET: int = 0x0A
const UNKNOWN_BYTES_COUNT: int = 6
const BEHAVIOR_BYTES_OFFSET: int = 0x10
const BEHAVIOR_BYTES_COUNT: int = 4
const SCRIPT_INDEX_OFFSET: int = 0x14
const CHEST_SCRIPT_INDEX_OFFSET: int = 0x16

const GRAPHICS_POINTER_BASE_BANK: int = 0x08
const GRAPHICS_TILE_BYTES: int = 16
const GRAPHICS_TILE_WIDTH: int = 2

const TILE_ORDER_BANK: int = NPC_TABLE_BANK
const TILE_ORDER_CPU_ADDRESS: int = 0x7B5A
const METASPRITE_BANK: int = NPC_TABLE_BANK
const METASPRITE_CPU_ADDRESS: int = 0x7B96
const METASPRITE_ENTRY_BYTES: int = 3
const METASPRITE_ENTRY_COUNT: int = 12

static func decode_rabite_definition(rom: PackedByteArray) -> Dictionary:
	return decode_actor_definition(rom, TARGET_ACTOR_ID)

static func decode_actor_definition(rom: PackedByteArray, actor_id: int) -> Dictionary:
	if actor_id != TARGET_ACTOR_ID:
		return _failure("only %s ($%02x) is supported" % [TARGET_ACTOR_NAME, TARGET_ACTOR_ID])
	var table_end := NPC_TABLE_FILE_OFFSET + NPC_DATA_RECORD_COUNT * NPC_DATA_RECORD_BYTES
	if table_end > rom.size():
		return _failure("ROM has %d bytes; NPC table needs bytes $%x..$%x" %
			[rom.size(), NPC_TABLE_FILE_OFFSET, table_end - 1])
	var record_end := TARGET_RECORD_FILE_OFFSET + NPC_DATA_RECORD_BYTES
	if record_end > table_end:
		return _failure("target NPC record exceeds the evidenced table boundary")
	var record := rom.slice(TARGET_RECORD_FILE_OFFSET, record_end)

	var graphics_pointer := _read_u16(record, GRAPHICS_POINTER_OFFSET)
	var tile_order_pointer := _read_u16(record, TILE_ORDER_POINTER_OFFSET)
	var metasprite_pointer := _read_u16(record, METASPRITE_POINTER_OFFSET)
	var graphics_location := _decode_graphics_pointer(graphics_pointer)
	if not graphics_location.ok:
		return graphics_location

	var tile_units: int = record[0x03]
	var source_tile_count := tile_units * GRAPHICS_TILE_WIDTH
	var graphics_byte_count := source_tile_count * GRAPHICS_TILE_BYTES
	var graphics_end: int = graphics_location.rom_offset + graphics_byte_count
	if graphics_location.rom_offset < 0 or graphics_end > rom.size():
		return _failure("ROM has %d bytes; Rabite graphics need bytes $%x..$%x" %
			[rom.size(), graphics_location.rom_offset, graphics_end - 1])

	var tile_order_location := _banked_location(TILE_ORDER_BANK, tile_order_pointer, rom.size(),
			tile_units * GRAPHICS_TILE_WIDTH, "Rabite tile order")
	if not tile_order_location.ok:
		return tile_order_location
	var metasprite_location := _banked_location(METASPRITE_BANK, metasprite_pointer, rom.size(),
			METASPRITE_ENTRY_BYTES * METASPRITE_ENTRY_COUNT, "Rabite metasprites")
	if not metasprite_location.ok:
		return metasprite_location

	return {
		"ok": true,
		"actor_id": TARGET_ACTOR_ID,
		"actor_name": TARGET_ACTOR_NAME,
		"source": {
			"bank": NPC_TABLE_BANK,
			"cpu_address": NPC_TABLE_CPU_ADDRESS + TARGET_ACTOR_ID * NPC_DATA_RECORD_BYTES,
			"rom_offset": TARGET_RECORD_FILE_OFFSET,
		},
		"record_bytes": record,
		"collision_byte": record[0x00],
		"stat_table_index": record[0x01],
		"tile_load_units": tile_units,
		"graphics_pointer_packed": graphics_pointer,
		"tile_order_pointer": tile_order_pointer,
		"metasprite_pointer": metasprite_pointer,
		"unknown_bytes": record.slice(UNKNOWN_BYTES_OFFSET, UNKNOWN_BYTES_OFFSET + UNKNOWN_BYTES_COUNT),
		"behavior_bytes": record.slice(BEHAVIOR_BYTES_OFFSET, BEHAVIOR_BYTES_OFFSET + BEHAVIOR_BYTES_COUNT),
		"script_index": _read_u16(record, SCRIPT_INDEX_OFFSET),
		"chest_script_index": _read_u16(record, CHEST_SCRIPT_INDEX_OFFSET),
		"graphics": {
			"bank": graphics_location.bank,
			"cpu_address": graphics_location.cpu_address,
			"rom_offset": graphics_location.rom_offset,
			"tile_count": source_tile_count,
			"bytes": rom.slice(graphics_location.rom_offset, graphics_end),
		},
		"tile_order": {
			"bank": tile_order_location.bank,
			"cpu_address": tile_order_location.cpu_address,
			"rom_offset": tile_order_location.rom_offset,
			"entries": rom.slice(tile_order_location.rom_offset,
				tile_order_location.rom_offset + source_tile_count),
		},
		"metasprites": {
			"bank": metasprite_location.bank,
			"cpu_address": metasprite_location.cpu_address,
			"rom_offset": metasprite_location.rom_offset,
			"entry_bytes": METASPRITE_ENTRY_BYTES,
			"entry_count": METASPRITE_ENTRY_COUNT,
			"bytes": rom.slice(metasprite_location.rom_offset,
				metasprite_location.rom_offset + METASPRITE_ENTRY_BYTES * METASPRITE_ENTRY_COUNT),
		},
	}

static func _decode_graphics_pointer(packed_pointer: int) -> Dictionary:
	var bank := GRAPHICS_POINTER_BASE_BANK + (packed_pointer >> 14)
	var cpu_address := 0x4000 + (packed_pointer & 0x3FFF)
	if bank < GRAPHICS_POINTER_BASE_BANK or bank > 0x0F:
		return _failure("packed graphics pointer $%04x selects unsupported bank $%02x" %
			[packed_pointer, bank])
	return {
		"ok": true,
		"bank": bank,
		"cpu_address": cpu_address,
		"rom_offset": bank * 0x4000 + (cpu_address - 0x4000),
	}

static func _banked_location(bank: int, cpu_address: int, rom_size: int, byte_count: int,
		label: String) -> Dictionary:
	if cpu_address < 0x4000 or cpu_address >= 0x8000:
		return _failure("%s pointer $%04x is outside the bank window" % [label, cpu_address])
	var rom_offset := bank * 0x4000 + (cpu_address - 0x4000)
	var end := rom_offset + byte_count
	if rom_offset < 0 or end > rom_size:
		return _failure("ROM has %d bytes; %s needs bytes $%x..$%x" %
			[rom_size, label, rom_offset, end - 1])
	return {
		"ok": true,
		"bank": bank,
		"cpu_address": cpu_address,
		"rom_offset": rom_offset,
	}

static func _read_u16(bytes: PackedByteArray, offset: int) -> int:
	return bytes[offset] | (bytes[offset + 1] << 8)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
