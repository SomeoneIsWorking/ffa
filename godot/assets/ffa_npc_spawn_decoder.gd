class_name FfaNpcSpawnDecoder
extends RefCounted

## Decoder for the immutable three-column NPCSpawnPointers table at bank03:$7142.
##
## `setNpcSpawnTable` selects one row through sSET_NPC_TYPES, then consumes one random byte
## per column and masks its low two bits to choose an actor ID.  Room scripts and authored
## placements remain responsible for deciding when a row is activated; this decoder only retains
## the bounded source choices needed by that transaction.

const TABLE_BANK := 0x03
const TABLE_CPU_ADDRESS := 0x7142
const TABLE_FILE_OFFSET := TABLE_BANK * 0x4000 + (TABLE_CPU_ADDRESS - 0x4000)
const ROW_COUNT := 109
const COLUMNS_PER_ROW := 3
const POINTER_BYTES := 2
const ROW_BYTES := COLUMNS_PER_ROW * POINTER_BYTES
const CHOICE_OFFSET := 2
const CHOICE_COUNT := 4

static func decode(rom: PackedByteArray) -> Dictionary:
	var table_end := TABLE_FILE_OFFSET + ROW_COUNT * ROW_BYTES
	if table_end > rom.size():
		return _failure("ROM has %d bytes; NPC spawn pointers need bytes $%x..$%x" %
			[rom.size(), TABLE_FILE_OFFSET, table_end - 1])
	var rows: Array = []
	for row_index in ROW_COUNT:
		var row_offset := TABLE_FILE_OFFSET + row_index * ROW_BYTES
		var columns: Array = []
		for column_index in COLUMNS_PER_ROW:
			var pointer_offset := row_offset + column_index * POINTER_BYTES
			var cpu_address := int(rom[pointer_offset]) | (int(rom[pointer_offset + 1]) << 8)
			if cpu_address < 0x4000 or cpu_address >= 0x8000:
				return _failure("NPC spawn row %d column %d pointer $%04x is outside bank $03" %
					[row_index, column_index, cpu_address])
			var option_offset := TABLE_BANK * 0x4000 + (cpu_address - 0x4000) + CHOICE_OFFSET
			if option_offset + CHOICE_COUNT > rom.size():
				return _failure("NPC spawn row %d column %d options exceed the ROM" %
					[row_index, column_index])
			columns.append({"source": {"bank": TABLE_BANK, "cpu_address": cpu_address,
				"rom_offset": option_offset - CHOICE_OFFSET},
				"choices": rom.slice(option_offset, option_offset + CHOICE_COUNT)})
		rows.append(columns)
	return {"ok": true, "source": {"bank": TABLE_BANK, "cpu_address": TABLE_CPU_ADDRESS,
		"rom_offset": TABLE_FILE_OFFSET}, "rows": rows}

static func validate(decoded: Variant) -> String:
	if not decoded is Dictionary:
		return "NPC spawn table is missing"
	var rows: Variant = decoded.get("rows", [])
	if not rows is Array or rows.size() != ROW_COUNT:
		return "NPC spawn table row count is not %d" % ROW_COUNT
	for row_index in rows.size():
		var columns: Variant = rows[row_index]
		if not columns is Array or columns.size() != COLUMNS_PER_ROW:
			return "NPC spawn row %d column count is not %d" % [row_index, COLUMNS_PER_ROW]
		for column_index in columns.size():
			var column: Variant = columns[column_index]
			if not column is Dictionary:
				return "NPC spawn row %d column %d is malformed" % [row_index, column_index]
			var choices: Variant = column.get("choices", PackedByteArray())
			if not choices is PackedByteArray or choices.size() != CHOICE_COUNT:
				return "NPC spawn row %d column %d choice count is not %d" % [row_index,
					column_index, CHOICE_COUNT]
	return ""

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
