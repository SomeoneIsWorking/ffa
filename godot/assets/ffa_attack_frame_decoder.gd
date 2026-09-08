class_name FfaAttackFrameDecoder
extends RefCounted

## Production decoder for FFA's immutable player attack-frame definitions.
##
## bank01:$5b6d (playerUseWeaponOrItem) reads the attack-frame header at the selected pointer.
## The base sword frame is bank01:$60ff, selected by the first entry in weaponAnimations at
## bank01:$5dcd. The item/spell menu subtracts one from the public equipped ID before indexing
## itemAnimations at bank01:$5ddd. The labelled table has 64 bytes, while the valid final item ID
## `$41` linearly reads the following zero byte; every selected nonzero frame is retained with its
## directional attack programs. Each program is a source sequence of `[control, sprite, y, x]`
## records addressed at the sprite byte; sprite zero ends the sequence. The active attack timeline
## belongs to the game layer.

const FRAME_FIXED_BYTES: int = 10
const DIRECTIONAL_STREAM_COUNT: int = 16
const FRAME_BYTES: int = FRAME_FIXED_BYTES + DIRECTIONAL_STREAM_COUNT * 2
const PROGRAM_RECORD_BYTES: int = 4
const SWORD_FRAME_OFFSET: int = 0x60FF
const ITEM_ANIMATIONS_OFFSET: int = 0x5DDD
const ITEM_ANIMATION_TABLE_BYTES: int = 64
const PUBLIC_ITEM_OR_SPELL_COUNT: int = 65
const ATTACK_FRAME_TABLE_OFFSET: int = 0x5E1D
const ATTACK_FRAME_TYPE_COUNT: int = 96
const FIRE_HOMING_PATTERN_TABLE_OFFSET: int = 0x5EDD
const FIRE_HOMING_PATTERN_COUNT: int = 16
const FIRE_HOMING_MAX_PATTERN_STEPS: int = 64
const CONTROL_SPAWNS_FOLLOW_UP_FRAME: int = 0x08
const FOLLOW_UP_FRAME_DELTA: int = 0x10
const FIRE_AUTO_TARGET_ANIMATION_TYPE: int = 0x1C

static func decode_sword_frame(rom: PackedByteArray) -> Dictionary:
	return decode_frame(rom, SWORD_FRAME_OFFSET)

## Decode bank01:$5edd's sixteen null-terminated E/D motion patterns used by Fire state 6. The
## private asset bundle keeps the derived steps, never the ROM bytes or a guessed procedural curve.
static func decode_fire_homing_patterns(rom: PackedByteArray) -> Dictionary:
	var table_end := FIRE_HOMING_PATTERN_TABLE_OFFSET + FIRE_HOMING_PATTERN_COUNT * 2
	if table_end > rom.size():
		return _failure("ROM has %d bytes; Fire homing pointer table needs bytes $%x..$%x" %
			[rom.size(), FIRE_HOMING_PATTERN_TABLE_OFFSET, table_end - 1])
	var patterns: Array[Dictionary] = []
	for pattern_index in FIRE_HOMING_PATTERN_COUNT:
		var pointer_offset := FIRE_HOMING_PATTERN_TABLE_OFFSET + pattern_index * 2
		var cpu_address := int(rom[pointer_offset]) | (int(rom[pointer_offset + 1]) << 8)
		if cpu_address < 0x4000 or cpu_address >= 0x8000:
			return _failure("Fire homing pattern %d points outside bank 01: $%04x" %
				[pattern_index, cpu_address])
		var decoded := _decode_fire_homing_pattern(rom, cpu_address, pattern_index)
		if not decoded.ok:
			return decoded
		patterns.append(decoded)
	return {"ok": true, "source": {"bank": 0x01, "cpu_address": FIRE_HOMING_PATTERN_TABLE_OFFSET,
		"rom_offset": FIRE_HOMING_PATTERN_TABLE_OFFSET}, "patterns": patterns}

