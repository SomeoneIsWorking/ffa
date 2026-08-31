class_name FfaNpcDecoder
extends RefCounted

## Decoder for immutable FFA NPC_DATA actor definitions.
##
## The source record is NPC_DATA at bank03:$60f2.  The record layout comes from
## data/npc/main.asm and the packed graphics-pointer layout comes from NPC_DATA in
## include/macros.inc.  npcLoadTiles (bank03:$43dc) doubles the record's tile-load
## count when walking the tile-order bytes. Those bytes can select source graphics tiles
## non-contiguously (the empty chest loads 4, 2, 5, and 3), so their maximum index bounds
## the copied graphics span. Raw bytes and source locations are retained for fields that
## are not needed by presentation; this decoder does not assign combat or topology meaning.

const TARGET_ACTOR_ID: int = 0x11
const TARGET_ACTOR_NAME: String = "NPC_RABBITE"

const NPC_TABLE_BANK: int = 0x03
const NPC_TABLE_CPU_ADDRESS: int = 0x5F5A
const NPC_TABLE_FILE_OFFSET: int = 0xDF5A
const NPC_DATA_RECORD_BYTES: int = 0x18
const NPC_DATA_RECORD_COUNT: int = 191
const TARGET_RECORD_FILE_OFFSET: int = NPC_TABLE_FILE_OFFSET + TARGET_ACTOR_ID * NPC_DATA_RECORD_BYTES
const NPC_STATS_TABLE_FILE_OFFSET: int = 0xD9FE
const NPC_STATS_RECORD_BYTES: int = 0x0E
const NPC_STATS_RECORD_COUNT: int = 98
const BEHAVIOR_TABLE_FILE_OFFSET: int = 0xD63E
const BEHAVIOR_TABLE_ROW_COUNT: int = 30
const BEHAVIOR_TABLE_ROW_SIZE: int = 0x20

const GRAPHICS_POINTER_OFFSET: int = 0x04
const TILE_ORDER_POINTER_OFFSET: int = 0x06
const METASPRITE_POINTER_OFFSET: int = 0x08
const TILE_DESTINATION_OFFSET: int = 0x02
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
const FIXED_ROM_BANK: int = 0x00
const METASPRITE_ENTRY_BYTES: int = 3
const METASPRITE_ENTRY_COUNT: int = 12

static func decode_rabite_definition(rom: PackedByteArray) -> Dictionary:
	return decode_actor_definition(rom, TARGET_ACTOR_ID)

## Return every distinct non-zero NPC_DATA death-chest script index without decoding graphics.
## This is the complete source family that processNpcDeath can install in its three dynamic
## chest-script buffers, rather than only the actor types selected by the current room.
static func decode_chest_script_indices(rom: PackedByteArray) -> Dictionary:
	var table_end := NPC_TABLE_FILE_OFFSET + NPC_DATA_RECORD_COUNT * NPC_DATA_RECORD_BYTES
	if table_end > rom.size():
		return _failure("ROM has %d bytes; NPC table needs bytes $%x..$%x" %
			[rom.size(), NPC_TABLE_FILE_OFFSET, table_end - 1])
	var actor_ids_by_script: Dictionary = {}
	for actor_id in NPC_DATA_RECORD_COUNT:
		var record_offset := NPC_TABLE_FILE_OFFSET + actor_id * NPC_DATA_RECORD_BYTES
		var script_index := int(rom[record_offset + CHEST_SCRIPT_INDEX_OFFSET]) | \
			(int(rom[record_offset + CHEST_SCRIPT_INDEX_OFFSET + 1]) << 8)
		if script_index == 0:
			continue
		if not actor_ids_by_script.has(script_index):
			actor_ids_by_script[script_index] = []
		actor_ids_by_script[script_index].append(actor_id)
	var indices: Array[int] = []
	for script_index in actor_ids_by_script:
		indices.append(int(script_index))
	indices.sort()
	return {"ok": true, "source": {"bank": NPC_TABLE_BANK, "cpu_address": NPC_TABLE_CPU_ADDRESS,
		"rom_offset": NPC_TABLE_FILE_OFFSET}, "script_indices": indices,
		"actor_ids_by_script": actor_ids_by_script}

