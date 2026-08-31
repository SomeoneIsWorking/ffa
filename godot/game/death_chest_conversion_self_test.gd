extends SceneTree

const Conversion = preload("res://godot/game/death_chest_conversion.gd")

var _checks := 0

func _init() -> void:
	_check(Conversion.required_actor_ids() == [0x0C, 0x0D, 0x0E, 0x0F],
		"death-chest lifetime retains all three dynamic selectors and the source empty chest")
	var missed := Conversion.resolve(false, 0x12, PackedByteArray([0x11, 0x12, 0x14]),
		0x0438, Vector3(4.0, 1.0, 3.0))
	_check(missed.ok and not missed.converted and missed.reason == "drop_roll_missed",
		"a missed one-in-eight roll does not convert the dying actor")

	var matched := Conversion.resolve(true, 0x12, PackedByteArray([0x11, 0x12, 0x14]),
		0x0438, Vector3(4.0, 1.0, 3.0))
	_check(matched.ok and matched.converted and matched.spawn_slot == 1 and
		matched.chest_actor_id == 0x0D and matched.open_script_slot == 1 and
		matched.open_script_index == 0x0438 and matched.position == Vector3(4.0, 1.0, 3.0),
		"a matching current spawn type selects its chest actor and dynamic script slot")

	var duplicate := Conversion.resolve(true, 0x12, PackedByteArray([0x12, 0x14, 0x12]),
		0x0438, Vector3.ZERO)
	_check(duplicate.ok and duplicate.spawn_slot == 0 and duplicate.chest_actor_id == 0x0C,
		"the source scan stops on the first matching spawn type")

	var unmatched := Conversion.resolve(true, 0x15, PackedByteArray([0x11, 0x12, 0x14]),
		0x044B, Vector3(9.0, 0.0, 7.0))
	_check(unmatched.ok and unmatched.converted and unmatched.spawn_slot == 0 and
		unmatched.chest_actor_id == 0x0C and unmatched.open_script_index == 0x044B,
		"an unmatched actor defaults to source chest slot zero")

	var no_script := Conversion.resolve(true, 0x11, PackedByteArray([0x11, 0x12, 0x14]),
		0, Vector3.ZERO)
	_check(no_script.ok and not no_script.converted and no_script.reason == "no_chest_script",
		"a zero NPC_DATA chest-script index cancels conversion after slot selection")

	_check(not Conversion.resolve(true, 0x100, PackedByteArray([1, 2, 3]), 1, Vector3.ZERO).ok,
		"actor IDs outside the source byte range are rejected")
	_check(not Conversion.resolve(true, 1, PackedByteArray([1, 2]), 1, Vector3.ZERO).ok,
		"spawn-type state must contain exactly the three scanned bytes")
	_check(not Conversion.resolve(true, 1, PackedByteArray([1, 2, 3]), 0x10000, Vector3.ZERO).ok,
		"script indexes outside the source word range are rejected")
	_check(not Conversion.resolve(true, 1, PackedByteArray([1, 2, 3]), 1,
		Vector3(INF, 0.0, 0.0)).ok, "non-finite conversion positions are rejected")

	print("death chest conversion self-test: %d checks" % _checks)
	quit()

func _check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		quit(1)
		return
	_checks += 1
