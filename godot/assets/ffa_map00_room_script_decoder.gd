class_name FfaMap00RoomScriptDecoder
extends RefCounted

## Bounded decoder for map $00 room-entry script references and their NPC-type setup prefix.
##
## Map $00's bank05:$4000 header has a four-byte preamble; its 16x16 room-pointer table starts at
## $4004. Each room record begins with a
## SCRIPT_IDX word into bank08:$4f05, whose packed pointer names a script in banks $0d/$0e.
## This decoder intentionally preserves every `sIF_FLAG` condition that guards an
## `sSET_NPC_TYPES` prefix.  It reports possible setup operands; it does not claim one is active
## until a room-script owner supplies the corresponding live script flags.

const MAP_BANK := 0x05
const MAP_CPU_ADDRESS := 0x4000
const MAP_FILE_OFFSET := MAP_BANK * 0x4000 + (MAP_CPU_ADDRESS - 0x4000)
const MAP_ROOM_TABLE_CPU_ADDRESS := MAP_CPU_ADDRESS + 4
const MAP_ROOM_TABLE_FILE_OFFSET := MAP_FILE_OFFSET + 4
const MAP_ROOM_WIDTH := 16
const MAP_ROOM_HEIGHT := 16
const ROOM_COUNT := MAP_ROOM_WIDTH * MAP_ROOM_HEIGHT
const ROOM_POINTER_BYTES := 4

const SCRIPT_POINTER_BANK := 0x08
const SCRIPT_POINTER_CPU_ADDRESS := 0x4F05
const SCRIPT_POINTER_FILE_OFFSET := SCRIPT_POINTER_BANK * 0x4000 + \
	(SCRIPT_POINTER_CPU_ADDRESS - 0x4000)
const SCRIPT_POINTER_COUNT := 1354
const SCRIPT_FIRST_BANK := 0x0D

const OPCODE_END := 0x00
const OPCODE_IF_FLAG := 0x08
const OPCODE_SET_NPC_TYPES := 0xFC
const OPCODE_SPAWN_NPC := 0xFD

static func decode(rom: PackedByteArray) -> Dictionary:
	var room_table_end := MAP_ROOM_TABLE_FILE_OFFSET + ROOM_COUNT * ROOM_POINTER_BYTES
	var script_table_end := SCRIPT_POINTER_FILE_OFFSET + SCRIPT_POINTER_COUNT * 2
	if room_table_end > rom.size() or script_table_end > rom.size():
		return _failure("ROM has %d bytes; map $00 room or script-pointer tables are incomplete" % rom.size())
	var rooms: Array = []
	for room_y in MAP_ROOM_HEIGHT:
		for room_x in MAP_ROOM_WIDTH:
			var room_index := room_y * MAP_ROOM_WIDTH + room_x
			var record_offset := MAP_ROOM_TABLE_FILE_OFFSET + room_index * ROOM_POINTER_BYTES
			var script_record_cpu_address := _u16(rom, record_offset)
			if script_record_cpu_address < 0x4000 or script_record_cpu_address >= 0x8000:
				return _failure("map $00 room %d,%d script-record pointer $%04x is outside bank $05" %
					[room_x, room_y, script_record_cpu_address])
			var script_record_offset := MAP_BANK * 0x4000 + (script_record_cpu_address - 0x4000)
			if script_record_offset + 2 > rom.size():
				return _failure("map $00 room %d,%d script record exceeds the ROM" % [room_x, room_y])
			var script_index := _u16(rom, script_record_offset)
			if script_index >= SCRIPT_POINTER_COUNT:
				return _failure("map $00 room %d,%d script index %d is outside 0..%d" %
					[room_x, room_y, script_index, SCRIPT_POINTER_COUNT - 1])
			var pointer_offset := SCRIPT_POINTER_FILE_OFFSET + script_index * 2
			var packed_pointer := _u16(rom, pointer_offset)
			var script_offset := SCRIPT_FIRST_BANK * 0x4000 + packed_pointer
			if script_offset >= rom.size():
				return _failure("map $00 room %d,%d script %d points outside the ROM" %
					[room_x, room_y, script_index])
			var setup := _decode_npc_type_setup(rom, script_offset)
			if not setup.ok:
				return _failure("map $00 room %d,%d script %d: %s" %
					[room_x, room_y, script_index, setup.error])
			rooms.append({"room": Vector2i(room_x, room_y), "script_index": script_index,
				"record_source": _source(MAP_BANK, MAP_ROOM_TABLE_CPU_ADDRESS + room_index * ROOM_POINTER_BYTES,
					record_offset), "script_index_source": _source(MAP_BANK, script_record_cpu_address,
					script_record_offset), "script_source": _packed_script_source(packed_pointer, script_offset),
				"npc_type_candidates": setup.candidates})
	return {"ok": true, "source": _source(MAP_BANK, MAP_CPU_ADDRESS, MAP_FILE_OFFSET),
		"script_pointer_source": _source(SCRIPT_POINTER_BANK, SCRIPT_POINTER_CPU_ADDRESS,
			SCRIPT_POINTER_FILE_OFFSET), "rooms": rooms}