## Decode the stat row selected by an NPC_DATA record during setup. The returned values are
## native inputs; no gameplay call reads the ROM after the session initialization boundary.
static func decode_stats(rom: PackedByteArray, stat_index: int) -> Dictionary:
	if stat_index < 0 or stat_index >= NPC_STATS_RECORD_COUNT:
		return _failure("NPC stat index %d is outside 0..%d" % [stat_index, NPC_STATS_RECORD_COUNT - 1])
	var record_offset := NPC_STATS_TABLE_FILE_OFFSET + stat_index * NPC_STATS_RECORD_BYTES
	var record_end := record_offset + NPC_STATS_RECORD_BYTES
	if record_end > rom.size():
		return _failure("ROM has %d bytes; NPC stat row needs bytes $%x..$%x" %
			[rom.size(), record_offset, record_end - 1])
	var record := rom.slice(record_offset, record_end)
	return {
		"ok": true,
		"stat_index": stat_index,
		"source": {"bank": NPC_TABLE_BANK, "cpu_address": 0x59FE + stat_index * NPC_STATS_RECORD_BYTES,
			"rom_offset": record_offset},
		"record_bytes": record,
		"speed": int(record[0x00]),
		"base_hp": int(record[0x01]),
		"weakness_mask": int(record[0x03]),
		"immunity_mask": int(record[0x04]),
		"touch_damage_elements": int(record[0x05]),
		"touch_damage": int(record[0x06]),
		"physical_defense": int(record[0x07]),
		"magical_defense": int(record[0x08]),
		"projectile_type": int(record[0x09]),
		"touch_status_effect": int(record[0x0B]),
		"experience": int(record[0x0C]),
		"gold": int(record[0x0D]),
	}

static func decode_behavior_table(rom: PackedByteArray) -> Dictionary:
	var byte_count := BEHAVIOR_TABLE_ROW_COUNT * BEHAVIOR_TABLE_ROW_SIZE
	if BEHAVIOR_TABLE_FILE_OFFSET + byte_count > rom.size():
		return _failure("ROM has %d bytes; NPC behavior table needs bytes $%x..$%x" %
			[rom.size(), BEHAVIOR_TABLE_FILE_OFFSET, BEHAVIOR_TABLE_FILE_OFFSET + byte_count - 1])
	var rows: Dictionary = {}
	for index in BEHAVIOR_TABLE_ROW_COUNT:
		var offset := BEHAVIOR_TABLE_FILE_OFFSET + index * BEHAVIOR_TABLE_ROW_SIZE
		rows[index] = rom.slice(offset, offset + BEHAVIOR_TABLE_ROW_SIZE)
	return {"ok": true, "source": {"bank": NPC_TABLE_BANK, "cpu_address": 0x563E,
		"rom_offset": BEHAVIOR_TABLE_FILE_OFFSET}, "rows": rows}