## Decode the menu-selected source attack families for public spell/item IDs 1..$41. The source
## subtracts one before indexing itemAnimations, so this result is keyed by the public ID rather
## than exposing a caller-specific table index. The last public ID preserves the source's adjacent
## zero byte read after the 64-byte labelled table.
static func decode_item_animation_set(rom: PackedByteArray) -> Dictionary:
	var selection_end := ITEM_ANIMATIONS_OFFSET + PUBLIC_ITEM_OR_SPELL_COUNT
	if selection_end > rom.size():
		return _failure("ROM has %d bytes; item/spell animation selection needs bytes $%x..$%x" %
			[rom.size(), ITEM_ANIMATIONS_OFFSET, selection_end - 1])
	var animation_types: Dictionary = {}
	var frames: Dictionary = {}
	var pending_types: Array[int] = []
	for table_index in PUBLIC_ITEM_OR_SPELL_COUNT:
		var public_id := table_index + 1
		var animation_type: int = rom[ITEM_ANIMATIONS_OFFSET + table_index]
		animation_types[public_id] = animation_type
		if animation_type == 0:
			continue
		pending_types.append(animation_type)
	while not pending_types.is_empty():
		var animation_type: int = pending_types.pop_back()
		if frames.has(animation_type):
			continue
		var decoded := decode_animation_frame(rom, animation_type)
		if not decoded.ok:
			return _failure("attack frame type $%02x: %s" % [animation_type, decoded.error])
		frames[animation_type] = decoded
		# Fire's collision handler calls call_01_5c9f from the auto-target family, which
		# requests its terminal family even though the auto-target records have no bit-3
		# follow-up control. Retain that runtime-requested frame for the shipping bundle.
		if animation_type == FIRE_AUTO_TARGET_ANIMATION_TYPE:
			pending_types.append(animation_type + FOLLOW_UP_FRAME_DELTA)
		for program in decoded.programs:
			for record in program.records:
				if (int(record.control) & CONTROL_SPAWNS_FOLLOW_UP_FRAME) == 0:
					continue
				var follow_up_type := animation_type + FOLLOW_UP_FRAME_DELTA
				if follow_up_type >= ATTACK_FRAME_TYPE_COUNT:
					return _failure("attack frame type $%02x requests out-of-range follow-up type $%02x" %
						[animation_type, follow_up_type])
				pending_types.append(follow_up_type)
	return {"ok": true, "source": {"bank": 0x01, "cpu_address": ITEM_ANIMATIONS_OFFSET,
		"rom_offset": ITEM_ANIMATIONS_OFFSET}, "animation_types": animation_types, "frames": frames}

## Decode one entry from the 96-pointer attackFrames table at bank01:$5e1d. All nonzero table
## pointers are bank-01 CPU addresses, which equal their offsets in the 256 KiB base ROM image.
static func decode_animation_frame(rom: PackedByteArray, animation_type: int) -> Dictionary:
	if animation_type < 0 or animation_type >= ATTACK_FRAME_TYPE_COUNT:
		return _failure("attack frame type $%02x is outside the %d-entry source table" %
			[animation_type, ATTACK_FRAME_TYPE_COUNT])
	var pointer_offset := ATTACK_FRAME_TABLE_OFFSET + animation_type * 2
	if pointer_offset + 2 > rom.size():
		return _failure("ROM has %d bytes; attack frame pointer $%02x needs bytes $%x..$%x" %
			[rom.size(), animation_type, pointer_offset, pointer_offset + 1])
	var cpu_address := int(rom[pointer_offset]) | (int(rom[pointer_offset + 1]) << 8)
	if cpu_address < 0x4000 or cpu_address >= 0x8000:
		return _failure("attack frame type $%02x points outside bank 01: $%04x" %
			[animation_type, cpu_address])
	var frame := decode_frame(rom, cpu_address)
	if not frame.ok:
		return frame
	var programs: Array = []
	for stream_offset in frame.stream_offsets:
		var program := decode_program(rom, stream_offset)
		if not program.ok:
			return _failure("attack frame type $%02x program $%04x: %s" %
				[animation_type, stream_offset, program.error])
		programs.append(program)
	frame["animation_type"] = animation_type
	frame["source_cpu_address"] = cpu_address
	frame["programs"] = programs
	return frame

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

