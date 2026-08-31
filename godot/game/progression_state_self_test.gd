extends SceneTree

const Progression = preload("res://godot/game/progression_state.gd")
const SaveStore = preload("res://godot/game/native_save_store.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var progression: RefCounted = Progression.new(3, 999990, 120)
	_check(progression.set_script_flag(0).ok and progression.set_script_flag(127).ok,
		"progression owns the complete 128-bit script flag range")
	_check(progression.get_script_flag(0).set and progression.get_script_flag(127).set,
		"progression reads script flags through the same owner")
	var initial_flags := [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
	initial_flags[15] = 0x80
	var initialized: RefCounted = Progression.new(1, 0, 0, initial_flags)
	_check(initialized.validation_error.is_empty() and initialized.get_script_flag(127).set,
		"progression installs a complete source-owned script-flag bank at construction")
	var gained: Dictionary = progression.add_experience(50)
	_check(gained.ok and gained.gained == 9 and progression.experience == Progression.MAX_EXPERIENCE,
		"experience saturates at FFA's evidenced 999999 maximum")
	var money_gain: Dictionary = progression.add_money(0xFFFF)
	_check(money_gain.ok and money_gain.gained == 0xFFFF - 120 and progression.money == 0xFFFF,
		"money gain saturates at the FFA 16-bit maximum")
	_check(progression.take_money(120).ok and progression.money == 0xFF87 and
		not progression.take_money(0xFFFF).ok, "money spending refuses an unaffordable amount")
	var snapshot: Dictionary = progression.snapshot()
	var encoded: Dictionary = SaveStore.encode({"progression": snapshot, "location": {"map": 0}})
	_check(encoded.ok and encoded.bytes.size() > 0, "native save encodes a non-empty versioned envelope")
	var decoded: Dictionary = SaveStore.decode(encoded.bytes)
	var decoded_progression: Dictionary = decoded.payload.progression if decoded.ok else {}
	var flags_match: bool = decoded_progression.has("script_flags") and decoded_progression.script_flags.size() == 16
	if flags_match:
		for index in 16:
			flags_match = flags_match and int(decoded_progression.script_flags[index]) == snapshot.script_flags[index]
	_check(decoded.ok and int(decoded_progression.get("level", -1)) == snapshot.level and
		int(decoded_progression.get("experience", -1)) == snapshot.experience and
		int(decoded_progression.get("money", -1)) == snapshot.money and flags_match,
		"native save decodes the exact progression payload")
	var corrupted: PackedByteArray = encoded.bytes.duplicate()
	corrupted[13] = 48 if corrupted[13] != 48 else 49
	_check(not SaveStore.decode(corrupted).ok, "native save rejects a checksum mutation")
	_check(not SaveStore.decode("{}".to_utf8_buffer()).ok, "native save rejects an unsupported schema")
	var old_schema := JSON.stringify({"magic": SaveStore.MAGIC, "version": 1}).to_utf8_buffer()
	_check(not SaveStore.decode(old_schema).ok, "native save rejects the superseded version-1 schema")
	_check(not progression.set_script_flag(128).ok and not progression.set_money(0x10000),
		"progression rejects out-of-range flag and money values")
	_check(not progression.set_script_flags([0]).ok,
		"progression refuses an incomplete script-flag bank")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
