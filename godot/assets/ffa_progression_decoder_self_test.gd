extends SceneTree

const Decoder = preload("res://godot/assets/ffa_progression_decoder.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var loaded := RomSource.load_base_rom()
	if not loaded.ok:
		print("FFA progression decoder self-test: real ROM not supplied; integration case not attempted")
		quit(0)
		return
	var rom: PackedByteArray = loaded.bytes
	var decoded := Decoder.decode(rom)
	_check(decoded.ok, "supplied FFA ROM decodes both progression tables")
	if decoded.ok:
		_check(decoded.thresholds.size() == Decoder.XP_THRESHOLD_COUNT and
			decoded.thresholds[1] == 16 and decoded.thresholds[2] == 44 and
			decoded.thresholds[-1] == Decoder.XP_TERMINAL,
			"decoder retains the complete indexed XP-threshold denominator")
		_check(decoded.choices == [[1, 2, 0, 1], [1, 0, 2, 1],
			[2, 1, 0, 1], [1, 0, 1, 2]],
			"decoder preserves all four Stamina/Power/Wisdom/Will growth rows")
		_check(decoded.sources.thresholds.bank == Decoder.XP_TABLE_BANK and
			decoded.sources.thresholds.cpu_address == Decoder.XP_TABLE_CPU_ADDRESS and
			decoded.sources.choices.cpu_address == Decoder.CHOICE_TABLE_CPU_ADDRESS,
			"decoded progression data retains both source addresses")
	var bad_terminal := rom.duplicate()
	bad_terminal[Decoder.XP_TABLE_FILE_OFFSET +
		(Decoder.XP_THRESHOLD_COUNT - 1) * Decoder.XP_THRESHOLD_BYTES] = 0
	_check(not Decoder.decode(bad_terminal).ok,
		"a changed terminal threshold is rejected instead of silently accepted")
	var bad_choice := rom.duplicate()
	bad_choice[Decoder.CHOICE_TABLE_FILE_OFFSET] = 9
	_check(not Decoder.decode(bad_choice).ok,
		"a malformed growth row is rejected instead of silently accepted")
	_check(not Decoder.decode(rom.slice(0, Decoder.XP_TABLE_FILE_OFFSET)).ok,
		"a truncated ROM is rejected before progression-table reads")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
