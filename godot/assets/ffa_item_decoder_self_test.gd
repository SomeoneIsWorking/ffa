extends SceneTree

const Decoder = preload("res://godot/assets/ffa_item_decoder.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	var rom_path := OS.get_environment("GODOT_FFA_ROM").strip_edges()
	if rom_path.is_empty():
		print("FFA item decoder self-test: real ROM not supplied; integration case not attempted")
		quit(0)
		return
	var rom := FileAccess.get_file_as_bytes(rom_path)
	var tables := Decoder.decode_tables(rom)
	_check(tables.ok, "supplied FFA ROM decodes item, spell, and equipment tables")
	if tables.ok:
		_check(tables.items.size() == Decoder.ITEM_RECORD_COUNT and
			tables.spells.size() == Decoder.SPELL_RECORD_COUNT and
			tables.equipment.size() == Decoder.EQUIPMENT_RECORD_COUNT,
			"decoder reports all three complete FFA table counts")
		var cure: Dictionary = tables.items[Decoder.ITEM_FIRST_ID]
		_check(cure.source.bank == Decoder.TABLE_BANK and cure.source.cpu_address == 0x5E5A and
			cure.source.rom_offset == Decoder.ITEM_TABLE_FILE_OFFSET and
			cure.record_bytes.size() == Decoder.RECORD_BYTES,
			"Cure retains the bank, CPU address, file offset, and copied record bytes")
		_check(cure.multi_use and cure.usable and cure.default_amount == 2 and cure.power == 0 and
			cure.price == 0x28, "Cure preserves FFA multi-use, usability, amount, and price fields")
		var broad_sword: Dictionary = tables.equipment[1]
		_check(broad_sword.source.cpu_address == Decoder.EQUIPMENT_TABLE_CPU_ADDRESS and
			broad_sword.power == 4 and broad_sword.category_flags == 1,
			"Broad Sword decodes as the first weapon equipment record")
		_check(tables.spells[1].source.cpu_address == Decoder.SPELL_TABLE_CPU_ADDRESS,
			"Cure spell source address remains the first spell record")
	var bad_item := Decoder.decode_item(rom, Decoder.ITEM_FIRST_ID - 1)
	_check(not bad_item.ok, "item ID before the unified item range is rejected")
	var bad_equipment := Decoder.decode_equipment(rom, Decoder.EQUIPMENT_RECORD_COUNT + 1)
	_check(not bad_equipment.ok, "equipment ID beyond the table is rejected")
	var truncated := rom.slice(0, Decoder.EQUIPMENT_TABLE_FILE_OFFSET)
	_check(not Decoder.decode_tables(truncated).ok, "truncated ROM is rejected before table reads")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
