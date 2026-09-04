extends SceneTree

const Effects = preload("res://godot/game/native_player_effects.gd")
const Inventory = preload("res://godot/game/inventory.gd")
const ItemDecoder = preload("res://godot/assets/ffa_item_decoder.gd")
const Mana = preload("res://godot/game/player_mana.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const Status = preload("res://godot/game/player_status.gd")
const Vitals = preload("res://godot/game/player_vitals.gd")
const Will = preload("res://godot/game/will_charge.gd")

const SCHEMA := "ffa.crystal-item-effect/v1"
const CASE_COUNT := 4

var _output: FileAccess

func _init() -> void:
	var options := _parse_args(OS.get_cmdline_user_args())
	if not options.ok:
		_fail(options.error)
		return
	var loaded_cases := _load_cases(options.guest)
	if not loaded_cases.ok:
		_fail(loaded_cases.error)
		return
	var rom := RomSource.load_base_rom()
	if not rom.ok:
		_fail(rom.error)
		return
	var tables := ItemDecoder.decode_tables(rom.bytes)
	if not tables.ok:
		_fail(tables.error)
		return
	_output = FileAccess.open(options.out, FileAccess.WRITE)
	if _output == null:
		_fail("cannot write native Crystal trace %s" % options.out)
		return
	_write({"record": "metadata", "schema": SCHEMA,
		"producer": "godot-native-crystal-item", "declared_cases": CASE_COUNT})
	for test_case: Dictionary in loaded_cases.cases:
		var result := _run_case(test_case, tables)
		if not result.ok:
			_fail("%s: %s" % [test_case.case_id, result.error])
			return
		_write(result.observation)
	_output.close()
	print("native Crystal oracle: %d/%d effect cases" % [loaded_cases.cases.size(), CASE_COUNT])
	quit(0)

func _run_case(test_case: Dictionary, tables: Dictionary) -> Dictionary:
	var item_id := int(test_case.item_id)
	if not tables.items.has(item_id):
		return _failure("decoded item table has no ID $%02x" % item_id)
	var inventory_result := Inventory.create(tables.items, tables.spells, tables.equipment)
	if not inventory_result.ok:
		return _failure(inventory_result.error)
	var inventory: RefCounted = inventory_result.inventory
	var given: Dictionary = inventory.give_item(item_id)
	if not given.ok or not given.added or not inventory.equip_item(item_id):
		return _failure("could not equip decoded item $%02x" % item_id)
	var will := Will.new(int(test_case.initial_charge), int(test_case.initial_subpoint))
	var random_table := PackedByteArray()
	random_table.resize(RandomState.TABLE_SIZE)
	var effects := Effects.new(inventory, tables.items, tables.spells, Vitals.new(1, 1),
		Mana.new(0, 0), Status.new(), RandomState.new(random_table, 0, 0), will)
	var effect: Dictionary = effects.use_equipped_item()
	var effect_ok := bool(effect.ok)
	var will_filled := effect_ok and bool(effect.get("will_filled", false))
	return {"ok": true, "observation": {
		"record": "case", "case_id": str(test_case.case_id), "item_id": item_id,
		"initial_charge": int(test_case.initial_charge),
		"initial_subpoint": int(test_case.initial_subpoint), "effect_ok": effect_ok,
		"will_filled": will_filled, "final_charge": will.charge,
		"final_subpoint": will.subpoint,
		"item_record_bytes": Array(tables.items[item_id].record_bytes),
		"native_item_consumed": inventory.equipped_item_id == Inventory.EMPTY_ID,
	}}

func _load_cases(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("cannot read guest Crystal trace %s" % path)
	var cases: Array[Dictionary] = []
	var metadata_count := 0
	var ids: Dictionary = {}
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var record: Variant = JSON.parse_string(line)
		if not record is Dictionary:
			return _failure("guest Crystal trace contains malformed JSON")
		if record.get("record", "") == "metadata":
			if record.get("schema", "") != SCHEMA or \
					record.get("producer", "") != "sameboy-byte-identical-guest":
				return _failure("guest Crystal trace has the wrong schema or producer")
			metadata_count += 1
			continue
		if record.get("record", "") != "case":
			return _failure("guest Crystal trace contains an unknown record")
		var case_id := str(record.get("case_id", ""))
		if case_id.is_empty() or ids.has(case_id):
			return _failure("guest trace has a missing or duplicate case ID")
		ids[case_id] = true
		cases.append(record)
	if metadata_count != 1 or cases.size() != CASE_COUNT:
		return _failure("guest trace contains %d metadata and %d/%d cases" %
			[metadata_count, cases.size(), CASE_COUNT])
	return {"ok": true, "cases": cases}

func _parse_args(arguments: PackedStringArray) -> Dictionary:
	var guest := ""
	var out := ""
	var index := 0
	while index < arguments.size():
		var argument := arguments[index]
		if argument not in ["--guest", "--out"] or index + 1 >= arguments.size():
			return _failure("usage: --guest <jsonl> --out <jsonl>")
		if argument == "--guest":
			guest = arguments[index + 1]
		else:
			out = arguments[index + 1]
		index += 2
	if guest.is_empty() or out.is_empty():
		return _failure("usage: --guest <jsonl> --out <jsonl>")
	return {"ok": true, "guest": guest, "out": out}

func _write(record: Dictionary) -> void:
	_output.store_line(JSON.stringify(record))

func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

func _fail(message: String) -> void:
	push_error(message)
	if _output != null:
		_output.close()
	quit(1)
