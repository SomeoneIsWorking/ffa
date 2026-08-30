class_name FfaProgressionDecoder
extends RefCounted

## Initialization-only decoder for FFA's level thresholds and growth-choice rows.
##
## xpPerLevelTable is bank 08:$4dd6 and contains 101 big-endian 24-bit values:
## indexes $00..$63 plus the $0fffff terminal value read after the level-99 cap.
## levelUpStatChoices is bank 02:$5cfe and contains four Stamina/Power/Wisdom/Will rows.

const XP_TABLE_BANK: int = 0x08
const XP_TABLE_CPU_ADDRESS: int = 0x4DD6
const XP_TABLE_FILE_OFFSET: int = 0x20DD6
const XP_THRESHOLD_COUNT: int = 101
const XP_THRESHOLD_BYTES: int = 3
const XP_TERMINAL: int = 0x0FFFFF

const CHOICE_TABLE_BANK: int = 0x02
const CHOICE_TABLE_CPU_ADDRESS: int = 0x5CFE
const CHOICE_TABLE_FILE_OFFSET: int = 0x9CFE
const CHOICE_COUNT: int = 4
const STAT_COUNT: int = 4

static func decode(rom: PackedByteArray) -> Dictionary:
	var xp_end := XP_TABLE_FILE_OFFSET + XP_THRESHOLD_COUNT * XP_THRESHOLD_BYTES
	var choice_end := CHOICE_TABLE_FILE_OFFSET + CHOICE_COUNT * STAT_COUNT
	if xp_end > rom.size() or choice_end > rom.size():
		return _failure("ROM has %d bytes; progression tables need bytes through $%x" %
			[rom.size(), maxi(xp_end, choice_end) - 1])
	var thresholds: Array[int] = []
	for index in XP_THRESHOLD_COUNT:
		var offset := XP_TABLE_FILE_OFFSET + index * XP_THRESHOLD_BYTES
		thresholds.append((int(rom[offset]) << 16) | (int(rom[offset + 1]) << 8) |
			int(rom[offset + 2]))
	if thresholds[0] != 0 or thresholds[1] != 16:
		return _failure("FFA XP table must begin with thresholds 0 and 16")
	for index in range(1, thresholds.size()):
		if thresholds[index] <= thresholds[index - 1]:
			return _failure("FFA XP threshold %d is not strictly increasing" % index)
	if thresholds[-1] != XP_TERMINAL:
		return _failure("FFA XP table terminal must be $%06x" % XP_TERMINAL)

	var choices: Array[Array] = []
	for choice_index in CHOICE_COUNT:
		var row: Array[int] = []
		var offset := CHOICE_TABLE_FILE_OFFSET + choice_index * STAT_COUNT
		for stat_index in STAT_COUNT:
			row.append(int(rom[offset + stat_index]))
		if row.reduce(func(sum: int, value: int) -> int: return sum + value, 0) != 4 or \
				row.max() != 2 or row.min() != 0:
			return _failure("FFA growth choice %d has an invalid stat-delta shape" % choice_index)
		choices.append(row)
	return {
		"ok": true,
		"thresholds": thresholds,
		"choices": choices,
		"sources": {
			"thresholds": {"bank": XP_TABLE_BANK, "cpu_address": XP_TABLE_CPU_ADDRESS,
				"rom_offset": XP_TABLE_FILE_OFFSET},
			"choices": {"bank": CHOICE_TABLE_BANK, "cpu_address": CHOICE_TABLE_CPU_ADDRESS,
				"rom_offset": CHOICE_TABLE_FILE_OFFSET},
		},
	}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
