class_name FfaAttackFrameDecoder
extends RefCounted

## Production decoder for FFA's immutable weapon-frame definitions.
##
## bank01:$5b6d (playerUseWeaponOrItem) reads the attack-frame header at the selected pointer.
## The base sword frame is bank01:$60ff, selected by the first entry in weaponAnimations at
## bank01:$5dcd. Header bytes and directional stream pointers are retained as one definition; the
## active attack timeline belongs to the game layer.

const FRAME_FIXED_BYTES: int = 10
const DIRECTIONAL_STREAM_COUNT: int = 16
const FRAME_BYTES: int = FRAME_FIXED_BYTES + DIRECTIONAL_STREAM_COUNT * 2
const STREAM_RECORD_BYTES: int = 4
const SWORD_FRAME_OFFSET: int = 0x60FF

static func decode_sword_frame(rom: PackedByteArray) -> Dictionary:
	return decode_frame(rom, SWORD_FRAME_OFFSET)

static func decode_frame(rom: PackedByteArray, offset: int) -> Dictionary:
	if offset < 0 or offset + FRAME_BYTES > rom.size():
		return _failure("ROM has %d bytes; attack frame needs bytes $%x..$%x" %
			[rom.size(), offset, offset + FRAME_BYTES - 1])
	var stream_offsets: Array[int] = []
	for stream_index in DIRECTIONAL_STREAM_COUNT:
		var pointer := offset + FRAME_FIXED_BYTES + stream_index * 2
		stream_offsets.append(rom[pointer] | (rom[pointer + 1] << 8))
	return {
		"ok": true,
		"rom_offset": offset,
		"speed_ticks": rom[offset],
		"collision_flags": rom[offset + 1],
		"metasprite_row": rom[offset + 2],
		"object_id": rom[offset + 3],
		"range_pixels": rom[offset + 4],
		"reserved": rom[offset + 5],
		"graphics_pointer": rom[offset + 6] | (rom[offset + 7] << 8),
		"tile_mapping_pointer": rom[offset + 8] | (rom[offset + 9] << 8),
		"stream_offsets": stream_offsets,
	}

static func decode_stream(rom: PackedByteArray, present_offset: int, max_records: int = 128) -> Dictionary:
	if max_records <= 0:
		return _failure("attack stream record limit must be positive")
	if present_offset < 1 or present_offset >= rom.size():
		return _failure("ROM has %d bytes; attack stream present byte $%x is outside the image" %
			[rom.size(), present_offset])
	var records: Array[Dictionary] = []
	var cursor := present_offset
	for _record_index in max_records:
		if cursor + 2 >= rom.size():
			return _failure("ROM has %d bytes; attack stream record at $%x is truncated" %
				[rom.size(), cursor - 1])
		var present := rom[cursor]
		if present == 0:
			return {"ok": true, "present_offset": present_offset, "records": records}
		records.append({
			"control": rom[cursor - 1],
			"present": present,
			"source_y_offset": _signed_byte(rom[cursor + 1]),
			"source_x_offset": _signed_byte(rom[cursor + 2]),
		})
		cursor += STREAM_RECORD_BYTES
	return _failure("attack stream at $%x exceeded the %d-record limit" % [present_offset, max_records])

static func _signed_byte(value: int) -> int:
	return value - 0x100 if value >= 0x80 else value

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
