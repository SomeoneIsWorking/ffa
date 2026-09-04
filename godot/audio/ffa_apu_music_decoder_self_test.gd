extends SceneTree

const Decoder = preload("res://godot/audio/ffa_apu_music_decoder.gd")

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	var rom := PackedByteArray()
	rom.resize(0x40000)
	for index in Decoder.NOTE_FREQUENCY_COUNT:
		_write_word(rom, Decoder.NOTE_FREQUENCY_TABLE_ADDRESS + index * 2, 0x8000 + index)
	for index in Decoder.NOTE_DURATION_COUNT:
		_write_byte(rom, Decoder.NOTE_DURATION_TABLE_ADDRESS + index, index + 1)
	var channel_2_address := 0x4ac9
	var channel_1_address := 0x4ae0
	var channel_3_address := 0x4af0
	var vibrato_address := 0x7a4f
	var volume_address := 0x7a82
	var wave_address := 0x7acc
	for request_index in Decoder.REQUEST_COUNT:
		var table_address := Decoder.SONG_TABLE_ADDRESS + request_index * 6
		_write_word(rom, table_address, channel_2_address)
		_write_word(rom, table_address + 2, channel_1_address)
		_write_word(rom, table_address + 4, channel_3_address)
	_write_bytes(rom, channel_2_address, PackedByteArray([
		0xe7, 0x7d, 0xe4, vibrato_address & 0xff, vibrato_address >> 8,
		0xe0, volume_address & 0xff, volume_address >> 8, 0xe5, 0x40, 0xe6, 0x03,
		0xd2, 0x55, 0xff,
	]))
	_write_bytes(rom, channel_1_address, PackedByteArray([
		0xe4, vibrato_address & 0xff, vibrato_address >> 8,
		0xe0, volume_address & 0xff, volume_address >> 8, 0xe5, 0x00, 0xe6, 0x03,
		0xd2, 0x52, 0xff,
	]))
	_write_bytes(rom, channel_3_address, PackedByteArray([
		0xe4, vibrato_address & 0xff, vibrato_address >> 8,
		0xe8, wave_address & 0xff, wave_address >> 8, 0xe0, 0x40, 0xe6, 0x03,
		0xd1, 0x2b, 0xff,
	]))
	_write_bytes(rom, vibrato_address, PackedByteArray([
		1, 0, 0, vibrato_address & 0xff, vibrato_address >> 8,
	]))
	_write_bytes(rom, volume_address, PackedByteArray([0xff, 0xf0]))
	for index in 16:
		_write_byte(rom, wave_address + index, 0xff if index < 4 else 0)
	var decoded: Dictionary = Decoder.decode(rom)
	_check(decoded.ok and decoded.request_count == Decoder.REQUEST_COUNT and
		decoded.tracks.size() == 3 and decoded.tracks.channel_2.entries.size() == 30,
		"the decoder reports all 30 one-based three-track requests")
	_check(decoded.ok and decoded.note_frequencies.size() == 85 and
		decoded.note_frequencies[84] == 0x8054,
		"the decoder preserves the complete frequency-table denominator")
	_check(decoded.ok and decoded.volume_envelopes.size() == 1 and
		decoded.vibrato_envelopes.size() == 1 and decoded.wave_patterns.size() == 1 and
		decoded.vibrato_envelopes[0].loop_event_index == 0 and
		decoded.wave_patterns[0].size() == 16,
		"guest pointers become deduplicated address-free envelope and wave resources")
	_check(decoded.ok and Decoder.validate(decoded).is_empty() and
		decoded.tracks.channel_2.instructions.any(func(op: Dictionary) -> bool:
			return op.kind == "set_tempo" and op.value == 0x7d),
		"the semantic graph validates and retains the channel-specific tempo operation")
	var malformed: Dictionary = decoded.duplicate(true)
	malformed.tracks.channel_1.instructions[0].next = 9999
	_check(not Decoder.validate(malformed).is_empty(),
		"validation rejects an instruction edge outside its address-free graph")
	var invalid_rom := rom.duplicate()
	_write_word(invalid_rom, Decoder.SONG_TABLE_ADDRESS, 0x2000)
	var rejected: Dictionary = Decoder.decode(invalid_rom)
	_check(not rejected.ok and String(rejected.error).contains("outside bank"),
		"an invalid source pointer is rejected with its channel and boundary")
	for failure in _failures:
		push_error("FFA APU music decoder self-test: " + failure)
	if _failures.is_empty():
		print("FFA APU music decoder self-test: %d checks passed" % _checks)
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
