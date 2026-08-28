class_name FfaItemDecoder
extends RefCounted

## Initialization-only decoder for FFA's item, spell, and equipment records.
##
## The source tables are bank 02 data: itemDataTable at 02:$5e5a,
## spellDataTable at 02:$5dda, and equipmentDataTable at 02:$61ea.  A
## bank-02 CPU address maps to the corresponding file offset by subtracting
## $4000 and adding the 16 KiB bank prefix ($4000), so these addresses are
## also the fixed offsets in the 256 KiB base image.
##
## Spell IDs are $01..$08 and unified item IDs are $09..$41.  FFA stores the
## multi-use marker in bit 7 of an item slot, so the definition decoder returns
## that policy while FfaInventory owns the encoded slot values.

const TABLE_BANK: int = 0x02
const ITEM_TABLE_CPU_ADDRESS: int = 0x5E5A
const ITEM_TABLE_FILE_OFFSET: int = 0x9E5A
const ITEM_RECORD_COUNT: int = 57
const ITEM_FIRST_ID: int = 9
const SPELL_TABLE_CPU_ADDRESS: int = 0x5DDA
const SPELL_TABLE_FILE_OFFSET: int = 0x9DDA
const SPELL_RECORD_COUNT: int = 8
const EQUIPMENT_TABLE_CPU_ADDRESS: int = 0x61EA
const EQUIPMENT_TABLE_FILE_OFFSET: int = 0xA1EA
const EQUIPMENT_RECORD_COUNT: int = 46
const RECORD_BYTES: int = 0x10

const MULTI_USE_FLAG: int = 0x80
const USABLE_FLAG: int = 0x80
const EQUIPMENT_CATEGORY_MASK: int = 0x0F
const DEFAULT_AMOUNT_MASK: int = 0x70

static func decode_tables(rom: PackedByteArray) -> Dictionary:

	var items := _decode_table(rom, ITEM_TABLE_FILE_OFFSET, ITEM_TABLE_CPU_ADDRESS,
		ITEM_RECORD_COUNT, "item", ITEM_FIRST_ID)
	if not items.ok:
		return items
	var spells := _decode_table(rom, SPELL_TABLE_FILE_OFFSET, SPELL_TABLE_CPU_ADDRESS,
		SPELL_RECORD_COUNT, "spell", 1)
	if not spells.ok:
		return spells
	var equipment := _decode_table(rom, EQUIPMENT_TABLE_FILE_OFFSET, EQUIPMENT_TABLE_CPU_ADDRESS,
		EQUIPMENT_RECORD_COUNT, "equipment", 1)
	if not equipment.ok:
		return equipment
	return {
		"ok": true,
		"items": items.records,
		"spells": spells.records,
		"equipment": equipment.records,
	}

static func decode_item(rom: PackedByteArray, inventory_id: int) -> Dictionary:
	var tables := decode_tables(rom)
	if not tables.ok:
		return tables
	if not tables.items.has(inventory_id):
		return _failure("item ID %d is outside the unified item range" % inventory_id)
	return {"ok": true, "record": tables.items[inventory_id]}

static func decode_equipment(rom: PackedByteArray, inventory_id: int) -> Dictionary:
	var tables := decode_tables(rom)
	if not tables.ok:
		return tables
	if not tables.equipment.has(inventory_id):
		return _failure("equipment ID %d is outside the one-based equipment table" % inventory_id)
	return {"ok": true, "record": tables.equipment[inventory_id]}

static func _decode_table(rom: PackedByteArray, file_offset: int, cpu_address: int,
		record_count: int, label: String, first_inventory_id: int) -> Dictionary:
	if record_count <= 0:
		return _failure("%s table has no records" % label)
	var table_end := file_offset + record_count * RECORD_BYTES
	if file_offset < 0 or table_end > rom.size():
		return _failure("ROM has %d bytes; %s table needs bytes $%x..$%x" %
			[rom.size(), label, file_offset, table_end - 1])
	var records: Dictionary = {}
	for table_index in record_count:
		var offset := file_offset + table_index * RECORD_BYTES
		var record: PackedByteArray = rom.slice(offset, offset + RECORD_BYTES)
		if record[0] != table_index:
			return _failure("%s table record %d has source ID $%02x" %
				[label, table_index, record[0]])
		var inventory_id := first_inventory_id + table_index
		records[inventory_id] = {
			"inventory_id": inventory_id,
			"table_index": table_index,
			"source": {
				"bank": TABLE_BANK,
				"cpu_address": cpu_address + table_index * RECORD_BYTES,
				"rom_offset": offset,
			},
			"record_bytes": record,
			"mana_cost": record[9] & 0x1F,
			"multi_use": (record[9] & MULTI_USE_FLAG) != 0,
			"usable": (record[10] & USABLE_FLAG) != 0,
			"category_flags": record[10] & EQUIPMENT_CATEGORY_MASK,
			"element_mask": record[11],
			"bonus_mask": record[12],
			"power": record[13],
			"price": _read_u16(record[14], record[15]),
			"default_amount": (record[10] & DEFAULT_AMOUNT_MASK) >> 4,
		}
	return {"ok": true, "records": records}

static func _read_u16(low: int, high: int) -> int:
	return low | (high << 8)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
