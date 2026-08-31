extends SceneTree

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const NpcDecoder = preload("res://godot/assets/ffa_npc_decoder.gd")
const Decoder = preload("res://godot/assets/ffa_npc_chest_script_decoder.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_check(not Decoder.decode(PackedByteArray(), [1]).ok,
		"the chest-script decoder refuses a ROM without the pointer table")
	var loaded := RomSource.load_base_rom()
	_check(loaded.ok, "the configured base ROM is available for chest-script decoding")
	if loaded.ok:
		var indices := NpcDecoder.decode_chest_script_indices(loaded.bytes)
		var decoded := Decoder.decode(loaded.bytes, indices.get("script_indices", []))
		_check(indices.ok and indices.script_indices.size() == 26,
			"NPC_DATA supplies the complete 26-program death-chest script family")
		_check(decoded.ok and Decoder.validate(decoded).is_empty(),
			"every source death-chest script has bounded recognised control flow: %s" %
			String(decoded.get("error", "validation failed")))
		if decoded.ok:
			var candy: Dictionary = decoded.programs[0x0438]
			var random_reward: Dictionary = decoded.programs[0x0439]
			_check(candy.instructions[0].op == "give_item" and candy.instructions[1].op == "if_flags" and
					candy.instructions[3].op == "change_into_empty_chest",
				"script 0438 retains its capacity-gated reward and empty-chest conversion")
			_check(random_reward.instructions[0].op == "random" and random_reward.instructions[1].op == "if_flags" and
					int(random_reward.instructions[random_reward.instructions.size() - 2].target_script_index) == 0x0440,
				"script 0439 retains both its RNG condition and source call target")
	print("NPC chest-script decoder self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
