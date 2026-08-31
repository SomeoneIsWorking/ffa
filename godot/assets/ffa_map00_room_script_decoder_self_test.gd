extends SceneTree

const Decoder = preload("res://godot/assets/ffa_map00_room_script_decoder.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_truncated_rom()
	_test_real_rom_if_supplied()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_truncated_rom() -> void:
	_check(not Decoder.decode(PackedByteArray()).ok,
		"map $00 script decoder refuses a ROM without both required pointer tables")

func _test_real_rom_if_supplied() -> void:
	var loaded := RomSource.load_base_rom()
	_check(loaded.ok, "configured real ROM passes provisioning before map $00 script decoding")
	if not loaded.ok:
		return
	var decoded := Decoder.decode(loaded.bytes)
	_check(decoded.ok and Decoder.validate(decoded).is_empty(),
		"real ROM provides all 256 bounded map $00 room-script records: %s" %
		String(decoded.get("error", "validation failed")))
	if not decoded.ok:
		return
	var room_07_05: Dictionary = decoded.rooms[5 * Decoder.MAP_ROOM_WIDTH + 7]
	var room_09_06: Dictionary = decoded.rooms[6 * Decoder.MAP_ROOM_WIDTH + 9]
	_check(room_07_05.script_index == 0x40 and room_07_05.record_source.cpu_address == 0x4160 and
			room_07_05.script_index_source.cpu_address == 0x57AC and
			room_07_05.script_source.bank == 0x0D and room_07_05.script_source.cpu_address == 0x43DF and
			room_07_05.npc_type_candidates.size() == 1 and
			room_07_05.npc_type_candidates[0].conditions == PackedByteArray([0x87]) and
			int(room_07_05.npc_type_candidates[0].table_index) == 0 and
			room_07_05.npc_type_candidates[0].spawn_columns == PackedByteArray([0, 1]),
		"room 07,05 preserves guarded table-zero setup and both source spawn-column calls")
	_check(room_09_06.script_index == 0x43 and room_09_06.npc_type_candidates.size() == 1 and
			room_09_06.npc_type_candidates[0].conditions == PackedByteArray([0x87]) and
			int(room_09_06.npc_type_candidates[0].table_index) == 1 and
			room_09_06.npc_type_candidates[0].spawn_columns == PackedByteArray([0, 1]),
		"room 09,06 independently resolves script-0043's guarded setup and spawn calls")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
