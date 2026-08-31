extends SceneTree

const Decoder = preload("res://godot/assets/ffa_npc_spawn_decoder.gd")
const RoomSpawns = preload("res://godot/game/native_room_npc_spawns.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_synthetic_activation()
	_test_real_rom_if_supplied()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_synthetic_activation() -> void:
	var rom := PackedByteArray()
	rom.resize(Decoder.TABLE_FILE_OFFSET + Decoder.ROW_COUNT * Decoder.ROW_BYTES)
	rom[Decoder.TABLE_BANK * 0x4000] = 1
	rom[Decoder.TABLE_BANK * 0x4000 + 1] = 1
	rom[Decoder.TABLE_BANK * 0x4000 + Decoder.LOCATION_OFFSET] = Decoder.RANDOM_LOCATION
	rom[Decoder.TABLE_BANK * 0x4000 + Decoder.LOCATION_OFFSET + 1] = Decoder.RANDOM_LOCATION
	for row in Decoder.ROW_COUNT:
		for column in Decoder.COLUMNS_PER_ROW:
			var pointer_offset := Decoder.TABLE_FILE_OFFSET + row * Decoder.ROW_BYTES + column * 2
			rom[pointer_offset] = 0x00
			rom[pointer_offset + 1] = 0x40
	var decoded := Decoder.decode(rom)
	_check(decoded.ok and Decoder.validate(decoded).is_empty(),
		"bounded table decoder accepts all 109 three-column source rows")
	_check(decoded.ok and decoded.rows[0][0].min_count == 1 and decoded.rows[0][0].max_count == 1 and
			decoded.rows[0][0].random_location and decoded.rows[0][0].locations.is_empty(),
		"bounded table decoder retains each column's count range and random-location sentinel")
	var malformed := Decoder.decode(PackedByteArray())
	_check(not malformed.ok, "bounded table decoder rejects a truncated ROM")
	if not decoded.ok:
		return
	for column in Decoder.COLUMNS_PER_ROW:
		var choices: PackedByteArray = decoded.rows[0][column].choices
		choices[0] = 0x10 + column * 4
		choices[1] = 0x11 + column * 4
		choices[2] = 0x12 + column * 4
		choices[3] = 0x13 + column * 4
	var random_table := PackedByteArray()
	for index in 256:
		random_table.append(index)
	var random := RandomState.new(random_table, 0, 200)
	var owner := RoomSpawns.new(decoded, random)
	var activated := owner.activate(0)
	_check(activated.ok and activated.random_bytes == PackedByteArray([201, 202, 203]) and
		activated.spawn_types == PackedByteArray([0x11, 0x16, 0x1b]),
		"activation consumes one shared RNG byte per source column and masks only its low two bits")
	var current := owner.current_types()
	_check(current.ok and current.table_index == 0 and current.spawn_types == activated.spawn_types,
		"room-local selected types remain available after activation")
	owner.clear()
	_check(not owner.current_types().ok, "clearing a room removes its chest-selection provenance")
	_check(not owner.activate(Decoder.ROW_COUNT).ok, "activation rejects an out-of-range script operand")

func _test_real_rom_if_supplied() -> void:
	var loaded := RomSource.load_base_rom()
	_check(loaded.ok, "configured real ROM passes provisioning before NPC spawn decoding")
	if not loaded.ok:
		return
	var decoded := Decoder.decode(loaded.bytes)
	_check(decoded.ok and Decoder.validate(decoded).is_empty(),
		"real ROM provides all 109 bounded NPC spawn rows: %s" %
		String(decoded.get("error", "validation failed")))
	if not decoded.ok:
		return
	_check(decoded.source.bank == 3 and decoded.source.cpu_address == 0x7142 and
		decoded.rows[0][0].source.cpu_address == 0x7440 and
		decoded.rows[0][1].source.cpu_address == 0x7448 and
		decoded.rows[0][2].source.cpu_address == 0x7518 and
		decoded.rows[0][0].choices == PackedByteArray([0x10, 0x10, 0x10, 0x10]) and
		decoded.rows[0][0].min_count == 1 and decoded.rows[0][0].max_count == 2 and
		decoded.rows[0][0].random_location and decoded.rows[0][0].locations.is_empty() and
		decoded.rows[0][1].choices == PackedByteArray([0x11, 0x11, 0x11, 0x11]) and
		decoded.rows[0][2].choices == PackedByteArray([0x5e, 0x5e, 0x5e, 0x5e]),
		"real row zero preserves Chibidevil, Rabite, and Water Demon choices from bank03")
	_check(decoded.rows[108][0].min_count == 3 and decoded.rows[108][0].max_count == 3 and
		decoded.rows[108][0].random_location and decoded.rows[108][0].locations == [Vector2i(4, 9)],
		"source placement may switch from fixed pairs to the random sentinel for remaining spawned NPCs")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