static func validate(decoded: Variant) -> String:
	if not decoded is Dictionary:
		return "map $00 room-script data is missing"
	var rooms: Variant = decoded.get("rooms", [])
	if not rooms is Array or rooms.size() != ROOM_COUNT:
		return "map $00 room-script count is not %d" % ROOM_COUNT
	for room_index in rooms.size():
		var room: Variant = rooms[room_index]
		if not room is Dictionary or not room.get("room", null) is Vector2i:
			return "map $00 room-script entry %d is malformed" % room_index
		var candidates: Variant = room.get("npc_type_candidates", [])
		if not candidates is Array:
			return "map $00 room-script entry %d candidates are malformed" % room_index
		for candidate_index in candidates.size():
			var candidate: Variant = candidates[candidate_index]
			if not (candidate is Dictionary) or not (candidate.get("conditions", null) is PackedByteArray) or \
					not (candidate.get("spawn_columns", null) is PackedByteArray) or \
					int(candidate.get("table_index", -1)) < 0:
				return "map $00 room-script entry %d candidate %d is malformed" % [room_index, candidate_index]
			for column in candidate.spawn_columns:
				if int(column) < 0 or int(column) >= 3:
					return "map $00 room-script entry %d candidate %d has an invalid spawn column" % [room_index, candidate_index]
	return ""

static func _decode_npc_type_setup(rom: PackedByteArray, script_offset: int) -> Dictionary:
	var cursor := script_offset
	var conditions := PackedByteArray()
	if int(rom[cursor]) == OPCODE_IF_FLAG:
		cursor += 1
		while true:
			if cursor >= rom.size():
				return _failure("sIF_FLAG conditions exceed the ROM")
			var condition := int(rom[cursor])
			cursor += 1
			if condition == OPCODE_END:
				break
			conditions.append(condition)
		if cursor >= rom.size():
			return _failure("sIF_FLAG jump byte exceeds the ROM")
		var branch_bytes := int(rom[cursor])
		cursor += 1
		if cursor + branch_bytes > rom.size():
			return _failure("sIF_FLAG branch exceeds the ROM")
	if cursor >= rom.size():
		return _failure("room script has no instruction after its setup prefix")
	if int(rom[cursor]) != OPCODE_SET_NPC_TYPES:
		return {"ok": true, "candidates": []}
	if cursor + 1 >= rom.size():
		return _failure("sSET_NPC_TYPES operand exceeds the ROM")
	var setup_source := _source_for_file_offset(cursor)
	var table_index := int(rom[cursor + 1])
	cursor += 2
	var spawn_columns := PackedByteArray()
	while cursor < rom.size() and int(rom[cursor]) == OPCODE_SPAWN_NPC:
		if cursor + 1 >= rom.size():
			return _failure("sSPAWN_NPC operand exceeds the ROM")
		var column := int(rom[cursor + 1])
		if column >= 3:
			return _failure("sSPAWN_NPC column %d is outside the three source columns" % column)
		spawn_columns.append(column)
		cursor += 2
	return {"ok": true, "candidates": [{"conditions": conditions,
		"table_index": table_index, "spawn_columns": spawn_columns,
		"source": setup_source}]}

static func _packed_script_source(packed_pointer: int, file_offset: int) -> Dictionary:
	var bank := SCRIPT_FIRST_BANK + packed_pointer / 0x4000
	return _source(bank, 0x4000 + packed_pointer % 0x4000, file_offset)

static func _source_for_file_offset(file_offset: int) -> Dictionary:
	var bank := file_offset / 0x4000
	return _source(bank, 0x4000 + file_offset % 0x4000, file_offset)

static func _source(bank: int, cpu_address: int, file_offset: int) -> Dictionary:
	return {"bank": bank, "cpu_address": cpu_address, "rom_offset": file_offset}

static func _u16(bytes: PackedByteArray, offset: int) -> int:
	return int(bytes[offset]) | (int(bytes[offset + 1]) << 8)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
