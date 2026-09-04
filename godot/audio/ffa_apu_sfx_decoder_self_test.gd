extends SceneTree

const Decoder = preload("res://godot/audio/ffa_apu_sfx_decoder.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var rom := PackedByteArray()
	rom.resize(0x40000)
	var unused_address := 0x7bd0
	_write_byte(rom, unused_address, 0)
	for table_address in [Decoder.CHANNEL_1_TABLE_ADDRESS, Decoder.CHANNEL_4_TABLE_ADDRESS]:
		for table_index in Decoder.REQUEST_COUNT:
			_write_word(rom, table_address + table_index * 2, unused_address)
	var pulse_address := 0x7c00
	var noise_address := 0x7c20
	_write_word(rom, Decoder.CHANNEL_1_TABLE_ADDRESS + 5 * 2, pulse_address)
	_write_word(rom, Decoder.CHANNEL_4_TABLE_ADDRESS + 5 * 2, noise_address)
	# Set loop count two, replay one pulse event, then terminate after the second iteration.
	_write_bytes(rom, pulse_address, PackedByteArray([
		0xf2, 2, 0x35, 0x00, 0xf7, 0xa0, 0x86,
		0xef, (pulse_address + 1) & 0xff, (pulse_address + 1) >> 8, 0,
	]))
	_write_bytes(rom, noise_address, PackedByteArray([3, 0x92, 0x08, 0]))
	var decoded: Dictionary = Decoder.decode(rom)
	_check(decoded.ok and decoded.request_count == Decoder.REQUEST_COUNT and
		decoded.programs.size() == Decoder.REQUEST_COUNT,
		"the decoder reports all 37 one-based requests")
	var status_program: Dictionary = decoded.programs.get(0x06, {})
	_check(status_program.get("total_ticks", -1) == 4 and status_program.channel_1.events.size() == 2 and
		status_program.channel_1.events[0].start_tick == 0 and
		status_program.channel_1.events[1].start_tick == 2 and
		status_program.channel_1.events[1].registers == PackedByteArray([0x35, 0x00, 0xf7, 0xa0, 0x86]) and
		status_program.channel_4.events.size() == 1 and status_program.channel_4.events[0].duration_ticks == 3,
		"SFX $06 expands loop control into contiguous channel register events")
	_check(Decoder.validate(decoded).is_empty(), "the decoded semantic bundle validates")
	var malformed: Dictionary = decoded.duplicate(true)
	malformed.programs[0x06].channel_1.events[1].start_tick = 3
	_check(not Decoder.validate(malformed).is_empty(),
		"validation rejects a gap in the source event timeline")
	var truncated := PackedByteArray()
	truncated.resize(0x3ffff)
	var rejected: Dictionary = Decoder.decode(truncated)
	_check(not rejected.ok and String(rejected.error).contains("needs"),
		"a truncated ROM is rejected with a measured byte denominator")
	for failure in _failures:
		push_error("FFA APU SFX decoder self-test: " + failure)
	if _failures.is_empty():
		print("FFA APU SFX decoder self-test: %d checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _write_byte(rom: PackedByteArray, address: int, value: int) -> void:
	rom[Decoder.ROM_BANK * 0x4000 + address - Decoder.BANK_ADDRESS_BEGIN] = value

func _write_word(rom: PackedByteArray, address: int, value: int) -> void:
	_write_byte(rom, address, value & 0xff)
	_write_byte(rom, address + 1, value >> 8)

func _write_bytes(rom: PackedByteArray, address: int, values: PackedByteArray) -> void:
	for index in values.size():
		_write_byte(rom, address + index, values[index])

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
