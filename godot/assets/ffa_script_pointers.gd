class_name FfaScriptPointers
extends RefCounted

## Resolves FFA SCRIPT_IDX entries and packed intra-script call addresses.
##
## Script-index consumers use bank08:$4f05; `sCALL` embeds the same bank/address packing in
## its two operands. Keeping both conversions here prevents decoders from diverging.

const POINTER_BANK := 0x08
const POINTER_CPU_ADDRESS := 0x4F05
const POINTER_FILE_OFFSET := POINTER_BANK * 0x4000 + (POINTER_CPU_ADDRESS - 0x4000)
const POINTER_COUNT := 1354
const FIRST_SCRIPT_BANK := 0x0D

static func source_for_index(rom: PackedByteArray, script_index: int) -> Dictionary:
	if script_index < 0 or script_index >= POINTER_COUNT:
		return _failure("script index %d is outside 0..%d" % [script_index, POINTER_COUNT - 1])
	var pointer_offset := POINTER_FILE_OFFSET + script_index * 2
	if pointer_offset + 2 > rom.size():
		return _failure("ROM has %d bytes; script-pointer table entry %d is incomplete" %
			[rom.size(), script_index])
	var source := source_for_packed_pointer(_u16(rom, pointer_offset), rom.size())
	if not source.ok:
		return _failure("script index %d: %s" % [script_index, source.error])
	source["script_index"] = script_index
	source["pointer_source"] = source_for_file_offset(pointer_offset)
	return source

static func source_for_packed_pointer(packed_pointer: int, rom_size: int) -> Dictionary:
	if packed_pointer < 0 or packed_pointer > 0xFFFF:
		return _failure("packed script pointer must be an unsigned word")
	var bank := FIRST_SCRIPT_BANK + packed_pointer / 0x4000
	var cpu_address := 0x4000 + packed_pointer % 0x4000
	var file_offset := bank * 0x4000 + (cpu_address - 0x4000)
	if file_offset < 0 or file_offset >= rom_size:
		return _failure("packed script pointer $%04x is outside the ROM" % packed_pointer)
	return {"ok": true, "bank": bank, "cpu_address": cpu_address, "rom_offset": file_offset,
		"packed_pointer": packed_pointer}

## `sCALL` writes the packed pointer in high-byte, low-byte order, unlike the little-endian
## SCRIPT_IDX table entries. Keep that byte order explicit at the call-site boundary.
static func source_for_call_operands(high_byte: int, low_byte: int, rom_size: int) -> Dictionary:
	if high_byte < 0 or high_byte > 0xFF or low_byte < 0 or low_byte > 0xFF:
		return _failure("sCALL operands must be unsigned bytes")
	return source_for_packed_pointer((high_byte << 8) | low_byte, rom_size)

static func source_for_file_offset(file_offset: int) -> Dictionary:
	var bank := file_offset / 0x4000
	return {"bank": bank, "cpu_address": 0x4000 + file_offset % 0x4000,
		"rom_offset": file_offset}

static func _u16(bytes: PackedByteArray, offset: int) -> int:
	return int(bytes[offset]) | (int(bytes[offset + 1]) << 8)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