static func decode_actor_definition(rom: PackedByteArray, actor_id: int) -> Dictionary:
	if actor_id < 0 or actor_id >= NPC_DATA_RECORD_COUNT:
		return _failure("NPC actor ID $%02x is outside the evidenced table" % actor_id)
	var table_end := NPC_TABLE_FILE_OFFSET + NPC_DATA_RECORD_COUNT * NPC_DATA_RECORD_BYTES
	if table_end > rom.size():
		return _failure("ROM has %d bytes; NPC table needs bytes $%x..$%x" %
			[rom.size(), NPC_TABLE_FILE_OFFSET, table_end - 1])
	var record_offset := NPC_TABLE_FILE_OFFSET + actor_id * NPC_DATA_RECORD_BYTES
	var record_end := record_offset + NPC_DATA_RECORD_BYTES
	if record_end > table_end:
		return _failure("target NPC record exceeds the evidenced table boundary")
	var record := rom.slice(record_offset, record_end)

	var graphics_pointer := _read_u16(record, GRAPHICS_POINTER_OFFSET)
	var tile_order_pointer := _read_u16(record, TILE_ORDER_POINTER_OFFSET)
	var metasprite_pointer := _read_u16(record, METASPRITE_POINTER_OFFSET)
	var graphics_location := _decode_graphics_pointer(graphics_pointer)
	if not graphics_location.ok:
		return graphics_location

	var tile_units: int = record[0x03]
	var tile_load_count := tile_units * GRAPHICS_TILE_WIDTH
	var tile_order_location := _banked_location(TILE_ORDER_BANK, tile_order_pointer, rom.size(),
		tile_load_count, "NPC tile order")
	if not tile_order_location.ok:
		return tile_order_location
	var tile_order_entries: PackedByteArray = rom.slice(tile_order_location.rom_offset,
		tile_order_location.rom_offset + tile_load_count)
	var source_tile_count := 0
	for source_tile in tile_order_entries:
		source_tile_count = maxi(source_tile_count, int(source_tile) + 1)
	var graphics_byte_count := source_tile_count * GRAPHICS_TILE_BYTES
	var graphics_end: int = graphics_location.rom_offset + graphics_byte_count
	if graphics_location.rom_offset < 0 or graphics_end > rom.size():
		return _failure("ROM has %d bytes; NPC $%02x graphics need bytes $%x..$%x" %
			[rom.size(), actor_id, graphics_location.rom_offset, graphics_end - 1])
	var metasprite_location := _metasprite_location(metasprite_pointer, rom.size(),
			METASPRITE_ENTRY_BYTES * METASPRITE_ENTRY_COUNT, "NPC metasprites")
	if not metasprite_location.ok:
		return metasprite_location
	var packed_destination: int = _swap_nibbles(record[TILE_DESTINATION_OFFSET])
	var vram_address: int = (((packed_destination & 0x0F) | 0x80) << 8) | (packed_destination & 0xF0)
	var vram_tile_base: int = (vram_address - 0x8000) / GRAPHICS_TILE_BYTES

	return {
		"ok": true,
		"actor_id": actor_id,
		"actor_name": _actor_name(actor_id),
		"source": {
			"bank": NPC_TABLE_BANK,
			"cpu_address": NPC_TABLE_CPU_ADDRESS + actor_id * NPC_DATA_RECORD_BYTES,
			"rom_offset": record_offset,
		},
		"record_bytes": record,
		"collision_byte": record[0x00],
		"stat_table_index": record[0x01],
		"tile_load_units": tile_units,
		"tile_load_count": tile_load_count,
		"vram_tile_base": vram_tile_base,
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
			"entries": tile_order_entries,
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

static func decode_tile(definition: Dictionary, source_tile: int) -> Dictionary:
	if not definition.get("ok", false) or not definition.has("graphics"):
		return _failure("cannot decode a tile from an invalid NPC definition")
	var graphics: Dictionary = definition.graphics
	var tile_count: int = graphics.tile_count
	if source_tile < 0 or source_tile >= tile_count:
		return _failure("NPC source tile %d is outside 0..%d" % [source_tile, tile_count - 1])
	var bytes: PackedByteArray = graphics.bytes
	var offset := source_tile * GRAPHICS_TILE_BYTES
	if offset + GRAPHICS_TILE_BYTES > bytes.size():
		return _failure("NPC source tile %d extends past its bounded graphics block" % source_tile)
	var pixels := PackedByteArray()
	pixels.resize(8 * 8)
	for row in 8:
		var low := bytes[offset + row * 2]
		var high := bytes[offset + row * 2 + 1]
		for column in 8:
			var bit := 7 - column
			pixels[row * 8 + column] = ((high >> bit) & 1) * 2 + ((low >> bit) & 1)
	return {"ok": true, "pixels": pixels, "source_tile": source_tile}

static func decode_pose(definition: Dictionary, direction: int, animation: int = 0) -> Dictionary:
	if not definition.get("ok", false) or not definition.has("metasprites"):
		return _failure("cannot decode a pose from an invalid NPC definition")
	if direction < 0 or direction >= 4 or animation < 0 or animation >= 3:
		return _failure("NPC pose direction/animation is outside its evidenced table")
	var metasprites: Dictionary = definition.metasprites
	var entry := animation * 4 + direction
	var offset := entry * int(metasprites.entry_bytes)
	var bytes: PackedByteArray = metasprites.bytes
	if offset + 3 > bytes.size():
		return _failure("NPC pose entry %d is outside its bounded metasprite block" % entry)
	var base: int = definition.vram_tile_base
	var tile_order: PackedByteArray = definition.tile_order.entries
	var destination_tiles := [int(bytes[offset + 1]), int(bytes[offset + 2])]
	var tiles: Array[PackedByteArray] = []
	for destination in destination_tiles:
		var source_index: int = int(destination) - base
		if source_index < 0 or source_index >= tile_order.size():
			return _failure("NPC pose entry %d addresses destination tile $%02x outside its load" %
				[entry, destination])
		var decoded := decode_tile(definition, int(tile_order[source_index]))
		if not decoded.ok:
			return decoded
		tiles.append(decoded.pixels)
	return {
		"ok": true,
		"entry": entry,
		"direction": direction,
		"animation": animation,
		"attr": bytes[offset],
		"destination_tiles": destination_tiles,
		"source_tiles": [int(tile_order[destination_tiles[0] - base]), int(tile_order[destination_tiles[1] - base])],
		"tiles": tiles,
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

## NPC_DATA metasprite tables normally live in switchable bank 03, but source data also
## names fixed-ROM tables directly (notably chestEmptyMetaspriteTable at $2cab).  A CPU
## address below $4000 therefore resolves to bank 00 rather than being rejected as an
## invalid switchable-window pointer.
static func _metasprite_location(cpu_address: int, rom_size: int, byte_count: int,
		label: String) -> Dictionary:
	if cpu_address >= 0 and cpu_address < 0x4000:
		var end := cpu_address + byte_count
		if end > rom_size:
			return _failure("ROM has %d bytes; %s needs bytes $%x..$%x" %
				[rom_size, label, cpu_address, end - 1])
		return {
			"ok": true,
			"bank": FIXED_ROM_BANK,
			"cpu_address": cpu_address,
			"rom_offset": cpu_address,
		}
	return _banked_location(METASPRITE_BANK, cpu_address, rom_size, byte_count, label)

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

static func _actor_name(actor_id: int) -> String:
	match actor_id:
		0x10:
			return "NPC_CHIBIDEVIL"
		0x11:
			return TARGET_ACTOR_NAME
		0x12:
			return "NPC_GOBLIN"
		0x13:
			return "NPC_MUSHROOM"
		0x14:
			return "NPC_JELLYFISH"
		0x15:
			return "NPC_SWAMPMAN"
		0x39:
			return "NPC_GARGOYLE"
	return "NPC_%02X" % actor_id

static func _swap_nibbles(value: int) -> int:
	return ((value & 0x0F) << 4) | ((value & 0xF0) >> 4)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