## The source pointer addresses the sprite byte, so its preceding byte is the first control byte.
## `attackObjectFunctionNormal` tests that sprite byte for zero before reading the following signed
## Y/X offsets; it never consumes the two bytes after the zero terminator.
static func decode_program(rom: PackedByteArray, sprite_offset: int, max_records: int = 128) -> Dictionary:
	if max_records <= 0:
		return _failure("attack program record limit must be positive")
	if sprite_offset < 1 or sprite_offset >= rom.size():
		return _failure("ROM has %d bytes; attack program sprite byte $%x is outside the image" %
			[rom.size(), sprite_offset])
	var records: Array[Dictionary] = []
	var cursor := sprite_offset
	for _record_index in max_records:
		if cursor + 2 >= rom.size():
			return _failure("ROM has %d bytes; attack program record at $%x is truncated" %
				[rom.size(), cursor - 1])
		var sprite_selector: int = rom[cursor]
		if sprite_selector == 0:
			return {"ok": true, "sprite_offset": sprite_offset, "records": records,
				"terminator_offset": cursor, "terminator_control": rom[cursor - 1]}
		records.append({
			"control": rom[cursor - 1],
			"sprite_selector": sprite_selector,
			"source_y_offset": _signed_byte(rom[cursor + 1]),
			"source_x_offset": _signed_byte(rom[cursor + 2]),
		})
		cursor += PROGRAM_RECORD_BYTES
	return _failure("attack program at $%x exceeded the %d-record limit" % [sprite_offset, max_records])

## The private bundle retains decoded programs, not raw ROM bytes. Validate the exact boundary a
## runtime executor relies on before accepting a cached asset envelope.
static func validate_program(program: Variant) -> String:
	if not program is Dictionary or not program.get("ok", false):
		return "attack program is missing"
	if int(program.get("sprite_offset", -1)) < 1 or int(program.get("terminator_offset", -1)) < 1:
		return "attack program source bounds are invalid"
	var records: Variant = program.get("records", [])
	if not records is Array:
		return "attack program records are missing"
	for record in records:
		if not record is Dictionary or int(record.get("sprite_selector", 0)) == 0:
			return "attack program has an invalid sprite record"
		for field in ["control", "source_y_offset", "source_x_offset"]:
			if typeof(record.get(field)) != TYPE_INT:
				return "attack program record %s is not an integer" % field
	return ""

static func validate_fire_homing_patterns(value: Variant) -> String:
	if not value is Dictionary or not value.get("ok", false):
		return "Fire homing pattern set is missing"
	var patterns: Variant = value.get("patterns", [])
	if not patterns is Array or patterns.size() != FIRE_HOMING_PATTERN_COUNT:
		return "Fire homing pattern count is not %d" % FIRE_HOMING_PATTERN_COUNT
	for pattern_index in patterns.size():
		var pattern: Variant = patterns[pattern_index]
		if not pattern is Dictionary or not pattern.get("ok", false):
			return "Fire homing pattern %d is invalid" % pattern_index
		var steps: Variant = pattern.get("steps", [])
		if not steps is Array or steps.is_empty() or steps.size() > FIRE_HOMING_MAX_PATTERN_STEPS:
			return "Fire homing pattern %d has an invalid step count" % pattern_index
		for step in steps:
			if not step is Vector2i or step.x < 0 or step.x > 0xff or step.y < 0 or step.y > 0xff:
				return "Fire homing pattern %d has invalid E/D bytes" % pattern_index
	return ""

static func _decode_fire_homing_pattern(rom: PackedByteArray, cpu_address: int,
		pattern_index: int) -> Dictionary:
	var steps: Array[Vector2i] = []
	var cursor := cpu_address
	for _step_index in FIRE_HOMING_MAX_PATTERN_STEPS:
		if cursor + 2 > rom.size():
			return _failure("Fire homing pattern %d at $%04x is truncated before its $0000 terminator" %
				[pattern_index, cpu_address])
		var step := Vector2i(int(rom[cursor]), int(rom[cursor + 1]))
		cursor += 2
		if step == Vector2i.ZERO:
			if steps.is_empty():
				return _failure("Fire homing pattern %d has no motion step before its terminator" % pattern_index)
			return {"ok": true, "source_cpu_address": cpu_address, "rom_offset": cpu_address,
				"steps": steps}
		steps.append(step)
	return _failure("Fire homing pattern %d exceeds %d steps without a $0000 terminator" %
		[pattern_index, FIRE_HOMING_MAX_PATTERN_STEPS])

static func _signed_byte(value: int) -> int:
	return value - 0x100 if value >= 0x80 else value

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
